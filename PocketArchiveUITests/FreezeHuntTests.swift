import XCTest

/// Temporary, for .github/workflows/freeze-hunt.yml: does the step in which the app once stood still, over and over.
final class FreezeHuntTests: TourCase {
    private func say(_ s: String) { print("HUNT \(s)"); fflush(stdout) }

    func testInstallPartsAgainAndAgain() throws {
        guard let minutes = ProcessInfo.processInfo.environment["HUNT_MINUTES"].flatMap(Double.init) else { throw XCTSkip("the hunt only") }
        continueAfterFailure = true
        let end = Date().addingTimeInterval(minutes * 60), app = XCUIApplication()
        let install = app.buttons["install-local-parts"], needed = app.staticTexts["parts-needed"], discard = app.buttons["Discard this pack"]
        func forget() {
            guard needed.exists else { return }
            reach(app, discard).tap()
            let sure = app.buttons["Discard"].firstMatch
            guard sure.waitForExistence(timeout: 10) else { return }
            sure.tap(); _ = needed.waitForNonExistence(timeout: 20)
        }

        app.launch(); tab(app, "profile")
        if app.buttons["catalog-notice"].waitForExistence(timeout: 5) {   // the whole pack first, like the real test
            app.buttons["catalog-notice"].tap(); tap(app, "install-local-pack")
            XCTAssertTrue(app.staticTexts["import-message"].waitForExistence(timeout: 120))
        }
        var rounds = 0, froze = 0, slowest = 0.0
        while Date() < end, froze < 3 {
            app.launch(); tab(app, "profile"); tap(app, "open-settings"); tap(app, "open-data-status")
            _ = needed.waitForExistence(timeout: 1); forget()
            for _ in 0..<2 {
                guard install.waitForExistence(timeout: 20) else { say("no parts listed"); break }
                rounds += 1
                let start = Date(); install.tap()
                let came = needed.waitForExistence(timeout: 60), took = Date().timeIntervalSince(start)
                slowest = max(slowest, came ? took : 0)
                say("round \(rounds): \(came ? "in" : "STOOD STILL") after \(String(format: "%.1f", took)) s")
                if !came { froze += 1; app.terminate(); break }
                _ = wait(20) { discard.isEnabled }
                forget()
            }
        }
        say("done: \(rounds) installs, stood still \(froze) times, slowest \(String(format: "%.1f", slowest)) s")
    }
}
