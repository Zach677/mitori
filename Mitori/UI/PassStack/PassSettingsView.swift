//
//  PassSettingsView.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/01.
//

import AppKit
import ServiceManagement

// MARK: - Compact Account Auto-Refresh Chip (Replaces Repetitive Toggle Rows)

@MainActor
private final class PassAccountChipButton: NSButton {
    var onToggle: (@MainActor (Bool) -> Void)?

    private let iconView = NSImageView()
    private let nameLabel: NSTextField
    private let regionLabel: NSTextField
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private let hasProbe: Bool

    var isOn: Bool {
        get { state == .on }
        set {
            let next: NSControl.StateValue = newValue ? .on : .off
            if state != next {
                state = next
            }
            updateVisuals()
        }
    }

    init(
        name: String,
        region: String,
        hasProbe: Bool,
        identifier: String,
        onToggle: (@MainActor (Bool) -> Void)? = nil
    ) {
        self.hasProbe = hasProbe
        self.onToggle = onToggle
        nameLabel = PassLabel.make(name, font: NSFont.systemFont(ofSize: 11.5, weight: .medium), color: PassTheme.inkPrimary)
        let suffix = hasProbe ? region : "No app"
        regionLabel = PassLabel.make(suffix, font: NSFont.systemFont(ofSize: 10, weight: .medium), color: PassTheme.inkTertiary)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        title = ""
        focusRingType = .none
        setButtonType(.switch)
        target = self
        action = #selector(handleToggle)

        setAccessibilityIdentifier(identifier)
        setAccessibilityLabel("Auto refresh \(name)")

        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleNone
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setAccessibilityElement(false)
        nameLabel.setAccessibilityElement(false)
        regionLabel.setAccessibilityElement(false)
        nameLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        regionLabel.setContentHuggingPriority(.required, for: .horizontal)
        regionLabel.isHidden = suffix.isEmpty

        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(regionLabel)

        if regionLabel.isHidden {
            NSLayoutConstraint.activate([
                heightAnchor.constraint(equalToConstant: 26),
                iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
                iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
                nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
                nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
                nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                heightAnchor.constraint(equalToConstant: 26),
                iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
                iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
                nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 5),
                nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
                regionLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 4),
                regionLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
                regionLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
            ])
        }
        updateVisuals()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet { updateVisuals() }
    }

    override var intrinsicContentSize: NSSize {
        let iconW: CGFloat = 12
        let nameW = ceil(nameLabel.intrinsicContentSize.width)
        let regionW: CGFloat = regionLabel.isHidden ? 0 : (4 + ceil(regionLabel.intrinsicContentSize.width))
        return NSSize(width: min(7 + iconW + 5 + nameW + regionW + 8, PassDeckMetrics.cardWidth - 28), height: 26)
    }

    override func draw(_: NSRect) {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isEnabled, !isHidden else { return nil }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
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
        isHovered = true
        updateVisuals()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        updateVisuals()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals()
    }

    private func updateVisuals() {
        alphaValue = isEnabled ? 1.0 : 0.44
        let active = hasProbe && isOn
        let symbolName: String
        if !hasProbe {
            symbolName = "minus.circle"
        } else if active {
            symbolName = "checkmark.circle.fill"
        } else {
            symbolName = "circle"
        }
        let cfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        iconView.contentTintColor = active ? PassTheme.jade : PassTheme.inkTertiary
        nameLabel.textColor = active ? PassTheme.inkPrimary : PassTheme.inkSecondary

        let isDark = effectiveAppearance.isDarkMode
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if active {
                let fillAlpha: CGFloat = isHovered ? (isDark ? 0.18 : 0.13) : (isDark ? 0.12 : 0.085)
                layer?.backgroundColor = PassTheme.jade.withAlphaComponent(fillAlpha).cgColor
                layer?.borderColor = PassTheme.jade.withAlphaComponent(isDark ? 0.34 : 0.28).cgColor
            } else {
                layer?.backgroundColor = (isHovered && isEnabled ? PassTheme.hover : PassTheme.inputFill).cgColor
                layer?.borderColor = PassTheme.hairline.cgColor
            }
        }
    }

    @objc
    private func handleToggle() {
        updateVisuals()
        onToggle?(isOn)
    }
}

