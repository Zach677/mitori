//
//  AppleSessionBridge.swift
//  Mitori
//
//  Created by @Zach677 on 2026/03/25.
//

import Foundation

protocol AppleSessionBridging: Sendable {
    func login(
        email: String,
        password: String,
        code: String,
        deviceIdentifier: String,
        probeBundleID: String,
        existing: StoredAccountMeta?
    ) async throws -> SessionRefreshResult

    func reauthenticate(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret?,
        passwordOverride: String?,
        code: String
    ) async throws -> SessionRefreshResult

    func refreshBalance(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret,
        allowsReauthentication: Bool
    ) async throws -> SessionRefreshResult
}

extension AppleSessionBridging {
    func reauthenticate(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret,
        code: String
    ) async throws -> SessionRefreshResult {
        try await reauthenticate(meta: meta, secret: secret, passwordOverride: nil, code: code)
    }
}

protocol AppleAuthenticating: Sendable {
    func authenticate(
        email: String,
        password: String,
        code: String,
        cookies: [Cookie],
        deviceIdentifier: String
    ) async throws -> AuthenticationResult
}

struct LiveAppleAuthenticator: AppleAuthenticating {
    var transport: any StoreTransport = URLSessionStoreTransport.shared
    var signAction: @Sendable (Data) async throws -> String = { try await AppleActionSigner.sign($0) }

    func authenticate(
        email: String,
        password: String,
        code: String,
        cookies: [Cookie],
        deviceIdentifier: String
    ) async throws -> AuthenticationResult {
        try await Authenticator.authenticateWithResponse(
            email: email,
            password: password,
            code: code,
            cookies: cookies,
            deviceIdentifier: deviceIdentifier,
            transport: transport,
            signAction: signAction
        )
    }
}

