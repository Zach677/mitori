//
//  PassInlineFlowsView.swift
//  Mitori
//
//  Created by @Zach677 on 2026/12/11.
//

import AppKit

// MARK: - Inline Flow Lifecycle

@MainActor
protocol PassCancellableInlineFlow: AnyObject {
    func cancelInFlightWork()
    var isDismissBlocked: Bool { get }
}

extension PassCancellableInlineFlow {
    var isDismissBlocked: Bool { false }
}

// MARK: - Shared Flow Card Helper

@MainActor
private func makeFlowHeader(
    title: String,
    subtitle: String? = nil,
    cancelIdentifier: String,
    onCancel: @escaping @MainActor () -> Void
) -> (view: NSView, cancelButton: PassPillButton) {
    let container = FlippedView()
    container.translatesAutoresizingMaskIntoConstraints = false

    let backButton = PassPillButton(
        title: "Cancel",
        style: .subtleGhost,
        identifier: cancelIdentifier,
        horizontalPadding: 8,
        verticalPadding: 4,
        font: PassFonts.pill,
        onPress: onCancel
    )
    let titleLabel = PassLabel.make(title, font: PassFonts.headerTitle, color: PassTheme.inkPrimary, alignment: .center)

    container.addSubview(backButton)
    container.addSubview(titleLabel)

    NSLayoutConstraint.activate([
        container.heightAnchor.constraint(equalToConstant: PassDeckMetrics.headerHeight),
        backButton.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: -4),
        backButton.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        titleLabel.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        titleLabel.centerYAnchor.constraint(equalTo: container.centerYAnchor),
    ])

    if let subtitle {
        let subLabel = PassLabel.make(subtitle, font: PassFonts.caption, color: PassTheme.inkSecondary, alignment: .center)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addFullWidthSubview(container)
        stack.addFullWidthSubview(subLabel)
        return (stack, backButton)
    }
    return (container, backButton)
}

@MainActor
private func makeErrorBanner(identifier: String) -> (container: PassSurfaceBox, label: NSTextField) {
    let box = PassSurfaceBox(
        fillColor: PassTheme.crimson.withAlphaComponent(0.10),
        borderColor: PassTheme.crimson.withAlphaComponent(0.28),
        cornerRadius: 10,
        showsSpecularHighlight: false
    )
    box.translatesAutoresizingMaskIntoConstraints = false
    box.isHidden = true

    let label = PassLabel.make(
        "",
        font: PassFonts.caption,
        color: PassTheme.crimson,
        alignment: .left,
        lineBreakMode: .byWordWrapping,
        maxLines: 0
    )
    label.preferredMaxLayoutWidth = PassDeckMetrics.cardWidth - 52
    label.setAccessibilityIdentifier(identifier)
    box.addSubview(label)

    NSLayoutConstraint.activate([
        label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
        label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
        label.topAnchor.constraint(equalTo: box.topAnchor, constant: 8),
        label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -8),
    ])
    return (box, label)
}

// MARK: - Inline Add Account Flow

@MainActor
final class InlineAddAccountView: FlippedView, PassCancellableInlineFlow {
    private let viewModel: PassStackViewModel
    private let flow = AddAccountFlowModel(mode: .addAccount)
    private var submitTask: Task<Void, Never>?
    var onLayoutChanged: (@MainActor () -> Void)?

