//
//  MenuBarLifecycleTests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/03/25.
//

import AppKit
import Foundation
import Testing

@testable import Mitori

@MainActor
struct DockIconPolicyControllerTests {
    @MainActor
    private final class WindowState {
        var isVisible: Bool
        var applied: [NSApplication.ActivationPolicy] = []

        init(isVisible: Bool) {
            self.isVisible = isVisible
        }
    }

    @Test
    func hidesInAccessoryModeWhenNoWindowIsVisibleAndPreferenceIsOn() {
        let state = WindowState(isVisible: true)
        let controller = DockIconPolicyController(
            hidesWhenClosed: { true },
            hasVisibleWindow: { state.isVisible },
            applyPolicy: { state.applied.append($0) }
        )

        controller.update()
        #expect(controller.currentPolicy == .regular)
        #expect(state.applied == [.regular])

        state.isVisible = false
        controller.update()
        #expect(controller.currentPolicy == .accessory)
        #expect(state.applied == [.regular, .accessory])
    }

    @Test
    func staysRegularWhenHidePreferenceIsOff() {
        let state = WindowState(isVisible: false)
        let controller = DockIconPolicyController(
            hidesWhenClosed: { false },
            hasVisibleWindow: { false },
            applyPolicy: { state.applied.append($0) }
        )

        controller.update()
        #expect(controller.currentPolicy == .regular)
        #expect(state.applied == [.regular])
    }

    @Test
    func ensureRegularSynchronizesPolicySoClosingReturnsToAccessory() {
        let state = WindowState(isVisible: false)
        let controller = DockIconPolicyController(
            hidesWhenClosed: { true },
            hasVisibleWindow: { state.isVisible },
            applyPolicy: { state.applied.append($0) }
        )

        controller.ensureRegular()
        #expect(controller.currentPolicy == .regular)
        #expect(state.applied == [.regular])

        // Even if no regular window stays visible, update() transitions back to .accessory.
        state.isVisible = false
        controller.update()
        #expect(controller.currentPolicy == .accessory)
        #expect(state.applied == [.regular, .accessory])
    }

    @Test
    func hideDockIconSettingDefaultsToTrue() throws {
        let suiteName = "test.dock.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = RefreshSettingsStore(defaults: defaults)

        #expect(settings.hidesDockIconWhenClosed == true)
        settings.hidesDockIconWhenClosed = false
        #expect(settings.hidesDockIconWhenClosed == false)
    }
}

@MainActor
struct StatusMenuBuilderTests {
    @Test
    func emptyContextMenuOmitsRefreshAllAndIncludesCoreActions() {
        let menu = NSMenu()
        StatusMenuBuilder.populateContextMenu(
            menu,
            hasAccounts: false,
            isRefreshingAll: false,
            actions: makeActions()
        )

        let ids = menu.items.compactMap { $0.identifier?.rawValue }
        #expect(!ids.contains("menu.refresh-all"))
        #expect(ids.contains("menu.add-account"))
        #expect(ids.contains("menu.settings"))
        #expect(ids.contains("menu.about"))
        #expect(ids.contains("menu.quit"))
    }

    @Test
    func populatedContextMenuIncludesRefreshAllAndDisablesWhileRefreshing() {
        let idleMenu = NSMenu()
        StatusMenuBuilder.populateContextMenu(
            idleMenu,
            hasAccounts: true,
            isRefreshingAll: false,
            actions: makeActions()
        )

        let idleRefresh = idleMenu.items.first { $0.identifier?.rawValue == "menu.refresh-all" }
        #expect(idleRefresh != nil)
        #expect(idleRefresh?.isEnabled == true)

        let refreshingMenu = NSMenu()
        StatusMenuBuilder.populateContextMenu(
            refreshingMenu,
            hasAccounts: true,
            isRefreshingAll: true,
            actions: makeActions()
        )
        let activeRefresh = refreshingMenu.items.first { $0.identifier?.rawValue == "menu.refresh-all" }
        #expect(activeRefresh?.isEnabled == false)
    }

    private func makeActions() -> StatusMenuBuilder.Actions {
        let sel = #selector(NSObject.description)
        return StatusMenuBuilder.Actions(
            target: nil,
            addAccount: sel,
            refreshAll: sel,
            openSettings: sel,
            openAbout: sel,
            quit: sel
        )
    }
}
