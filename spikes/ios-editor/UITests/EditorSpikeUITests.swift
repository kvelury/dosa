import XCTest

/// Drives the spike through the real keyboard. Lines prefixed `SPIKE:` are the
/// results; screenshots are attached to the result bundle.
final class EditorSpikeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true
    }

    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SPIKE_MODE"] = mode
        app.launch()
        return app
    }

    private func editor(in app: XCUIApplication) -> XCUIElement {
        let editor = app.textViews["editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 30))
        return editor
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func text(of element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    private func log(_ message: String) {
        for line in message.split(separator: "\n", omittingEmptySubsequences: false) {
            print("SPIKE: \(line)")
        }
    }

    private func waitForReport(in app: XCUIApplication, timeout: TimeInterval) -> String {
        let report = app.staticTexts["report"]
        let finished = NSPredicate(format: "label ENDSWITH 'done'")
        let expectation = XCTNSPredicateExpectation(predicate: finished, object: report)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed)
        return report.label
    }

    /// Focuses the editor and dismisses the keyboard's first-run tutorial if shown.
    private func focus(_ editor: XCUIElement, in app: XCUIApplication) {
        editor.tap()
        let tutorial = app.buttons["Continue"]
        if tutorial.waitForExistence(timeout: 2) { tutorial.tap() }
    }

    func testRendering() {
        let app = launch("sample")
        let editor = editor(in: app)
        sleep(1)
        attach("sample-top")
        editor.swipeUp()
        sleep(1)
        attach("sample-bottom")
    }

    func testRenderingDark() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        let app = launch("sample")
        _ = editor(in: app)
        sleep(1)
        attach("sample-dark")
    }

    func testChecks() {
        let app = launch("checks")
        let report = waitForReport(in: app, timeout: 60)
        log(report)
        XCTAssertFalse(report.contains("FAIL"), report)
    }

    func testListsAndUndo() {
        let app = launch("empty")
        let editor = editor(in: app)
        focus(editor, in: app)

        editor.typeText("- apples\npears\n\nafter")
        let typed = text(of: editor)
        log("lists value=\(typed.debugDescription)")
        XCTAssertTrue(typed.lowercased().contains("- apples\n- pears"), typed)
        attach("typed-list")

        app.buttons["Undo"].tap()
        let undone = text(of: editor)
        log("undo value=\(undone.debugDescription)")
        XCTAssertNotEqual(undone, typed)
        app.buttons["Redo"].tap()
        let redone = text(of: editor)
        log("redo value=\(redone.debugDescription)")
        XCTAssertEqual(redone, typed)
    }

    /// Reported rather than asserted: the Simulator's keyboard settings decide it.
    func testAutocorrect() {
        let app = launch("empty")
        let editor = editor(in: app)
        focus(editor, in: app)
        editor.typeText("I saw teh dog and **teh** cat \n")
        log("autocorrect value=\(text(of: editor).debugDescription)")
        editor.typeText("```\nteh code \n```\n")
        log("autocorrect_code value=\(text(of: editor).debugDescription)")
        attach("autocorrect")
    }

    func testTypingSpeed() {
        let app = launch("bench")
        log(waitForReport(in: app, timeout: 900))
        attach("bench")
    }
}
