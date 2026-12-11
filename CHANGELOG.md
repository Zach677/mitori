# Changelog

All notable changes to Mitori are documented in this file.

## 0.4.0 - 2026-12-11

- Replaced the main window, standalone Settings window, and account list menu with a pure AppKit Pass Stack popover in light Porcelain and dark Obsidian appearances, with a compact right-click status menu.
- Drag passes in the stack to reorder accounts (saved across launches), click any pass to focus it, and flip the active pass to inspect details, copy Apple ID or Device ID, change the background refresh app, sign in again, or remove the account.
- Moved Settings, Open Source Licenses, Add Account, Sign In Again, Choose Background Refresh App, and Remove Account inline inside the popover, keeping credential forms open while you switch apps for a 2FA code.
- Redesigned Background Refresh settings with 1h, 3h, 6h, 12h, and 24h intervals, a live next-check readiness summary, wake/unlock and refresh-on-open toggles, per-account auto-refresh chips, and a Hide Dock icon toggle.
- Sign In Again now accepts a new Apple ID password, starting with clean cookies while preserving the stored device identifier and updating the Keychain only after Apple accepts sign-in.
- Missing or unowned probe apps now surface a dedicated background-app issue instead of a generic balance error, and cards display the probe app name alongside refresh freshness.
- Replaced the macOS app icon with a new layered Icon Composer design supporting light and dark appearances.

## 0.3.2 - 2026-11-20

- Automatic refresh now runs while the screen is unlocked. Previously, macOS's missing lock-screen key kept background refreshes paused.
- Balances formatted with space or apostrophe thousands separators (such as `1 234,56 €` or `CHF 1'234.50`) now parse without losing leading digits, and non-ISO currency prefixes no longer override the storefront currency.
- Routine probe refreshes now cache the probe app's store ID instead of looking it up on every refresh, and keep session cookies returned by probe responses.
- Automatic refresh schedules a single timer for the next due account and wakes on system wake or screen unlock instead of polling every minute.
- The menu bar list starts at the top when scrolling, updates account rows in place without losing hover or focus, and shows an auto-hiding scrollbar.
- Account Details keeps keyboard focus while accounts refresh, keeps a cleared probe field empty until saved, shows 2FA guidance and the Apple Account recovery link during re-authentication, and indicates when an app search is running.
- Changing the email address in Add Account clears a previous account's 2FA prompt.

## 0.3.1 - 2026-11-16

- A probe app change that you make while a refresh fails is no longer lost.
- Sign-in works again for an account whose stored credentials are damaged.
- Sign-in and refresh work again. Apple started to reject most sign-in requests from Mitori in November 2026.
- An account that has no credit and no probe app shows a zero balance, not "Unavailable".
- Add Account shows the 2FA code field when Apple does not accept a sign-in. Apple no longer says that a code is necessary.
- A cookie that Apple sets for one host is no longer sent to its subdomains.

## 0.3.0 - 2026-11-15

- Show store credit from Apple's sign-in response so adding an account no longer requires a probe app first.
- Refresh accounts without a probe app by signing in silently, and keep probe apps as an optional background-refresh shortcut.
- Automatic refresh now needs a probe app and never sends your password. Accounts without a probe app refresh when you ask, and an expired session pauses automatic refresh until you refresh manually.
- Show probe app failures after a manual refresh signs in again, instead of hiding them.
- Paste, copy, select all, and undo work in text fields again, so a 2FA code or password can be pasted.
- Sign-in follows a redirect only to an Apple Store host over HTTPS, so your password is never sent elsewhere.
- Apple server errors and rate limits, also during sign-in, keep the normal retry backoff instead of pausing automatic refresh.
- VoiceOver names each switch and pop-up in Settings.
- Mitori no longer depends on third-party Swift packages; the Apple Store code it used now ships inside the app.
- Fix sign-in and manual refresh for accounts without a probe app, which failed with a redirect error.
- Clearing the probe app in account details now saves.
- New accounts use this Mac's hardware address as their device identifier, so it no longer changes with the Wi-Fi network.
- Wait 10 and 20 seconds before retrying a failed Apple sign-in and follow Apple's Retry-After, instead of resending the password within a second.
- Opening Add Account again no longer clears the email and password you typed.
- An error in account details stays visible until your next action.
- Mitori reads the account list again after a failed load, without a restart.
- A probe app lookup no longer fails when Apple leaves out app details that Mitori does not use.
- You can delete an account when its stored credentials cannot be read.
- Credentials now live in the Data Protection Keychain. Items that older builds saved in the login Keychain move there the first time Mitori reads them.
- Mitori is now signed with Developer ID and notarized by Apple, so macOS opens it without a Gatekeeper warning.
- New app icon and menu bar icon. On macOS 26 and later, the app icon follows the Dark, Tinted, and Clear appearances.

## 0.2.3 - 2026-09-02

- Retry temporary Apple authentication failures before asking users to sign in again.

## 0.2.2 - 2026-09-01

- Restore Apple ID sign-in after Apple began requiring signed authentication requests.
- Keep scheduled refreshes from opening Keychain authorization prompts while allowing manual refreshes to request access when needed.

## 0.2.1 - 2026-08-11

- Cancel in-flight sign-ins without saving partial account data.
- Support macOS 14 or later with compatible visual feedback on systems before macOS 26.
- Add a standard About panel with version and build information, and group privacy and legal links in Settings.
- Harden community packages with Universal binary and launch-readiness checks.

## 0.2.0 - 2026-08-08

- Add controls to open Mitori at login and hide personal account information.
- Keep zero-balance accounts visible when Apple returns an empty credit display.
- Restore reliable account row interactions with mouse, keyboard, hover, pressed, and loading states.
- Refine the menu panel and Settings layout for clearer visual hierarchy.
- Show complete Apple IDs and device IDs on hover, copy them with a click, and confirm the action with Liquid Glass feedback.

## 0.1.0 - 2026-07-29

- Monitor Apple ID store credit balances for multiple accounts from the menu bar.
- Sign in with two-factor authentication and recover expired sessions without recreating accounts.
- Refresh balances automatically with configurable intervals, lock-screen awareness, and failure backoff.
- Configure a probe app per account and localize balances using the storefront region.
- Store credentials in the macOS Keychain and keep account metadata on the local device.
- View the privacy policy and bundled third-party license terms from Settings.
- Install an ad hoc-signed Universal DMG on macOS 26 or later without an Apple Developer account.
