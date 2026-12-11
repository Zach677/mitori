//
//  PassCardView.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/11.
//

import AppKit
import QuartzCore

// MARK: - Subtle 6-Dot Drag Grip

private final class PassGripDotsView: NSView {
    private var dotLayers: [CALayer] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        for _ in 0 ..< 6 {
            let dot = CALayer()
            dot.cornerRadius = 1.25
            layer?.addSublayer(dot)
            dotLayers.append(dot)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 14),
        ])
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let dotSize: CGFloat = 2.5
        let colGap: CGFloat = 4.5
        let rowGap: CGFloat = 4.5
        for index in 0 ..< 6 {
            let col = index % 2
            let row = index / 2
            let x = CGFloat(col) * colGap
            let y = 1 + CGFloat(row) * rowGap
            dotLayers[index].frame = CGRect(x: x, y: y, width: dotSize, height: dotSize)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = PassTheme.inkTertiary.cgColor
            for dot in dotLayers {
                dot.backgroundColor = color
            }
        }
    }
}

// MARK: - Compact Issue Chip

private final class PassIssueBadgeView: FlippedView {
    private let iconView = NSImageView()
    private let label = PassLabel.make("", font: PassFonts.chip, color: PassTheme.amber)
    private var currentTone: PassIssueTone = .amber

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleNone
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)

        addSubview(iconView)
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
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
        label.stringValue = chip.label
        let config = NSImage.SymbolConfiguration(pointSize: 9.5, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: chip.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        let isDark = effectiveAppearance.isDarkMode
        let accent = PassTheme.issueAccent(currentTone)
        label.textColor = accent
        iconView.contentTintColor = accent
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PassTheme.issueSoftFill(currentTone, isDark: isDark).cgColor
            layer?.borderColor = PassTheme.issueRim(currentTone, isDark: isDark).cgColor
        }
    }
}

// MARK: - Header Strip (Exact 48pt AX Button & Pointer Target)

final class PassHeaderStripView: FlippedView {
    var onMouseDownEvent: ((NSEvent) -> Void)?
    var onMouseDraggedEvent: ((NSEvent) -> Void)?
    var onMouseUpEvent: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onAccessibilityPress: (() -> Void)?

    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityChildren() -> [Any]? {
        nil
    }

    override func accessibilityPerformPress() -> Bool {
        onAccessibilityPress?()
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDownEvent?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseDraggedEvent?(event)
    }

    override func mouseUp(with event: NSEvent) {
        onMouseUpEvent?(event)
    }
}

// MARK: - PassCardView (Pure AppKit, Front + Details Back)

@MainActor
final class PassCardView: FlippedView {
    struct Configuration {
        let account: StoredAccountMeta
        let presentation: AccountPresentation
        let regionCode: String
        let storefrontName: String
        let probeDisplayName: String
        let freshnessText: String
        let issueChip: PassIssueChip?
        let rowAccessibilityValue: String
        let depthFromFront: Int
        let isFront: Bool
        let isFlipped: Bool
        let isRefreshing: Bool
        let isHeld: Bool
        let canReorder: Bool
        let copiedAppleID: Bool
        let copiedDeviceID: Bool
        let hidesPersonalInformation: Bool
        let recentlySettled: Bool
        var showsRearBody: Bool = false
    }

    struct Callbacks {
        var onSelect: @MainActor () -> Void
        var onToggleFlip: @MainActor () -> Void
        var onRefresh: @MainActor () -> Void
        var onCopyAppleID: @MainActor () -> Void
        var onCopyDeviceID: @MainActor () -> Void
        var onChooseProbe: @MainActor () -> Void
        var onReauthenticate: @MainActor () -> Void
        var onRequestRemove: @MainActor () -> Void
        var onHeaderMouseDown: @MainActor (NSEvent) -> Void
        var onHeaderMouseDragged: @MainActor (NSEvent) -> Void
        var onHeaderMouseUp: @MainActor (NSEvent) -> Void
    }

    let accountID: String
    var callbacks: Callbacks

