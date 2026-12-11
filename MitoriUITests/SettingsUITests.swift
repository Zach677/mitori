//
//  SettingsUITests.swift
//  Mitori
//
//  Created by @Zach677 on 2026/10/13.
//

import XCTest

final class SettingsUITests: MitoriUITestCase {
    func testSettingsShowsEveryControl() throws {
        openSettingsFromHeader()

        // Open at login changes a real login item, so tests only check that it exists.
        for identifier in [
            "settings.back",
            "settings.open-at-login",
            "settings.hide-dock-icon",
            "settings.hide-personal-information",
            "settings.auto-refresh",
            "settings.refresh-status",
            "settings.interval",
            "settings.refresh-on-wake",
            "settings.refresh-on-open",
            "settings.account-auto.ready@example.com",
            "settings.privacy-policy",
            "settings.licenses",
        ] {
            XCTAssertTrue(require(identifier).exists, "\(identifier) missing")
        }
        XCTAssertEqual(require("settings.hide-personal-information").label, "Hide personal information")
        XCTAssertTrue(value(of: require("settings.refresh-status")).contains("Manual"))
        captureScreen("settings", containing: "settings.auto-refresh")
    }

    func testAutoRefreshEnablesIntervalAndUpdatesStatus() throws {
        openSettingsFromHeader()
        let interval = require("settings.interval")
        XCTAssertFalse(interval.isEnabled)

        require("settings.auto-refresh").click()

        XCTAssertTrue(waitUntil { interval.isEnabled })
        require("settings.interval.12h").click()
        let status = require("settings.refresh-status")
        XCTAssertTrue(waitUntil(status, valueContains: "ready"), value(of: status))
    }

    func testHidePersonalInformationMasksAccounts() throws {
        openSettingsFromHeader()
        require("settings.hide-personal-information").click()
        require("settings.back").click()

        let ready = require(readyRow, timeout: 10)
        XCTAssertFalse(ready.label.contains("Ready"), ready.label)
        XCTAssertFalse(app.staticTexts["ready@example.com"].exists)
        captureScreen("main-hidden-personal-information", containing: readyRow)
    }

    func testLicensesOpenInlineDocumentAndReturn() throws {
        openSettingsFromContextMenu()
        require("settings.licenses").click()

        let document = require("document.content")
        XCTAssertTrue(value(of: document).contains("MIT") || document.label.contains("License"))
        captureScreen("licenses", containing: "document.content")

        require("document.back").click()
        XCTAssertTrue(require("settings.auto-refresh").exists)
    }

    private func openSettingsFromHeader() {
        require("main.settings").click()
        XCTAssertTrue(require("settings.auto-refresh").exists)
    }

    private func openSettingsFromContextMenu() {
        openContextMenu()
        require("menu.settings").click()
        XCTAssertTrue(require("settings.auto-refresh").exists)
    }
}
