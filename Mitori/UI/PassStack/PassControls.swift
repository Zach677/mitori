//
//  PassControls.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/01.
//

import AppKit
import QuartzCore

// MARK: - Flipped Surface Containers

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
extension NSStackView {
    func addFullWidthSubview(_ subview: NSView) {
        subview.translatesAutoresizingMaskIntoConstraints = false
        addArrangedSubview(subview)
        NSLayoutConstraint.activate([
            subview.leadingAnchor.constraint(equalTo: leadingAnchor),
            subview.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}

final class PassSurfaceBox: FlippedView, NSAccessibilityGroup {
    var fillColor: NSColor {
        didSet { updateAppearanceColors() }
    }

    var borderColor: NSColor? {
        didSet { updateAppearanceColors() }
    }

    var cornerRadius: CGFloat {
        didSet {
            layer?.cornerRadius = cornerRadius
            updateSpecularFrame()
        }
    }

    var showsSpecularHighlight: Bool {
        didSet {
            specularLayer.isHidden = !showsSpecularHighlight
            updateAppearanceColors()
        }
    }

    private let specularLayer = CALayer()

    init(
        fillColor: NSColor = PassTheme.card0,
        borderColor: NSColor? = PassTheme.rimFront,
        cornerRadius: CGFloat = 16,
        showsSpecularHighlight: Bool = false
    ) {
        self.fillColor = fillColor
        self.borderColor = borderColor
        self.cornerRadius = cornerRadius
        self.showsSpecularHighlight = showsSpecularHighlight
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = borderColor == nil ? 0 : 1
        layer?.masksToBounds = true
        specularLayer.isHidden = !showsSpecularHighlight
        layer?.addSublayer(specularLayer)
        updateAppearanceColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        updateSpecularFrame()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearanceColors()
    }

    private func updateSpecularFrame() {
        let inset = max(10, cornerRadius * 0.65)
        specularLayer.frame = CGRect(
            x: inset,
            y: 1,
            width: max(0, bounds.width - inset * 2),
            height: 1
        )
    }

    func updateAppearanceColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fillColor.cgColor
            if let borderColor {
                layer?.borderWidth = 1
                layer?.borderColor = borderColor.cgColor
            } else {
                layer?.borderWidth = 0
                layer?.borderColor = nil
            }
            specularLayer.backgroundColor = PassTheme.specular.cgColor
        }
    }
}

final class PassHairlineDivider: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
        updateColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColor()
    }

    private func updateColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PassTheme.hairline.cgColor
        }
    }
}

// MARK: - Labels

@MainActor
enum PassLabel {
    static func make(
        _ text: String = "",
        font: NSFont,
        color: NSColor = PassTheme.inkPrimary,
        alignment: NSTextAlignment = .left,
        lineBreakMode: NSLineBreakMode = .byTruncatingTail,
        maxLines: Int = 1,
        preferredMaxWidth: CGFloat? = nil
    ) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = font
        label.textColor = color
        label.alignment = alignment
        label.lineBreakMode = lineBreakMode
        label.maximumNumberOfLines = maxLines
        label.usesSingleLineMode = maxLines == 1
        label.cell?.truncatesLastVisibleLine = true
        if let preferredMaxWidth {
            label.preferredMaxLayoutWidth = preferredMaxWidth
        } else if maxLines != 1 {
            label.preferredMaxLayoutWidth = PassDeckMetrics.cardWidth - 36
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }
}

// MARK: - Icon Button

final class PassIconButton: NSButton {
    var onPress: (@MainActor () -> Void)?
    var iconTint: NSColor = PassTheme.inkSecondary {
        didSet { updateVisuals() }
    }

    var hoverFillColor: NSColor = PassTheme.hover {
        didSet { updateVisuals() }
    }

    var isSpinning = false {
        didSet {
            guard isSpinning != oldValue else { return }
            updateSpinAnimation()
        }
    }

    private let iconImageView = NSImageView()
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private let dimension: CGFloat
    private let symbolPointSize: CGFloat
    private let symbolWeight: NSFont.Weight

