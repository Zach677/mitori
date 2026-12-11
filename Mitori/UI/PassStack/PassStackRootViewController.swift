//
//  PassStackRootViewController.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/11.
//

import AppKit
import QuartzCore

// MARK: - Root Shell View (Appearance & Keyboard Handling)

private final class PassShellView: FlippedView, NSAccessibilityGroup {
    var onEscape: (@MainActor () -> Void)?
    var onCycleUp: (@MainActor () -> Void)?
    var onCycleDown: (@MainActor () -> Void)?
    var onOpenSettings: (@MainActor () -> Void)?
    var onCloseWindow: (@MainActor () -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityIdentifier("main.popover")
        setAccessibilityLabel("Mitori")
        updateBackground()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBackground()
    }

    override func cancelOperation(_: Any?) {
        onEscape?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command {
            if event.charactersIgnoringModifiers?.lowercased() == "w" {
                onCloseWindow?()
                return true
            }
            if event.charactersIgnoringModifiers == "," {
                onOpenSettings?()
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if window?.firstResponder is NSTextView {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 126: // Up arrow
            onCycleUp?()
        case 125: // Down arrow
            onCycleDown?()
        case 53: // Escape
            onEscape?()
        default:
            super.keyDown(with: event)
        }
    }

    private func updateBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PassTheme.shellFill.cgColor
        }
    }
}

// MARK: - Issue Recovery Drawer

@MainActor
private final class PassIssueDrawerView: FlippedView {
    var onAction: (@MainActor () -> Void)?

    private let surface = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: 14,
        showsSpecularHighlight: false
    )
    private let iconView = NSImageView()
    private let titleLabel = PassLabel.make("", font: PassFonts.settingTitle, color: PassTheme.inkPrimary)
    private let subtitleLabel = PassLabel.make(
        "",
        font: PassFonts.caption,
        color: PassTheme.inkSecondary,
        lineBreakMode: .byWordWrapping,
        maxLines: 2
    )
    private let actionButton: PassPillButton
    private var currentTone: PassIssueTone = .amber

    override init(frame frameRect: NSRect) {
        actionButton = PassPillButton(
            title: "Refresh",
            style: .issue(.amber),
            identifier: "account-detail.issue-action",
            horizontalPadding: 10,
            verticalPadding: 5,
            font: PassFonts.pill
        )
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        configureLayout()
        actionButton.onPress = { [weak self] in
            self?.onAction?()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(chip: PassIssueChip?) {
        guard let chip else {
            isHidden = true
            return
        }
        isHidden = false
        currentTone = chip.tone

        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: chip.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)

        titleLabel.stringValue = chip.drawerTitle
        titleLabel.setAccessibilityIdentifier("account-detail.issue")
        titleLabel.setAccessibilityValue(chip.drawerTitle)
        subtitleLabel.stringValue = chip.drawerSubtitle

        if let actionTitle = chip.actionTitle {
            actionButton.isHidden = false
            actionButton.title = actionTitle
            actionButton.style = .issue(chip.tone)
        } else {
            actionButton.isHidden = true
        }
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func configureLayout() {
        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleNone
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.preferredMaxLayoutWidth = 200

        let textStack = NSStackView(views: [titleLabel, subtitleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        actionButton.setContentHuggingPriority(.required, for: .horizontal)
        actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        surface.addSubview(iconView)
        surface.addSubview(textStack)
        surface.addSubview(actionButton)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 12),
            iconView.topAnchor.constraint(equalTo: surface.topAnchor, constant: 12),

            textStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 9),
            textStack.topAnchor.constraint(equalTo: surface.topAnchor, constant: 10),
            textStack.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -10),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: actionButton.leadingAnchor, constant: -10),

            actionButton.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -12),
            actionButton.centerYAnchor.constraint(equalTo: surface.centerYAnchor),
        ])
    }

    private func updateColors() {
        let isDark = effectiveAppearance.isDarkMode
        let accent = PassTheme.issueAccent(currentTone)
        surface.fillColor = PassTheme.issueSoftFill(currentTone, isDark: isDark)
        surface.borderColor = PassTheme.issueRim(currentTone, isDark: isDark)
        iconView.contentTintColor = accent
        titleLabel.textColor = accent
    }
}

// MARK: - Live-Layer Clipping Stage for Zero-Flash Route Transitions

