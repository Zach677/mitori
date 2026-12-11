//
//  PassDeckView.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/11.
//

import AppKit
import QuartzCore

/// Pure AppKit Pass Stack with GPU-driven `CASpringAnimation` physics and an explicit
/// Option A zero-bounce pointer state machine:
/// - `< 5pt` movement: focus rear card on `mouseUp` with interruptible spring choreography
/// - `>= 5pt` movement: lift into live drag reorder with velocity-coupled micro-tilt,
///   sibling spread springs, haptic alignment ticks, and momentum-preserving drop settle.
@MainActor
final class PassDeckView: FlippedView {
    private struct DragSession {
        let cardID: String
        let startPointInDeck: NSPoint
        let startSlotY: CGFloat
        var workingVisibleIDs: [String]
        var hasCrossedThreshold: Bool
        var currentDragY: CGFloat
        var currentDragX: CGFloat
        var lastEventY: CGFloat
        var lastEventTimestamp: TimeInterval
        var smoothedVelocityY: CGFloat
    }

    private let viewModel: PassStackViewModel
    private var cardViews: [String: PassCardView] = [:]
    private var dragSession: DragSession?
    private var lastVisibleIDs: [String] = []
    private var heightConstraint: NSLayoutConstraint!
    private var pendingDropReleaseVelocity: (cardID: String, velocityY: CGFloat)?

    // Overflow rear scroll pills (shown only when > 5 accounts)
    private let overflowBar = FlippedView()
    private let scrollEarlierButton: PassPillButton
    private let scrollLaterButton: PassPillButton

    init(viewModel: PassStackViewModel) {
        self.viewModel = viewModel
        scrollEarlierButton = PassPillButton(
            title: "Earlier",
            leadingSymbol: "chevron.up",
            style: .neutral,
            horizontalPadding: 8,
            verticalPadding: 2,
            font: PassFonts.chip
        )
        scrollLaterButton = PassPillButton(
            title: "More",
            trailingSymbol: "chevron.down",
            style: .neutral,
            horizontalPadding: 8,
            verticalPadding: 2,
            font: PassFonts.chip
        )
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false

        heightConstraint = heightAnchor.constraint(equalToConstant: PassDeckMetrics.cardHeight)
        heightConstraint.isActive = true
        widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth).isActive = true