    init(
        symbolName: String,
        accessibilityLabel: String,
        identifier: String? = nil,
        dimension: CGFloat = 30,
        symbolPointSize: CGFloat = 13.5,
        symbolWeight: NSFont.Weight = .medium,
        onPress: (@MainActor () -> Void)? = nil
    ) {
        self.dimension = dimension
        self.symbolPointSize = symbolPointSize
        self.symbolWeight = symbolWeight
        self.onPress = onPress
        super.init(frame: NSRect(x: 0, y: 0, width: dimension, height: dimension))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        title = ""
        focusRingType = .none
        target = self
        action = #selector(handleClick)

        setAccessibilityLabel(accessibilityLabel)
        toolTip = accessibilityLabel
        if let identifier {
            setAccessibilityIdentifier(identifier)
        }

        layer?.cornerRadius = dimension / 2
        layer?.masksToBounds = false

        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.imageScaling = .scaleNone
        iconImageView.wantsLayer = true
        iconImageView.setAccessibilityElement(false)
        setSymbol(symbolName)
        addSubview(iconImageView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: dimension),
            heightAnchor.constraint(equalToConstant: dimension),
            iconImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateVisuals()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSymbol(_ name: String) {
        let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: symbolWeight)
        iconImageView.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        updateVisuals()
    }

    override var isEnabled: Bool {
        didSet { updateVisuals() }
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

    override func layout() {
        super.layout()
        guard let imgLayer = iconImageView.layer else { return }
        let iconFrame = iconImageView.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if imgLayer.anchorPoint == CGPoint(x: 0.5, y: 0.5) {
            imgLayer.position = CGPoint(x: iconFrame.midX, y: iconFrame.midY)
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals()
    }

    private func updateVisuals() {
        alphaValue = isEnabled ? 1.0 : 0.42
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let showHover = isHovered && isEnabled
            layer?.backgroundColor = showHover ? hoverFillColor.cgColor : NSColor.clear.cgColor
            iconImageView.contentTintColor = showHover ? PassTheme.inkPrimary : iconTint
        }
    }

    private func updateSpinAnimation() {
        guard let imgLayer = iconImageView.layer else { return }
        imgLayer.removeAnimation(forKey: "pass.spin")
        layoutSubtreeIfNeeded()
        let iconFrame = iconImageView.frame
        guard isSpinning, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imgLayer.anchorPoint = .zero
            imgLayer.position = iconFrame.origin
            CATransaction.commit()
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imgLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        imgLayer.position = CGPoint(x: iconFrame.midX, y: iconFrame.midY)
        CATransaction.commit()

        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = -CGFloat.pi * 2
        rotation.duration = 0.85
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        imgLayer.add(rotation, forKey: "pass.spin")
    }

    @objc
    private func handleClick() {
        onPress?()
    }
}

// MARK: - Pill / Action Button

final class PassPillButton: NSButton {
    enum Style {
        case neutral
        case subtleGhost
        case jadeFilled
        case destructiveGhost
        case destructiveFilled
        case issue(PassIssueTone)
    }

    var onPress: (@MainActor () -> Void)?
    var style: Style {
        didSet { updateVisuals() }
    }

    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private var displayTitle: String
    private let leadingSymbolName: String?
    private let trailingSymbolName: String?
    private let horizontalPadding: CGFloat
    private let verticalPadding: CGFloat

