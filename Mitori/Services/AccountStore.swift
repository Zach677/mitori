//
//  AccountStore.swift
//  Mitori
//
//  Created by @Zach677 on 2026/03/25.
//

import Foundation

actor AccountStore {
    private let fileManager: FileManager
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let writeData: @Sendable (Data, URL) throws -> Void

    nonisolated var directoryURL: URL {
        fileURL.deletingLastPathComponent()
    }

    init(
        fileManager: FileManager = .default,
        baseDirectory: URL? = nil,
        writeData: @escaping @Sendable (Data, URL) throws -> Void = {
            try $0.write(to: $1, options: .atomic)
        }
    ) {
        self.fileManager = fileManager
        self.writeData = writeData
        let applicationSupportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!

        let rootDirectory = baseDirectory
            ?? applicationSupportDirectory.appendingPathComponent("Mitori", isDirectory: true)
        fileURL = rootDirectory.appendingPathComponent("accounts.json")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func loadAccounts() throws -> [StoredAccountMeta] {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([StoredAccountMeta].self, from: data)
    }

    @discardableResult
    func upsert(_ meta: StoredAccountMeta) throws -> [StoredAccountMeta] {
        var accounts = try loadAccounts()
        if let existingIndex = accounts.firstIndex(where: { $0.id == meta.id }) {
            accounts[existingIndex] = meta
        } else {
            accounts.append(meta)
        }
        try persist(accounts)
        return accounts
    }

    @discardableResult
    func reorderAccounts(orderedIDs: [String]) throws -> [StoredAccountMeta] {
        let existing = try loadAccounts()
        guard !existing.isEmpty else { return [] }
        let byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var reordered: [StoredAccountMeta] = []
        reordered.reserveCapacity(existing.count)
        for id in orderedIDs {
            let normalized = id.lowercased()
            if let account = byID[normalized], seen.insert(normalized).inserted {
                reordered.append(account)
            }
        }
        for account in existing where seen.insert(account.id).inserted {
            reordered.append(account)
        }
        try persist(reordered)
        return reordered
    }

    @discardableResult
    func deleteAccount(id: String) throws -> [StoredAccountMeta] {
        let accounts = try loadAccounts().filter { $0.id != id }
        try persist(accounts)
        return accounts
    }

    private func persist(_ accounts: [StoredAccountMeta]) throws {
        try ensureDirectoryExists()
        let data = try encoder.encode(accounts)
        try writeData(data, fileURL)
    }

    private func ensureDirectoryExists() throws {
        try fileManager.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }
}
