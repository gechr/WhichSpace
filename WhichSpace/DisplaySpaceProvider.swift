import Cocoa

// MARK: - Display Space Provider Protocol

/// Protocol for abstracting CGS display space functions for testability
protocol DisplaySpaceProvider: Sendable {
    // swiftlint:disable:next discouraged_optional_collection
    func copyManagedDisplaySpaces() -> [NSDictionary]?
    func copyActiveMenuBarDisplayIdentifier() -> String?
    func displayBounds(forIdentifier identifier: String) -> CGRect?
    @MainActor func screenOrder() -> [String]
    func fullscreenOwnerPIDs(forSpaceIDs spaceIDs: [Int]) -> [Int: pid_t]
    func spacesWithWindows(forSpaceIDs spaceIDs: [Int]) -> Set<Int>
    /// Which of the Spaces have windows, or `.unknown` when the window list
    /// could not be read, so a caller can tell an empty Space from an unread one.
    func windowOccupancy(forSpaceIDs spaceIDs: [Int]) -> WindowOccupancy
    func windowOwnerPIDs(forSpaceIDs spaceIDs: [Int]) -> [Int: [pid_t]]
}

/// Window occupancy as read from WindowServer.
enum WindowOccupancy: Equatable {
    /// The Spaces, among those asked about, that have windows
    case known(Set<Int>)
    /// The window list could not be read
    case unknown
}

extension DisplaySpaceProvider {
    func windowOccupancy(forSpaceIDs spaceIDs: [Int]) -> WindowOccupancy {
        .known(spacesWithWindows(forSpaceIDs: spaceIDs))
    }
}

// MARK: - Space Content Windows

/// Picks the windows that count as a Space's content.
enum SpaceContentWindows {
    private static let systemBundleIDs = ["com.apple.WindowManager", "com.apple.dock"]

    /// The processes that draw Mission Control. On macOS 27 WindowManager
    /// puts a layer-0 title or thumbnail backdrop on every Desktop while
    /// Mission Control is open, so an empty Desktop has a window too.
    static var systemPIDs: Set<pid_t> {
        Set(systemBundleIDs.flatMap {
            NSRunningApplication.runningApplications(withBundleIdentifier: $0).map(\.processIdentifier)
        })
    }

    /// Regular layer-0 windows, front to back. Windows of 5x5 or smaller are
    /// likely utility or overlay windows.
    static func qualifying(
        in windowList: [[String: Any]],
        excluding excludedPIDs: Set<pid_t> = systemPIDs
    ) -> [(id: Int, pid: pid_t)] {
        windowList.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double,
                  width > 5, height > 5,
                  let id = window[kCGWindowNumber as String] as? Int,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  !excludedPIDs.contains(pid)
            else {
                return nil
            }
            return (id, pid)
        }
    }
}

// MARK: - Fullscreen Space Owners

enum FullscreenSpaceOwners {
    /// Settings and picker windows can briefly belong to another app's
    /// fullscreen Space. Exclude every running copy, including debug builds,
    /// and the processes that draw Mission Control.
    static var excludedPIDs: Set<pid_t> {
        var pids = SpaceContentWindows.systemPIDs
        pids.insert(ProcessInfo.processInfo.processIdentifier)
        if let bundleID = Bundle.main.bundleIdentifier {
            let copies = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            pids.formUnion(copies.map(\.processIdentifier))
        }
        return pids
    }

    static func bundleIdentifier(for owner: pid_t) -> String? {
        NSRunningApplication(processIdentifier: owner)?.bundleIdentifier
    }

    /// Keep the first available value for each app in tile order. A second
    /// instance can supply the value if the first has already exited.
    static func uniqueAppValues<Value>(
        for owners: [pid_t],
        bundleIdentifier: (pid_t) -> String?,
        resolve: (pid_t) -> Value?
    ) -> [Value] {
        guard owners.count > 1 else {
            return owners.compactMap(resolve)
        }
        var processes = Set<pid_t>()
        var bundles = Set<String>()
        return owners.compactMap { owner in
            guard processes.insert(owner).inserted else {
                return nil
            }
            let bundle = bundleIdentifier(owner)
            guard bundle.map(bundles.contains) != true, let value = resolve(owner) else {
                return nil
            }
            if let bundle {
                bundles.insert(bundle)
            }
            return value
        }
    }

