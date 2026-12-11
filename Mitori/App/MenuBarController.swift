//
//  MenuBarController.swift
//  Mitori
//
//  Created by @Zach677 on 2026/03/25.
//

import AppKit
import Combine

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private static let privacyPolicyURL = URL(string: "https://zaxh.org/mitori/privacy")!

    private let model: MitoriModel
    private let settings: RefreshSettingsStore
    private let probeAppSearch: any ProbeAppSearching
    private let onRefreshSettingsChanged: @MainActor () -> Void
    private let statusItem: NSStatusItem
    private let contextMenu = NSMenu()
    private var isContextMenuOpen = false
    private var modelChangeCancellable: AnyCancellable?
    private var windowCloseCancellable: AnyCancellable?

    private lazy var dockPolicyController = DockIconPolicyController(
        hidesWhenClosed: { [weak self] in
            self?.settings.hidesDockIconWhenClosed ?? true
        },
        hasVisibleWindow: { [weak self] in
            self?.hasAnyVisibleRegularWindow ?? false
        }
    )

    private lazy var passPopoverController = PassPopoverController(
        model: model,
        settings: settings,
        probeAppSearch: probeAppSearch,
        onDockIconPolicyChanged: { [weak self] in
            self?.dockPolicyController.update()
        },
        onRefreshSettingsChanged: { [weak self] in
            self?.onRefreshSettingsChanged()
        },
        onOpenPrivacyPolicy: {
            NSWorkspace.shared.open(Self.privacyPolicyURL)
        }
    )

    init(
        model: MitoriModel,
        settings: RefreshSettingsStore,
        probeAppSearch: any ProbeAppSearching = ProbeAppSearchService(),
        onRefreshSettingsChanged: @escaping @MainActor () -> Void = {}
    ) {
        self.model = model
        self.settings = settings
        self.probeAppSearch = probeAppSearch
        self.onRefreshSettingsChanged = onRefreshSettingsChanged
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()
        configureStatusItem()
        modelChangeCancellable = model.changeEvents.sink { [weak self] _ in
            self?.handleModelChange()
        }
        windowCloseCancellable = NotificationCenter.default
            .publisher(for: NSWindow.willCloseNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dockPolicyController.update()
                }
            }
        dockPolicyController.update()
    }

    // MARK: - Popover & Menu Actions

    func presentMainWindow() {
        passPopoverController.viewModel.returnToDeck()
        showPopover(attempt: 0)
    }

    func presentMainWindow(accountID: String) {
        passPopoverController.viewModel.returnToDeck()
        passPopoverController.viewModel.selectAccount(id: accountID)
        showPopover(attempt: 0)
    }

    @objc
    func openMainWindow() {
        presentMainWindow()
    }

    @objc
    func addAccount() {
        passPopoverController.viewModel.presentAddAccount()
        showPopover(attempt: 0)
    }

    @objc
    func refreshSelectedAccount() {
        if passPopoverController.isShown {
            passPopoverController.refreshActiveAccount()
        } else {
            refreshAll()
        }
    }

    @objc
    func refreshAll() {
        Task {
            await model.refreshAll()
        }
    }

    @objc
    func openSettings() {
        passPopoverController.viewModel.presentSettings()
        showPopover(attempt: 0)
    }

    @objc
    func openAbout() {
        passPopoverController.close()
        activateAsRegularApp()
        NSApp.orderFrontStandardAboutPanel(nil)
        dockPolicyController.update()
    }

    @objc
    func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        isContextMenuOpen = true
        rebuildContextMenu(menu)
    }

    func menuDidClose(_: NSMenu) {
        isContextMenuOpen = false
        statusItem.menu = nil
    }

    // MARK: - Private

    private var hasAnyVisibleRegularWindow: Bool {
        let popoverWindow = passPopoverController.window
        // Include standard About panel or any other titled app window, excluding popovers and status bar.
        return NSApp.windows.contains { window in
            window.isVisible
                && window !== popoverWindow
                && !window.isSheet
                && window.level == .normal
                && window.styleMask.contains(.titled)
                && window.className != "NSStatusBarWindow"
                && window.className != "_NSPopoverWindow"
        }
    }

    private func activateAsRegularApp() {
        dockPolicyController.ensureRegular()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func configureStatusItem() {
        contextMenu.delegate = self
        statusItem.menu = nil

        guard let button = statusItem.button else { return }
        if let image = NSImage(named: "MitoriStatusIcon") {
            image.isTemplate = true
            image.size = NSSize(width: 18, height: 18)
            image.accessibilityDescription = "Mitori"
            button.image = image
        } else {
            button.title = "Mitori"
        }
        button.toolTip = "Mitori"
        button.setAccessibilityIdentifier("menu.status-item")
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc
    private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            presentContextMenu(from: sender)
        } else {
            passPopoverController.toggle(relativeTo: sender)
        }
    }

    private func presentContextMenu(from button: NSStatusBarButton) {
        if passPopoverController.isShown {
            passPopoverController.closeImmediately()
        }
        rebuildContextMenu(contextMenu)
        DispatchQueue.main.async { [weak self, weak button] in
            guard let self, let button else { return }
            self.statusItem.menu = self.contextMenu
            button.performClick(nil)
            self.statusItem.menu = nil
        }
    }

    private func showPopover(attempt: Int) {
        guard let button = statusItem.button else { return }
        if button.window == nil, attempt < 12 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(50))
                self?.showPopover(attempt: attempt + 1)
            }
            return
        }
        guard button.window != nil else { return }
        passPopoverController.show(relativeTo: button)
    }

    private func rebuildContextMenu(_ menu: NSMenu) {
        let actions = StatusMenuBuilder.Actions(
            target: self,
            addAccount: #selector(addAccount),
            refreshAll: #selector(refreshAll),
            openSettings: #selector(openSettings),
            openAbout: #selector(openAbout),
            quit: #selector(quit)
        )
        StatusMenuBuilder.populateContextMenu(
            menu,
            hasAccounts: !model.accounts.isEmpty,
            isRefreshingAll: model.isRefreshingAll,
            actions: actions
        )
    }

    private func handleModelChange() {
        passPopoverController.reload()
        if isContextMenuOpen {
            rebuildContextMenu(contextMenu)
        }
    }
}