    init(
        title: String,
        leadingSymbol: String? = nil,
        trailingSymbol: String? = nil,
        style: Style = .neutral,
        identifier: String? = nil,
        horizontalPadding: CGFloat = 11,
        verticalPadding: CGFloat = 5,
        font: NSFont = PassFonts.pill,
        onPress: (@MainActor () -> Void)? = nil
    ) {
        self.style = style
        displayTitle = title
        leadingSymbolName = leadingSymbol
        trailingSymbolName = trailingSymbol
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.onPress = onPress
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        focusRingType = .none
        self.font = font
        setAccessibilityLabel(title)
        target = self
        action = #selector(handleClick)
        if let identifier {
            setAccessibilityIdentifier(identifier)
        }
        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        updateVisuals()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var title: String {
        get { displayTitle }
        set {
            displayTitle = newValue
            setAccessibilityLabel(newValue)
            updateAttributedTitle()
            invalidateIntrinsicContentSize()
        }
    }

    override var isEnabled: Bool {
        didSet { updateVisuals() }
    }

    override var intrinsicContentSize: NSSize {
        let base = attributedTitle.size()
        return NSSize(
            width: ceil(base.width) + horizontalPadding * 2,
            height: max(26, ceil(base.height) + verticalPadding * 2)
        )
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

    private func resolvedTextColor() -> NSColor {
        switch style {
        case .neutral:
            return PassTheme.inkPrimary
        case .subtleGhost:
            return isHovered ? PassTheme.inkPrimary : PassTheme.inkSecondary
        case .jadeFilled, .destructiveFilled:
            return .white
        case .destructiveGhost:
            return PassTheme.crimson
        case let .issue(tone):
            return PassTheme.issueAccent(tone)
        }
    }

    private func updateVisuals() {
        alphaValue = isEnabled ? 1.0 : 0.45
        let isDark = effectiveAppearance.isDarkMode
        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch style {
            case .neutral:
                layer?.backgroundColor = (isHovered ? PassTheme.hover : PassTheme.pillFill).cgColor
                layer?.borderWidth = 1
                layer?.borderColor = PassTheme.hairline.cgColor
            case .subtleGhost:
                layer?.backgroundColor = (isHovered ? PassTheme.hover : NSColor.clear).cgColor
                layer?.borderWidth = 0
                layer?.borderColor = nil
            case .jadeFilled:
                layer?.backgroundColor = PassTheme.jade
                    .withAlphaComponent(isHovered ? 0.90 : 1.0)
                    .cgColor
                layer?.borderWidth = 0
                layer?.borderColor = nil
            case .destructiveGhost:
                layer?.backgroundColor = (isHovered
                    ? PassTheme.crimson.withAlphaComponent(isDark ? 0.16 : 0.10)
                    : NSColor.clear).cgColor
                layer?.borderWidth = 0
                layer?.borderColor = nil
            case .destructiveFilled:
                layer?.backgroundColor = PassTheme.crimson
                    .withAlphaComponent(isHovered ? 0.90 : 1.0)
                    .cgColor
                layer?.borderWidth = 0
                layer?.borderColor = nil
            case let .issue(tone):
                let fillAlpha: CGFloat = isHovered ? (isDark ? 0.24 : 0.18) : (isDark ? 0.16 : 0.11)
                layer?.backgroundColor = PassTheme.issueAccent(tone).withAlphaComponent(fillAlpha).cgColor
                layer?.borderWidth = 1
                layer?.borderColor = PassTheme.issueRim(tone, isDark: isDark).cgColor
            }
        }
        updateAttributedTitle()
    }

    private func updateAttributedTitle() {
        let color = resolvedTextColor()
        let currentFont = font ?? PassFonts.pill
        let result = NSMutableAttributedString()
        let symConfig = NSImage.SymbolConfiguration(pointSize: currentFont.pointSize - 1, weight: .semibold)

        if let leadingSymbolName,
           let image = NSImage(systemSymbolName: leadingSymbolName, accessibilityDescription: nil)?
           .withSymbolConfiguration(symConfig)
        {
            let tinted = tintImage(image, with: color)
            let attachment = NSTextAttachment()
            attachment.image = tinted
            let yOffset = round((currentFont.capHeight - tinted.size.height) / 2)
            attachment.bounds = CGRect(origin: CGPoint(x: 0, y: yOffset), size: tinted.size)
            result.append(NSAttributedString(attachment: attachment))
            if !displayTitle.isEmpty {
                result.append(NSAttributedString(string: " ", attributes: [.font: currentFont]))
            }
        }

        if !displayTitle.isEmpty {
            result.append(NSAttributedString(
                string: displayTitle,
                attributes: [
                    .font: currentFont,
                    .foregroundColor: color,
                ]
            ))
        }

        if let trailingSymbolName,
           let image = NSImage(systemSymbolName: trailingSymbolName, accessibilityDescription: nil)?
           .withSymbolConfiguration(symConfig)
        {
            if !displayTitle.isEmpty {
                result.append(NSAttributedString(string: " ", attributes: [.font: currentFont]))
            }
            let tinted = tintImage(image, with: color)
            let attachment = NSTextAttachment()
            attachment.image = tinted
            let yOffset = round((currentFont.capHeight - tinted.size.height) / 2)
            attachment.bounds = CGRect(origin: CGPoint(x: 0, y: yOffset), size: tinted.size)
            result.append(NSAttributedString(attachment: attachment))
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        attributedTitle = result
        invalidateIntrinsicContentSize()
    }

    private func tintImage(_ image: NSImage, with color: NSColor) -> NSImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let out = NSImage(size: size)
        out.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
        }
        out.unlockFocus()
        out.isTemplate = false
        return out
    }

