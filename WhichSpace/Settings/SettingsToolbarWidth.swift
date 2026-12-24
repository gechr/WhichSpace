import AppKit

/// Finds how wide the settings window has to be for its toolbar.
///
/// AppKit neither wraps a tab's name nor publishes the space one takes, and it
/// collapses the search field to a button when the row is too narrow. Laying
/// the same toolbar out in a window that never appears gives the exact answer
/// for whatever the names are.
@MainActor
enum SettingsToolbarWidth {
    /// The width of every settings pane: the usual one, or more when the names
    /// in the current language need it.
    private(set) static var paneContentWidth = Layout.settingsPaneMinimumContentWidth

    /// Measures the toolbar. Call before the panes exist: this lays out a
    /// window, which aborts when it happens inside a SwiftUI update.
    static func updatePaneContentWidth() {
        let tabs = SettingsPaneID.allCases.filter(\.isAvailable).map { ($0.localizedName, $0.symbolName) }
        paneContentWidth = max(Layout.settingsPaneMinimumContentWidth, minimum(for: tabs) ?? 0)
    }

    /// Past this the names are not what is wrong, so the usual width stands
    private static let limit = 1200

    /// The narrowest content width that shows every tab beside a full search
    /// field, or nil when none does.
    static func minimum(for tabs: [(title: String, symbolName: String)]) -> Double? {
        let search = SettingsSearchController.makeSearchItem()
        let items = Items(tabs: tabs, search: search)
        let toolbar = NSToolbar(identifier: "settingsToolbarWidth")
        toolbar.delegate = items
        toolbar.displayMode = .iconAndLabel
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.toolbar = toolbar
        window.toolbarStyle = .expanded

        func fits(_ width: Int) -> Bool {
            window.setContentSize(CGSize(width: width, height: 100))
            window.layoutIfNeeded()
            return search.searchField.window != nil
                && search.searchField.frame.width >= SettingsSearchController.searchFieldWidth
                && toolbar.visibleItems?.count == toolbar.items.count
        }

        var tooNarrow = 0
        var enough = limit
        guard fits(enough) else {
            return nil
        }
        while enough - tooNarrow > 1 {
            let middle = (tooNarrow + enough) / 2
            if fits(middle) {
                enough = middle
            } else {
                tooNarrow = middle
            }
        }
        return Double(enough)
    }

    /// The settings toolbar's items: a tab for each pane, then the search field
    /// at the far end.
    private final class Items: NSObject, NSToolbarDelegate {
        private let tabs: [(title: String, symbolName: String)]
        private let search: SettingsSearchItem

        init(tabs: [(title: String, symbolName: String)], search: SettingsSearchItem) {
            self.tabs = tabs
            self.search = search
        }

        private var tabIdentifiers: [NSToolbarItem.Identifier] {
            tabs.indices.map { NSToolbarItem.Identifier(String($0)) }
        }

        func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
            tabIdentifiers + [.flexibleSpace, search.itemIdentifier]
        }

        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
            toolbarDefaultItemIdentifiers(toolbar)
        }

        func toolbarSelectableItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
            tabIdentifiers
        }

        func toolbar(
            _: NSToolbar,
            itemForItemIdentifier identifier: NSToolbarItem.Identifier,
            willBeInsertedIntoToolbar _: Bool
        ) -> NSToolbarItem? {
            guard let index = Int(identifier.rawValue), tabs.indices.contains(index) else {
                return search
            }
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = tabs[index].title
            item.image = NSImage(systemSymbolName: tabs[index].symbolName, accessibilityDescription: nil)
            return item
        }
    }
}