// MARK: - Wrapping Horizontal Chip Flow

@MainActor
private final class PassChipFlowView: FlippedView {
    private var chips: [NSView] = []
    private let horizontalSpacing: CGFloat = 6
    private let verticalSpacing: CGFloat = 6
    private var lastLayoutWidth: CGFloat = 0
    private var measuredHeight: CGFloat = 26

    func setChips(_ newChips: [NSView], availableWidth: CGFloat) {
        for subview in subviews {
            subview.removeFromSuperview()
        }
        chips = newChips
        for chip in newChips {
            chip.translatesAutoresizingMaskIntoConstraints = true
            addSubview(chip)
        }
        layoutChips(forWidth: availableWidth)
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: measuredHeight)
    }

    override func layout() {
        super.layout()
        if bounds.width > 0, abs(bounds.width - lastLayoutWidth) > 0.5 {
            layoutChips(forWidth: bounds.width)
        }
    }

    private func layoutChips(forWidth width: CGFloat) {
        let maxW = max(120, width)
        lastLayoutWidth = maxW
        var cursorX: CGFloat = 0
        var cursorY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for chip in chips {
            let size = chip.intrinsicContentSize
            let itemW = min(size.width, maxW)
            let itemH = max(26, size.height)
            if cursorX > 0, cursorX + itemW > maxW {
                cursorX = 0
                cursorY += rowHeight + verticalSpacing
                rowHeight = 0
            }
            chip.frame = NSRect(x: cursorX, y: cursorY, width: itemW, height: itemH)
            cursorX += itemW + horizontalSpacing
            rowHeight = max(rowHeight, itemH)
        }

        let newHeight = chips.isEmpty ? 0 : (cursorY + rowHeight)
        if abs(measuredHeight - newHeight) > 0.5 {
            measuredHeight = newHeight
            invalidateIntrinsicContentSize()
        }
    }
}

// MARK: - Inline Settings View

@MainActor
final class PassSettingsView: FlippedView {
    private let viewModel: PassStackViewModel
    var onContentHeightChanged: (@MainActor () -> Void)?

    private let headerBar = FlippedView()
    private let backButton: PassPillButton
    private let titleLabel = PassLabel.make("Settings", font: PassFonts.headerTitle, color: PassTheme.inkPrimary, alignment: .center)

    private let scrollView = NSScrollView()
    private let scrollDocument = FlippedView()
    private let cardsStack = NSStackView()
    private var scrollHeightConstraint: NSLayoutConstraint!

    // General controls
    private let openAtLoginSwitch: PassToggleSwitch
    private let hideDockIconSwitch: PassToggleSwitch
    private let hidePersonalInfoSwitch: PassToggleSwitch

    // Background Refresh controls (R1 + R2 + R3)
    private let autoRefreshSwitch: PassToggleSwitch
    private let statusDot = NSView()
    private let statusLabel = PassLabel.make("", font: PassFonts.caption, color: PassTheme.inkSecondary)
    private let intervalControl: PassSegmentedControl
    private let refreshOnWakeSwitch: PassToggleSwitch
    private let refreshOnOpenSwitch: PassToggleSwitch

    private let perAccountSectionDivider = PassHairlineDivider()
    private let perAccountHeaderLabel = PassLabel.make(
        "Included accounts",
        font: PassFonts.settingSubtitle,
        color: PassTheme.inkSecondary
    )
    private let accountChipsFlow = PassChipFlowView()
    private let perAccountContainer = FlippedView()

    // Compact About footer controls
    private let privacyLinkButton: PassPillButton
    private let licensesLinkButton: PassPillButton
    private let versionValueLabel: NSTextField

    private var renderedAccountSignature: [String] = []

