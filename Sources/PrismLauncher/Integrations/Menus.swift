import AppKit

extension AppController {
    func configureMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu(title: "PrismLauncher")
        app.addItem(menuItem(String(localized: "Open PrismLauncher"), #selector(openMenuAction)))
        app.addItem(menuItem(String(localized: "Settings…"), #selector(settingsMenuAction), key: ","))
        app.addItem(.separator())
        app.addItem(menuItem(String(localized: "Quit PrismLauncher"), #selector(quitMenuAction), key: "q"))
        menu.addItem(appItem)
        appItem.submenu = app

        let editItem = NSMenuItem()
        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(editItem)
        editItem.submenu = edit
        NSApp.mainMenu = menu
    }

    func updateStatusItem() {
        guard model.preferences.showMenuBar else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: nil)
            image?.isTemplate = true
            button.image = image ?? (brandImage.copy() as? NSImage)
            button.target = self
            button.action = #selector(statusButtonPressed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "PrismLauncher"
            button.setAccessibilityLabel(String(localized: "Open PrismLauncher"))
        }
        statusItem = item
    }

    @objc private func statusButtonPressed(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(menuItem(String(localized: "Settings…"), #selector(settingsMenuAction), key: ","))
            menu.addItem(.separator())
            menu.addItem(menuItem(String(localized: "Quit PrismLauncher"), #selector(quitMenuAction), key: "q"))
            let y = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: y), in: button)
        } else {
            toggleLauncher()
        }
    }

    private func menuItem(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func openMenuAction() { present() }
    @objc private func settingsMenuAction() { showSettings() }
    @objc private func quitMenuAction() { NSApp.terminate(nil) }
}