private final class PassTransitionStageView: FlippedView {
    weak var activeView: NSView?
    weak var outgoingView: NSView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let activeView, activeView.superview === self, !activeView.isHidden else {
            return nil
        }
        let localPoint = convert(point, from: superview)
        guard bounds.contains(localPoint) else { return nil }
        return activeView.hitTest(localPoint)
    }

    override func accessibilityChildren() -> [Any]? {
        guard let activeView, activeView.superview === self, !activeView.isHidden else {
            return []
        }
        return [activeView]
    }
}

private struct PassLiveVisualState {
    let offset: CGPoint
    let opacity: Float
}

// MARK: - Root View Controller

@MainActor
final class PassStackRootViewController: NSViewController {
    let viewModel: PassStackViewModel
    var onPreferredSizeChanged: (@MainActor (NSSize, Bool, TimeInterval) -> Void)?
    var shouldReduceMotion: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    var allowsAnimationWithoutVisibleWindowForTesting = false

    private let shellView = PassShellView()
    private let stageView = PassTransitionStageView()
    private var stageMountConstraints: [ObjectIdentifier: [NSLayoutConstraint]] = [:]
    private var transitionGeneration = 0
    private var transitionCleanupWorkItem: DispatchWorkItem?
    private var lastRequestedContentSize: NSSize = .zero

    // Deck destination views
    private let deckDestinationStack = NSStackView()
    private let deckHeaderBar = FlippedView()
    private let appIconView = NSImageView()
    private let brandLabel = PassLabel.make("Mitori", font: PassFonts.brandTitle, color: PassTheme.inkPrimary)
    private let refreshAllButton: PassIconButton
    private let addAccountButton: PassIconButton
    private let settingsButton: PassIconButton

