//
//  PassTheme.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/10.
//

import AppKit
import QuartzCore

@MainActor
enum PassTheme {
    private static func named(_ name: String, fallback: NSColor) -> NSColor {
        NSColor(named: NSColor.Name(name)) ?? fallback
    }

    static let shellFill = named("PassShellFill", fallback: .windowBackgroundColor)
    static let card0 = named("PassCard0", fallback: .controlBackgroundColor)
    static let card1 = named("PassCard1", fallback: .controlBackgroundColor)
    static let card2 = named("PassCard2", fallback: .controlBackgroundColor)
    static let card3 = named("PassCard3", fallback: .controlBackgroundColor)
    static let card4 = named("PassCard4", fallback: .controlBackgroundColor)

    static let rimFront = named("PassRimFront", fallback: .separatorColor)
    static let rimRear = named("PassRimRear", fallback: .separatorColor)
    static let rimHeld = named("PassRimHeld", fallback: .separatorColor)
    static let specular = named("PassSpecular", fallback: .white.withAlphaComponent(0.25))

    static let inkPrimary = named("PassInkPrimary", fallback: .labelColor)
    static let inkSecondary = named("PassInkSecondary", fallback: .secondaryLabelColor)
    static let inkTertiary = named("PassInkTertiary", fallback: .tertiaryLabelColor)
    static let hairline = named("PassHairline", fallback: .separatorColor)
    static let hover = named("PassHover", fallback: .quaternaryLabelColor)
    static let pillFill = named("PassPillFill", fallback: .quaternaryLabelColor)
    static let inputFill = named("PassInputFill", fallback: .textBackgroundColor)

    static let jade = named("PassJade", fallback: .systemGreen)
    static let amber = named("PassAmber", fallback: .systemOrange)
    static let crimson = named("PassCrimson", fallback: .systemRed)

    static func cardSurface(depthFromFront: Int) -> NSColor {
        switch depthFromFront {
        case ...0: card0
        case 1: card1
        case 2: card2
        case 3: card3
        default: card4
        }
    }

    static func issueAccent(_ tone: PassIssueTone) -> NSColor {
        switch tone {
        case .amber: amber
        case .crimson: crimson
        }
    }

    static func issueSoftFill(_ tone: PassIssueTone, isDark: Bool) -> NSColor {
        issueAccent(tone).withAlphaComponent(isDark ? 0.13 : 0.085)
    }

    static func issueRim(_ tone: PassIssueTone, isDark: Bool) -> NSColor {
        issueAccent(tone).withAlphaComponent(isDark ? 0.28 : 0.22)
    }
}

extension NSAppearance {
    var isDarkMode: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}

@MainActor
enum PassFonts {
    static let brandTitle = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let headerTitle = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let cardName = NSFont.systemFont(ofSize: 14.5, weight: .semibold)
    static let rearBalance = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
    static let heroBalance = NSFont.monospacedDigitSystemFont(ofSize: 42, weight: .bold)
    static let regionBadge = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    static let storefront = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    static let statusLine = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let metadata = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let detailLabel = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    static let detailValue = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    static let detailMono = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let sectionHeader = NSFont.systemFont(ofSize: 11, weight: .semibold)
    static let settingTitle = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let settingSubtitle = NSFont.systemFont(ofSize: 11.5, weight: .regular)
    static let pill = NSFont.systemFont(ofSize: 12, weight: .medium)
    static let button = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let chip = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
    static let input = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let caption = NSFont.systemFont(ofSize: 11.5, weight: .regular)
}

enum PassIssueTone: Equatable, Sendable {
    case amber
    case crimson
}

struct PassSlotLayout: Equatable, Sendable {
    let y: CGFloat
    let scale: CGFloat
    let zPosition: CGFloat
    let depthFromFront: Int
}

enum PassDeckMetrics {
    static let popoverWidth: CGFloat = 392
    static let shellPadding: CGFloat = 15
    static let headerHeight: CGFloat = 34
    static let headerBottomSpacing: CGFloat = 12
    static let cardWidth: CGFloat = popoverWidth - shellPadding * 2
    static let cardHeight: CGFloat = 220
    static let headerStripHeight: CGFloat = 48
    static let cardCornerRadius: CGFloat = 20
    static let dragThreshold: CGFloat = 5
    static let maxVisibleRearCards = 4
    static let hysteresis: CGFloat = 6

