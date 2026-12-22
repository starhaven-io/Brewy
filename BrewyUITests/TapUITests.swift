import XCTest

extension SidebarNavigationUITests {
    func testUntrustedMovedTapExplainsHiddenPackagesAndBlockedMigration() throws {
        app.terminate()
        app.launchEnvironment["BREWY_UI_UNTRUSTED_MOVED_TAP"] = "1"
        app.launch()
        app.activate()

        let notice = app.staticTexts["untrusted-taps-notice"]
        assertExists(notice, timeout: Self.launchTimeout, "Package lists should name the untrusted tap")
        app.links["Show Taps"].click()

        let tap = app.staticTexts["tap-row-acme/tools"]
        assertExists(tap, timeout: Self.elementTimeout, "Show Taps should open the tap list")
        tap.click()
        assertExists(
            app.staticTexts["tap-trust-command"],
            timeout: Self.elementTimeout,
            "Tap details should show the trust command"
        )

        let migrate = app.buttons["Migrate to acme/toolbox"]
        assertExists(migrate, timeout: Self.elementTimeout, "The moved tap should offer to migrate")
        XCTAssertFalse(migrate.isEnabled, "Migrating should be unavailable while a package is installed")
        XCTAssertTrue(app.staticTexts["tap-migration-blocked"].exists)
    }
}