    private let stack = NSStackView()
    private let card = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: 16,
        showsSpecularHighlight: true
    )
    private let emailField = PassTextFieldBox(
        placeholder: "Apple ID (email)",
        identifier: "add-account.email",
        accessibilityLabel: "Apple ID"
    )
    private let passwordField = PassTextFieldBox(
        placeholder: "Password",
        isSecure: true,
        identifier: "add-account.password",
        accessibilityLabel: "Password"
    )
    private let codeContainer = NSStackView()
    private let codeField = PassTextFieldBox(
        placeholder: "6-digit verification code",
        identifier: "add-account.code",
        accessibilityLabel: "Verification code"
    )
    private let codeHintLabel = PassLabel.make(
        "",
        font: PassFonts.caption,
        color: PassTheme.inkSecondary,
        lineBreakMode: .byWordWrapping,
        maxLines: 0
    )
    private let errorBanner: PassSurfaceBox
    private let errorLabel: NSTextField
    private let recoveryButton: PassPillButton
    private let submitButton: PassPillButton

    init(viewModel: PassStackViewModel) {
        self.viewModel = viewModel
        let banner = makeErrorBanner(identifier: "add-account.error")
        errorBanner = banner.container
        errorLabel = banner.label

        recoveryButton = PassPillButton(
            title: "Open account.apple.com",
            trailingSymbol: "arrow.up.right",
            style: .neutral,
            identifier: "add-account.recovery",
            horizontalPadding: 10,
            verticalPadding: 5,
            font: PassFonts.caption
        )
        submitButton = PassPillButton(
            title: "Sign In",
            style: .jadeFilled,
            identifier: "add-account.submit",
            horizontalPadding: 16,
            verticalPadding: 6,
            font: PassFonts.button
        )

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        configureLayout()
        wireActions()
        refreshState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        if newSuperview == nil {
            cancelInFlightWork()
        }
    }

    func cancelInFlightWork() {
        submitTask?.cancel()
        submitTask = nil
    }

    func focusInitialField() {
        window?.makeFirstResponder(emailField.textField)
    }

    private func configureLayout() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let header = makeFlowHeader(
            title: "Add Account",
            cancelIdentifier: "add-account.cancel"
        ) { [weak self] in
            self?.cancelInFlightWork()
            self?.viewModel.dismissInlineSheet()
        }
        stack.addFullWidthSubview(header.view)

        card.translatesAutoresizingMaskIntoConstraints = false
        let formStack = NSStackView()
        formStack.orientation = .vertical
        formStack.alignment = .leading
        formStack.spacing = 10
        formStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(formStack)

        formStack.addFullWidthSubview(fieldGroup(label: "Apple ID", box: emailField))
        formStack.addFullWidthSubview(fieldGroup(label: "Password", box: passwordField))

        codeContainer.orientation = .vertical
        codeContainer.alignment = .leading
        codeContainer.spacing = 6
        codeContainer.translatesAutoresizingMaskIntoConstraints = false
        codeContainer.addFullWidthSubview(fieldGroup(label: "Verification Code", box: codeField))
        codeContainer.addFullWidthSubview(codeHintLabel)
        codeContainer.isHidden = true
        formStack.addFullWidthSubview(codeContainer)

        formStack.addFullWidthSubview(errorBanner)

        recoveryButton.isHidden = true
        formStack.addFullWidthSubview(recoveryButton)

        let actionsRow = FlippedView()
        actionsRow.translatesAutoresizingMaskIntoConstraints = false
        actionsRow.addSubview(submitButton)
        NSLayoutConstraint.activate([
            actionsRow.heightAnchor.constraint(equalToConstant: 34),
            submitButton.leadingAnchor.constraint(equalTo: actionsRow.leadingAnchor),
            submitButton.trailingAnchor.constraint(equalTo: actionsRow.trailingAnchor),
            submitButton.topAnchor.constraint(equalTo: actionsRow.topAnchor),
            submitButton.bottomAnchor.constraint(equalTo: actionsRow.bottomAnchor),
        ])
        formStack.addFullWidthSubview(actionsRow)

        let privacyNote = PassLabel.make(
            "Stored locally in your macOS Keychain. Mitori connects only to Apple.",
            font: PassFonts.caption,
            color: PassTheme.inkTertiary,
            alignment: .center,
            lineBreakMode: .byWordWrapping,
            maxLines: 2
        )
        formStack.addFullWidthSubview(privacyNote)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            formStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            formStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            formStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])

        stack.addFullWidthSubview(card)
    }

    private func fieldGroup(label: String, box: PassTextFieldBox) -> NSView {
        let group = NSStackView()
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 4
        group.translatesAutoresizingMaskIntoConstraints = false
        let title = PassLabel.make(label, font: PassFonts.detailLabel, color: PassTheme.inkSecondary)
        group.addFullWidthSubview(title)
        group.addFullWidthSubview(box)
        return group
    }

    private func wireActions() {
        emailField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.flow.email = text
            self.refreshState()
        }
        passwordField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.flow.password = text
            self.refreshState()
        }
        codeField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.flow.verificationCode = text
            self.refreshState()
        }
        emailField.onSubmit = { [weak self] in
            self?.window?.makeFirstResponder(self?.passwordField.textField)
        }
        passwordField.onSubmit = { [weak self] in
            self?.submit()
        }
        codeField.onSubmit = { [weak self] in
            self?.submit()
        }
        recoveryButton.onPress = { [weak self] in
            guard let url = self?.flow.recoveryLink?.url else { return }
            NSWorkspace.shared.open(url)
        }
        submitButton.onPress = { [weak self] in
            self?.submit()
        }
    }

    private func refreshState() {
        let showedCodeBefore = !codeContainer.isHidden
        codeContainer.isHidden = !flow.showsVerificationCode
        codeHintLabel.stringValue = flow.twoFactorMessage
        if codeField.textField.stringValue != flow.verificationCode {
            codeField.textField.stringValue = flow.verificationCode
        }

        if let error = flow.errorMessage, !error.isEmpty {
            errorBanner.isHidden = false
            errorLabel.stringValue = error
            errorLabel.setAccessibilityValue(error)
        } else {
            errorBanner.isHidden = true
            errorLabel.stringValue = ""
        }

        if let link = flow.recoveryLink {
            recoveryButton.isHidden = false
            recoveryButton.title = link.title
        } else {
            recoveryButton.isHidden = true
        }

        submitButton.title = flow.isSubmitting ? "Signing In…" : "Sign In"
        submitButton.isEnabled = flow.canSubmit
        emailField.textField.isEnabled = !flow.isSubmitting
        passwordField.textField.isEnabled = !flow.isSubmitting
        codeField.textField.isEnabled = !flow.isSubmitting

        if !showedCodeBefore, flow.showsVerificationCode {
            window?.makeFirstResponder(codeField.textField)
        }
        onLayoutChanged?()
    }

    private func submit() {
        guard flow.canSubmit else { return }
        flow.beginSubmission()
        refreshState()

        let email = flow.email
        let password = flow.password
        let code = flow.verificationCode
        let deviceID = flow.deviceIdentifier

        submitTask?.cancel()
        submitTask = Task { [weak self] in
            guard let self else { return }
            do {
                let addedID = try await self.viewModel.model.addAccount(
                    email: email,
                    password: password,
                    code: code,
                    deviceIdentifier: deviceID,
                    probeBundleID: ""
                )
                guard !Task.isCancelled else { return }
                self.submitTask = nil
                self.flow.resetAfterSuccess()
                self.viewModel.selectAccount(id: addedID)
                self.viewModel.dismissInlineSheet()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.submitTask = nil
                self.flow.handleFailure(error)
                self.flow.finishSubmission()
                self.refreshState()
            }
        }
    }
}

