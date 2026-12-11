//
//  StatusMenuBuilder.swift
//  Mitori
//
//  Created by @Zach677 on 2026/11/25.
//

import AppKit

@MainActor
enum StatusMenuBuilder {
    struct Actions {
        weak var target: AnyObject?
        var addAccount: Selector
        var refreshAll: Selector
        var openSettings: Selector
        var openAbout: Selector
        var quit: Selector
    }

    static func populateContextMenu(
        _ menu: NSMenu,
        hasAccounts: Bool,
        isRefreshingAll: Bool,
        actions: Actions
    ) {
        menu.removeAllItems()
        menu.autoenablesItems = false

        if hasAccounts {
            let refreshAllItem = NSMenuItem(title: "Refresh All", action: actions.refreshAll, keyEquivalent: "R")
            refreshAllItem.keyEquivalentModifierMask = [.command, .shift]
            refreshAllItem.target = actions.target
            refreshAllItem.isEnabled = !isRefreshingAll
            refreshAllItem.identifier = NSUserInterfaceItemIdentifier("menu.refresh-all")
            menu.addItem(refreshAllItem)
        }

        let addAccountItem = NSMenuItem(title: "Add Account…", action: actions.addAccount, keyEquivalent: "n")
        addAccountItem.keyEquivalentModifierMask = .command
        addAccountItem.target = actions.target
        addAccountItem.identifier = NSUserInterfaceItemIdentifier("menu.add-account")
        menu.addItem(addAccountItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: actions.openSettings, keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = .command
        settingsItem.target = actions.target
        settingsItem.identifier = NSUserInterfaceItemIdentifier("menu.settings")
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            settingsItem.preferredImageVisibility = .hidden
        }
        #endif
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: "About Mitori", action: actions.openAbout, keyEquivalent: "")
        aboutItem.target = actions.target
        aboutItem.identifier = NSUserInterfaceItemIdentifier("menu.about")
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Mitori", action: actions.quit, keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = .command
        quitItem.target = actions.target
        quitItem.identifier = NSUserInterfaceItemIdentifier("menu.quit")
        menu.addItem(quitItem)
    }
}