    private let deckView: PassDeckView
    private let issueDrawer = PassIssueDrawerView()
    private let emptyStateCard = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: PassDeckMetrics.cardCornerRadius,
        showsSpecularHighlight: true
    )
    private let loadErrorCard = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: PassDeckMetrics.cardCornerRadius,
        showsSpecularHighlight: true
    )
    private let loadErrorMessageLabel = PassLabel.make(
        "",
        font: PassFonts.metadata,
        color: PassTheme.inkSecondary,
        alignment: .center,
        lineBreakMode: .byWordWrapping,
        maxLines: 3
    )

    // Non-deck destination views
    private lazy var settingsView = PassSettingsView(viewModel: viewModel)
    private lazy var licensesView = PassLicensesView(viewModel: viewModel)
    private var activeSheetView: NSView?
    private var currentDestination: PassDestination?

    init(viewModel: PassStackViewModel) {
        self.viewModel = viewModel
        refreshAllButton = PassIconButton(
            symbolName: "arrow.clockwise",
            accessibilityLabel: "Refresh All",
            identifier: "main.refresh-all",
            dimension: 30,
            symbolPointSize: 13,
            symbolWeight: .medium
        )
        addAccountButton = PassIconButton(
            symbolName: "plus",
            accessibilityLabel: "Add Account",
            identifier: "main.add-account",
            dimension: 30,
            symbolPointSize: 14,
            symbolWeight: .medium
        )
        settingsButton = PassIconButton(
            symbolName: "gearshape",
            accessibilityLabel: "Settings",
            identifier: "main.settings",
            dimension: 30,
            symbolPointSize: 13.5,
            symbolWeight: .medium
        )
        deckView = PassDeckView(viewModel: viewModel)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = shellView
        configureLayout()
        wireActions()

        viewModel.onChange = { [weak self] in
            self?.reload(animated: true)
        }
        viewModel.onPersistenceError = { [weak self] message in
            self?.presentPersistenceErrorAlert(message)
        }
        reload(animated: false)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if case .deck = viewModel.destination {
            view.window?.makeFirstResponder(shellView)
        } else if case .settings = viewModel.destination {
            view.window?.makeFirstResponder(shellView)
        }
        updatePreferredContentSize(animated: false)
    }

    var activeDestinationViewForTesting: NSView? {
        stageView.activeView
    }

    var outgoingDestinationViewForTesting: NSView? {
        stageView.outgoingView
    }

    var stageSubviewCountForTesting: Int {
        stageView.subviews.count
    }

    func finishPendingTransition() {
        deckView.cancelDragIfNeeded()
        transitionGeneration += 1
        transitionCleanupWorkItem?.cancel()
        transitionCleanupWorkItem = nil

        if let outgoing = stageView.outgoingView {
            detachFromStage(outgoing)
            stageView.outgoingView = nil
        }
        if let active = stageView.activeView {
            resetLayerPresentation(of: active, alpha: 1, offset: .zero, zPosition: 0)
        }
        if lastRequestedContentSize != .zero {
            preferredContentSize = lastRequestedContentSize
        }
    }

    func commitPreferredContentSize(_ size: NSSize, syncRequested: Bool = true) {
        if syncRequested {
            lastRequestedContentSize = size
        }
        preferredContentSize = size
    }

    func reload(animated: Bool) {
        guard isViewLoaded else { return }

        let destination = viewModel.destination
        let isSwitching = destination != currentDestination
        if isSwitching {
            switchDestination(to: destination, animated: animated && canAnimateTransitions)
            return
        }

        switch destination {
        case .deck:
            updateDeckDestination(animated: animated)
        case .settings:
            settingsView.reload()
        case .licenses:
            break
        case .sheet:
            break
        }

        updatePreferredContentSize(animated: animated && canAnimateTransitions)
    }

    private var canAnimateTransitions: Bool {
        (view.window?.isVisible == true) || allowsAnimationWithoutVisibleWindowForTesting
    }

    // MARK: - Private Setup

    private func configureLayout() {
        stageView.translatesAutoresizingMaskIntoConstraints = false
        shellView.addSubview(stageView)

        NSLayoutConstraint.activate([
            shellView.widthAnchor.constraint(equalToConstant: PassDeckMetrics.popoverWidth),

            stageView.leadingAnchor.constraint(equalTo: shellView.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: shellView.trailingAnchor),
            stageView.topAnchor.constraint(equalTo: shellView.topAnchor),
            stageView.bottomAnchor.constraint(equalTo: shellView.bottomAnchor),
        ])

        buildDeckDestination()
    }

    private func buildDeckDestination() {
        deckDestinationStack.orientation = .vertical
        deckDestinationStack.alignment = .leading
        deckDestinationStack.spacing = PassDeckMetrics.headerBottomSpacing
        deckDestinationStack.translatesAutoresizingMaskIntoConstraints = false

        // Explicit popover header: app icon + Mitori on left; ↻ + ⚙ on right
        deckHeaderBar.translatesAutoresizingMaskIntoConstraints = false
        appIconView.translatesAutoresizingMaskIntoConstraints = false
        appIconView.imageScaling = .scaleProportionallyUpOrDown
        appIconView.imageAlignment = .alignCenter
        if let appIcon = NSApp.applicationIconImage ?? NSImage(named: "MitoriStatusIcon") {
            appIconView.image = appIcon
        }

        let rightButtons = NSStackView(views: [refreshAllButton, addAccountButton, settingsButton])
        rightButtons.orientation = .horizontal
        rightButtons.alignment = .centerY
        rightButtons.spacing = 4
        rightButtons.translatesAutoresizingMaskIntoConstraints = false

        deckHeaderBar.addSubview(appIconView)
        deckHeaderBar.addSubview(brandLabel)
        deckHeaderBar.addSubview(rightButtons)

        NSLayoutConstraint.activate([
            deckHeaderBar.heightAnchor.constraint(equalToConstant: PassDeckMetrics.headerHeight),
            appIconView.leadingAnchor.constraint(equalTo: deckHeaderBar.leadingAnchor, constant: 1),
            appIconView.centerYAnchor.constraint(equalTo: deckHeaderBar.centerYAnchor),
            appIconView.widthAnchor.constraint(equalToConstant: 24),
            appIconView.heightAnchor.constraint(equalToConstant: 24),

            brandLabel.leadingAnchor.constraint(equalTo: appIconView.trailingAnchor, constant: 7),
            brandLabel.centerYAnchor.constraint(equalTo: deckHeaderBar.centerYAnchor),

            rightButtons.trailingAnchor.constraint(equalTo: deckHeaderBar.trailingAnchor, constant: 2),
            rightButtons.centerYAnchor.constraint(equalTo: deckHeaderBar.centerYAnchor),
        ])

        buildEmptyStateCard()
        buildLoadErrorCard()

        deckDestinationStack.addFullWidthSubview(deckHeaderBar)
        deckDestinationStack.addFullWidthSubview(deckView)
        deckDestinationStack.addFullWidthSubview(issueDrawer)
        deckDestinationStack.addFullWidthSubview(emptyStateCard)
        deckDestinationStack.addFullWidthSubview(loadErrorCard)
    }

    private func buildEmptyStateCard() {
        emptyStateCard.translatesAutoresizingMaskIntoConstraints = false
        emptyStateCard.setAccessibilityIdentifier("main.empty-state")

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        let config = NSImage.SymbolConfiguration(pointSize: 28, weight: .light)
        icon.image = NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        icon.contentTintColor = PassTheme.inkTertiary

        let title = PassLabel.make(
            "No Apple IDs yet",
            font: PassFonts.cardName,
            color: PassTheme.inkPrimary,
            alignment: .center
        )
        let body = PassLabel.make(
            "Add an Apple ID to keep an eye on its App Store balance from your menu bar.",
            font: PassFonts.metadata,
            color: PassTheme.inkSecondary,
            alignment: .center,
            lineBreakMode: .byWordWrapping,
            maxLines: 3
        )
        body.preferredMaxLayoutWidth = PassDeckMetrics.cardWidth - 48
        let addButton = PassPillButton(
            title: "Add Account",
            leadingSymbol: "plus",
            style: .jadeFilled,
            identifier: "menu.empty-add-account",
            horizontalPadding: 14,
            verticalPadding: 6,
            font: PassFonts.button
        ) { [weak self] in
            self?.viewModel.presentAddAccount()
        }

        let stack = NSStackView(views: [icon, title, body, addButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(16, after: body)
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyStateCard.addSubview(stack)

        NSLayoutConstraint.activate([
            emptyStateCard.widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),
            emptyStateCard.heightAnchor.constraint(greaterThanOrEqualToConstant: PassDeckMetrics.cardHeight),
            stack.leadingAnchor.constraint(equalTo: emptyStateCard.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: emptyStateCard.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: emptyStateCard.centerYAnchor),
        ])
    }

    private func buildLoadErrorCard() {
        loadErrorCard.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .medium)
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        icon.contentTintColor = PassTheme.amber

        let title = PassLabel.make(
            "Couldn't load saved accounts",
            font: PassFonts.cardName,
            color: PassTheme.inkPrimary,
            alignment: .center
        )
        let retryButton = PassPillButton(
            title: "Try Again",
            style: .jadeFilled,
            horizontalPadding: 12,
            verticalPadding: 5,
            font: PassFonts.pill
        ) { [weak self] in
            self?.viewModel.retryLoadAccounts()
        }
        let revealButton = PassPillButton(
            title: "Show in Finder",
            style: .neutral,
            horizontalPadding: 12,
            verticalPadding: 5,
            font: PassFonts.pill
        ) { [weak self] in
            self?.viewModel.revealAccountsInFinder()
        }

        let buttons = NSStackView(views: [revealButton, retryButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [icon, title, loadErrorMessageLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        loadErrorCard.addSubview(stack)

        loadErrorMessageLabel.preferredMaxLayoutWidth = PassDeckMetrics.cardWidth - 44

        NSLayoutConstraint.activate([
            loadErrorCard.widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),
            loadErrorCard.heightAnchor.constraint(greaterThanOrEqualToConstant: PassDeckMetrics.cardHeight),
            stack.leadingAnchor.constraint(equalTo: loadErrorCard.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: loadErrorCard.trailingAnchor, constant: -22),
            stack.centerYAnchor.constraint(equalTo: loadErrorCard.centerYAnchor),
        ])
    }

    private func wireActions() {
        refreshAllButton.onPress = { [weak self] in
            self?.viewModel.refreshAll()
        }
        addAccountButton.onPress = { [weak self] in
            self?.viewModel.presentAddAccount()
        }
        settingsButton.onPress = { [weak self] in
            self?.viewModel.presentSettings()
        }
        issueDrawer.onAction = { [weak self] in
            guard let self, let account = self.viewModel.activeAccount else { return }
            self.viewModel.handleIssueAction(for: account)
        }
        settingsView.onContentHeightChanged = { [weak self] in
            guard let self, self.stageView.activeView === self.settingsView else { return }
            self.updatePreferredContentSize(animated: self.canAnimateTransitions)
        }

        shellView.onEscape = { [weak self] in
            self?.handleEscapeKey()
        }
        shellView.onCycleUp = { [weak self] in
            guard let self, case .deck = self.viewModel.destination else { return }
            self.viewModel.cycleAccount(step: -1)
        }
        shellView.onCycleDown = { [weak self] in
            guard let self, case .deck = self.viewModel.destination else { return }
            self.viewModel.cycleAccount(step: 1)
        }
        shellView.onOpenSettings = { [weak self] in
            guard let self else { return }
            if case .deck = self.viewModel.destination {
                self.viewModel.presentSettings()
            }
        }
        shellView.onCloseWindow = { [weak self] in
            guard let self, !self.isDismissBlocked else { return }
            self.viewModel.onClosePopover?()
        }
    }

    var isDismissBlocked: Bool {
        (activeSheetView as? PassCancellableInlineFlow)?.isDismissBlocked == true
    }

    private func presentPersistenceErrorAlert(_ message: String) {
        guard view.window != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Couldn't save changes"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func handleEscapeKey() {
        switch viewModel.destination {
        case .licenses:
            viewModel.presentSettings()
        case .settings:
            viewModel.returnToDeck()
        case .sheet:
            if isDismissBlocked {
                return
            }
            viewModel.dismissInlineSheet()
        case .deck:
            if viewModel.flippedAccountID != nil {
                viewModel.unflipIfNeeded()
            } else {
                viewModel.onClosePopover?()
            }
        }
    }

    // MARK: - Destination Switching & Sizing

    private func switchDestination(to destination: PassDestination, animated: Bool) {
        let previousDestination = currentDestination
        let previousActiveView = stageView.activeView
        let previousOutgoingView = stageView.outgoingView
        let shouldAnimate = animated
            && canAnimateTransitions
            && previousActiveView != nil
            && !shouldReduceMotion()

        transitionGeneration += 1
        let generation = transitionGeneration
        transitionCleanupWorkItem?.cancel()
        transitionCleanupWorkItem = nil

        // Capture live presentation positions before cancelling any in-flight animations
        // so rapid A -> B -> A reversals can retarget smoothly without jumping.
        let previousActiveVisual = previousActiveView.map { liveVisualState(of: $0) }
        let previousOutgoingVisual = previousOutgoingView.map { liveVisualState(of: $0) }

        if view.window?.firstResponder is NSTextView {
            view.window?.makeFirstResponder(shellView)
        }

        if previousDestination == .deck, destination != .deck {
            deckView.cancelDragIfNeeded()
        }
        if case .sheet = previousDestination {
            (previousActiveView as? PassCancellableInlineFlow)?.cancelInFlightWork()
        }

        currentDestination = destination

        let nextView = destinationView(for: destination)

        if let previousOutgoingView, previousOutgoingView !== nextView {
            detachFromStage(previousOutgoingView)
            stageView.outgoingView = nil
        }

        if nextView === previousActiveView {
            resetLayerPresentation(of: nextView, alpha: 1, offset: .zero, zPosition: 0)
            let targetSize = measuredPreferredContentSize(for: nextView)
            applyPreferredContentSize(targetSize, animated: shouldAnimate, duration: PassMotion.contentResizeDuration)
            focusActiveDestination(destination, generation: generation)
            return
        }

        let isReversingIntoPreviousOutgoing = (nextView === previousOutgoingView)
        mountInStageIfNeeded(nextView)
        stageView.activeView = nextView

        if shouldAnimate, let outgoingView = previousActiveView {
            stageView.outgoingView = outgoingView
        } else {
            if let outgoingView = previousActiveView {
                detachFromStage(outgoingView)
            }
            if let leftoverOutgoing = previousOutgoingView, leftoverOutgoing !== nextView {
                detachFromStage(leftoverOutgoing)
            }
            stageView.outgoingView = nil
        }

        if case .sheet = destination {
            activeSheetView = nextView
        } else {
            activeSheetView = nil
        }

        let previousHeight: CGFloat = if shellView.bounds.height > 1 {
            shellView.bounds.height
        } else if lastRequestedContentSize.height > 0 {
            lastRequestedContentSize.height
        } else {
            preferredContentSize.height
        }
        let targetSize = measuredPreferredContentSize(for: nextView)
        let heightDelta = targetSize.height - previousHeight
        let spec = PassMotion.routeTransition(from: previousDestination, to: destination, heightDelta: heightDelta)

        if shouldAnimate {
            let timing = PassMotion.routeTimingFunction()

            let enterStartOffset = isReversingIntoPreviousOutgoing
                ? (previousOutgoingVisual?.offset ?? spec.enterOffset)
                : spec.enterOffset
            let enterStartAlpha: Float = isReversingIntoPreviousOutgoing
                ? (previousOutgoingVisual?.opacity ?? 0)
                : 0
            let enterDelay: TimeInterval = isReversingIntoPreviousOutgoing ? 0 : spec.enterFadeDelay
            let enterSlideDuration = max(0.14, spec.duration - enterDelay)

            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor [weak self] in
                    self?.completeTransition(for: generation)
                }
            }

            applyRouteAnimation(
                to: nextView,
                fromOffset: enterStartOffset,
                toOffset: .zero,
                slideDelay: enterDelay,
                slideDuration: enterSlideDuration,
                fromAlpha: enterStartAlpha,
                toAlpha: 1,
                fadeDelay: enterDelay,
                fadeDuration: spec.enterFadeDuration,
                zPosition: 2,
                usesOpaqueBackdrop: true,
                timingFunction: timing
            )
            CATransaction.commit()

            if let outgoingView = stageView.outgoingView {
                let exitStartOffset = previousActiveVisual?.offset ?? .zero
                let exitStartAlpha = previousActiveVisual?.opacity ?? 1
                CATransaction.begin()
                CATransaction.setCompletionBlock { [weak self, weak outgoingView] in
                    Task { @MainActor [weak self, weak outgoingView] in
                        guard let self, let outgoingView else { return }
                        self.detachOutgoingViewIfNeeded(outgoingView, for: generation)
                    }
                }
                applyRouteAnimation(
                    to: outgoingView,
                    fromOffset: exitStartOffset,
                    toOffset: spec.exitOffset,
                    slideDelay: 0,
                    slideDuration: spec.exitSlideDuration,
                    fromAlpha: exitStartAlpha,
                    toAlpha: 0,
                    fadeDelay: 0,
                    fadeDuration: spec.exitFadeDuration,
                    zPosition: 1,
                    usesOpaqueBackdrop: false,
                    timingFunction: timing
                )
                CATransaction.commit()
            }

            applyPreferredContentSize(targetSize, animated: true, duration: spec.duration)

            let fallbackDelay = max(spec.duration, spec.exitSlideDuration) + 0.03
            let cleanupWork = DispatchWorkItem { [weak self] in
                self?.completeTransition(for: generation)
            }
            transitionCleanupWorkItem = cleanupWork
            DispatchQueue.main.asyncAfter(deadline: .now() + fallbackDelay, execute: cleanupWork)
        } else {
            resetLayerPresentation(of: nextView, alpha: 1, offset: .zero, zPosition: 0)
            applyPreferredContentSize(targetSize, animated: false, duration: 0)
        }

        focusActiveDestination(destination, generation: generation)
    }

    private func destinationView(for destination: PassDestination) -> NSView {
        switch destination {
        case .deck:
            updateDeckDestination(animated: false)
            return deckDestinationStack
        case .settings:
            settingsView.reload()
            return settingsView
        case .licenses:
            return licensesView
        case let .sheet(sheet):
            return makeSheetView(for: sheet)
        }
    }

    private func mountInStageIfNeeded(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.allowsGroupOpacity = true
        guard view.superview !== stageView else { return }

        stageView.addSubview(view)
        let pad = PassDeckMetrics.shellPadding
        let constraints = [
            view.leadingAnchor.constraint(equalTo: stageView.leadingAnchor, constant: pad),
            view.trailingAnchor.constraint(equalTo: stageView.trailingAnchor, constant: -pad),
            view.topAnchor.constraint(equalTo: stageView.topAnchor, constant: pad),
        ]
        NSLayoutConstraint.activate(constraints)
        stageMountConstraints[ObjectIdentifier(view)] = constraints
    }

    private func detachFromStage(_ view: NSView) {
        let key = ObjectIdentifier(view)
        if let constraints = stageMountConstraints.removeValue(forKey: key) {
            NSLayoutConstraint.deactivate(constraints)
        }
        // Remove from the visible layer tree before resetting alpha to 1 so an outgoing view
        // never flashes opaque behind the active destination on cleanup.
        if view.superview === stageView {
            view.removeFromSuperview()
            if let window = stageView.window, window.isVisible {
                window.invalidateCursorRects(for: stageView)
                if !(window.firstResponder is NSTextView) {
                    NSCursor.arrow.set()
                }
            }
        }
        resetLayerPresentation(of: view, alpha: 1, offset: .zero, zPosition: 0)
    }

    private func detachOutgoingViewIfNeeded(_ outgoingView: NSView, for generation: Int) {
        guard transitionGeneration == generation, stageView.outgoingView === outgoingView else { return }
        detachFromStage(outgoingView)
        stageView.outgoingView = nil
    }

    private func completeTransition(for generation: Int) {
        guard transitionGeneration == generation else { return }
        transitionCleanupWorkItem?.cancel()
        transitionCleanupWorkItem = nil

        if let outgoingView = stageView.outgoingView {
            detachFromStage(outgoingView)
            stageView.outgoingView = nil
        }
        if let activeView = stageView.activeView {
            resetLayerPresentation(of: activeView, alpha: 1, offset: .zero, zPosition: 0)
        }
    }

    private func liveVisualState(of view: NSView) -> PassLiveVisualState {
        if let presentation = view.layer?.presentation() {
            let transform = presentation.sublayerTransform
            return PassLiveVisualState(
                offset: CGPoint(x: transform.m41, y: transform.m42),
                opacity: presentation.opacity
            )
        }
        let transform = view.layer?.sublayerTransform ?? CATransform3DIdentity
        return PassLiveVisualState(
            offset: CGPoint(x: transform.m41, y: transform.m42),
            opacity: Float(view.alphaValue)
        )
    }

    private func resetLayerPresentation(
        of view: NSView,
        alpha: CGFloat,
        offset: CGPoint,
        zPosition: CGFloat
    ) {
        view.wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.removeAnimation(forKey: "pass.routeSlide")
        view.layer?.removeAnimation(forKey: "pass.routeFade")
        view.layer?.sublayerTransform = CATransform3DMakeTranslation(offset.x, offset.y, 0)
        view.layer?.zPosition = zPosition
        view.layer?.backgroundColor = nil
        view.alphaValue = alpha
        view.layer?.opacity = Float(alpha)
        CATransaction.commit()
    }

    private func applyRouteAnimation(
        to view: NSView,
        fromOffset: CGPoint,
        toOffset: CGPoint,
        slideDelay: TimeInterval,
        slideDuration: TimeInterval,
        fromAlpha: Float,
        toAlpha: Float,
        fadeDelay: TimeInterval,
        fadeDuration: TimeInterval,
        zPosition: CGFloat,
        usesOpaqueBackdrop: Bool,
        timingFunction: CAMediaTimingFunction
    ) {
        view.wantsLayer = true
        guard let layer = view.layer else {
            view.alphaValue = CGFloat(toAlpha)
            return
        }
        layer.allowsGroupOpacity = true

        let fromTransform = CATransform3DMakeTranslation(fromOffset.x, fromOffset.y, 0)
        let toTransform = CATransform3DMakeTranslation(toOffset.x, toOffset.y, 0)

        // Commit final model values atomically before adding CA animations so completion never snaps back.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "pass.routeSlide")
        layer.removeAnimation(forKey: "pass.routeFade")
        layer.zPosition = zPosition
        if usesOpaqueBackdrop {
            shellView.effectiveAppearance.performAsCurrentDrawingAppearance {
                layer.backgroundColor = PassTheme.shellFill.cgColor
            }
        } else {
            layer.backgroundColor = nil
        }
        layer.sublayerTransform = toTransform
        view.alphaValue = CGFloat(toAlpha)
        layer.opacity = toAlpha
        CATransaction.commit()

        let now = layer.convertTime(CACurrentMediaTime(), from: nil)

        let slide = CABasicAnimation(keyPath: "sublayerTransform")
        slide.fromValue = NSValue(caTransform3D: fromTransform)
        slide.toValue = NSValue(caTransform3D: toTransform)
        slide.duration = slideDuration
        slide.timingFunction = timingFunction
        if slideDelay > 0 {
            slide.beginTime = now + slideDelay
            slide.fillMode = .backwards
        }
        slide.isRemovedOnCompletion = true
        layer.add(slide, forKey: "pass.routeSlide")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromAlpha
        fade.toValue = toAlpha
        fade.duration = fadeDuration
        fade.timingFunction = timingFunction
        if fadeDelay > 0 {
            fade.beginTime = now + fadeDelay
            fade.fillMode = .backwards
        }
        fade.isRemovedOnCompletion = true
        layer.add(fade, forKey: "pass.routeFade")
    }

    private func makeSheetView(for sheet: PassInlineSheet) -> NSView {
        switch sheet {
        case .addAccount:
            let view = InlineAddAccountView(viewModel: viewModel)
            view.onLayoutChanged = { [weak self, weak view] in
                guard let self, let view, self.stageView.activeView === view else { return }
                self.updatePreferredContentSize(animated: self.canAnimateTransitions)
            }
            return view
        case let .signInAgain(accountID, requiresCode):
            let view = InlineSignInAgainView(viewModel: viewModel, accountID: accountID, requiresCode: requiresCode)
            view.onLayoutChanged = { [weak self, weak view] in
                guard let self, let view, self.stageView.activeView === view else { return }
                self.updatePreferredContentSize(animated: self.canAnimateTransitions)
            }
            return view
        case let .chooseProbeApp(accountID):
            let view = InlineChooseProbeAppView(viewModel: viewModel, accountID: accountID)
            view.onLayoutChanged = { [weak self, weak view] in
                guard let self, let view, self.stageView.activeView === view else { return }
                self.updatePreferredContentSize(animated: self.canAnimateTransitions)
            }
            return view
        case let .confirmRemove(accountID):
            let view = InlineConfirmRemoveView(viewModel: viewModel, accountID: accountID)
            view.onLayoutChanged = { [weak self, weak view] in
                guard let self, let view, self.stageView.activeView === view else { return }
                self.updatePreferredContentSize(animated: self.canAnimateTransitions)
            }
            return view
        }
    }

    private func focusActiveDestination(_ destination: PassDestination, generation: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.transitionGeneration == generation,
                  self.currentDestination == destination
            else { return }
            switch destination {
            case .deck, .settings, .licenses:
                self.view.window?.makeFirstResponder(self.shellView)
            case .sheet:
                if let addView = self.activeSheetView as? InlineAddAccountView {
                    addView.focusInitialField()
                } else if let signInView = self.activeSheetView as? InlineSignInAgainView {
                    signInView.focusInitialField()
                } else if let probeView = self.activeSheetView as? InlineChooseProbeAppView {
                    probeView.focusInitialField()
                }
            }
        }
    }

    private func updateDeckDestination(animated: Bool) {
        refreshAllButton.isEnabled = !viewModel.accounts.isEmpty && !viewModel.isRefreshingAll
        refreshAllButton.isSpinning = viewModel.isRefreshingAll

        let hasLoadError = viewModel.loadError != nil && viewModel.accounts.isEmpty
        let isEmpty = viewModel.accounts.isEmpty && !hasLoadError

        loadErrorCard.isHidden = !hasLoadError
        if let error = viewModel.loadError {
            loadErrorMessageLabel.stringValue = error
        }
        emptyStateCard.isHidden = !isEmpty
        deckView.isHidden = hasLoadError || isEmpty

        if !deckView.isHidden {
            deckView.reload(animated: animated)
        }

        if !deckView.isHidden,
           let active = viewModel.activeAccount,
           viewModel.flippedAccountID != active.id,
           let chip = viewModel.issueChip(for: active)
        {
            issueDrawer.configure(chip: chip)
        } else {
            issueDrawer.configure(chip: nil)
        }
    }

    private func measuredPreferredContentSize(for activeView: NSView?) -> NSSize {
        stageView.layoutSubtreeIfNeeded()
        activeView?.layoutSubtreeIfNeeded()
        let contentHeight = activeView?.fittingSize.height ?? 0
        let totalHeight = contentHeight + PassDeckMetrics.shellPadding * 2
        return NSSize(
            width: PassDeckMetrics.popoverWidth,
            height: max(180, ceil(totalHeight))
        )
    }

    private func updatePreferredContentSize(animated: Bool, duration: TimeInterval = PassMotion.contentResizeDuration) {
        let size = measuredPreferredContentSize(for: stageView.activeView)
        applyPreferredContentSize(size, animated: animated, duration: duration)
    }

    private func applyPreferredContentSize(_ size: NSSize, animated: Bool, duration: TimeInterval) {
        let referenceSize = lastRequestedContentSize == .zero ? preferredContentSize : lastRequestedContentSize
        guard abs(referenceSize.width - size.width) > 0.5
            || abs(referenceSize.height - size.height) > 0.5
        else { return }
        lastRequestedContentSize = size

        let shouldAnimate = animated && !shouldReduceMotion() && duration > 0
        if shouldAnimate, let onPreferredSizeChanged {
            // Delegate animated window resizing to PassPopoverController so NSPopover does not
            // resize the content view bottom-anchored before the popover window animates.
            onPreferredSizeChanged(size, true, duration)
        } else {
            preferredContentSize = size
            onPreferredSizeChanged?(size, false, 0)
        }
    }
}
