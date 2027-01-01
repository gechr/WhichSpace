import AppKit

// MARK: - StatusMenuSpaceItems

/// The status menu's Space items, which start out hidden. The first group acts
/// on the Space the menu was opened over, and the second lists other Spaces.
/// The separator below each group shows only along with it, so the menu never
/// has two in a row. Their shortcuts need Command: a bare letter types into the
/// label field, where Command-C and Command-X copy and cut.
@MainActor
final class StatusMenuSpaceItems {
    /// Hides the Space the menu was opened over, or shows it when it is a
    /// hidden one that is only visible because it is active
    let visibility = NSMenuItem(title: Localization.actionHideSpace, action: nil, keyEquivalent: "h")
    /// Closes the Space the menu was opened over
    let close = NSMenuItem(title: Localization.actionCloseSpace, action: nil, keyEquivalent: "w")
    let actionsSeparator = NSMenuItem.separator()
    /// Holds the submenu of hidden Spaces
    let hidden = NSMenuItem(title: Localization.menuHiddenSpaces, action: nil, keyEquivalent: "")
    let hiddenSeparator = NSMenuItem.separator()

    /// Whether the visibility item offers to show the Space or to hide it.
    var offersShow = false {
        didSet {
            visibility.title = offersShow ? Localization.actionShowSpace : Localization.actionHideSpace
            visibility.image = NSImage(
                systemSymbolName: offersShow ? "eye" : "eye.slash", accessibilityDescription: nil
            )
        }
    }

    init() {
        for item in [visibility, close, actionsSeparator, hidden, hiddenSeparator] {
            item.isHidden = true
        }
    }

    func updateSeparators() {
        actionsSeparator.isHidden = visibility.isHidden && close.isHidden
        hiddenSeparator.isHidden = hidden.isHidden
    }
}

// MARK: - MenuBuilder

/// Builds the status menu and the left-click Space picker menu. All
/// configuration lives in the settings window.
@MainActor
enum MenuBuilder {
    /// Builds the right-click status menu: version header, a "Label" header
    /// over the label field, the Space items, Settings, Check for Updates, and
    /// Quit. The caller owns the field and the Space items, and points them at
    /// a Space before each presentation.
    static func buildMenu(
        target: AnyObject,
        labelField: SpaceLabelMenuField,
        spaceItems: StatusMenuSpaceItems
    ) -> NSMenu {
        let menu = NSMenu()

        configureVersionHeader(in: menu)
        let labelHeader = NSMenuItem(title: Localization.menuLabel, action: nil, keyEquivalent: "")
        labelHeader.isEnabled = false
        labelHeader.image = NSImage(systemSymbolName: "character.textbox", accessibilityDescription: nil)
        showImage(of: labelHeader)
        menu.addItem(labelHeader)
        let labelItem = NSMenuItem()
        labelItem.view = labelField
        menu.addItem(labelItem)
        menu.addItem(.separator())
        for (item, symbolName) in [
            (spaceItems.visibility, "eye.slash"),
            (spaceItems.close, "rectangle.badge.xmark"),
            (spaceItems.hidden, "rectangle.stack"),
        ] {
            item.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            showImage(of: item)
        }
        for item in [
            spaceItems.visibility, spaceItems.close, spaceItems.actionsSeparator,
            spaceItems.hidden, spaceItems.hiddenSeparator,
        ] {
            menu.addItem(item)
        }
        configureSettingsMenuItem(in: menu, target: target)
        menu.addItem(.separator())
        configureUpdateMenuItem(in: menu, target: target)
        configureQuitMenuItem(in: menu)

        return menu
    }

    // MARK: - Hidden Spaces Menu