    /// Front-to-back owner order matters when a fullscreen Space has several
    /// windows. During dismissal WindowServer can own the frontmost window
    /// while it animates the outgoing Space. Only apps can own the tile.
    static func candidates(
        in windowList: [[String: Any]],
        runningAppPIDs: Set<pid_t> = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
    ) -> [(pid: pid_t, windows: [Int])] {
        let eligible = runningAppPIDs.subtracting(excludedPIDs)
        var windowsByPID: [pid_t: [Int]] = [:]
        var orderedPIDs: [pid_t] = []
        for window in windowList {
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let id = window[kCGWindowNumber as String] as? Int,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  eligible.contains(pid)
            else {
                continue
            }
            if windowsByPID[pid] == nil {
                orderedPIDs.append(pid)
            }
            windowsByPID[pid, default: []].append(id)
        }
        return orderedPIDs.map { ($0, windowsByPID[$0, default: []]) }
    }
}

// MARK: - Managed Space Kind

/// Classifies raw space dictionaries returned by `CGSCopyManagedDisplaySpaces`.
enum ManagedSpaceKind {
    /// `CGSSpaceTypeSystem`, including legacy Dashboard spaces.
    private static let systemType = 2

    /// System spaces are excluded from Mission Control's Desktop list.
    static func isSystemSpace(_ space: [String: Any]) -> Bool {
        (space["type"] as? Int) == systemType
    }
}

// MARK: - Display Geometry

/// Resolves a CGS "Display Identifier" UUID string to its global CG frame.
/// Returns nil for identifiers with no matching display, including the
/// literal "Main" used when "Displays have separate Spaces" is off.
enum DisplayGeometry {
    static func bounds(forDisplayIdentifier identifier: String) -> CGRect? {
        guard let uuid = CFUUIDCreateFromString(nil, identifier as CFString) else {
            return nil
        }
        let displayID = CGDisplayGetDisplayIDFromUUID(uuid)
        guard displayID != kCGNullDirectDisplay else {
            return nil
        }
        return CGDisplayBounds(displayID)
    }

    /// UUID strings of the displays in `NSScreen.screens` order, menu bar
    /// screen first.
    @MainActor static func screenOrder() -> [String] {
        NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let displayID = screen.deviceDescription[key] as? CGDirectDisplayID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
            else {
                return nil
            }
            return CFUUIDCreateString(nil, uuid) as String?
        }
    }
}

// MARK: - Display Arrangement

/// Orders display-keyed items by physical monitor position, left to right
/// then top to bottom. Generic so the snapshot builder and the space
/// switcher share one definition of arrangement order.
enum DisplayArrangement {
    /// Stable sort by (origin.x, origin.y) of each item's display frame in
    /// global CG coordinates. Returns `items` unchanged when any frame is
    /// unresolvable, keeping CGS order rather than sorting a partial set.
    static func sorted<Element>(
        _ items: [Element],
        identifier: (Element) -> String,
        bounds: (String) -> CGRect?
    ) -> [Element] {
        guard items.count > 1 else {
            return items
        }
        var frames: [CGRect] = []
        for item in items {
            guard let frame = bounds(identifier(item)) else {
                return items
            }
            frames.append(frame)
        }
        let order = items.indices.sorted { lhs, rhs in
            let left = frames[lhs]
            let right = frames[rhs]
            if left.origin.x != right.origin.x {
                return left.origin.x < right.origin.x
            }
            if left.origin.y != right.origin.y {
                return left.origin.y < right.origin.y
            }
            // Swift's sort is not guaranteed stable; equal frames (e.g.
            // mirrored displays) keep their CGS relative order.
            return lhs < rhs
        }
        return order.map { items[$0] }
    }

    /// Stable sort by each item's position in `screenOrder`. Returns `items`
    /// unchanged when any identifier is missing from it, including the
    /// literal "Main", keeping CGS order rather than sorting a partial set.
    static func screenOrdered<Element>(
        _ items: [Element],
        identifier: (Element) -> String,
        screenOrder: [String]
    ) -> [Element] {
        guard items.count > 1 else {
            return items
        }
        let positions = Dictionary(screenOrder.enumerated().map { ($1.uppercased(), $0) }) { first, _ in first }
        var ranks: [Int] = []
        for item in items {
            guard let rank = positions[identifier(item).uppercased()] else {
                return items
            }
            ranks.append(rank)
        }
        let order = items.indices.sorted { lhs, rhs in
            ranks[lhs] != ranks[rhs] ? ranks[lhs] < ranks[rhs] : lhs < rhs
        }
        return order.map { items[$0] }
    }
}

