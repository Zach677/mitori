//
//  DarkModeUITests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/11/25.
//

import XCTest

/// Captures the main screens in Dark Mode for the UI catalog.
final class DarkModeUITests: MitoriUITestCase {
    override var appearance: String? { "dark" }

    func testMainWindowAndSettingsInDarkMode() throws {
        _ = require(readyRow, timeout: 10)
        XCTAssertTrue(require("account-detail.balance").exists)
        captureScreen("dark-main-accounts", containing: "account-detail.balance")

        require("account-detail.info").click()
        XCTAssertTrue(require("account-detail.back").exists)
        captureScreen("dark-account-detail-back", containing: "account-detail.back")
        require("account-detail.back").click()

        require(codeRow).click()
        XCTAssertTrue(require("account-detail.issue").exists)
        captureScreen("dark-main-code-needed", containing: "account-detail.issue")

        openContextMenu()
        captureScreen("dark-status-menu", containing: "menu.settings")
        require("menu.settings").click()
        XCTAssertTrue(require("settings.auto-refresh").exists)
        captureScreen("dark-settings", containing: "settings.auto-refresh")
    }
}