    /// Builds the submenu of hidden Spaces. Choosing one shows it in the menu
    /// bar again. Show All appears once there is more than one to show.
    static func buildHiddenSpacesMenu(
        entries: [HiddenSpaceEntry],
        target: AnyObject,
        showAction: Selector,
        showAllAction: Selector
    ) -> NSMenu {
        let menu = NSMenu()
        for entry in entries {
            let item = NSMenuItem(title: entry.title, action: showAction, keyEquivalent: "")
            item.target = target
            item.image = entry.icon
            showImage(of: item)
            item.representedObject = entry.spaceID
            menu.addItem(item)
        }
        if entries.count > 1 {
            menu.addItem(.separator())
            addMenuItem(to: menu, title: Localization.actionShowAll, action: showAllAction, target: target)
        }
        return menu
    }

    // MARK: - Space Picker Menu

    /// Builds the transient menu shown on left-click in single-icon mode: one
    /// item per Space, rendered exactly like its status bar icon, titled with
    /// its Desktop name and the icons of the apps on it per the picker style,
    /// with a checkmark on the active Space.
    static func buildSpacePickerMenu(
        entries: [SpacePickerEntry],
        style: SpacePickerStyle,
        emptyIndicator: SpacePickerEmptyIndicator,
        target: AnyObject
    ) -> NSMenu {
        let menu = NSMenu()
        for entry in entries {
            let item = NSMenuItem(
                title: entry.title,
                action: #selector(ActionHandler.switchToPickedSpace(_:)),
                keyEquivalent: entry.keyEquivalent
            )
            // Bare digits and letters: the initializer defaults the mask to Command
            item.keyEquivalentModifierMask = []
            item.target = target
            item.image = entry.icon
            showImage(of: item)
            item.state = entry.isActive ? .on : .off
            item.representedObject = entry
            if let attributed = attributedTitle(for: entry, style: style, emptyIndicator: emptyIndicator) {
                // AppKit draws the plain title in place of an empty
                // attributed one, so a blanked row clears the title itself
                // and keeps the Desktop name as a tooltip
                if attributed.length == 0 {
                    item.title = ""
                    item.toolTip = entry.title
                } else {
                    item.attributedTitle = attributed
                    // An empty Space indicator on its own does not name the
                    // Space either, so those rows keep the tooltip too
                    if style == .icons, entry.appIcons.isEmpty, entry.overflowCount == 0 {
                        item.toolTip = entry.title
                    }
                }
            }
            menu.addItem(item)
        }
        configureHiddenSettingsItem(in: menu, target: target)
        return menu
    }

    /// Hidden items still match key equivalents, so Cmd+, keeps opening the
    /// settings window while this menu is tracking instead of falling through
    /// to the app's hidden main menu.
    private static func configureHiddenSettingsItem(in menu: NSMenu, target: AnyObject) {
        let item = NSMenuItem(
            title: Localization.menuSettingsWindow,
            action: #selector(ActionHandler.openSettingsWindow),
            keyEquivalent: ","
        )
        item.keyEquivalentModifierMask = [.command]
        item.target = target
        item.isHidden = true
        menu.addItem(item)
    }