// MARK: - Inline Sign In Again / 2FA Flow

@MainActor
final class InlineSignInAgainView: FlippedView, PassCancellableInlineFlow {
    private let viewModel: PassStackViewModel
    private let accountID: String
    private let flow: AddAccountFlowModel
    private var submitTask: Task<Void, Never>?
    var onLayoutChanged: (@MainActor () -> Void)?

    private let stack = NSStackView()
    private let card = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: 16,
        showsSpecularHighlight: true
    )
    private let passwordField = PassTextFieldBox(
        placeholder: "Leave blank to reuse saved password",
        isSecure: true,
        identifier: "account-detail.password",
        accessibilityLabel: "Password"
    )
    private let codeContainer = NSStackView()
    private let codeField = PassTextFieldBox(
        placeholder: "6-digit verification code",
        identifier: "account-detail.code",
        accessibilityLabel: "Verification code"
    )
    private let codeHintLabel = PassLabel.make(
        "",
        font: PassFonts.caption,
        color: PassTheme.inkSecondary,
        lineBreakMode: .byWordWrapping,
        maxLines: 0
    )
    private let errorBanner: PassSurfaceBox
    private let errorLabel: NSTextField
    private let recoveryButton: PassPillButton
    private let submitButton: PassPillButton

    init(viewModel: PassStackViewModel, accountID: String, requiresCode: Bool) {
        self.viewModel = viewModel
        self.accountID = accountID
        flow = AddAccountFlowModel(mode: .reauthenticate)
        flow.requiresVerificationCode = requiresCode

        let banner = makeErrorBanner(identifier: "account-detail.error")
        errorBanner = banner.container
        errorLabel = banner.label

        recoveryButton = PassPillButton(
            title: "Open account.apple.com",
            trailingSymbol: "arrow.up.right",
            style: .neutral,
            identifier: "account-detail.recovery",
            horizontalPadding: 10,
            verticalPadding: 5,
            font: PassFonts.caption
        )
        submitButton = PassPillButton(
            title: "Sign In",
            style: .jadeFilled,
            identifier: "account-detail.reauthenticate-submit",
            horizontalPadding: 16,
            verticalPadding: 6,
            font: PassFonts.button
        )

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        configureLayout()
        wireActions()
        refreshState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        if newSuperview == nil {
            cancelInFlightWork()
        }
    }

    func cancelInFlightWork() {
        submitTask?.cancel()
        submitTask = nil
    }

    func focusInitialField() {
        if flow.showsVerificationCode {
            window?.makeFirstResponder(codeField.textField)
        } else {
            window?.makeFirstResponder(passwordField.textField)
        }
    }

    private func configureLayout() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let account = viewModel.accounts.first(where: { $0.id == accountID })
        let subtitle = account.map { viewModel.presentation(for: $0).appleID }
        let header = makeFlowHeader(
            title: "Sign In Again",
            subtitle: subtitle,
            cancelIdentifier: "account-detail.reauth-cancel"
        ) { [weak self] in
            self?.cancelInFlightWork()
            self?.viewModel.dismissInlineSheet()
        }
        stack.addFullWidthSubview(header.view)

        card.translatesAutoresizingMaskIntoConstraints = false
        let formStack = NSStackView()
        formStack.orientation = .vertical
        formStack.alignment = .leading
        formStack.spacing = 10
        formStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(formStack)

        let passTitle = PassLabel.make("Password (optional)", font: PassFonts.detailLabel, color: PassTheme.inkSecondary)
        let passGroup = NSStackView()
        passGroup.orientation = .vertical
        passGroup.alignment = .leading
        passGroup.spacing = 4
        passGroup.translatesAutoresizingMaskIntoConstraints = false
        passGroup.addFullWidthSubview(passTitle)
        passGroup.addFullWidthSubview(passwordField)
        formStack.addFullWidthSubview(passGroup)

        codeContainer.orientation = .vertical
        codeContainer.alignment = .leading
        codeContainer.spacing = 6
        codeContainer.translatesAutoresizingMaskIntoConstraints = false
        let codeTitle = PassLabel.make("Verification Code", font: PassFonts.detailLabel, color: PassTheme.inkSecondary)
        codeContainer.addFullWidthSubview(codeTitle)
        codeContainer.addFullWidthSubview(codeField)
        codeContainer.addFullWidthSubview(codeHintLabel)
        formStack.addFullWidthSubview(codeContainer)

        formStack.addFullWidthSubview(errorBanner)
        recoveryButton.isHidden = true
        formStack.addFullWidthSubview(recoveryButton)

        let actionsRow = FlippedView()
        actionsRow.translatesAutoresizingMaskIntoConstraints = false
        actionsRow.addSubview(submitButton)
        NSLayoutConstraint.activate([
            actionsRow.heightAnchor.constraint(equalToConstant: 34),
            submitButton.leadingAnchor.constraint(equalTo: actionsRow.leadingAnchor),
            submitButton.trailingAnchor.constraint(equalTo: actionsRow.trailingAnchor),
            submitButton.topAnchor.constraint(equalTo: actionsRow.topAnchor),
            submitButton.bottomAnchor.constraint(equalTo: actionsRow.bottomAnchor),
        ])
        formStack.addFullWidthSubview(actionsRow)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            formStack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            formStack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            formStack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
        ])

        stack.addFullWidthSubview(card)
    }

    private func wireActions() {
        passwordField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.flow.password = text
            self.refreshState()
        }
        codeField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.flow.verificationCode = text
            self.refreshState()
        }
        passwordField.onSubmit = { [weak self] in
            self?.submit()
        }
        codeField.onSubmit = { [weak self] in
            self?.submit()
        }
        recoveryButton.onPress = { [weak self] in
            guard let url = self?.flow.recoveryLink?.url else { return }
            NSWorkspace.shared.open(url)
        }
        submitButton.onPress = { [weak self] in
            self?.submit()
        }
    }

    private func refreshState() {
        let showedCodeBefore = !codeContainer.isHidden
        codeContainer.isHidden = !flow.showsVerificationCode
        codeHintLabel.stringValue = flow.twoFactorMessage
        if codeField.textField.stringValue != flow.verificationCode {
            codeField.textField.stringValue = flow.verificationCode
        }

        if let error = flow.errorMessage, !error.isEmpty {
            errorBanner.isHidden = false
            errorLabel.stringValue = error
            errorLabel.setAccessibilityValue(error)
        } else {
            errorBanner.isHidden = true
            errorLabel.stringValue = ""
        }

        if let link = flow.recoveryLink {
            recoveryButton.isHidden = false
            recoveryButton.title = link.title
        } else {
            recoveryButton.isHidden = true
        }

        submitButton.title = flow.isSubmitting ? "Signing In…" : "Sign In"
        submitButton.isEnabled = flow.canSubmit
        passwordField.textField.isEnabled = !flow.isSubmitting
        codeField.textField.isEnabled = !flow.isSubmitting

        if !showedCodeBefore, flow.showsVerificationCode {
            window?.makeFirstResponder(codeField.textField)
        }
        onLayoutChanged?()
    }

    private func submit() {
        guard flow.canSubmit else { return }
        flow.beginSubmission()
        refreshState()

        let passwordOverride = flow.password.isEmpty ? nil : flow.password
        let code = flow.verificationCode
        let id = accountID

        submitTask?.cancel()
        submitTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.viewModel.model.reauthenticateAccount(
                    id: id,
                    password: passwordOverride,
                    code: code
                )
                guard !Task.isCancelled else { return }
                self.submitTask = nil
                self.flow.resetAfterSuccess()
                self.viewModel.dismissInlineSheet()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.submitTask = nil
                self.flow.handleFailure(error)
                self.flow.finishSubmission()
                self.refreshState()
            }
        }
    }
}