    @objc
    private func handleClick() {
        onPress?()
    }
}

// MARK: - Custom Jade Toggle Switch (Accessible NSButton)

final class PassToggleSwitch: NSButton {
    var onToggle: (@MainActor (Bool) -> Void)?

    private let trackLayer = CALayer()
    private let knobLayer = CALayer()
    private let trackSize = NSSize(width: 28, height: 16)
    private let knobSize: CGFloat = 12

    var isOn: Bool {
        get { state == .on }
        set {
            let newState: NSControl.StateValue = newValue ? .on : .off
            if state != newState {
                state = newState
            }
            updateVisuals(animated: window != nil)
        }
    }

    init(
        accessibilityLabel: String,
        identifier: String,
        onToggle: (@MainActor (Bool) -> Void)? = nil
    ) {
        self.onToggle = onToggle
        super.init(frame: NSRect(origin: .zero, size: trackSize))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        title = ""
        focusRingType = .none
        setButtonType(.switch)
        target = self
        action = #selector(handleToggle)

        setAccessibilityLabel(accessibilityLabel)
        setAccessibilityIdentifier(identifier)

        trackLayer.cornerRadius = trackSize.height / 2
        trackLayer.borderWidth = 1
        layer?.addSublayer(trackLayer)

        knobLayer.cornerRadius = knobSize / 2
        knobLayer.backgroundColor = NSColor.white.cgColor
        knobLayer.shadowColor = NSColor.black.cgColor
        knobLayer.shadowOpacity = 0.22
        knobLayer.shadowRadius = 2.0
        knobLayer.shadowOffset = CGSize(width: 0, height: -0.5)
        layer?.addSublayer(knobLayer)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: trackSize.width),
            heightAnchor.constraint(equalToConstant: trackSize.height),
        ])
        updateVisuals(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isEnabled: Bool {
        didSet { updateVisuals(animated: false) }
    }

    override func draw(_: NSRect) {}

    override func layout() {
        super.layout()
        updateVisuals(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals(animated: false)
    }

    private func updateVisuals(animated: Bool) {
        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(!shouldAnimate)
        CATransaction.setAnimationDuration(0.20)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0))

        alphaValue = isEnabled ? 1.0 : 0.40
        trackLayer.frame = bounds
        let knobX: CGFloat = isOn ? (bounds.width - knobSize - 2) : 2
        let knobY: CGFloat = (bounds.height - knobSize) / 2
        knobLayer.frame = CGRect(x: knobX, y: knobY, width: knobSize, height: knobSize)

        let isDark = effectiveAppearance.isDarkMode
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isOn {
                let tint = isDark ? PassTheme.jade.withAlphaComponent(0.88) : PassTheme.jade
                trackLayer.backgroundColor = tint.cgColor
                trackLayer.borderColor = tint.cgColor
            } else {
                trackLayer.backgroundColor = PassTheme.pillFill.cgColor
                trackLayer.borderColor = PassTheme.hairline.cgColor
            }
        }
        CATransaction.commit()
    }

    @objc
    private func handleToggle() {
        updateVisuals(animated: true)
        onToggle?(isOn)
    }
}

// MARK: - 5-Segment Pill Bar (R1 Interval Selector)

final class PassSegmentedControl: NSControl, NSAccessibilityGroup {
    var onSelectionChanged: (@MainActor (Int) -> Void)?

    private var titles: [String]
    private var buttons: [NSButton] = []
    private let stack = NSStackView()
    private let selectionLayer = CALayer()
    private let itemIdentifierPrefix: String?

    var selectedIndex: Int = 0 {
        didSet {
            let clamped = min(max(0, selectedIndex), max(0, titles.count - 1))
            if selectedIndex != clamped {
                selectedIndex = clamped
            }
            updateVisuals(animated: window != nil)
        }
    }

    override var isEnabled: Bool {
        didSet {
            for button in buttons {
                button.isEnabled = isEnabled
            }
            updateVisuals(animated: false)
        }
    }