        configureOverflowBar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            cancelDragIfNeeded()
        }
    }

    func cancelDragIfNeeded() {
        guard dragSession != nil else { return }
        dragSession = nil
        pendingDropReleaseVelocity = nil
        reload(animated: false)
    }

    func reload(animated: Bool, forceSpringLayout: Bool = false) {
        if dragSession?.hasCrossedThreshold == true {
            return
        }

        let ordered = viewModel.visualOrderAccounts
        let rearAll = Array(ordered.dropLast())
        let activeAccount = ordered.last
        let hasOverflow = rearAll.count > PassDeckMetrics.maxVisibleRearCards

        let clampedOffset = max(0, min(viewModel.rearScrollOffset, max(0, rearAll.count - PassDeckMetrics.maxVisibleRearCards)))
        let visibleRear = Array(rearAll.dropFirst(clampedOffset).prefix(PassDeckMetrics.maxVisibleRearCards))
        let visibleAccounts = visibleRear + (activeAccount.map { [$0] } ?? [])
        let visibleIDs = visibleAccounts.map(\.id)

        let targetHeight = PassDeckMetrics.deckHeight(
            forVisibleCount: visibleAccounts.count,
            hasOverflow: hasOverflow
        )
        if abs(heightConstraint.constant - targetHeight) > 0.5 {
            heightConstraint.constant = targetHeight
        }

        // Prune removed cards
        let visibleSet = Set(visibleIDs)
        for (id, view) in cardViews where !visibleSet.contains(id) {
            view.removeFromSuperview()
            cardViews.removeValue(forKey: id)
        }

        // Ensure card views exist with fixed 362x220 bounds (GPU transform handles scaling smoothly)
        for account in visibleAccounts where cardViews[account.id] == nil {
            let card = makeCardView(for: account.id)
            card.frame = NSRect(x: 0, y: 0, width: PassDeckMetrics.cardWidth, height: PassDeckMetrics.cardHeight)
            addSubview(card)
            cardViews[account.id] = card
        }

        // Update overflow controls
        overflowBar.isHidden = !hasOverflow
        if hasOverflow {
            let hiddenAbove = clampedOffset
            let hiddenBelow = max(0, rearAll.count - clampedOffset - PassDeckMetrics.maxVisibleRearCards)
            scrollEarlierButton.isHidden = hiddenAbove == 0
            scrollEarlierButton.title = "\(hiddenAbove) earlier"
            scrollLaterButton.isHidden = hiddenBelow == 0
            scrollLaterButton.title = "\(hiddenBelow) more"
            overflowBar.layer?.zPosition = 50
        }

        let orderChanged = !lastVisibleIDs.isEmpty && lastVisibleIDs != visibleIDs
        lastVisibleIDs = visibleIDs

        applyCardConfigurations(
            visibleIDs: visibleIDs,
            accountsByID: Dictionary(visibleAccounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            heldID: nil,
            animatedFlip: animated
        )

        let dropRelease = pendingDropReleaseVelocity
        pendingDropReleaseVelocity = nil

        layoutCards(
            visibleIDs: visibleIDs,
            hasOverflow: hasOverflow,
            drag: nil,
            animateSiblings: animated && (orderChanged || forceSpringLayout || dropRelease != nil),
            animateHeldLift: false,
            dropRelease: dropRelease
        )
    }

    // MARK: - Pointer State Machine (Option A: Zero Bounce-Back + Spring Physics)

    private func handleHeaderMouseDown(cardID: String, event: NSEvent) {
        let ordered = viewModel.visualOrderAccounts
        let rearAll = Array(ordered.dropLast())
        let activeAccount = ordered.last
        let hasOverflow = rearAll.count > PassDeckMetrics.maxVisibleRearCards
        let clampedOffset = max(0, min(viewModel.rearScrollOffset, max(0, rearAll.count - PassDeckMetrics.maxVisibleRearCards)))
        let visibleRear = Array(rearAll.dropFirst(clampedOffset).prefix(PassDeckMetrics.maxVisibleRearCards))
        let visibleIDs = visibleRear.map(\.id) + (activeAccount.map { [$0.id] } ?? [])

        guard let index = visibleIDs.firstIndex(of: cardID) else { return }
        let slots = PassDeckMetrics.slots(forVisibleCount: visibleIDs.count, hasOverflow: hasOverflow)
        guard slots.indices.contains(index) else { return }

        let pointInDeck = convert(event.locationInWindow, from: nil)
        dragSession = DragSession(
            cardID: cardID,
            startPointInDeck: pointInDeck,
            startSlotY: slots[index].y,
            workingVisibleIDs: visibleIDs,
            hasCrossedThreshold: false,
            currentDragY: slots[index].y,
            currentDragX: 0,
            lastEventY: pointInDeck.y,
            lastEventTimestamp: event.timestamp,
            smoothedVelocityY: 0
        )
    }

    private func handleHeaderMouseDragged(event: NSEvent) {
        guard var session = dragSession else { return }
        guard session.workingVisibleIDs.count > 1 else { return }

        let pointInDeck = convert(event.locationInWindow, from: nil)
        let dx = pointInDeck.x - session.startPointInDeck.x
        let dy = pointInDeck.y - session.startPointInDeck.y

        var justEnteredDrag = false
        if !session.hasCrossedThreshold {
            guard hypot(dx, dy) >= PassDeckMetrics.dragThreshold else { return }
            session.hasCrossedThreshold = true
            justEnteredDrag = true
            viewModel.unflipIfNeeded()
        }

        // Exponentially smoothed vertical velocity (points/sec) for micro-tilt & drop momentum
        let dt = max(0.004, event.timestamp - session.lastEventTimestamp)
        let instantVelocity = (pointInDeck.y - session.lastEventY) / CGFloat(dt)
        session.smoothedVelocityY = session.smoothedVelocityY * 0.68 + instantVelocity * 0.32
        session.lastEventY = pointInDeck.y
        session.lastEventTimestamp = event.timestamp

        let ordered = viewModel.visualOrderAccounts
        let hasOverflow = max(0, ordered.count - 1) > PassDeckMetrics.maxVisibleRearCards
        let slots = PassDeckMetrics.slots(
            forVisibleCount: session.workingVisibleIDs.count,
            hasOverflow: hasOverflow
        )
        guard let minY = slots.first?.y, let maxY = slots.last?.y else { return }

        let rawY = session.startSlotY + dy
        session.currentDragY = PassDeckMetrics.clampWithRubberBand(
            rawY,
            min: minY - 12,
            max: maxY + 14
        )
        session.currentDragX = PassDeckMetrics.rubberBand(dx, dimension: 22, coefficient: 0.14)

        var didSwap = false
        if var currentIndex = session.workingVisibleIDs.firstIndex(of: session.cardID) {
            while currentIndex > 0 {
                let targetAbove = slots[currentIndex - 1].y + 18 - PassDeckMetrics.hysteresis
                if session.currentDragY < targetAbove {
                    session.workingVisibleIDs.swapAt(currentIndex, currentIndex - 1)
                    currentIndex -= 1
                    didSwap = true
                } else {
                    break
                }
            }
            while currentIndex < slots.count - 1 {
                let targetBelow = slots[currentIndex + 1].y - 18 + PassDeckMetrics.hysteresis
                if session.currentDragY > targetBelow {
                    session.workingVisibleIDs.swapAt(currentIndex, currentIndex + 1)
                    currentIndex += 1
                    didSwap = true
                } else {
                    break
                }
            }
        }

        if didSwap {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }

        dragSession = session

        let accountsByID = Dictionary(viewModel.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        applyCardConfigurations(
            visibleIDs: session.workingVisibleIDs,
            accountsByID: accountsByID,
            heldID: session.cardID,
            animatedFlip: false
        )
        layoutCards(
            visibleIDs: session.workingVisibleIDs,
            hasOverflow: hasOverflow,
            drag: session,
            animateSiblings: justEnteredDrag || didSwap,
            animateHeldLift: justEnteredDrag,
            dropRelease: nil
        )
    }

    private func handleHeaderMouseUp(event _: NSEvent) {
        guard let session = dragSession else { return }
        dragSession = nil

        if !session.hasCrossedThreshold {
            // Pure tap (< 5pt movement): focus rear card without reordering.
            if session.cardID != viewModel.resolvedActiveAccountID {
                viewModel.selectAccount(id: session.cardID)
            }
            return
        }

        // Drag commit: preserve release momentum so the held card settles into its slot with spring physics.
        pendingDropReleaseVelocity = (cardID: session.cardID, velocityY: session.smoothedVelocityY)
        let fullNewOrder = mergedAccountOrder(visibleIDs: session.workingVisibleIDs)
        viewModel.reorderAccounts(orderedIDs: fullNewOrder)
        if pendingDropReleaseVelocity != nil {
            reload(animated: true, forceSpringLayout: true)
        }
    }

    private func mergedAccountOrder(visibleIDs: [String]) -> [String] {
        let ordered = viewModel.visualOrderAccounts
        let rearAll = Array(ordered.dropLast())
        let clampedOffset = max(0, min(viewModel.rearScrollOffset, max(0, rearAll.count - PassDeckMetrics.maxVisibleRearCards)))
        let beforeWindow = Array(rearAll.prefix(clampedOffset)).map(\.id)
        let afterStart = min(rearAll.count, clampedOffset + PassDeckMetrics.maxVisibleRearCards)
        let afterWindow = Array(rearAll.dropFirst(afterStart)).map(\.id)

        let visibleRear = Array(visibleIDs.dropLast())
        let newActive = visibleIDs.last.map { [$0] } ?? []
        return beforeWindow + visibleRear + afterWindow + newActive
    }

    // MARK: - Card Configuration & GPU Spring Layout

    private func applyCardConfigurations(
        visibleIDs: [String],
        accountsByID: [String: StoredAccountMeta],
        heldID: String?,
        animatedFlip: Bool
    ) {
        let total = visibleIDs.count
        let canReorder = viewModel.accounts.count > 1

        for (index, id) in visibleIDs.enumerated() {
            guard let account = accountsByID[id], let card = cardViews[id] else { continue }
            let depthFromFront = max(0, total - 1 - index)
            let isFront = depthFromFront == 0
            let isHeld = heldID == id
            let isFlipped = isFront && heldID == nil && viewModel.flippedAccountID == id

            let config = PassCardView.Configuration(
                account: account,
                presentation: viewModel.presentation(for: account),
                regionCode: viewModel.regionCode(for: account),
                storefrontName: account.storeDisplayName,
                probeDisplayName: viewModel.probeDisplayName(for: account),
                freshnessText: viewModel.freshnessLine(for: account),
                issueChip: viewModel.issueChip(for: account),
                rowAccessibilityValue: viewModel.rowAccessibilityValue(for: account),
                depthFromFront: depthFromFront,
                isFront: isFront,
                isFlipped: isFlipped,
                isRefreshing: viewModel.isRefreshing(id),
                isHeld: isHeld,
                canReorder: canReorder,
                copiedAppleID: viewModel.copiedField == .appleID(id),
                copiedDeviceID: viewModel.copiedField == .deviceID(id),
                hidesPersonalInformation: viewModel.hidesPersonalInformation,
                recentlySettled: viewModel.recentlySettledAccountID == id,
                showsRearBody: heldID != nil
            )
            card.apply(config, animatedFlip: animatedFlip)
        }
    }

    private func layoutCards(
        visibleIDs: [String],
        hasOverflow: Bool,
        drag: DragSession?,
        animateSiblings: Bool,
        animateHeldLift: Bool,
        dropRelease: (cardID: String, velocityY: CGFloat)?
    ) {
        let slots = PassDeckMetrics.slots(forVisibleCount: visibleIDs.count, hasOverflow: hasOverflow)
        guard slots.count == visibleIDs.count else { return }

        let heldIndex = drag.flatMap { visibleIDs.firstIndex(of: $0.cardID) }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        // Apple Pay interleaved stacking: subviews strictly follow slot order (0..n-1)
        // so the dragged card always tucks naturally behind the card below it and never occludes insertion slots.
        for id in visibleIDs {
            if let card = cardViews[id] {
                addSubview(card, positioned: .above, relativeTo: nil)
            }
        }
        if !overflowBar.isHidden {
            addSubview(overflowBar, positioned: .above, relativeTo: nil)
        }

        let centerX = PassDeckMetrics.cardWidth / 2

        for (index, id) in visibleIDs.enumerated() {
            guard let card = cardViews[id], let cardLayer = card.layer else { continue }
            let slot = slots[index]
            let isHeld = drag?.cardID == id && drag?.hasCrossedThreshold == true

            var targetY = slot.y
            var targetXOffset: CGFloat = 0
            var targetScale = slot.scale
            let targetZ = slot.zPosition

            if let drag, drag.hasCrossedThreshold {
                if isHeld {
                    targetY = drag.currentDragY
                    targetXOffset = drag.currentDragX * 0.6
                    // Subtle composed lift proportional to the card's current slot scale
                    targetScale = min(1.015, slot.scale + 0.014)
                } else if let heldIndex {
                    if index < heldIndex {
                        // Cards above compress gently upward to emphasize the open slot below them
                        targetY -= 4
                    } else if index > heldIndex {
                        let dist = index - heldIndex
                        let isFrontCard = index == visibleIDs.count - 1
                        targetY += PassDeckMetrics.spreadOffset(distanceBelowHeld: dist, isFrontCard: isFrontCard)
                    }
                }
            }

            // Build top-center scaled transform so bounds stay fixed at 362x220 (zero Auto Layout thrash).
            var targetTransform = CATransform3DIdentity
            targetTransform = CATransform3DTranslate(targetTransform, centerX + targetXOffset, 0, 0)
            targetTransform = CATransform3DScale(targetTransform, targetScale, targetScale, 1)
            targetTransform = CATransform3DTranslate(targetTransform, -centerX, 0, 0)

            let targetFrame = NSRect(
                x: 0,
                y: round(targetY),
                width: PassDeckMetrics.cardWidth,
                height: PassDeckMetrics.cardHeight
            )

            let currentPresentationPos = cardLayer.presentation()?.position ?? cardLayer.position
            let currentPresentationTransform = cardLayer.presentation()?.transform ?? cardLayer.transform

            // Commit model state without implicit Core Animation fighting our spring.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cardLayer.zPosition = targetZ
            card.frame = targetFrame
            cardLayer.transform = targetTransform
            CATransaction.commit()

            let targetPos = cardLayer.position

            guard !reduceMotion, window != nil else {
                cardLayer.removeAnimation(forKey: "pass.pos")
                cardLayer.removeAnimation(forKey: "pass.transform")
                continue
            }

            if isHeld {
                // Pointer tracks Y 1:1 immediately; scale smoothly adapts on lift and on each slot swap.
                cardLayer.removeAnimation(forKey: "pass.pos")
                if animateHeldLift || animateSiblings {
                    addSpringAnimation(
                        to: cardLayer,
                        keyPath: "transform",
                        key: "pass.transform",
                        from: NSValue(caTransform3D: currentPresentationTransform),
                        to: NSValue(caTransform3D: targetTransform),
                        stiffness: 420,
                        damping: 30,
                        initialVelocity: 0
                    )
                } else {
                    cardLayer.removeAnimation(forKey: "pass.transform")
                }
            } else if animateSiblings {
                let isDroppedCard = dropRelease?.cardID == id
                let posDelta = abs(targetPos.y - currentPresentationPos.y)
                let initialVel: CGFloat
                if isDroppedCard, let releaseVel = dropRelease?.velocityY, posDelta > 1 {
                    // Convert points/sec to normalized spring velocity, clamped for composure
                    let signedDir: CGFloat = (targetPos.y >= currentPresentationPos.y) ? 1 : -1
                    initialVel = max(-10, min(10, (releaseVel * signedDir) / max(40, posDelta)))
                } else {
                    initialVel = 0
                }

                let stiffness: CGFloat = isDroppedCard ? 360 : 310
                let damping: CGFloat = isDroppedCard ? 28 : 26

                if hypot(targetPos.x - currentPresentationPos.x, targetPos.y - currentPresentationPos.y) > 0.5 {
                    addSpringAnimation(
                        to: cardLayer,
                        keyPath: "position",
                        key: "pass.pos",
                        from: NSValue(point: currentPresentationPos),
                        to: NSValue(point: targetPos),
                        stiffness: stiffness,
                        damping: damping,
                        initialVelocity: initialVel
                    )
                }
                if !CATransform3DEqualToTransform(currentPresentationTransform, targetTransform) {
                    addSpringAnimation(
                        to: cardLayer,
                        keyPath: "transform",
                        key: "pass.transform",
                        from: NSValue(caTransform3D: currentPresentationTransform),
                        to: NSValue(caTransform3D: targetTransform),
                        stiffness: stiffness,
                        damping: damping,
                        initialVelocity: 0
                    )
                }
            }
        }
    }

    private func addSpringAnimation(
        to layer: CALayer,
        keyPath: String,
        key: String,
        from: Any,
        to: Any,
        stiffness: CGFloat,
        damping: CGFloat,
        initialVelocity: CGFloat
    ) {
        let spring = CASpringAnimation(keyPath: keyPath)
        spring.mass = 1.0
        spring.stiffness = stiffness
        spring.damping = damping
        spring.initialVelocity = initialVelocity
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        spring.isRemovedOnCompletion = true
        layer.add(spring, forKey: key)
    }

    private func makeCardView(for accountID: String) -> PassCardView {
        let callbacks = PassCardView.Callbacks(
            onSelect: { [weak self] in
                guard let self else { return }
                if self.viewModel.resolvedActiveAccountID != accountID {
                    self.viewModel.selectAccount(id: accountID)
                }
            },
            onToggleFlip: { [weak self] in
                self?.viewModel.toggleFlip(for: accountID)
            },
            onRefresh: { [weak self] in
                self?.viewModel.refreshAccount(id: accountID)
            },
            onCopyAppleID: { [weak self] in
                guard let self,
                      let account = self.viewModel.accounts.first(where: { $0.id == accountID })
                else { return }
                self.viewModel.copyAppleID(for: account)
            },
            onCopyDeviceID: { [weak self] in
                guard let self,
                      let account = self.viewModel.accounts.first(where: { $0.id == accountID })
                else { return }
                self.viewModel.copyDeviceID(for: account)
            },
            onChooseProbe: { [weak self] in
                self?.viewModel.presentChooseProbe(for: accountID)
            },
            onReauthenticate: { [weak self] in
                self?.viewModel.presentSignInAgain(for: accountID, requiresCode: false)
            },
            onRequestRemove: { [weak self] in
                self?.viewModel.presentRemoveConfirmation(for: accountID)
            },
            onHeaderMouseDown: { [weak self] event in
                self?.handleHeaderMouseDown(cardID: accountID, event: event)
            },
            onHeaderMouseDragged: { [weak self] event in
                self?.handleHeaderMouseDragged(event: event)
            },
            onHeaderMouseUp: { [weak self] event in
                self?.handleHeaderMouseUp(event: event)
            }
        )
        return PassCardView(accountID: accountID, callbacks: callbacks)
    }

    private func configureOverflowBar() {
        overflowBar.translatesAutoresizingMaskIntoConstraints = false
        overflowBar.isHidden = true
        addSubview(overflowBar)

        scrollEarlierButton.onPress = { [weak self] in
            self?.viewModel.scrollRearFan(delta: -1)
        }
        scrollLaterButton.onPress = { [weak self] in
            self?.viewModel.scrollRearFan(delta: 1)
        }

        overflowBar.addSubview(scrollEarlierButton)
        overflowBar.addSubview(scrollLaterButton)

        NSLayoutConstraint.activate([
            overflowBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            overflowBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            overflowBar.topAnchor.constraint(equalTo: topAnchor, constant: -6),
            overflowBar.heightAnchor.constraint(equalToConstant: 24),

            scrollEarlierButton.leadingAnchor.constraint(equalTo: overflowBar.leadingAnchor, constant: 6),
            scrollEarlierButton.centerYAnchor.constraint(equalTo: overflowBar.centerYAnchor),

            scrollLaterButton.trailingAnchor.constraint(equalTo: overflowBar.trailingAnchor, constant: -6),
            scrollLaterButton.centerYAnchor.constraint(equalTo: overflowBar.centerYAnchor),
        ])
    }
}