    /// The attributed row title carrying the app icons, or nil when the plain
    /// title already says everything: name mode, fullscreen rows, and an empty
    /// Space with no indicator in the combined style. An empty string blanks
    /// the row entirely, in the none style or for an empty Space with no
    /// indicator in icons mode.
    static func attributedTitle(
        for entry: SpacePickerEntry,
        style: SpacePickerStyle,
        emptyIndicator: SpacePickerEmptyIndicator
    ) -> NSAttributedString? {
        if style == .none {
            return NSAttributedString(string: "")
        }
        guard style != .name, entry.targetSpace != nil else {
            return nil
        }
        let isEmpty = entry.appIcons.isEmpty && entry.overflowCount == 0
        if isEmpty, style == .both, emptyIndicator == .none {
            return nil
        }
        let font = NSFont.menuFont(ofSize: 0)
        let result = NSMutableAttributedString()
        if style == .both {
            // No foreground color on the name run: the menu substitutes the
            // highlight and dark-mode colors only for unstyled text
            result.append(NSAttributedString(string: entry.title + "  ", attributes: [.font: font]))
        }
        if isEmpty {
            // A dim indicator in place of the app icons
            result.append(NSAttributedString(
                string: emptyIndicator.placeholder,
                attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
            ))
            return result
        }
        let side = Layout.spacePickerAppIconSize
        for (index, icon) in entry.appIcons.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\u{2009}", attributes: [.font: font]))
            }
            let attachment = NSTextAttachment()
            attachment.image = icon
            // An icon taller than the font's ascent grows the line box and
            // drags the title off the row's centre with it, so the icon is
            // held inside the ascent and centred on the cap height
            attachment.bounds = CGRect(x: 0, y: (font.capHeight - side) / 2, width: side, height: side)
            result.append(NSAttributedString(attachment: attachment))
        }
        if entry.overflowCount > 0 {
            result.append(NSAttributedString(
                string: " +\(entry.overflowCount)",
                attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
            ))
        }
        // An attachment run carries no font of its own, so the line would
        // otherwise take its metrics from the default font while the icons
        // are placed against the menu font, tilting them off centre
        result.addAttribute(.font, value: font, range: NSRange(location: 0, length: result.length))
        return result
    }

    // MARK: - Version Header

    private static func configureVersionHeader(in menu: NSMenu) {
        let title = "\(AppInfo.appName) v\(AppInfo.version)"
        let versionItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        versionItem.toolTip = AppInfo.website
        // White on a dark menu and navy on a light one, whichever icon style
        // macOS uses for the app icon
        if let icon = NSImage(named: "MenuIcon") {
            versionItem.image = icon
            showImage(of: versionItem)
        }
        menu.addItem(versionItem)
        menu.addItem(.separator())
    }

    // MARK: - Update

    private static func configureUpdateMenuItem(in menu: NSMenu, target: AnyObject) {
        let updateItem = addMenuItem(
            to: menu,
            title: Localization.actionCheckForUpdates,
            action: #selector(ActionHandler.checkForUpdates),
            target: target,
            symbolName: "square.and.arrow.down",
            toolTip: String(format: Localization.tipCheckForUpdates, AppInfo.appName)
        )
        updateItem.keyEquivalent = "u"
        updateItem.keyEquivalentModifierMask = [.command]
    }

    // MARK: - Settings

    private static func configureSettingsMenuItem(in menu: NSMenu, target: AnyObject) {
        let settingsItem = addMenuItem(
            to: menu,
            title: Localization.menuSettingsWindow,
            action: #selector(ActionHandler.openSettingsWindow),
            target: target,
            symbolName: "gearshape",
            toolTip: String(format: Localization.tipSettingsWindow, AppInfo.appName)
        )
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = [.command]
    }

    // MARK: - Quit

    private static func configureQuitMenuItem(in menu: NSMenu) {
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: Localization.actionQuit,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.image = NSImage(systemSymbolName: "xmark.rectangle", accessibilityDescription: nil)
        showImage(of: quitItem)
        quitItem.toolTip = String(format: Localization.tipQuit, AppInfo.appName)
        menu.addItem(quitItem)
    }

    // MARK: - Helpers

    @discardableResult
    private static func addMenuItem(
        to menu: NSMenu,
        title: String,
        action: Selector,
        target: AnyObject?,
        symbolName: String? = nil,
        toolTip: String? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        if let symbolName {
            item.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            showImage(of: item)
        }
        item.toolTip = toolTip
        menu.addItem(item)
        return item
    }

    /// macOS 27 hides item images unless the system setting shows them;
    /// the app's menus show their own regardless. Builds against an older
    /// SDK, which has no such setting, skip it.
    private static func showImage(of item: NSMenuItem) {
        #if compiler(>=6.4)
            if #available(macOS 27.0, *) {
                item.preferredImageVisibility = .visible
            }
        #endif
    }
}