    init(
        titles: [String],
        identifier: String,
        accessibilityLabel: String,
        itemIdentifierPrefix: String? = nil,
        onSelectionChanged: (@MainActor (Int) -> Void)? = nil
    ) {
        self.titles = titles
        self.itemIdentifierPrefix = itemIdentifierPrefix
        self.onSelectionChanged = onSelectionChanged
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        focusRingType = .none

        setAccessibilityIdentifier(identifier)
        setAccessibilityLabel(accessibilityLabel)

        layer?.cornerRadius = 9
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1

        selectionLayer.cornerRadius = 6.5
        selectionLayer.cornerCurve = .continuous
        selectionLayer.shadowColor = NSColor.black.cgColor
        selectionLayer.shadowOpacity = 0.12
        selectionLayer.shadowRadius = 2.0
        selectionLayer.shadowOffset = CGSize(width: 0, height: -0.5)
        layer?.addSublayer(selectionLayer)

        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.alignment = .centerY
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2.5),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2.5),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2.5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2.5),
        ])

        for (index, title) in titles.enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(handleSegmentClick(_:)))
            button.tag = index
            button.isBordered = false
            button.focusRingType = .none
            button.font = PassFonts.pill
            button.translatesAutoresizingMaskIntoConstraints = false
            if let prefix = itemIdentifierPrefix {
                button.setAccessibilityIdentifier("\(prefix).\(title)")
            }
            buttons.append(button)
            stack.addArrangedSubview(button)
            button.heightAnchor.constraint(equalTo: stack.heightAnchor).isActive = true
        }
        updateVisuals(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .radioGroup
    }

    override func accessibilityChildren() -> [Any]? {
        NSAccessibility.unignoredChildren(from: buttons)
    }

    override func isAccessibilityEnabled() -> Bool {
        isEnabled
    }

    override func accessibilityValue() -> Any? {
        guard titles.indices.contains(selectedIndex) else { return "" }
        return titles[selectedIndex]
    }

    override func layout() {
        super.layout()
        updateSelectionFrame(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateVisuals(animated: false)
    }

    private func updateVisuals(animated: Bool) {
        alphaValue = isEnabled ? 1.0 : 0.45
        let isDark = effectiveAppearance.isDarkMode
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PassTheme.inputFill.cgColor
            layer?.borderColor = PassTheme.hairline.cgColor
            selectionLayer.backgroundColor = isDark
                ? NSColor.white.withAlphaComponent(0.13).cgColor
                : PassTheme.card0.cgColor
            selectionLayer.borderWidth = isDark ? 0.5 : 1
            selectionLayer.borderColor = isDark
                ? NSColor.white.withAlphaComponent(0.16).cgColor
                : PassTheme.rimFront.cgColor
        }
        for (index, button) in buttons.enumerated() {
            let isSelected = index == selectedIndex
            let color = isSelected ? PassTheme.inkPrimary : PassTheme.inkSecondary
            let font = isSelected ? NSFont.systemFont(ofSize: 11.5, weight: .semibold) : NSFont.systemFont(ofSize: 11.5, weight: .medium)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            button.attributedTitle = NSAttributedString(
                string: titles[index],
                attributes: [
                    .font: font,
                    .foregroundColor: color,
                    .paragraphStyle: paragraph,
                ]
            )
            button.setAccessibilityValue(isSelected ? 1 : 0)
        }
        updateSelectionFrame(animated: animated)
    }

    private func updateSelectionFrame(animated: Bool) {
        let count = titles.count
        guard count > 0, bounds.width > 6, bounds.height > 6 else { return }
        let inset: CGFloat = 2.5
        let innerWidth = bounds.width - inset * 2
        let segmentWidth = innerWidth / CGFloat(count)
        let targetFrame = CGRect(
            x: inset + CGFloat(selectedIndex) * segmentWidth,
            y: inset,
            width: segmentWidth,
            height: bounds.height - inset * 2
        )

        let shouldAnimate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldAnimate {
            let fromPos = selectionLayer.presentation()?.position ?? selectionLayer.position
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            selectionLayer.frame = targetFrame
            CATransaction.commit()

            let spring = CASpringAnimation(keyPath: "position")
            spring.mass = 1.0
            spring.stiffness = 420
            spring.damping = 32
            spring.fromValue = NSValue(point: fromPos)
            spring.toValue = NSValue(point: selectionLayer.position)
            spring.duration = spring.settlingDuration
            selectionLayer.add(spring, forKey: "pass.segmentSlide")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            selectionLayer.frame = targetFrame
            CATransaction.commit()
        }
    }

    @objc
    private func handleSegmentClick(_ sender: NSButton) {
        guard isEnabled else { return }
        let newIndex = sender.tag
        if newIndex != selectedIndex {
            selectedIndex = newIndex
        }
        onSelectionChanged?(newIndex)
    }
}