    init(viewModel: PassStackViewModel) {
        self.viewModel = viewModel

        backButton = PassPillButton(
            title: "Passes",
            leadingSymbol: "chevron.left",
            style: .subtleGhost,
            identifier: "settings.back",
            horizontalPadding: 8,
            verticalPadding: 4,
            font: PassFonts.pill
        )
        openAtLoginSwitch = PassToggleSwitch(
            accessibilityLabel: "Open at login",
            identifier: "settings.open-at-login"
        )
        hideDockIconSwitch = PassToggleSwitch(
            accessibilityLabel: "Hide Dock icon",
            identifier: "settings.hide-dock-icon"
        )
        hidePersonalInfoSwitch = PassToggleSwitch(
            accessibilityLabel: "Hide personal information",
            identifier: "settings.hide-personal-information"
        )
        autoRefreshSwitch = PassToggleSwitch(
            accessibilityLabel: "Refresh balances automatically",
            identifier: "settings.auto-refresh"
        )
        intervalControl = PassSegmentedControl(
            titles: PassStackViewModel.intervalChoices.map(\.shortTitle),
            identifier: "settings.interval",
            accessibilityLabel: "Refresh interval",
            itemIdentifierPrefix: "settings.interval"
        )
        refreshOnWakeSwitch = PassToggleSwitch(
            accessibilityLabel: "Refresh after wake or unlock",
            identifier: "settings.refresh-on-wake"
        )
        refreshOnOpenSwitch = PassToggleSwitch(
            accessibilityLabel: "Refresh stale accounts on open",
            identifier: "settings.refresh-on-open"
        )
        privacyLinkButton = PassPillButton(
            title: "Privacy Policy",
            trailingSymbol: "arrow.up.right",
            style: .subtleGhost,
            identifier: "settings.privacy-policy",
            horizontalPadding: 6,
            verticalPadding: 3,
            font: PassFonts.caption
        )
        privacyLinkButton.setAccessibilityHelp("Open the Mitori privacy policy in your browser.")

        licensesLinkButton = PassPillButton(
            title: "Open Source Licenses",
            style: .subtleGhost,
            identifier: "settings.licenses",
            horizontalPadding: 6,
            verticalPadding: 3,
            font: PassFonts.caption
        )
        licensesLinkButton.setAccessibilityHelp("View third-party license terms bundled with Mitori.")

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        versionValueLabel = PassLabel.make("v\(version)", font: PassFonts.caption, color: PassTheme.inkTertiary, alignment: .right)
        versionValueLabel.isSelectable = true
        versionValueLabel.setAccessibilityIdentifier("settings.version")
        versionValueLabel.setAccessibilityValue(version)

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        configureLayout()
        wireActions()
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reload() {
        openAtLoginSwitch.isOn = SMAppService.mainApp.status == .enabled
        hideDockIconSwitch.isOn = viewModel.settings.hidesDockIconWhenClosed
        hidePersonalInfoSwitch.isOn = viewModel.settings.isPersonalInformationHidden

        let autoEnabled = viewModel.settings.isAutoRefreshEnabled
        autoRefreshSwitch.isOn = autoEnabled
        intervalControl.isEnabled = autoEnabled
        intervalControl.selectedIndex = viewModel.selectedIntervalIndex
        refreshOnWakeSwitch.isOn = viewModel.settings.refreshOnWakeEnabled
        refreshOnWakeSwitch.isEnabled = autoEnabled
        refreshOnOpenSwitch.isOn = viewModel.settings.refreshOnOpenEnabled
        refreshOnOpenSwitch.isEnabled = autoEnabled

        let summary = viewModel.autoRefreshReadinessSummary()
        statusLabel.stringValue = summary
        statusLabel.setAccessibilityIdentifier("settings.refresh-status")
        statusLabel.setAccessibilityValue(summary)
        updateStatusDotColor(autoEnabled: autoEnabled)

        rebuildPerAccountChipsIfNeeded(autoEnabled: autoEnabled)
        updateScrollHeight()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStatusDotColor(autoEnabled: viewModel.settings.isAutoRefreshEnabled)
    }

    private func updateStatusDotColor(autoEnabled: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let hasEligible = viewModel.accounts.contains { !$0.needsProbeBundleID && $0.allowsAutoRefresh }
            if autoEnabled, hasEligible {
                statusDot.layer?.backgroundColor = PassTheme.jade.cgColor
            } else if autoEnabled {
                statusDot.layer?.backgroundColor = PassTheme.amber.cgColor
            } else {
                statusDot.layer?.backgroundColor = PassTheme.inkTertiary.cgColor
            }
        }
    }