// MARK: - CGSDisplaySpaceProvider

/// Default implementation using the actual CGS/SLS functions
struct CGSDisplaySpaceProvider: DisplaySpaceProvider {
    /// Window server attribute bit set while a window is ordered in,
    /// including windows on other Spaces and displays.
    private static let orderedInAttribute: UInt64 = 0x2

    /// Tag bits carried by windows that are ordered out yet still occupy
    /// their Space: minimized to the Dock (bit 60, bit 58 on older
    /// releases) or part of a hidden app (bit 39).
    private static let orderedOutOccupantTags: UInt64 = 0x1400_0080_0000_0000

    private let conn: Int32

    init() {
        conn = _CGSDefaultConnection()
    }

    /// Whether iterator state describes a window that occupies its Space.
    /// A closed window an app keeps alive in the window server clears the
    /// ordered-in attribute and carries none of the minimized or hidden
    /// tags, yet still reports the Space it was last on. Counting it kept
    /// the app's icon on that Space until the app quit (issue #86).
    static func isSpaceOccupant(attributes: UInt64, tags: UInt64) -> Bool {
        attributes & orderedInAttribute != 0 || tags & orderedOutOccupantTags != 0
    }

    /// Filters `windowIDs` to windows that occupy their Space, dropping
    /// closed windows the owning app never released. Returns the input
    /// unchanged when the query fails so occupancy degrades to the
    /// unfiltered behavior rather than reporting every Space empty.
    private func spaceOccupantWindowIDs(_ windowIDs: [Int]) -> [Int] {
        guard !windowIDs.isEmpty,
              let query = SLSWindowQueryWindows(conn, windowIDs as CFArray, Int32(windowIDs.count))
        else {
            return windowIDs
        }
        let queryObject = query.takeRetainedValue()
        guard let result = SLSWindowQueryResultCopyWindows(queryObject) else {
            return windowIDs
        }
        let iterator = result.takeRetainedValue()
        var occupants: Set<Int> = []
        while SLSWindowIteratorAdvance(iterator) {
            let attributes = SLSWindowIteratorGetAttributes(iterator)
            let tags = SLSWindowIteratorGetTags(iterator)
            if Self.isSpaceOccupant(attributes: attributes, tags: tags) {
                occupants.insert(Int(SLSWindowIteratorGetWindowID(iterator)))
            }
        }
        return windowIDs.filter(occupants.contains)
    }

    // swiftlint:disable:next discouraged_optional_collection
    func copyManagedDisplaySpaces() -> [NSDictionary]? {
        guard let result = CGSCopyManagedDisplaySpaces(conn) else {
            return nil
        }
        return result.takeRetainedValue() as? [NSDictionary]
    }

    func copyActiveMenuBarDisplayIdentifier() -> String? {
        guard let result = CGSCopyActiveMenuBarDisplayIdentifier(conn) else {
            return nil
        }
        return result.takeRetainedValue() as String
    }

    func displayBounds(forIdentifier identifier: String) -> CGRect? {
        DisplayGeometry.bounds(forDisplayIdentifier: identifier)
    }

    @MainActor func screenOrder() -> [String] {
        DisplayGeometry.screenOrder()
    }

    func spacesWithWindows(forSpaceIDs spaceIDs: [Int]) -> Set<Int> {
        guard case let .known(spaces) = windowOccupancy(forSpaceIDs: spaceIDs) else {
            return []
        }
        return spaces
    }

    func windowOccupancy(forSpaceIDs spaceIDs: [Int]) -> WindowOccupancy {
        // Get all windows (not just on-screen) to detect windows on other spaces
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return .unknown
        }

        let windowIDs = SpaceContentWindows.qualifying(in: windowList).map(\.id)
        let occupantIDs = spaceOccupantWindowIDs(windowIDs)
        guard !occupantIDs.isEmpty else {
            return .known([])
        }

