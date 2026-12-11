//
//  PassPopoverController.swift
//  Mitori
//
//  Created by @Zach677 on 2026/11/30.
//

import AppKit
import QuartzCore

@MainActor
private final class PopoverDisplayLinkDriver: NSObject {
    private var displayLink: CADisplayLink?
    private var onTick: (@MainActor () -> Void)?

    func start(on view: NSView, tick: @escaping @MainActor () -> Void) {
        stop()
        onTick = tick
        let link = view.displayLink(target: self, selector: #selector(handleTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        onTick = nil
    }

    @objc
    private func handleTick(_: CADisplayLink) {
        onTick?()
    }
}

@MainActor
final class PassPopoverController: NSObject, NSPopoverDelegate {
    let viewModel: PassStackViewModel
    private let popover = NSPopover()
    private let rootViewController: PassStackRootViewController
    private let resizeDriver = PopoverDisplayLinkDriver()
    private var isInteractionLocked = false
    private var savedPopoverAnimates: Bool?
    var allowsTransientClose = true

    var isShown: Bool {
        popover.isShown
    }

    var window: NSWindow? {
        popover.contentViewController?.view.window
    }

    init(
        model: MitoriModel,
        settings: RefreshSettingsStore,
        probeAppSearch: any ProbeAppSearching = ProbeAppSearchService(),
        onDockIconPolicyChanged: @escaping @MainActor () -> Void = {},
        onRefreshSettingsChanged: @escaping @MainActor () -> Void = {},
        onOpenPrivacyPolicy: @escaping @MainActor () -> Void = {}
    ) {
        let vm = PassStackViewModel(
            model: model,
            settings: settings,
            probeAppSearch: probeAppSearch,
            onDockIconPolicyChanged: onDockIconPolicyChanged,
            onRefreshSettingsChanged: onRefreshSettingsChanged,
            onOpenPrivacyPolicy: onOpenPrivacyPolicy
        )
        viewModel = vm
        rootViewController = PassStackRootViewController(viewModel: vm)

        super.init()

        popover.delegate = self
        popover.animates = true
        popover.behavior = .transient
        popover.contentViewController = rootViewController

        rootViewController.onPreferredSizeChanged = { [weak self] newSize, animated, duration in
            self?.handlePreferredSizeChange(newSize, animated: animated, duration: duration)
        }
        vm.onClosePopover = { [weak self] in
            self?.close()
        }
        vm.onInteractionLockChanged = { [weak self] locked in
            guard let self else { return }
            self.isInteractionLocked = locked
            self.popover.behavior = (locked || !self.allowsTransientClose) ? .applicationDefined : .transient
        }
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            close()
        } else {
            show(relativeTo: button)
        }
    }

    func show(relativeTo button: NSStatusBarButton) {
        stopActiveResize()
        viewModel.syncFromModel()
        popover.appearance = NSApp.appearance
        rootViewController.loadViewIfNeeded()
        rootViewController.finishPendingTransition()
        rootViewController.reload(animated: false)
        popover.contentSize = rootViewController.preferredContentSize

        if popover.isShown {
            NSApp.activate(ignoringOtherApps: true)
            popover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
            return
        }
        guard button.window != nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.behavior = (isInteractionLocked || !allowsTransientClose) ? .applicationDefined : .transient
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        viewModel.refreshDueAccountsOnOpenIfNeeded()
    }

    func close() {
        guard popover.isShown, !rootViewController.isDismissBlocked else { return }
        stopActiveResize()
        popover.performClose(nil)
    }

    func closeImmediately() {
        guard popover.isShown else { return }
        stopActiveResize()
        let wasAnimated = popover.animates
        popover.animates = false
        popover.close()
        popover.animates = wasAnimated
    }

    func refreshActiveAccount() {
        viewModel.refreshActiveAccount()
    }

    func reload() {
        viewModel.syncFromModel()
    }

    // MARK: - VSync Top-Anchored Popover Resizing

    private func handlePreferredSizeChange(_ newSize: NSSize, animated: Bool, duration: TimeInterval) {
        let shouldAnimate = popover.isShown
            && animated
            && duration > 0
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && rootViewController.view.window != nil

        guard shouldAnimate else {
            stopActiveResize()
            applyContentSizeImmediately(newSize, syncRequested: true)
            return
        }

        let startSize = popover.contentSize
        guard abs(startSize.width - newSize.width) > 0.5
            || abs(startSize.height - newSize.height) > 0.5
        else {
            stopActiveResize()
            applyContentSizeImmediately(newSize, syncRequested: true)
            return
        }

        // Drive popover.contentSize per VSync with popover.animates disabled so NSPopoverFrame,
        // shellView, and stageView resize in lockstep (top-anchored, zero end-of-animation snap-back).
        if savedPopoverAnimates == nil {
            savedPopoverAnimates = popover.animates
        }
        popover.animates = false

        let startTime = CACurrentMediaTime()
        resizeDriver.start(on: rootViewController.view) { [weak self] in
            guard let self else { return }
            guard self.popover.isShown else {
                self.stopActiveResize()
                return
            }
            let elapsed = CACurrentMediaTime() - startTime
            let raw = min(1.0, max(0.0, elapsed / duration))
            let eased = PassMotion.evaluateRouteCurve(raw)
            let stepSize = if raw >= 1.0 {
                newSize
            } else {
                NSSize(
                    width: round(startSize.width + (newSize.width - startSize.width) * eased),
                    height: round(startSize.height + (newSize.height - startSize.height) * eased)
                )
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.rootViewController.commitPreferredContentSize(stepSize, syncRequested: raw >= 1.0)
            self.popover.contentSize = stepSize
            self.rootViewController.view.layoutSubtreeIfNeeded()
            CATransaction.commit()

            if raw >= 1.0 {
                self.stopActiveResize()
            }
        }
    }

    private func applyContentSizeImmediately(_ size: NSSize, syncRequested: Bool) {
        let wasAnimated = popover.animates
        popover.animates = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootViewController.commitPreferredContentSize(size, syncRequested: syncRequested)
        popover.contentSize = size
        rootViewController.view.layoutSubtreeIfNeeded()
        CATransaction.commit()
        popover.animates = wasAnimated
    }

    private func stopActiveResize() {
        resizeDriver.stop()
        if let saved = savedPopoverAnimates {
            popover.animates = saved
            savedPopoverAnimates = nil
        }
    }

    // MARK: - NSPopoverDelegate

    func popoverShouldClose(_: NSPopover) -> Bool {
        !rootViewController.isDismissBlocked
    }

    func popoverDidClose(_: Notification) {
        stopActiveResize()
        rootViewController.finishPendingTransition()
        viewModel.unflipIfNeeded()
        if !isInteractionLocked {
            viewModel.returnToDeck()
        }
    }
}