    static func deckHeight(forVisibleCount count: Int, hasOverflow: Bool) -> CGFloat {
        switch count {
        case ...0: 224
        case 1: 220
        case 2: 268
        case 3: 316
        case 4: 368
        default: hasOverflow ? 414 : 408
        }
    }

    static func slots(forVisibleCount count: Int, hasOverflow: Bool) -> [PassSlotLayout] {
        switch count {
        case ...0:
            return []
        case 1:
            return [PassSlotLayout(y: 0, scale: 1.0, zPosition: 10, depthFromFront: 0)]
        case 2:
            return [
                PassSlotLayout(y: 0, scale: 0.968, zPosition: 1, depthFromFront: 1),
                PassSlotLayout(y: 48, scale: 1.0, zPosition: 10, depthFromFront: 0),
            ]
        case 3:
            return [
                PassSlotLayout(y: 0, scale: 0.936, zPosition: 1, depthFromFront: 2),
                PassSlotLayout(y: 48, scale: 0.968, zPosition: 2, depthFromFront: 1),
                PassSlotLayout(y: 96, scale: 1.0, zPosition: 10, depthFromFront: 0),
            ]
        case 4:
            return [
                PassSlotLayout(y: 0, scale: 0.904, zPosition: 1, depthFromFront: 3),
                PassSlotLayout(y: 46, scale: 0.936, zPosition: 2, depthFromFront: 2),
                PassSlotLayout(y: 94, scale: 0.968, zPosition: 3, depthFromFront: 1),
                PassSlotLayout(y: 146, scale: 1.0, zPosition: 10, depthFromFront: 0),
            ]
        default:
            let topOffset: CGFloat = hasOverflow ? 10 : 0
            return [
                PassSlotLayout(y: topOffset, scale: 0.876, zPosition: 1, depthFromFront: 4),
                PassSlotLayout(y: topOffset + 44, scale: 0.908, zPosition: 2, depthFromFront: 3),
                PassSlotLayout(y: topOffset + 90, scale: 0.940, zPosition: 3, depthFromFront: 2),
                PassSlotLayout(y: topOffset + 138, scale: 0.972, zPosition: 4, depthFromFront: 1),
                PassSlotLayout(y: topOffset + 188, scale: 1.0, zPosition: 10, depthFromFront: 0),
            ]
        }
    }

    static func spreadOffset(distanceBelowHeld dist: Int, isFrontCard: Bool) -> CGFloat {
        if isFrontCard {
            return dist == 1 ? 14 : 10
        }
        return switch dist {
        case ...0: 0
        case 1: 18
        case 2: 14
        default: 10
        }
    }

    static func rubberBand(_ delta: CGFloat, dimension: CGFloat = 75, coefficient: CGFloat = 0.5) -> CGFloat {
        guard delta != 0 else { return 0 }
        let sign: CGFloat = delta >= 0 ? 1 : -1
        let absDelta = abs(delta)
        return sign * ((absDelta * dimension * coefficient) / (dimension + coefficient * absDelta))
    }

    static func clampWithRubberBand(_ value: CGFloat, min minVal: CGFloat, max maxVal: CGFloat) -> CGFloat {
        if value < minVal {
            return minVal + rubberBand(value - minVal, dimension: 34, coefficient: 0.42)
        }
        if value > maxVal {
            return maxVal + rubberBand(value - maxVal, dimension: 32, coefficient: 0.44)
        }
        return value
    }
}

enum PassRouteAxis: Equatable, Sendable {
    /// Lateral navigation push/pop (`+1` pushes forward from right, `-1` pops back from left).
    case horizontal(direction: CGFloat)
    /// Modal inline sheet present/dismiss (`+1` rises from below, `-1` settles downward).
    case vertical(direction: CGFloat)
}