// MARK: - Inline Choose Background Refresh App Flow

@MainActor
final class InlineChooseProbeAppView: FlippedView, PassCancellableInlineFlow {
    private let viewModel: PassStackViewModel
    private let accountID: String
    private let lookup: ProbeAppLookupModel
    private var searchTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    var onLayoutChanged: (@MainActor () -> Void)?

    private let initialBundleID: String
    private var selectedBundleID: String
    private var selectedAdamID: Int64?
    private var selectedAppName: String?
    private var isManualExpanded = false
    private var isSaving = false
    private var saveError: String?

    private let stack = NSStackView()
    private let card = PassSurfaceBox(
        fillColor: PassTheme.card0,
        borderColor: PassTheme.rimFront,
        cornerRadius: 16,
        showsSpecularHighlight: true
    )
    private let searchField = PassTextFieldBox(
        placeholder: "Search an app owned by this Apple ID",
        identifier: "account-detail.probe-search",
        accessibilityLabel: "Search App Store"
    )
    private let searchButton: PassPillButton
    private let resultsStack = NSStackView()
    private let statusLabel = PassLabel.make(
        "",
        font: PassFonts.caption,
        color: PassTheme.inkSecondary,
        lineBreakMode: .byWordWrapping,
        maxLines: 0
    )
    private let manualToggleButton: PassPillButton
    private let manualContainer = NSStackView()
    private let bundleIDField = PassTextFieldBox(
        placeholder: "com.example.app",
        identifier: "account-detail.probe-bundle-id",
        accessibilityLabel: "Bundle ID",
        font: PassFonts.detailMono
    )
    private let errorBanner: PassSurfaceBox
    private let errorLabel: NSTextField
    private let clearButton: PassPillButton
    private let saveButton: PassPillButton