actor AppleSessionBridge: AppleSessionBridging {
    private let authenticator: any AppleAuthenticating
    private let balanceService: any BalanceRefreshing

    init(
        authenticator: any AppleAuthenticating = LiveAppleAuthenticator(),
        balanceService: any BalanceRefreshing = BalanceService()
    ) {
        self.authenticator = authenticator
        self.balanceService = balanceService
    }

    func login(
        email: String,
        password: String,
        code: String,
        deviceIdentifier: String,
        probeBundleID: String,
        existing: StoredAccountMeta?
    ) async throws -> SessionRefreshResult {
        try await StoreTrace.run("login") {
            try await authenticate(
                email: email,
                password: password,
                code: code,
                cookies: [],
                deviceIdentifier: deviceIdentifier,
                probeBundleID: probeBundleID,
                existing: existing
            )
        }
    }

    func reauthenticate(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret?,
        passwordOverride: String? = nil,
        code: String = ""
    ) async throws -> SessionRefreshResult {
        // Explicit reauth with a new password starts with clean cookies while keeping deviceIdentifier (D-22).
        let effectivePassword: String
        let effectiveCookies: [Cookie]
        if let passwordOverride, !passwordOverride.isEmpty {
            effectivePassword = passwordOverride
            effectiveCookies = []
        } else if let secret {
            effectivePassword = secret.password
            effectiveCookies = secret.cookies
        } else {
            throw MitoriError.missingSecret
        }
        return try await StoreTrace.run("reauth") {
            try await authenticate(
                email: meta.email,
                password: effectivePassword,
                code: code,
                cookies: effectiveCookies,
                deviceIdentifier: meta.deviceIdentifier,
                probeBundleID: meta.probeBundleID,
                existing: meta
            )
        }
    }

    /// With `allowsReauthentication == false` this only probes and never sends a password (I-6).
    func refreshBalance(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret,
        allowsReauthentication: Bool
    ) async throws -> SessionRefreshResult {
        try await StoreTrace.run(allowsReauthentication ? "refresh.manual" : "refresh.auto") {
            try await refreshBalanceUntraced(meta: meta, secret: secret, allowsReauthentication: allowsReauthentication)
        }
    }

    private func refreshBalanceUntraced(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret,
        allowsReauthentication: Bool
    ) async throws -> SessionRefreshResult {
        if meta.needsProbeBundleID {
            guard allowsReauthentication else { throw MitoriError.missingProbeBundleID }
            return try await reauthenticate(meta: meta, secret: secret)
        }

        do {
            return try await refreshBalanceOnly(meta: meta, secret: secret)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let mappedError = MitoriError.map(error)
            if allowsReauthentication, case .sessionExpired = mappedError {
                return try await reauthenticate(meta: meta, secret: secret)
            }
            throw mappedError
        }
    }

    private func authenticate(
        email: String,
        password: String,
        code: String,
        cookies: [Cookie],
        deviceIdentifier: String,
        probeBundleID: String,
        existing: StoredAccountMeta?
    ) async throws -> SessionRefreshResult {
        let authenticationResult: AuthenticationResult
        do {
            authenticationResult = try await authenticator.authenticate(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password,
                code: code.trimmingCharacters(in: .whitespacesAndNewlines),
                cookies: cookies,
                deviceIdentifier: deviceIdentifier
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MitoriError.map(error)
        }

        let preservesProbeMetadata = existing?.probeBundleID == probeBundleID
        let preservedAdamID = preservesProbeMetadata ? existing?.probeAdamID : nil
        let preservedAppName = preservesProbeMetadata ? existing?.probeAppName : nil
        var meta = StoredAccountMeta(
            account: authenticationResult.account,
            deviceIdentifier: deviceIdentifier,
            probeBundleID: probeBundleID,
            probeAdamID: preservedAdamID,
            probeAppName: preservedAppName,
            balanceSnapshot: existing?.balanceSnapshot,
            lastIssue: nil,
            lastRefreshAt: existing?.lastRefreshAt,
            nextEligibleRefreshAt: nil,
            consecutiveFailureCount: 0,
            isAutoRefreshEnabled: existing?.isAutoRefreshEnabled
        )
        if let snapshot = try? BalanceParser.parse(
            plistData: authenticationResult.responsePlist,
            source: .authentication
        ) {
            meta.balanceSnapshot = snapshot
            meta.lastRefreshAt = snapshot.fetchedAt
        }

        let secret = StoredAccountSecret(account: authenticationResult.account)
        guard !meta.needsProbeBundleID else {
            return SessionRefreshResult(meta: meta, secret: secret)
        }

        do {
            let balanceResult = try await balanceService.refreshBalance(for: meta, secret: secret)
            meta = updatedMeta(
                from: meta,
                account: balanceResult.account,
                snapshot: balanceResult.snapshot,
                probeAdamID: balanceResult.probeAdamID
            )
            return SessionRefreshResult(meta: meta, secret: StoredAccountSecret(account: balanceResult.account))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Keep the fresh session and auth snapshot, but never swallow the probe failure (I-9).
            let mappedError = MitoriError.map(error)
            if case .sessionExpired = mappedError {
                // A new session cannot fix this, so retrying would only repeat the login.
                meta.lastIssue = RefreshIssue(
                    kind: .balanceUnavailable,
                    message: "Signed in, but the probe app still reports an expired session.",
                    updatedAt: Date()
                )
            } else {
                meta.lastIssue = mappedError.refreshIssue()
            }
            return SessionRefreshResult(meta: meta, secret: secret)
        }
    }

    private func refreshBalanceOnly(
        meta: StoredAccountMeta,
        secret: StoredAccountSecret
    ) async throws -> SessionRefreshResult {
        let balanceResult = try await balanceService.refreshBalance(for: meta, secret: secret)
        let updatedMeta = updatedMeta(
            from: meta,
            account: balanceResult.account,
            snapshot: balanceResult.snapshot,
            probeAdamID: balanceResult.probeAdamID
        )
        return SessionRefreshResult(
            meta: updatedMeta,
            secret: StoredAccountSecret(account: balanceResult.account)
        )
    }

    private func updatedMeta(
        from meta: StoredAccountMeta,
        account: Account,
        snapshot: BalanceSnapshot,
        probeAdamID: Int64?
    ) -> StoredAccountMeta {
        var updated = meta
        updated.appleID = account.appleId
        updated.firstName = account.firstName
        updated.lastName = account.lastName
        updated.storefront = account.store
        updated.countryCode = Configuration.countryCode(for: account.store)
        updated.pod = account.pod
        if let probeAdamID {
            updated.probeAdamID = probeAdamID
        }
        updated.balanceSnapshot = snapshot
        updated.lastRefreshAt = snapshot.fetchedAt
        updated.lastIssue = nil
        updated.nextEligibleRefreshAt = nil
        updated.consecutiveFailureCount = 0
        return updated
    }
}

extension StoredAccountMeta {
    init(
        account: Account,
        deviceIdentifier: String,
        probeBundleID: String,
        probeAdamID: Int64? = nil,
        probeAppName: String? = nil,
        balanceSnapshot: BalanceSnapshot? = nil,
        lastIssue: RefreshIssue? = nil,
        lastRefreshAt: Date? = nil,
        nextEligibleRefreshAt: Date? = nil,
        consecutiveFailureCount: Int = 0,
        isAutoRefreshEnabled: Bool? = nil
    ) {
        email = account.email
        appleID = account.appleId
        firstName = account.firstName
        lastName = account.lastName
        storefront = account.store
        countryCode = Configuration.countryCode(for: account.store)
        pod = account.pod
        self.deviceIdentifier = deviceIdentifier
        self.probeBundleID = probeBundleID
        self.probeAdamID = probeAdamID
        self.probeAppName = probeAppName
        self.balanceSnapshot = balanceSnapshot
        self.lastIssue = lastIssue
        self.lastRefreshAt = lastRefreshAt
        self.nextEligibleRefreshAt = nextEligibleRefreshAt
        self.consecutiveFailureCount = consecutiveFailureCount
        self.isAutoRefreshEnabled = isAutoRefreshEnabled
    }
}

extension StoredAccountSecret {
    init(account: Account) {
        password = account.password
        cookies = account.cookie
        passwordToken = account.passwordToken
        directoryServicesIdentifier = account.directoryServicesIdentifier
    }

    func restoredAccount(meta: StoredAccountMeta) -> Account {
        Account(
            email: meta.email,
            password: password,
            appleId: meta.appleID,
            store: meta.storefront,
            firstName: meta.firstName,
            lastName: meta.lastName,
            passwordToken: passwordToken,
            directoryServicesIdentifier: directoryServicesIdentifier,
            cookie: cookies,
            pod: meta.pod
        )
    }
}