struct PassRouteTransitionSpec: Equatable, Sendable {
    let axis: PassRouteAxis
    let duration: TimeInterval
    let enterOffset: CGPoint
    let exitOffset: CGPoint
    let enterFadeDelay: TimeInterval
    let enterFadeDuration: TimeInterval
    let exitFadeDuration: TimeInterval
    let exitSlideDuration: TimeInterval
}

enum PassMotion {
    /// Strong ease-out matching Mitori's tactile controls: immediate response with zero overshoot.
    static func routeTimingFunction() -> CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
    }

    /// Evaluates `cubic-bezier(0.23, 1.0, 0.32, 1.0)` at normalized time `progress` in `[0, 1]`
    /// so VSync-driven popover resizing stays phase-locked to CoreAnimation route slides.
    static func evaluateRouteCurve(_ progress: Double) -> Double {
        if progress <= 0 { return 0 }
        if progress >= 1 { return 1 }
        let p1x = 0.23
        let p2x = 0.32
        var u = progress
        for _ in 0 ..< 6 {
            let inv = 1.0 - u
            let x = 3 * inv * inv * u * p1x + 3 * inv * u * u * p2x + u * u * u
            let dx = 3 * inv * inv * p1x + 6 * inv * u * (p2x - p1x) + 3 * u * u * (1.0 - p2x)
            if abs(dx) < 1e-6 { break }
            u = min(1.0, max(0.0, u - (x - progress) / dx))
        }
        let inv = 1.0 - u
        return 3 * inv * inv * u + 3 * inv * u * u + u * u * u
    }

    static let minRouteDuration: TimeInterval = 0.22
    static let maxRouteDuration: TimeInterval = 0.28
    static let contentResizeDuration: TimeInterval = 0.22

    static func routeDuration(heightDelta: CGFloat) -> TimeInterval {
        let extra = (abs(heightDelta) / 600.0) * (maxRouteDuration - minRouteDuration)
        return min(maxRouteDuration, max(minRouteDuration, minRouteDuration + extra))
    }

    static func routeAxis(from previous: PassDestination?, to next: PassDestination) -> PassRouteAxis {
        switch (previous, next) {
        case (.sheet, .sheet):
            return .horizontal(direction: 1)
        case (_, .sheet):
            return .vertical(direction: 1)
        case (.sheet, _):
            return .vertical(direction: -1)
        default:
            let prevDepth = navigationDepth(of: previous)
            let nextDepth = navigationDepth(of: next)
            return .horizontal(direction: nextDepth >= prevDepth ? 1 : -1)
        }
    }

    static func routeTransition(
        from previous: PassDestination?,
        to next: PassDestination,
        heightDelta: CGFloat
    ) -> PassRouteTransitionSpec {
        let axis = routeAxis(from: previous, to: next)
        let duration = routeDuration(heightDelta: heightDelta)
        let enterOffset: CGPoint
        let exitOffset: CGPoint
        switch axis {
        case let .horizontal(direction):
            enterOffset = CGPoint(x: direction * 14, y: 0)
            exitOffset = CGPoint(x: -direction * 10, y: 0)
        case let .vertical(direction):
            enterOffset = CGPoint(x: 0, y: direction * 10)
            exitOffset = CGPoint(x: 0, y: -direction * 6)
        }
        // Fast exit clears old text swiftly while a brief enter delay avoids both a blank flash
        // and muddy text overlap; exit slide outlives exit fade so the exiting view never snaps.
        let exitFadeDuration = duration * 0.32
        let exitSlideDuration = duration * 0.42
        let enterFadeDelay = duration * 0.14
        let enterFadeDuration = max(0.14, duration - enterFadeDelay)
        return PassRouteTransitionSpec(
            axis: axis,
            duration: duration,
            enterOffset: enterOffset,
            exitOffset: exitOffset,
            enterFadeDelay: enterFadeDelay,
            enterFadeDuration: enterFadeDuration,
            exitFadeDuration: exitFadeDuration,
            exitSlideDuration: exitSlideDuration
        )
    }

    private static func navigationDepth(of destination: PassDestination?) -> Int {
        switch destination {
        case .none, .deck: 0
        case .settings, .sheet: 1
        case .licenses: 2
        }
    }
}