    init(viewModel: PassStackViewModel, accountID: String) {
        self.viewModel = viewModel
        self.accountID = accountID
        lookup = ProbeAppLookupModel(searchService: viewModel.probeAppSearch)

        let existing = viewModel.accounts.first(where: { $0.id == accountID })
        let existingBundleID = existing?.probeBundleID.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        initialBundleID = existingBundleID
        selectedBundleID = existing?.probeBundleID ?? ""
        selectedAdamID = existing?.probeAdamID
        selectedAppName = existing?.probeAppName

        searchButton = PassPillButton(
            title: "Search",
            style: .neutral,
            horizontalPadding: 11,
            verticalPadding: 6,
            font: PassFonts.pill
        )
        manualToggleButton = PassPillButton(
            title: "Enter bundle ID manually",
            trailingSymbol: "chevron.down",
            style: .subtleGhost,
            identifier: "account-detail.probe-manual",
            horizontalPadding: 6,
            verticalPadding: 4,
            font: PassFonts.caption
        )
        let banner = makeErrorBanner(identifier: "account-detail.probe-error")
        errorBanner = banner.container
        errorLabel = banner.label

        clearButton = PassPillButton(
            title: "Clear",
            style: .destructiveGhost,
            identifier: "account-detail.clear-probe",
            horizontalPadding: 10,
            verticalPadding: 5,
            font: PassFonts.pill
        )
        saveButton = PassPillButton(
            title: "Save App",
            style: .jadeFilled,
            identifier: "account-detail.save-probe",
            horizontalPadding: 14,
            verticalPadding: 5,
            font: PassFonts.button
        )

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        bundleIDField.textField.stringValue = selectedBundleID
        configureLayout()
        wireActions()
        refreshState()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillMove(toSuperview newSuperview: NSView?) {
        super.viewWillMove(toSuperview: newSuperview)
        if newSuperview == nil {
            cancelInFlightWork()
        }
    }

    func cancelInFlightWork() {
        searchTask?.cancel()
        searchTask = nil
        saveTask?.cancel()
        saveTask = nil
    }

    func focusInitialField() {
        window?.makeFirstResponder(searchField.textField)
    }

    private func configureLayout() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let header = makeFlowHeader(
            title: "Background Refresh App",
            subtitle: "Pick any free or paid app this Apple ID already owns",
            cancelIdentifier: "account-detail.probe-cancel"
        ) { [weak self] in
            self?.cancelInFlightWork()
            self?.viewModel.dismissInlineSheet()
        }
        stack.addFullWidthSubview(header.view)

        card.translatesAutoresizingMaskIntoConstraints = false
        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)