    // Card visual chrome
    private let cardSurface = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: PassDeckMetrics.cardCornerRadius,
        showsSpecularHighlight: true
    )

    // Front face containers
    private let frontFace = FlippedView()
    private let headerStrip = PassHeaderStripView()
    private let gripView = PassGripDotsView()
    private var gripWidthConstraint: NSLayoutConstraint!
    private var nameLeadingToGripConstraint: NSLayoutConstraint!
    private let headerNameLabel = PassLabel.make("", font: PassFonts.cardName, color: PassTheme.inkPrimary)
    private let headerRegionLabel = PassLabel.make("", font: PassFonts.regionBadge, color: PassTheme.inkTertiary)
    private let headerChipView = PassIssueBadgeView()
    private let headerStorefrontLabel = PassLabel.make(
        "",
        font: PassFonts.storefront,
        color: PassTheme.inkTertiary,
        alignment: .right
    )
    private let headerRearBalanceLabel = PassLabel.make(
        "",
        font: PassFonts.rearBalance,
        color: PassTheme.inkPrimary,
        alignment: .right
    )
    private let headerTrailingStack = NSStackView()

    private let frontBody = FlippedView()
    private let heroBalanceLabel = PassLabel.make("", font: PassFonts.heroBalance, color: PassTheme.inkPrimary)
    private let statusLineLabel = PassLabel.make("", font: PassFonts.statusLine, color: PassTheme.inkSecondary)
    private let frontDivider = PassHairlineDivider()
    private let frontFooter = FlippedView()
    private let copyAppleIDButton: PassCopyButton
    private let refreshButton: PassIconButton
    private let infoButton: PassIconButton

    // Back face containers (Fitts's Law swap: Remove top-right, ‹ Balance bottom-right)
    private let backFace = FlippedView()
    private let backHeader = FlippedView()
    private let backNameLabel = PassLabel.make("", font: PassFonts.cardName, color: PassTheme.inkPrimary)
    private let backRegionLabel = PassLabel.make("", font: PassFonts.regionBadge, color: PassTheme.inkTertiary)
    private let removeButton: PassPillButton

    private let backAppleIDCopyButton: PassCopyButton
    private let backProbeValueLabel = PassLabel.make(
        "",
        font: PassFonts.detailValue,
        color: PassTheme.inkPrimary,
        alignment: .right
    )
    private let backDeviceIDCopyButton: PassCopyButton

    private let backDivider = PassHairlineDivider()
    private let backFooter = FlippedView()
    private let chooseProbeButton: PassPillButton
    private let reauthenticateButton: PassPillButton
    private let backReturnButton: PassPillButton

    private var isHeaderHovered = false
    private var currentDepth = 0
    private var currentIsFront = true
    private var currentIsHeld = false
    private var currentCanReorder = false
    private var currentIsFlipped = false
    private var flipGeneration = 0
    private var didPulseSettle = false

    init(accountID: String, callbacks: Callbacks) {
        self.accountID = accountID
        self.callbacks = callbacks

        copyAppleIDButton = PassCopyButton(
            identifier: "account-detail.copy.Apple ID",
            accessibilityLabel: "Copy Apple ID",
            font: PassFonts.metadata,
            color: PassTheme.inkSecondary
        )
        refreshButton = PassIconButton(
            symbolName: "arrow.clockwise",
            accessibilityLabel: "Refresh",
            identifier: "account-detail.refresh",
            dimension: 28,
            symbolPointSize: 12.5,
            symbolWeight: .medium
        )
        infoButton = PassIconButton(
            symbolName: "info.circle",
            accessibilityLabel: "Account Details",
            identifier: "account-detail.info",
            dimension: 28,
            symbolPointSize: 13.5,
            symbolWeight: .medium
        )

        removeButton = PassPillButton(
            title: "Remove",
            style: .destructiveGhost,
            identifier: "account-detail.delete",
            horizontalPadding: 9,
            verticalPadding: 4,
            font: PassFonts.pill
        )
        backAppleIDCopyButton = PassCopyButton(
            identifier: "account-detail.back.copy-apple-id",
            accessibilityLabel: "Copy Apple ID",
            font: PassFonts.detailValue,
            color: PassTheme.inkPrimary
        )
        backDeviceIDCopyButton = PassCopyButton(
            identifier: "account-detail.copy.Device ID",
            accessibilityLabel: "Copy Device ID",
            font: PassFonts.detailMono,
            color: PassTheme.inkSecondary
        )
        chooseProbeButton = PassPillButton(
            title: "Choose App…",
            style: .neutral,
            identifier: "account-detail.choose-probe",
            horizontalPadding: 10,
            verticalPadding: 4,
            font: PassFonts.pill
        )
        reauthenticateButton = PassPillButton(
            title: "Sign In",
            style: .neutral,
            identifier: "account-detail.reauthenticate",
            horizontalPadding: 10,
            verticalPadding: 4,
            font: PassFonts.pill
        )
        backReturnButton = PassPillButton(
            title: "Balance",
            leadingSymbol: "chevron.left",
            style: .neutral,
            identifier: "account-detail.back",
            horizontalPadding: 10,
            verticalPadding: 4,
            font: PassFonts.pill
        )

        super.init(frame: NSRect(x: 0, y: 0, width: PassDeckMetrics.cardWidth, height: PassDeckMetrics.cardHeight))
        wantsLayer = true
        layer?.masksToBounds = false

        configureHierarchy()
        wireActions()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ config: Configuration, animatedFlip: Bool) {
        let wasFlipped = currentIsFlipped
        let wasFront = currentIsFront
        currentDepth = config.depthFromFront
        currentIsFront = config.isFront
        currentIsHeld = config.isHeld
        currentCanReorder = config.canReorder
        currentIsFlipped = config.isFront && config.isFlipped

        // Header strip accessibility & text
        headerStrip.setAccessibilityIdentifier("account-row.\(config.account.id)")
        let regionSuffix = config.regionCode.isEmpty ? "" : " \(config.regionCode)"
        headerStrip.setAccessibilityLabel("\(config.presentation.name)\(regionSuffix)")
        headerStrip.setAccessibilityValue(config.rowAccessibilityValue)

        headerNameLabel.stringValue = config.presentation.name
        headerRegionLabel.stringValue = config.regionCode
        headerRegionLabel.isHidden = config.regionCode.isEmpty

        let balanceText = config.account.balanceDisplayText ?? "—"
        headerRearBalanceLabel.stringValue = balanceText
        headerStorefrontLabel.stringValue = config.storefrontName

        let showFrontHeaderStyle = config.isFront
        headerStorefrontLabel.isHidden = !showFrontHeaderStyle || config.issueChip != nil
        headerRearBalanceLabel.isHidden = showFrontHeaderStyle
        headerChipView.configure(chip: config.issueChip)

        // Hero balance & status: keep rendered on every card so peeking/dragging never shows a blank slab;
        // restrict accessibility identifiers strictly to the active front card.
        heroBalanceLabel.setAccessibilityIdentifier(config.isFront ? "account-detail.balance" : "")
        heroBalanceLabel.setAccessibilityElement(config.isFront)
        heroBalanceLabel.setAccessibilityValue(balanceText)
        let balanceAttr = NSMutableAttributedString(
            string: balanceText,
            attributes: [
                .font: PassFonts.heroBalance,
                .foregroundColor: PassTheme.inkPrimary,
                .kern: -1.2,
            ]
        )
        heroBalanceLabel.attributedStringValue = balanceAttr

        statusLineLabel.setAccessibilityIdentifier(config.isFront ? "account-detail.updated" : "")
        statusLineLabel.setAccessibilityElement(config.isFront)
        statusLineLabel.stringValue = config.freshnessText
        statusLineLabel.setAccessibilityValue(config.freshnessText)
        if let chip = config.issueChip {
            statusLineLabel.textColor = PassTheme.issueAccent(chip.tone)
        } else {
            statusLineLabel.textColor = PassTheme.inkSecondary
        }

        // Front footer controls
        let canCopy = !config.hidesPersonalInformation
        copyAppleIDButton.configure(
            text: config.presentation.appleID,
            copied: config.copiedAppleID,
            canCopy: canCopy
        )
        refreshButton.isSpinning = config.isRefreshing
        refreshButton.isEnabled = !config.isRefreshing

        // Hide rear card bodies at rest so 3D flipping the front card never flashes a rear balance behind it;
        // reveal rear bodies during drag-to-reorder peeking and on the active front card.
        let becameFront = config.isFront && !wasFront
        let showBody = config.isFront || config.isHeld || config.showsRearBody
        frontBody.isHidden = !showBody
        frontBody.alphaValue = config.isFront ? 1.0 : (config.isHeld ? 0.92 : (config.showsRearBody ? 0.72 : 0))
        frontDivider.isHidden = !config.isFront
        frontFooter.isHidden = !config.isFront
        if becameFront, window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            frontDivider.alphaValue = 0
            frontFooter.alphaValue = 0
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
                frontDivider.animator().alphaValue = 1
                frontFooter.animator().alphaValue = 1
            }
        } else {
            frontDivider.alphaValue = config.isFront ? 1 : 0
            frontFooter.alphaValue = config.isFront ? 1 : 0
        }

        // Back face content
        backNameLabel.stringValue = config.presentation.name
        backRegionLabel.stringValue = config.regionCode
        backRegionLabel.isHidden = config.regionCode.isEmpty

        backAppleIDCopyButton.configure(
            text: config.presentation.appleID,
            copied: config.copiedAppleID,
            canCopy: canCopy
        )
        backProbeValueLabel.stringValue = config.probeDisplayName
        backProbeValueLabel.setAccessibilityIdentifier("account-detail.probe-value")
        backProbeValueLabel.setAccessibilityValue(config.probeDisplayName)

        backDeviceIDCopyButton.configure(
            text: config.presentation.deviceIdentifier,
            copied: config.copiedDeviceID,
            canCopy: canCopy
        )

        let probeButtonTitle = config.account.needsProbeBundleID ? "Choose App…" : "Change…"
        if chooseProbeButton.title != probeButtonTitle {
            chooseProbeButton.title = probeButtonTitle
        }

        let issueAlreadyOffersSignIn: Bool = {
            guard case .signInAgain = config.issueChip?.action else { return false }
            return true
        }()
        reauthenticateButton.isHidden = issueAlreadyOffersSignIn

        // Flip face transition
        if wasFlipped != currentIsFlipped {
            applyFlipState(toFlipped: currentIsFlipped, animated: animatedFlip && window != nil)
        } else {
            flipGeneration += 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardSurface.layer?.removeAnimation(forKey: "transform")
            cardSurface.layer?.transform = CATransform3DIdentity
            CATransaction.commit()
            frontFace.isHidden = currentIsFlipped
            backFace.isHidden = !currentIsFlipped
        }

        // Balance settle pulse
        if config.recentlySettled, !didPulseSettle {
            didPulseSettle = true
            pulseHeroBalance()
        } else if !config.recentlySettled {
            didPulseSettle = false
        }

        updateGripVisibility(animated: false)
        updateSurfaceChrome()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurfaceChrome()
    }

    // MARK: - Private Layout

    private func configureHierarchy() {
        cardSurface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cardSurface)
        NSLayoutConstraint.activate([
            cardSurface.leadingAnchor.constraint(equalTo: leadingAnchor),
            cardSurface.trailingAnchor.constraint(equalTo: trailingAnchor),
            cardSurface.topAnchor.constraint(equalTo: topAnchor),
            cardSurface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        frontFace.translatesAutoresizingMaskIntoConstraints = false
        backFace.translatesAutoresizingMaskIntoConstraints = false
        backFace.isHidden = true
        cardSurface.addSubview(frontFace)
        cardSurface.addSubview(backFace)
        NSLayoutConstraint.activate([
            frontFace.leadingAnchor.constraint(equalTo: cardSurface.leadingAnchor),
            frontFace.trailingAnchor.constraint(equalTo: cardSurface.trailingAnchor),
            frontFace.topAnchor.constraint(equalTo: cardSurface.topAnchor),
            frontFace.bottomAnchor.constraint(equalTo: cardSurface.bottomAnchor),

            backFace.leadingAnchor.constraint(equalTo: cardSurface.leadingAnchor),
            backFace.trailingAnchor.constraint(equalTo: cardSurface.trailingAnchor),
            backFace.topAnchor.constraint(equalTo: cardSurface.topAnchor),
            backFace.bottomAnchor.constraint(equalTo: cardSurface.bottomAnchor),
        ])

        buildFrontFace()
        buildBackFace()
    }

    private func buildFrontFace() {
        frontFace.addSubview(headerStrip)
        frontBody.translatesAutoresizingMaskIntoConstraints = false
        frontFooter.translatesAutoresizingMaskIntoConstraints = false
        frontFace.addSubview(frontBody)
        frontFace.addSubview(frontDivider)
        frontFace.addSubview(frontFooter)

        // Header strip contents
        headerStrip.addSubview(gripView)
        headerStrip.addSubview(headerNameLabel)
        headerStrip.addSubview(headerRegionLabel)

        headerTrailingStack.orientation = .horizontal
        headerTrailingStack.alignment = .centerY
        headerTrailingStack.spacing = 8
        headerTrailingStack.translatesAutoresizingMaskIntoConstraints = false
        headerTrailingStack.addArrangedSubview(headerChipView)
        headerTrailingStack.addArrangedSubview(headerStorefrontLabel)
        headerTrailingStack.addArrangedSubview(headerRearBalanceLabel)
        headerStrip.addSubview(headerTrailingStack)

        headerNameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerRegionLabel.setContentHuggingPriority(.required, for: .horizontal)
        headerStorefrontLabel.setContentHuggingPriority(.required, for: .horizontal)
        headerRearBalanceLabel.setContentHuggingPriority(.required, for: .horizontal)
        headerTrailingStack.setContentHuggingPriority(.required, for: .horizontal)

        gripWidthConstraint = gripView.widthAnchor.constraint(equalToConstant: 0)
        nameLeadingToGripConstraint = headerNameLabel.leadingAnchor.constraint(
            equalTo: gripView.trailingAnchor,
            constant: 0
        )

        NSLayoutConstraint.activate([
            headerStrip.leadingAnchor.constraint(equalTo: frontFace.leadingAnchor),
            headerStrip.trailingAnchor.constraint(equalTo: frontFace.trailingAnchor),
            headerStrip.topAnchor.constraint(equalTo: frontFace.topAnchor),
            headerStrip.heightAnchor.constraint(equalToConstant: PassDeckMetrics.headerStripHeight),

            gripView.leadingAnchor.constraint(equalTo: headerStrip.leadingAnchor, constant: 16),
            gripView.centerYAnchor.constraint(equalTo: headerStrip.centerYAnchor),
            gripWidthConstraint,

            nameLeadingToGripConstraint,
            headerNameLabel.centerYAnchor.constraint(equalTo: headerStrip.centerYAnchor),

            headerRegionLabel.leadingAnchor.constraint(equalTo: headerNameLabel.trailingAnchor, constant: 6),
            headerRegionLabel.firstBaselineAnchor.constraint(equalTo: headerNameLabel.firstBaselineAnchor),

            headerTrailingStack.trailingAnchor.constraint(equalTo: headerStrip.trailingAnchor, constant: -18),
            headerTrailingStack.centerYAnchor.constraint(equalTo: headerStrip.centerYAnchor),
            headerRegionLabel.trailingAnchor.constraint(lessThanOrEqualTo: headerTrailingStack.leadingAnchor, constant: -8),
        ])

        // Front hero body
        frontBody.addSubview(heroBalanceLabel)
        frontBody.addSubview(statusLineLabel)

        NSLayoutConstraint.activate([
            frontBody.leadingAnchor.constraint(equalTo: frontFace.leadingAnchor, constant: 18),
            frontBody.trailingAnchor.constraint(equalTo: frontFace.trailingAnchor, constant: -18),
            frontBody.topAnchor.constraint(equalTo: headerStrip.bottomAnchor, constant: 6),
            frontBody.bottomAnchor.constraint(equalTo: frontDivider.topAnchor, constant: -10),

            heroBalanceLabel.leadingAnchor.constraint(equalTo: frontBody.leadingAnchor),
            heroBalanceLabel.trailingAnchor.constraint(lessThanOrEqualTo: frontBody.trailingAnchor),
            heroBalanceLabel.bottomAnchor.constraint(equalTo: statusLineLabel.topAnchor, constant: -8),

            statusLineLabel.leadingAnchor.constraint(equalTo: frontBody.leadingAnchor),
            statusLineLabel.trailingAnchor.constraint(equalTo: frontBody.trailingAnchor),
            statusLineLabel.bottomAnchor.constraint(equalTo: frontBody.bottomAnchor, constant: -4),
        ])

        // Front divider & footer
        frontFooter.addSubview(copyAppleIDButton)
        frontFooter.addSubview(refreshButton)
        frontFooter.addSubview(infoButton)

        NSLayoutConstraint.activate([
            frontDivider.leadingAnchor.constraint(equalTo: frontFace.leadingAnchor, constant: 18),
            frontDivider.trailingAnchor.constraint(equalTo: frontFace.trailingAnchor, constant: -18),
            frontDivider.bottomAnchor.constraint(equalTo: frontFooter.topAnchor),

            frontFooter.leadingAnchor.constraint(equalTo: frontFace.leadingAnchor),
            frontFooter.trailingAnchor.constraint(equalTo: frontFace.trailingAnchor),
            frontFooter.bottomAnchor.constraint(equalTo: frontFace.bottomAnchor),
            frontFooter.heightAnchor.constraint(equalToConstant: 46),

            copyAppleIDButton.leadingAnchor.constraint(equalTo: frontFooter.leadingAnchor, constant: 14),
            copyAppleIDButton.centerYAnchor.constraint(equalTo: frontFooter.centerYAnchor),
            copyAppleIDButton.trailingAnchor.constraint(lessThanOrEqualTo: refreshButton.leadingAnchor, constant: -8),

            infoButton.trailingAnchor.constraint(equalTo: frontFooter.trailingAnchor, constant: -14),
            infoButton.centerYAnchor.constraint(equalTo: frontFooter.centerYAnchor),

            refreshButton.trailingAnchor.constraint(equalTo: infoButton.leadingAnchor, constant: -4),
            refreshButton.centerYAnchor.constraint(equalTo: frontFooter.centerYAnchor),
        ])
    }

    private func buildBackFace() {
        backHeader.translatesAutoresizingMaskIntoConstraints = false
        backFooter.translatesAutoresizingMaskIntoConstraints = false
        backFace.addSubview(backHeader)
        backFace.addSubview(backDivider)
        backFace.addSubview(backFooter)

        // Top bar: Account name + region on left, quiet crimson Remove on top-right
        backHeader.addSubview(backNameLabel)
        backHeader.addSubview(backRegionLabel)
        backHeader.addSubview(removeButton)

        backNameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        backRegionLabel.setContentHuggingPriority(.required, for: .horizontal)
        removeButton.setContentHuggingPriority(.required, for: .horizontal)

        NSLayoutConstraint.activate([
            backHeader.leadingAnchor.constraint(equalTo: backFace.leadingAnchor),
            backHeader.trailingAnchor.constraint(equalTo: backFace.trailingAnchor),
            backHeader.topAnchor.constraint(equalTo: backFace.topAnchor),
            backHeader.heightAnchor.constraint(equalToConstant: 48),

            backNameLabel.leadingAnchor.constraint(equalTo: backHeader.leadingAnchor, constant: 18),
            backNameLabel.centerYAnchor.constraint(equalTo: backHeader.centerYAnchor),

            backRegionLabel.leadingAnchor.constraint(equalTo: backNameLabel.trailingAnchor, constant: 6),
            backRegionLabel.firstBaselineAnchor.constraint(equalTo: backNameLabel.firstBaselineAnchor),
            backRegionLabel.trailingAnchor.constraint(lessThanOrEqualTo: removeButton.leadingAnchor, constant: -8),

            removeButton.trailingAnchor.constraint(equalTo: backHeader.trailingAnchor, constant: -12),
            removeButton.centerYAnchor.constraint(equalTo: backHeader.centerYAnchor),
        ])

        // Middle metadata grid (3 rows)
        let rowsStack = NSStackView()
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 10
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        backFace.addSubview(rowsStack)

        rowsStack.addFullWidthSubview(makeDetailRow(title: "Apple ID", trailingView: backAppleIDCopyButton))
        rowsStack.addFullWidthSubview(makeDetailRow(title: "Background Refresh", trailingView: backProbeValueLabel))
        rowsStack.addFullWidthSubview(makeDetailRow(title: "Device ID", trailingView: backDeviceIDCopyButton))

        // Back footer: Change… + Sign In on bottom-left, ‹ Balance on bottom-right (same spot as front ⓘ)
        chooseProbeButton.setContentHuggingPriority(.required, for: .horizontal)
        reauthenticateButton.setContentHuggingPriority(.required, for: .horizontal)
        backReturnButton.setContentHuggingPriority(.required, for: .horizontal)

        let leftActions = NSStackView(views: [chooseProbeButton, reauthenticateButton])
        leftActions.orientation = .horizontal
        leftActions.alignment = .centerY
        leftActions.spacing = 6
        leftActions.setContentHuggingPriority(.required, for: .horizontal)
        leftActions.translatesAutoresizingMaskIntoConstraints = false

        backFooter.addSubview(leftActions)
        backFooter.addSubview(backReturnButton)

        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: backFace.leadingAnchor, constant: 18),
            rowsStack.trailingAnchor.constraint(equalTo: backFace.trailingAnchor, constant: -18),
            rowsStack.topAnchor.constraint(equalTo: backHeader.bottomAnchor, constant: 6),
            rowsStack.bottomAnchor.constraint(lessThanOrEqualTo: backDivider.topAnchor, constant: -8),

            backDivider.leadingAnchor.constraint(equalTo: backFace.leadingAnchor, constant: 18),
            backDivider.trailingAnchor.constraint(equalTo: backFace.trailingAnchor, constant: -18),
            backDivider.bottomAnchor.constraint(equalTo: backFooter.topAnchor),

            backFooter.leadingAnchor.constraint(equalTo: backFace.leadingAnchor),
            backFooter.trailingAnchor.constraint(equalTo: backFace.trailingAnchor),
            backFooter.bottomAnchor.constraint(equalTo: backFace.bottomAnchor),
            backFooter.heightAnchor.constraint(equalToConstant: 46),

            leftActions.leadingAnchor.constraint(equalTo: backFooter.leadingAnchor, constant: 14),
            leftActions.centerYAnchor.constraint(equalTo: backFooter.centerYAnchor),
            leftActions.trailingAnchor.constraint(lessThanOrEqualTo: backReturnButton.leadingAnchor, constant: -8),

            backReturnButton.trailingAnchor.constraint(equalTo: backFooter.trailingAnchor, constant: -14),
            backReturnButton.centerYAnchor.constraint(equalTo: backFooter.centerYAnchor),
        ])
    }

    private func makeDetailRow(title: String, trailingView: NSView) -> NSView {
        let row = FlippedView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let titleLabel = PassLabel.make(title, font: PassFonts.detailLabel, color: PassTheme.inkTertiary)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailingView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.addSubview(titleLabel)
        row.addSubview(trailingView)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
            titleLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            trailingView.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            trailingView.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            trailingView.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 12),
        ])
        return row
    }

    private func wireActions() {
        headerStrip.onHoverChanged = { [weak self] hovered in
            guard let self else { return }
            self.isHeaderHovered = hovered
            self.updateGripVisibility(animated: true)
        }
        headerStrip.onAccessibilityPress = { [weak self] in
            self?.callbacks.onSelect()
        }
        headerStrip.onMouseDownEvent = { [weak self] event in
            self?.callbacks.onHeaderMouseDown(event)
        }
        headerStrip.onMouseDraggedEvent = { [weak self] event in
            self?.callbacks.onHeaderMouseDragged(event)
        }
        headerStrip.onMouseUpEvent = { [weak self] event in
            self?.callbacks.onHeaderMouseUp(event)
        }

        copyAppleIDButton.onPress = { [weak self] in self?.callbacks.onCopyAppleID() }
        backAppleIDCopyButton.onPress = { [weak self] in self?.callbacks.onCopyAppleID() }
        backDeviceIDCopyButton.onPress = { [weak self] in self?.callbacks.onCopyDeviceID() }
        refreshButton.onPress = { [weak self] in self?.callbacks.onRefresh() }
        infoButton.onPress = { [weak self] in self?.callbacks.onToggleFlip() }
        backReturnButton.onPress = { [weak self] in self?.callbacks.onToggleFlip() }
        chooseProbeButton.onPress = { [weak self] in self?.callbacks.onChooseProbe() }
        reauthenticateButton.onPress = { [weak self] in self?.callbacks.onReauthenticate() }
        removeButton.onPress = { [weak self] in self?.callbacks.onRequestRemove() }
    }

    private func updateGripVisibility(animated: Bool) {
        let shouldShow = currentCanReorder && (isHeaderHovered || currentIsHeld)
        let targetWidth: CGFloat = shouldShow ? 8 : 0
        let targetSpacing: CGFloat = shouldShow ? 7 : 0
        let targetAlpha: CGFloat = currentIsHeld ? 1.0 : (shouldShow ? 0.65 : 0.0)

        let applyChanges = {
            self.gripWidthConstraint.constant = targetWidth
            self.nameLeadingToGripConstraint.constant = targetSpacing
            self.gripView.alphaValue = targetAlpha
            self.headerStrip.layoutSubtreeIfNeeded()
        }

        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                ctx.allowsImplicitAnimation = true
                applyChanges()
            }
        } else {
            applyChanges()
        }
    }

    private func updateSurfaceChrome() {
        let isDark = effectiveAppearance.isDarkMode
        cardSurface.fillColor = currentIsHeld
            ? PassTheme.card0
            : PassTheme.cardSurface(depthFromFront: currentDepth)
        cardSurface.borderColor = currentIsHeld
            ? PassTheme.rimHeld
            : (currentIsFront ? PassTheme.rimFront : PassTheme.rimRear)
        cardSurface.showsSpecularHighlight = currentIsFront || currentIsHeld

        let targetOpacity: Float
        let targetRadius: CGFloat
        let targetOffset: CGSize
        if currentIsHeld {
            targetOpacity = isDark ? 0.58 : 0.24
            targetRadius = isDark ? 24 : 22
            targetOffset = CGSize(width: 0, height: -12)
        } else if currentIsFront {
            targetOpacity = isDark ? 0.42 : 0.11
            targetRadius = isDark ? 14 : 12
            targetOffset = CGSize(width: 0, height: -6)
        } else {
            targetOpacity = isDark ? 0.24 : 0.05
            targetRadius = isDark ? 6 : 5
            targetOffset = CGSize(width: 0, height: -2)
        }

        let animateShadow = window != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(!animateShadow)
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0))
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.shadowColor = NSColor.black.cgColor
            layer?.shadowOpacity = targetOpacity
            layer?.shadowRadius = targetRadius
            layer?.shadowOffset = targetOffset
        }
        CATransaction.commit()
    }

    private func applyFlipState(toFlipped: Bool, animated: Bool) {
        flipGeneration += 1
        let generation = flipGeneration
        guard animated,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let cardLayer = cardSurface.layer
        else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardSurface.layer?.removeAnimation(forKey: "transform")
            cardSurface.layer?.transform = CATransform3DIdentity
            CATransaction.commit()
            frontFace.isHidden = toFlipped
            backFace.isHidden = !toFlipped
            return
        }

        // Crisp, clean two-stage perspective flip with subtle scale depth.
        let halfDuration: TimeInterval = 0.14
        let outFace = toFlipped ? frontFace : backFace
        let inFace = toFlipped ? backFace : frontFace

        inFace.isHidden = true
        outFace.isHidden = false

        var outTransform = CATransform3DIdentity
        outTransform.m34 = -1.0 / 1200.0
        outTransform = CATransform3DRotate(outTransform, toFlipped ? .pi / 2 : -.pi / 2, 0, 1, 0)

        let surfaceFrame = cardSurface.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cardLayer.removeAnimation(forKey: "transform")
        cardLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        cardLayer.position = CGPoint(x: surfaceFrame.midX, y: surfaceFrame.midY)
        cardLayer.transform = outTransform
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor [weak self] in
                guard let self,
                      self.flipGeneration == generation,
                      self.currentIsFlipped == toFlipped,
                      let activeLayer = self.cardSurface.layer
                else { return }
                let hideFront = toFlipped
                self.frontFace.isHidden = hideFront
                self.backFace.isHidden = !hideFront

                var startIn = CATransform3DIdentity
                startIn.m34 = -1.0 / 1200.0
                startIn = CATransform3DRotate(startIn, toFlipped ? -.pi / 2 : .pi / 2, 0, 1, 0)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                activeLayer.transform = CATransform3DIdentity
                CATransaction.commit()

                let inAnim = CABasicAnimation(keyPath: "transform")
                inAnim.fromValue = NSValue(caTransform3D: startIn)
                inAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                inAnim.duration = halfDuration + 0.04
                inAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                activeLayer.add(inAnim, forKey: "transform")
            }
        }
        let outAnim = CABasicAnimation(keyPath: "transform")
        outAnim.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        outAnim.toValue = NSValue(caTransform3D: outTransform)
        outAnim.duration = halfDuration
        outAnim.timingFunction = CAMediaTimingFunction(name: .easeIn)
        cardLayer.add(outAnim, forKey: "transform")
        CATransaction.commit()
    }

    private func pulseHeroBalance() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let labelLayer = heroBalanceLabel.layer
        else { return }
        let anim = CAKeyframeAnimation(keyPath: "transform.scale")
        anim.values = [1.0, 1.035, 1.0]
        anim.keyTimes = [0, 0.45, 1]
        anim.duration = 0.32
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        labelLayer.add(anim, forKey: "pass.settlePop")
    }
}
