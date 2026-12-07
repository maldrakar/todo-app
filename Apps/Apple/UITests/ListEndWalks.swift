import XCTest

/// Where a list scrolled to its end stops: its last element, Today's Done strip, ends as far above the screen's bottom
/// as the content's bottom margin and the home indicator's inset make, and with the keyboard up, while a new list's
/// name or a card's title is being typed, it is in sight above the keyboard and ends no further above it than the
/// bottom margin and the keyboard's suggestion bar make, `keyboardGap`, the field being typed in sight (#202).
final class ListEndWalks: Walk {
    /// The phone's `contentBottom`, 116, of `phoneStyle` in `Sources/Features/TaskList/TaskList+Metrics.swift`: how far
    /// the list's content ends above what the safe area leaves it at the bottom.
    private static let contentBottom: CGFloat = 116

    /// The home indicator's inset, 34 on an iPhone 17, which the content keeps clear of with no keyboard
    /// (`ListSurface`) and which the keyboard covers.
    private static let homeIndicator: CGFloat = 34

    /// The bar of suggestions over the keyboard, which the keyboard's element leaves out and the safe area does not:
    /// 44 high on an iPhone 17 under iOS 26.3, the keyboard's element starting at y 583 and the safe area ending at 539
    /// (2026-12-08).
    private static let suggestionBar: CGFloat = 44

    /// How far the list's last element stands above the screen's bottom at the list's end with no keyboard.
    private static let endGap = contentBottom + homeIndicator

    /// How far the list's last element stands above the keyboard's element at the list's end with the keyboard up:
    /// the bottom margin above the suggestions, with no home indicator's inset, which the keyboard covers.
    private static let keyboardGap = contentBottom + suggestionBar

    /// Today scrolled to its end with no keyboard: the Done strip ends `endGap` above the screen's bottom.
    func testEndWithoutTheKeyboard() {
        open("/view/" + Self.today)
        scrollToTheEnd()
        XCTAssertEqual(
            screenBottom - doneStrip().frame.maxY, Self.endGap, accuracy: 1,
            "the Done strip ends \(Self.endGap) above the screen's bottom; \(frames)"
        )
    }

    /// A new list's name being typed, then a fling to the end: the Done strip is above the keyboard and ends no further
    /// above it than `keyboardGap`, and the name field is in sight above it.
    func testEndWhileAListNameIsTyped() {
        open("/view/" + Self.today)
        addList(named: "Named")
        scrollToTheEnd()
        assertEndAboveTheKeyboard()
        assertInSight(
            app.textFields.matching(NSPredicate(format: "value == %@", "Named")).firstMatch, "the new list's field"
        )
    }

    /// A card's title being typed in the second-to-last row, then a fling to the end: the Done strip is above the
    /// keyboard and ends no further above it than `keyboardGap`, and the card's title field is in sight above it.
    func testEndWhileACardTitleIsTyped() {
        open("/view/" + Self.today)
        scroll(to: row("Filler 13"), "Filler 13")
        typeAtTheEnd(of: "Filler 13", " typed")
        scrollToTheEnd()
        assertEndAboveTheKeyboard()
        assertInSight(titleField("Filler 13 typed"), "the card's title field")
    }

    // MARK: - Helpers

    /// The bottom of the app's window, the screen's.
    private var screenBottom: CGFloat { app.windows.firstMatch.frame.maxY }

    /// The top of the keyboard on the screen.
    private var keyboardTop: CGFloat { app.keyboards.firstMatch.frame.minY }

    /// The frames a failure names: the keyboard's, the first scroll view's, which with the keyboard up is the
    /// suggestion bar's 44 pt band and not the list, the Done strip's, the window's and the fields'.
    private var frames: String {
        let fields = app.textFields.allElementsBoundByIndex.map { "\($0.value as? String ?? "") \($0.frame)" }
        return "keyboard \(app.keyboards.firstMatch.frame), scroll view \(app.scrollViews.firstMatch.frame), "
            + "Done strip \(row("Done today").frame), window \(app.windows.firstMatch.frame), fields \(fields)"
    }

    /// With the keyboard up and the list at its end, the Done strip is in sight above the keyboard and ends no further
    /// above it than `keyboardGap`. Before #202's fix it ended 495 above the keyboard's element, the field typed in
    /// out of sight above.
    private func assertEndAboveTheKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard went down in the fling", file: file, line: line)
        let strip = row("Done today")
        XCTAssertTrue(strip.exists, "the Done strip is not drawn; \(frames)", file: file, line: line)
        let gap = keyboardTop - strip.frame.maxY
        XCTAssertGreaterThanOrEqual(
            strip.frame.minY, 0, "the Done strip went out of sight above; \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            strip.frame.maxY, keyboardTop, "the Done strip is under the keyboard; \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            gap, Self.keyboardGap + 1, "the Done strip ends \(gap) above the keyboard, past the list's end; \(frames)",
            file: file, line: line
        )
    }

    /// A field, called `name` in a failure, is on the screen above the keyboard.
    private func assertInSight(
        _ field: XCUIElement, _ name: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(field.exists, "\(name) is gone, the fields read \(fieldValues)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            field.frame.minY, 0, "\(name) went out of sight above; \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            field.frame.maxY, keyboardTop, "\(name) is under the keyboard; \(frames)", file: file, line: line
        )
    }
}