// MARK: - Styled Text & Secure Input Container

final class PassTextFieldBox: FlippedView, NSTextFieldDelegate {
    let textField: NSTextField
    var onTextChanged: (@MainActor (String) -> Void)?
    var onSubmit: (@MainActor () -> Void)?

    init(
        placeholder: String,
        isSecure: Bool = false,
        identifier: String,
        accessibilityLabel: String,
        font: NSFont = PassFonts.input
    ) {
        textField = isSecure ? NSSecureTextField() : NSTextField()
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1

        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = font
        textField.textColor = PassTheme.inkPrimary
        textField.placeholderString = placeholder
        textField.lineBreakMode = .byTruncatingTail
        textField.usesSingleLineMode = true
        textField.delegate = self
        textField.setAccessibilityIdentifier(identifier)
        textField.setAccessibilityLabel(accessibilityLabel)
        addSubview(textField)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            textField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = PassTheme.inputFill.cgColor
            layer?.borderColor = PassTheme.hairline.cgColor
        }
    }

    func controlTextDidChange(_: Notification) {
        onTextChanged?(textField.stringValue)
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSubmit?()
            return true
        }
        return false
    }
}

// MARK: - Click-to-Copy Button (Apple ID / Device ID)

final class PassCopyButton: NSButton {
    var onPress: (@MainActor () -> Void)?

    private let iconView = NSImageView()
    private let textLabel: NSTextField
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    private var isCopied = false
    private var normalText = ""
    private var fontStyle: NSFont
    private var normalColor: NSColor

    init(
        identifier: String,
        accessibilityLabel: String,
        font: NSFont = PassFonts.metadata,
        color: NSColor = PassTheme.inkSecondary,
        onPress: (@MainActor () -> Void)? = nil
    ) {
        fontStyle = font
        normalColor = color
        self.onPress = onPress
        textLabel = PassLabel.make("", font: font, color: color, alignment: .left)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        title = ""
        focusRingType = .none
        target = self
        action = #selector(handleClick)
        setAccessibilityIdentifier(identifier)
        setAccessibilityLabel(accessibilityLabel)
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleNone
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setAccessibilityElement(false)
        textLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textLabel.setAccessibilityElement(false)

        addSubview(iconView)
        addSubview(textLabel)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            textLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            textLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            textLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        configure(text: "", copied: false, canCopy: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, copied: Bool, canCopy: Bool) {
        normalText = text
        isCopied = copied
        isEnabled = canCopy
        textLabel.stringValue = copied ? "Copied" : text
        setAccessibilityValue(text)
        updateVisuals()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let iconWidth: CGFloat = iconView.isHidden ? 0 : (max(12, iconView.intrinsicContentSize.width) + 6)
        let textWidth = ceil(textLabel.intrinsicContentSize.width)
        return NSSize(width: 4 + iconWidth + textWidth + 6, height: 24)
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
        let symbolName = isCopied ? "checkmark" : "doc.on.doc"
        let config = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        iconView.isHidden = !isEnabled && !isCopied

        let activeColor: NSColor
        if isCopied {
            activeColor = PassTheme.jade
        } else if isHovered && isEnabled {
            activeColor = PassTheme.inkPrimary
        } else {
            activeColor = normalColor
        }
        iconView.contentTintColor = activeColor
        textLabel.textColor = activeColor
        textLabel.font = isCopied ? NSFont.systemFont(ofSize: fontStyle.pointSize, weight: .medium) : fontStyle

        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isHovered && isEnabled ? PassTheme.hover : NSColor.clear).cgColor
        }
    }

    @objc
    private func handleClick() {
        onPress?()
    }
}