        // Search bar row
        let searchRow = NSStackView(views: [searchField, searchButton])
        searchRow.orientation = .horizontal
        searchRow.alignment = .centerY
        searchRow.spacing = 8
        searchButton.setContentHuggingPriority(.required, for: .horizontal)
        content.addFullWidthSubview(searchRow)

        // Results list
        resultsStack.orientation = .vertical
        resultsStack.alignment = .leading
        resultsStack.spacing = 6
        resultsStack.isHidden = true
        content.addFullWidthSubview(resultsStack)

        statusLabel.isHidden = true
        content.addFullWidthSubview(statusLabel)

        // Manual entry disclosure
        let manualHeaderRow = FlippedView()
        manualHeaderRow.translatesAutoresizingMaskIntoConstraints = false
        manualHeaderRow.addSubview(manualToggleButton)
        NSLayoutConstraint.activate([
            manualHeaderRow.heightAnchor.constraint(equalToConstant: 26),
            manualToggleButton.leadingAnchor.constraint(equalTo: manualHeaderRow.leadingAnchor, constant: -4),
            manualToggleButton.centerYAnchor.constraint(equalTo: manualHeaderRow.centerYAnchor),
        ])
        content.addFullWidthSubview(manualHeaderRow)

        manualContainer.orientation = .vertical
        manualContainer.alignment = .leading
        manualContainer.spacing = 4
        let bundleLabel = PassLabel.make("Bundle ID", font: PassFonts.detailLabel, color: PassTheme.inkSecondary)
        manualContainer.addFullWidthSubview(bundleLabel)
        manualContainer.addFullWidthSubview(bundleIDField)
        manualContainer.isHidden = true
        content.addFullWidthSubview(manualContainer)

        content.addFullWidthSubview(errorBanner)