        // Single batch call to get all spaces for all windows
        // Selector 0x7 = all spaces the windows are on
        guard let result = SLSCopySpacesForWindows(conn, 0x7, occupantIDs as CFArray),
              let spaces = result.takeRetainedValue() as? [Int]
        else {
            return .unknown
        }

        let spaceIDSet = Set(spaceIDs)
        return .known(Set(spaces).intersection(spaceIDSet))
    }

    /// Maps each fullscreen space ID to the PID of the app whose window lives on it.
    /// Windows are grouped by owning app (front-to-back) so each app needs one
    /// batched space query, and the walk stops once every space is resolved.
    func fullscreenOwnerPIDs(forSpaceIDs spaceIDs: [Int]) -> [Int: pid_t] {
        guard !spaceIDs.isEmpty else {
            return [:]
        }
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }

        let candidates = FullscreenSpaceOwners.candidates(in: windowList)
        let occupantIDs = Set(spaceOccupantWindowIDs(candidates.flatMap(\.windows)))
        var unresolved = Set(spaceIDs)
        var owners: [Int: pid_t] = [:]
        for (pid, windows) in candidates {
            guard !unresolved.isEmpty else {
                break
            }
            let windowNumbers = windows.filter(occupantIDs.contains)
            guard !windowNumbers.isEmpty,
                  let result = SLSCopySpacesForWindows(conn, 0x7, windowNumbers as CFArray)
            else {
                continue
            }
            let spaces = result.takeRetainedValue() as? [Int] ?? []
            for spaceID in spaces where unresolved.contains(spaceID) {
                owners[spaceID] = pid
                unresolved.remove(spaceID)
            }
        }
        return owners
    }

    /// Maps each requested Space ID to the apps with qualifying windows on
    /// it, frontmost app first. Windows are grouped by owning app so each app
    /// needs one batched space query in the common case.
    func windowOwnerPIDs(forSpaceIDs spaceIDs: [Int]) -> [Int: [pid_t]] {
        guard !spaceIDs.isEmpty else {
            return [:]
        }
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }

        var windowsByPID: [pid_t: [Int]] = [:]
        var orderedPIDs: [pid_t] = []
        for window in SpaceContentWindows.qualifying(in: windowList) {
            if windowsByPID[window.pid] == nil {
                orderedPIDs.append(window.pid)
            }
            windowsByPID[window.pid, default: []].append(window.id)
        }

        let occupantIDs = Set(spaceOccupantWindowIDs(Array(windowsByPID.values.joined())))
        let appWindows = orderedPIDs.map { pid in
            (pid: pid, windowIDs: windowsByPID[pid, default: []].filter(occupantIDs.contains))
        }
        return Self.resolveWindowOwners(appWindows: appWindows, spaceIDs: spaceIDs) { windowNumbers in
            guard let result = SLSCopySpacesForWindows(conn, 0x7, windowNumbers as CFArray) else {
                return []
            }
            return result.takeRetainedValue() as? [Int] ?? []
        }
    }

    /// Resolves each app's Space occupancy from its windows. The batched
    /// query returns the union over an app's windows, so an app that covers
    /// every requested Space is re-queried per window: a window assigned to
    /// all Spaces is dropped rather than attributing the app everywhere,
    /// while an app with one real window per Space keeps them all. The
    /// filter is skipped for a single requested Space, where every window
    /// trivially covers the whole set.
    static func resolveWindowOwners(
        appWindows: [(pid: pid_t, windowIDs: [Int])],
        spaceIDs: [Int],
        spacesForWindows: ([Int]) -> [Int]
    ) -> [Int: [pid_t]] {
        let requested = Set(spaceIDs)
        guard !requested.isEmpty else {
            return [:]
        }
        var owners: [Int: [pid_t]] = [:]
        for app in appWindows where !app.windowIDs.isEmpty {
            var covered = Set(spacesForWindows(app.windowIDs)).intersection(requested)
            if covered == requested, requested.count > 1 {
                var surviving: Set<Int> = []
                for windowID in app.windowIDs {
                    let windowSpaces = Set(spacesForWindows([windowID])).intersection(requested)
                    if windowSpaces != requested {
                        surviving.formUnion(windowSpaces)
                    }
                }
                covered = surviving
            }
            for spaceID in spaceIDs where covered.contains(spaceID) {
                owners[spaceID, default: []].append(app.pid)
            }
        }
        return owners
    }
}