    private func configureLayout() {
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)
        headerBar.addSubview(backButton)
        headerBar.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: PassDeckMetrics.headerHeight),

            backButton.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: -4),
            backButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            titleLabel.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
        ])

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        addSubview(scrollView)

        scrollDocument.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = scrollDocument

        cardsStack.orientation = .vertical
        cardsStack.alignment = .leading
        cardsStack.spacing = 12
        cardsStack.translatesAutoresizingMaskIntoConstraints = false
        scrollDocument.addSubview(cardsStack)

        cardsStack.addFullWidthSubview(makeSection(title: "GENERAL", card: makeGeneralCard()))
        cardsStack.addFullWidthSubview(makeSection(title: "BACKGROUND REFRESH", card: makeRefreshCard()))
        cardsStack.addFullWidthSubview(makeAboutFooter())

        scrollHeightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 440)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: 10),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollHeightConstraint,

            scrollDocument.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            scrollDocument.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            scrollDocument.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            cardsStack.leadingAnchor.constraint(equalTo: scrollDocument.leadingAnchor),
            cardsStack.trailingAnchor.constraint(equalTo: scrollDocument.trailingAnchor),
            cardsStack.topAnchor.constraint(equalTo: scrollDocument.topAnchor),
            cardsStack.bottomAnchor.constraint(equalTo: scrollDocument.bottomAnchor, constant: -2),
        ])
    }

    private func makeSection(title: String, card: NSView) -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 6
        container.translatesAutoresizingMaskIntoConstraints = false

        let header = PassLabel.make(title, font: PassFonts.sectionHeader, color: PassTheme.inkTertiary)
        let headerWrapper = FlippedView()
        headerWrapper.translatesAutoresizingMaskIntoConstraints = false
        headerWrapper.addSubview(header)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: headerWrapper.leadingAnchor, constant: 6),
            header.trailingAnchor.constraint(equalTo: headerWrapper.trailingAnchor),
            header.topAnchor.constraint(equalTo: headerWrapper.topAnchor),
            header.bottomAnchor.constraint(equalTo: headerWrapper.bottomAnchor),
        ])

        container.addFullWidthSubview(headerWrapper)
        container.addFullWidthSubview(card)
        return container
    }

    private func makeGeneralCard() -> NSView {
        let card = PassSurfaceBox(
            fillColor: PassTheme.card0,
            borderColor: PassTheme.rimFront,
            cornerRadius: 15,
            showsSpecularHighlight: true
        )
        card.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        stack.addFullWidthSubview(makeSwitchRow(title: "Open at login", subtitle: nil, toggle: openAtLoginSwitch))
        stack.addFullWidthSubview(insetDivider())
        stack.addFullWidthSubview(makeSwitchRow(
            title: "Hide Dock icon",
            subtitle: "Keep Mitori in the menu bar only",
            toggle: hideDockIconSwitch
        ))
        stack.addFullWidthSubview(insetDivider())
        stack.addFullWidthSubview(makeSwitchRow(
            title: "Hide personal information",
            subtitle: nil,
            toggle: hidePersonalInfoSwitch
        ))

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
        ])
        return card
    }

    private func makeRefreshCard() -> NSView {
        let card = PassSurfaceBox(
            fillColor: PassTheme.card0,
            borderColor: PassTheme.rimFront,
            cornerRadius: 15,
            showsSpecularHighlight: true
        )
        card.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        // Master switch with borderless inline live readiness summary (R2)
        let masterRow = FlippedView()
        masterRow.translatesAutoresizingMaskIntoConstraints = false
        let masterTitle = PassLabel.make("Refresh balances automatically", font: PassFonts.settingTitle, color: PassTheme.inkPrimary)
        masterTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 2.5

        masterRow.addSubview(masterTitle)
        masterRow.addSubview(statusDot)
        masterRow.addSubview(statusLabel)
        masterRow.addSubview(autoRefreshSwitch)

        NSLayoutConstraint.activate([
            masterTitle.leadingAnchor.constraint(equalTo: masterRow.leadingAnchor, constant: 14),
            masterTitle.topAnchor.constraint(equalTo: masterRow.topAnchor, constant: 9),
            masterTitle.trailingAnchor.constraint(lessThanOrEqualTo: autoRefreshSwitch.leadingAnchor, constant: -10),

            statusDot.leadingAnchor.constraint(equalTo: masterTitle.leadingAnchor),
            statusDot.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: 5),
            statusDot.heightAnchor.constraint(equalToConstant: 5),

            statusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 6),
            statusLabel.topAnchor.constraint(equalTo: masterTitle.bottomAnchor, constant: 3),
            statusLabel.bottomAnchor.constraint(equalTo: masterRow.bottomAnchor, constant: -9),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: autoRefreshSwitch.leadingAnchor, constant: -10),

            autoRefreshSwitch.trailingAnchor.constraint(equalTo: masterRow.trailingAnchor, constant: -14),
            autoRefreshSwitch.centerYAnchor.constraint(equalTo: masterRow.centerYAnchor),
        ])
        stack.addFullWidthSubview(masterRow)
        stack.addFullWidthSubview(insetDivider())

        // R1: 5-segment interval bar (1h | 3h | 6h | 12h | 24h)
        let intervalContainer = FlippedView()
        intervalContainer.translatesAutoresizingMaskIntoConstraints = false
        let intervalTitle = PassLabel.make("Check every", font: PassFonts.settingSubtitle, color: PassTheme.inkSecondary)
        intervalContainer.addSubview(intervalTitle)
        intervalContainer.addSubview(intervalControl)
        NSLayoutConstraint.activate([
            intervalTitle.leadingAnchor.constraint(equalTo: intervalContainer.leadingAnchor, constant: 14),
            intervalTitle.topAnchor.constraint(equalTo: intervalContainer.topAnchor, constant: 9),

            intervalControl.leadingAnchor.constraint(equalTo: intervalContainer.leadingAnchor, constant: 14),
            intervalControl.trailingAnchor.constraint(equalTo: intervalContainer.trailingAnchor, constant: -14),
            intervalControl.topAnchor.constraint(equalTo: intervalTitle.bottomAnchor, constant: 6),
            intervalControl.bottomAnchor.constraint(equalTo: intervalContainer.bottomAnchor, constant: -10),
        ])
        stack.addFullWidthSubview(intervalContainer)
        stack.addFullWidthSubview(insetDivider())

        // R3: Trigger switches
        stack.addFullWidthSubview(makeSwitchRow(
            title: "Refresh after wake or unlock",
            subtitle: nil,
            toggle: refreshOnWakeSwitch
        ))
        stack.addFullWidthSubview(insetDivider())
        stack.addFullWidthSubview(makeSwitchRow(
            title: "Refresh stale accounts on open",
            subtitle: nil,
            toggle: refreshOnOpenSwitch
        ))

        // R3: Compact wrapping per-account toggle chips
        perAccountContainer.translatesAutoresizingMaskIntoConstraints = false
        accountChipsFlow.translatesAutoresizingMaskIntoConstraints = false

        perAccountContainer.addSubview(perAccountSectionDivider)
        perAccountContainer.addSubview(perAccountHeaderLabel)
        perAccountContainer.addSubview(accountChipsFlow)

        NSLayoutConstraint.activate([
            perAccountSectionDivider.leadingAnchor.constraint(equalTo: perAccountContainer.leadingAnchor, constant: 14),
            perAccountSectionDivider.trailingAnchor.constraint(equalTo: perAccountContainer.trailingAnchor, constant: -14),
            perAccountSectionDivider.topAnchor.constraint(equalTo: perAccountContainer.topAnchor),

            perAccountHeaderLabel.leadingAnchor.constraint(equalTo: perAccountContainer.leadingAnchor, constant: 14),
            perAccountHeaderLabel.topAnchor.constraint(equalTo: perAccountSectionDivider.bottomAnchor, constant: 9),

            accountChipsFlow.leadingAnchor.constraint(equalTo: perAccountContainer.leadingAnchor, constant: 14),
            accountChipsFlow.trailingAnchor.constraint(equalTo: perAccountContainer.trailingAnchor, constant: -14),
            accountChipsFlow.topAnchor.constraint(equalTo: perAccountHeaderLabel.bottomAnchor, constant: 7),
            accountChipsFlow.bottomAnchor.constraint(equalTo: perAccountContainer.bottomAnchor, constant: -11),
        ])
        stack.addFullWidthSubview(perAccountContainer)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -2),
        ])
        return card
    }

    private func makeAboutFooter() -> NSView {
        let footer = FlippedView()
        footer.translatesAutoresizingMaskIntoConstraints = false

        let dotSeparator = PassLabel.make("·", font: PassFonts.caption, color: PassTheme.inkTertiary)
        dotSeparator.setContentHuggingPriority(.required, for: .horizontal)
        privacyLinkButton.setContentHuggingPriority(.required, for: .horizontal)
        licensesLinkButton.setContentHuggingPriority(.required, for: .horizontal)
        versionValueLabel.setContentHuggingPriority(.required, for: .horizontal)

        let links = NSStackView(views: [privacyLinkButton, dotSeparator, licensesLinkButton])
        links.orientation = .horizontal
        links.alignment = .centerY
        links.spacing = 2
        links.translatesAutoresizingMaskIntoConstraints = false

        footer.addSubview(links)
        footer.addSubview(versionValueLabel)

        NSLayoutConstraint.activate([
            footer.heightAnchor.constraint(equalToConstant: 26),
            links.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 2),
            links.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            versionValueLabel.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -6),
            versionValueLabel.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            links.trailingAnchor.constraint(lessThanOrEqualTo: versionValueLabel.leadingAnchor, constant: -8),
        ])
        return footer
    }

    private func makeSwitchRow(title: String, subtitle: String?, toggle: PassToggleSwitch) -> NSView {
        let row = FlippedView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let titleLabel = PassLabel.make(title, font: PassFonts.settingTitle, color: PassTheme.inkPrimary)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.addSubview(titleLabel)
        row.addSubview(toggle)

        if let subtitle {
            let subLabel = PassLabel.make(subtitle, font: PassFonts.settingSubtitle, color: PassTheme.inkTertiary)
            subLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.addSubview(subLabel)
            NSLayoutConstraint.activate([
                titleLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                titleLabel.topAnchor.constraint(equalTo: row.topAnchor, constant: 8),
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -10),

                subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
                subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
                subLabel.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -8),
                subLabel.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -10),

                toggle.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                toggle.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
        } else {
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 36),
                titleLabel.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
                titleLabel.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: toggle.leadingAnchor, constant: -10),

                toggle.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
                toggle.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            ])
        }
        return row
    }

    private func insetDivider() -> NSView {
        let wrap = FlippedView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        let line = PassHairlineDivider()
        wrap.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
            line.topAnchor.constraint(equalTo: wrap.topAnchor),
            line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
        ])
        return wrap
    }

    private func rebuildPerAccountChipsIfNeeded(autoEnabled: Bool) {
        let accounts = viewModel.accounts
        perAccountContainer.isHidden = accounts.isEmpty
        guard !accounts.isEmpty else {
            renderedAccountSignature = []
            return
        }

        let signature = accounts.map { account in
            let pres = viewModel.presentation(for: account)
            return "\(account.id)|\(pres.name)|\(viewModel.regionCode(for: account))|\(account.needsProbeBundleID)|\(account.allowsAutoRefresh)|\(autoEnabled)"
        }
        guard signature != renderedAccountSignature else { return }
        renderedAccountSignature = signature

        let chips: [PassAccountChipButton] = accounts.map { account in
            let pres = viewModel.presentation(for: account)
            let region = viewModel.regionCode(for: account)
            let hasProbe = !account.needsProbeBundleID

            let chip = PassAccountChipButton(
                name: pres.name,
                region: region,
                hasProbe: hasProbe,
                identifier: "settings.account-auto.\(account.id)"
            ) { [weak self] isOn in
                self?.viewModel.setAccountAutoRefresh(isOn, for: account.id)
            }
            chip.isOn = hasProbe && account.allowsAutoRefresh
            chip.isEnabled = autoEnabled && hasProbe
            return chip
        }

        accountChipsFlow.setChips(chips, availableWidth: PassDeckMetrics.cardWidth - 28)
    }

    private func updateScrollHeight() {
        cardsStack.layoutSubtreeIfNeeded()
        let contentHeight = cardsStack.fittingSize.height + 2
        let maxScrollHeight: CGFloat = 560
        let clamped = min(max(contentHeight, 240), maxScrollHeight)
        scrollView.hasVerticalScroller = contentHeight > maxScrollHeight
        if abs(scrollHeightConstraint.constant - clamped) > 0.5 {
            scrollHeightConstraint.constant = clamped
            onContentHeightChanged?()
        }
    }

    private func wireActions() {
        backButton.onPress = { [weak self] in
            self?.viewModel.returnToDeck()
        }
        openAtLoginSwitch.onToggle = { [weak self] enabled in
            self?.applyOpenAtLogin(enabled)
        }
        hideDockIconSwitch.onToggle = { [weak self] hidden in
            self?.viewModel.setHideDockIcon(hidden)
        }
        hidePersonalInfoSwitch.onToggle = { [weak self] hidden in
            self?.viewModel.setHidePersonalInformation(hidden)
        }
        autoRefreshSwitch.onToggle = { [weak self] enabled in
            self?.viewModel.setAutoRefreshEnabled(enabled)
        }
        intervalControl.onSelectionChanged = { [weak self] index in
            self?.viewModel.selectAutoRefreshInterval(at: index)
        }
        refreshOnWakeSwitch.onToggle = { [weak self] enabled in
            self?.viewModel.setRefreshOnWakeEnabled(enabled)
        }
        refreshOnOpenSwitch.onToggle = { [weak self] enabled in
            self?.viewModel.setRefreshOnOpenEnabled(enabled)
        }
        privacyLinkButton.onPress = { [weak self] in
            self?.viewModel.onOpenPrivacyPolicy()
        }
        licensesLinkButton.onPress = { [weak self] in
            self?.viewModel.presentLicenses()
        }
    }

    private func applyOpenAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
                if service.status == .requiresApproval {
                    showLoginItemAlert(
                        message: "Allow Mitori in System Settings to open it automatically when you log in.",
                        offersSystemSettings: true
                    )
                }
            } else {
                try service.unregister()
            }
        } catch {
            showLoginItemAlert(
                message: error.localizedDescription,
                offersSystemSettings: service.status == .requiresApproval
            )
        }
        reload()
    }

    private func showLoginItemAlert(message: String, offersSystemSettings: Bool) {
        let alert = NSAlert()
        alert.messageText = "Unable to change login setting"
        alert.informativeText = message
        alert.alertStyle = .warning
        if offersSystemSettings {
            alert.addButton(withTitle: "Open System Settings")
        }
        alert.addButton(withTitle: "OK")

        let response = alert.runModal()
        if offersSystemSettings, response == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

// MARK: - Inline Open Source Licenses Reader

@MainActor
final class PassLicensesView: FlippedView {
    private let viewModel: PassStackViewModel
    private let headerBar = FlippedView()
    private let backButton: PassPillButton
    private let titleLabel = PassLabel.make(
        BundledDocument.openSourceLicenses.title,
        font: PassFonts.headerTitle,
        color: PassTheme.inkPrimary,
        alignment: .center
    )
    private let card = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: 16,
        showsSpecularHighlight: true
    )

    init(viewModel: PassStackViewModel) {
        self.viewModel = viewModel
        backButton = PassPillButton(
            title: "Settings",
            leadingSymbol: "chevron.left",
            style: .subtleGhost,
            identifier: "document.back",
            horizontalPadding: 8,
            verticalPadding: 4,
            font: PassFonts.pill
        )
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        configureLayout()
        backButton.onPress = { [weak self] in
            self?.viewModel.presentSettings()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureLayout() {
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerBar)
        addSubview(card)

        headerBar.addSubview(backButton)
        headerBar.addSubview(titleLabel)

        let text = BundledDocument.openSourceLicenses.text()
        let scrollView = NSTextView.scrollableTextView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.setAccessibilityIdentifier("document.content")
        scrollView.setAccessibilityLabel(BundledDocument.openSourceLicenses.title)
        scrollView.setAccessibilityValue(text)

        if let textView = scrollView.documentView as? NSTextView {
            textView.string = text
            textView.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
            textView.textColor = PassTheme.inkPrimary
            textView.textContainerInset = NSSize(width: 14, height: 14)
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = false
            textView.drawsBackground = false
        }
        card.addSubview(scrollView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),

            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: PassDeckMetrics.headerHeight),

            backButton.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: -4),
            backButton.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            titleLabel.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: headerBar.bottomAnchor, constant: PassDeckMetrics.headerBottomSpacing),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
            card.heightAnchor.constraint(equalToConstant: 380),

            scrollView.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: card.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
    }
}