        // Action bar
        let actionBar = FlippedView()
        actionBar.translatesAutoresizingMaskIntoConstraints = false
        actionBar.addSubview(clearButton)
        actionBar.addSubview(saveButton)
        NSLayoutConstraint.activate([
            actionBar.heightAnchor.constraint(equalToConstant: 32),
            clearButton.leadingAnchor.constraint(equalTo: actionBar.leadingAnchor, constant: -4),
            clearButton.centerYAnchor.constraint(equalTo: actionBar.centerYAnchor),
            saveButton.trailingAnchor.constraint(equalTo: actionBar.trailingAnchor),
            saveButton.centerYAnchor.constraint(equalTo: actionBar.centerYAnchor),
        ])
        content.addFullWidthSubview(actionBar)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])

        stack.addFullWidthSubview(card)
    }

    private func wireActions() {
        searchField.onTextChanged = { [weak self] text in
            self?.lookup.query = text
        }
        searchField.onSubmit = { [weak self] in
            self?.performSearch()
        }
        searchButton.onPress = { [weak self] in
            self?.performSearch()
        }
        manualToggleButton.onPress = { [weak self] in
            guard let self else { return }
            self.isManualExpanded.toggle()
            self.refreshState()
            if self.isManualExpanded {
                self.window?.makeFirstResponder(self.bundleIDField.textField)
            }
        }
        bundleIDField.onTextChanged = { [weak self] text in
            guard let self else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != self.selectedBundleID {
                self.selectedBundleID = trimmed
                self.selectedAdamID = nil
                self.selectedAppName = nil
            }
            self.refreshState()
        }
        bundleIDField.onSubmit = { [weak self] in
            self?.saveProbe()
        }
        clearButton.onPress = { [weak self] in
            self?.clearProbe()
        }
        saveButton.onPress = { [weak self] in
            self?.saveProbe()
        }
    }

    private func performSearch() {
        let countryCode = viewModel.accounts.first(where: { $0.id == accountID })?.countryCode
        searchButton.isEnabled = false
        statusLabel.isHidden = false
        statusLabel.stringValue = "Searching App Store…"
        onLayoutChanged?()

        searchTask?.cancel()
        searchTask = Task { [weak self] in
            guard let self else { return }
            await self.lookup.search(countryCode: countryCode)
            guard !Task.isCancelled else { return }
            self.searchTask = nil
            self.searchButton.isEnabled = true
            self.rebuildResultRows()
            self.refreshState()
        }
    }

    private func rebuildResultRows() {
        for subview in resultsStack.arrangedSubviews {
            resultsStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        resultsStack.isHidden = lookup.results.isEmpty
        for candidate in lookup.results {
            let isSelected = candidate.bundleID == selectedBundleID
            let rowButton = ProbeCandidateRowButton(candidate: candidate, isSelected: isSelected) { [weak self] in
                guard let self else { return }
                self.selectedBundleID = candidate.bundleID
                self.selectedAdamID = candidate.id
                self.selectedAppName = candidate.name
                self.bundleIDField.textField.stringValue = candidate.bundleID
                self.rebuildResultRows()
                self.refreshState()
            }
            resultsStack.addFullWidthSubview(rowButton)
        }
    }

    private func refreshState() {
        manualContainer.isHidden = !isManualExpanded

        if lookup.isSearching {
            statusLabel.isHidden = false
            statusLabel.stringValue = "Searching App Store…"
        } else if let lookupError = lookup.errorMessage {
            statusLabel.isHidden = false
            statusLabel.stringValue = lookupError
        } else {
            statusLabel.isHidden = true
        }

        if let saveError {
            errorBanner.isHidden = false
            errorLabel.stringValue = saveError
            errorLabel.setAccessibilityValue(saveError)
        } else {
            errorBanner.isHidden = true
        }

        let trimmedBundleID = selectedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        saveButton.isEnabled = !isSaving && !trimmedBundleID.isEmpty
        saveButton.title = isSaving ? "Saving…" : "Save App"

        let existingProbe = viewModel.accounts.first(where: { $0.id == accountID })?.probeBundleID ?? ""
        clearButton.isHidden = existingProbe.isEmpty && trimmedBundleID.isEmpty
        clearButton.isEnabled = !isSaving

        onLayoutChanged?()
    }

    private func saveProbe() {
        let trimmed = selectedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSaving else { return }
        isSaving = true
        saveError = nil
        refreshState()

        let id = accountID
        let adamID = selectedAdamID
        let appName = selectedAppName

        saveTask?.cancel()
        saveTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.viewModel.model.saveProbeBundleID(
                    trimmed,
                    adamID: adamID,
                    appName: appName,
                    for: id
                )
                guard !Task.isCancelled else { return }
                self.saveTask = nil
                self.viewModel.dismissInlineSheet()
                if trimmed != self.initialBundleID {
                    self.viewModel.refreshAccount(id: id)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.saveTask = nil
                self.isSaving = false
                self.saveError = MitoriError.map(error).localizedDescription
                self.refreshState()
            }
        }
    }

    private func clearProbe() {
        guard !isSaving else { return }
        isSaving = true
        saveError = nil
        refreshState()

        let id = accountID
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.viewModel.model.saveProbeBundleID(
                    "",
                    adamID: nil,
                    appName: nil,
                    for: id
                )
                guard !Task.isCancelled else { return }
                self.saveTask = nil
                self.viewModel.dismissInlineSheet()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.saveTask = nil
                self.isSaving = false
                self.saveError = MitoriError.map(error).localizedDescription
                self.refreshState()
            }
        }
    }
}

private final class ProbeCandidateRowButton: NSButton {
    private let onSelect: @MainActor () -> Void
    private let isSelectedCandidate: Bool
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    init(candidate: ProbeAppCandidate, isSelected: Bool, onSelect: @escaping @MainActor () -> Void) {
        self.onSelect = onSelect
        isSelectedCandidate = isSelected
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        isBordered = false
        title = ""
        focusRingType = .none
        target = self
        action = #selector(handleClick)

        setAccessibilityIdentifier("account-detail.probe-result.\(candidate.bundleID)")
        setAccessibilityLabel("\(candidate.name), \(candidate.bundleID)")

        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1

        let nameLabel = PassLabel.make(candidate.name, font: PassFonts.settingTitle, color: PassTheme.inkPrimary)
        let bundleLabel = PassLabel.make(candidate.bundleID, font: PassFonts.detailMono, color: PassTheme.inkTertiary)
        let checkView = NSImageView()
        checkView.translatesAutoresizingMaskIntoConstraints = false
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        checkView.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        checkView.contentTintColor = PassTheme.jade
        checkView.isHidden = !isSelected
        nameLabel.setAccessibilityElement(false)
        bundleLabel.setAccessibilityElement(false)
        checkView.setAccessibilityElement(false)

        addSubview(nameLabel)
        addSubview(bundleLabel)
        addSubview(checkView)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 44),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: checkView.leadingAnchor, constant: -8),

            bundleLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            bundleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            bundleLabel.trailingAnchor.constraint(lessThanOrEqualTo: checkView.leadingAnchor, constant: -8),

            checkView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            checkView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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
        updateColors()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovered = false
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelectedCandidate {
                layer?.backgroundColor = PassTheme.jade.withAlphaComponent(0.12).cgColor
                layer?.borderColor = PassTheme.jade.withAlphaComponent(0.38).cgColor
            } else {
                layer?.backgroundColor = (isHovered ? PassTheme.hover : PassTheme.inputFill).cgColor
                layer?.borderColor = PassTheme.hairline.cgColor
            }
        }
    }

    @objc
    private func handleClick() {
        onSelect()
    }
}

// MARK: - Inline Remove Account Confirmation

@MainActor
final class InlineConfirmRemoveView: FlippedView, PassCancellableInlineFlow {
    private let viewModel: PassStackViewModel
    private let accountID: String
    var onLayoutChanged: (@MainActor () -> Void)?

    private var isDeleting = false
    private let errorBanner: PassSurfaceBox
    private let errorLabel: NSTextField
    private var headerCancelButton: PassPillButton?
    private let cancelButton: PassPillButton
    private let confirmButton: PassPillButton

    var isDismissBlocked: Bool { isDeleting }

    func cancelInFlightWork() {}

    init(viewModel: PassStackViewModel, accountID: String) {
        self.viewModel = viewModel
        self.accountID = accountID

        let banner = makeErrorBanner(identifier: "account-detail.remove-error")
        errorBanner = banner.container
        errorLabel = banner.label

        cancelButton = PassPillButton(
            title: "Cancel",
            style: .neutral,
            identifier: "account-detail.cancel-remove",
            horizontalPadding: 14,
            verticalPadding: 6,
            font: PassFonts.button
        )
        confirmButton = PassPillButton(
            title: "Remove Account",
            style: .destructiveFilled,
            identifier: "account-detail.confirm-remove",
            horizontalPadding: 14,
            verticalPadding: 6,
            font: PassFonts.button
        )

        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        configureLayout()
        wireActions()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureLayout() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let header = makeFlowHeader(
            title: "Remove Account",
            cancelIdentifier: "account-detail.remove-back"
        ) { [weak self] in
            guard let self, !self.isDeleting else { return }
            self.viewModel.dismissInlineSheet()
        }
        headerCancelButton = header.cancelButton
        stack.addFullWidthSubview(header.view)

        let card = PassSurfaceBox(
            fillColor: PassTheme.card0,
            borderColor: PassTheme.rimFront,
            cornerRadius: 16,
            showsSpecularHighlight: true
        )
        card.translatesAutoresizingMaskIntoConstraints = false

        let account = viewModel.accounts.first(where: { $0.id == accountID })
        let pres = account.map { viewModel.presentation(for: $0) }
        let displayName = pres?.name ?? "this account"

        let title = PassLabel.make(
            "Remove \(displayName)?",
            font: PassFonts.cardName,
            color: PassTheme.inkPrimary,
            lineBreakMode: .byWordWrapping,
            maxLines: 2
        )
        let body = PassLabel.make(
            "This removes the account and its saved credentials from Mitori on this Mac. Your Apple ID itself is not affected.",
            font: PassFonts.metadata,
            color: PassTheme.inkSecondary,
            lineBreakMode: .byWordWrapping,
            maxLines: 0
        )

        let buttonsRow = NSStackView(views: [cancelButton, confirmButton])
        buttonsRow.orientation = .horizontal
        buttonsRow.distribution = .fillEqually
        buttonsRow.spacing = 8

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addFullWidthSubview(title)
        content.addFullWidthSubview(body)
        content.addFullWidthSubview(errorBanner)
        content.addFullWidthSubview(buttonsRow)
        card.addSubview(content)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PassDeckMetrics.cardWidth),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),

            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
        ])

        stack.addFullWidthSubview(card)
    }

    private func wireActions() {
        cancelButton.onPress = { [weak self] in
            guard let self, !self.isDeleting else { return }
            self.viewModel.dismissInlineSheet()
        }
        confirmButton.onPress = { [weak self] in
            self?.performRemove()
        }
    }

    private func performRemove() {
        guard !isDeleting else { return }
        isDeleting = true
        confirmButton.isEnabled = false
        cancelButton.isEnabled = false
        headerCancelButton?.isEnabled = false
        confirmButton.title = "Removing…"

        let id = accountID
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.viewModel.performDelete(accountID: id)
                self.isDeleting = false
            } catch {
                self.isDeleting = false
                self.confirmButton.isEnabled = true
                self.cancelButton.isEnabled = true
                self.headerCancelButton?.isEnabled = true
                self.confirmButton.title = "Remove Account"
                self.errorBanner.isHidden = false
                let message = MitoriError.map(error).localizedDescription
                self.errorLabel.stringValue = message
                self.errorLabel.setAccessibilityValue(message)
                self.onLayoutChanged?()
            }
        }
    }
}
