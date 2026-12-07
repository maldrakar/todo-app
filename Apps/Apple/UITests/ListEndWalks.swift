import XCTest

/// Where a list scrolled to its end stops: its last element, Today's Done strip, ends as far above the screen's bottom
/// as the content's bottom margin and the home indicator's inset make, and with the keyboard up, while a new list's
/// name or a card's title is being typed, it ends above the keyboard and no further from it, the field being typed in
/// sight (#202).
final class ListEndWalks: Walk {
    /// How far the list's last element stands above the screen's bottom at the list's end with no keyboard: the
    /// phone's `contentBottom`, 116, of `phoneStyle` in `Sources/Features/TaskList/TaskList+Metrics.swift`, and the
    /// home indicator's inset, 34 on an iPhone 17, which the content keeps clear of (`ListSurface`).
    private static let endGap: CGFloat = 116 + 34

    /// The bar of suggestions over the keyboard, which the keyboard's element leaves out and the safe area does not:
    /// 44 high on an iPhone 17 under iOS 26.3, the keyboard's element starting at y 583 and the safe area ending at 539
    /// (2026-12-08). The list's end may stand this much further above the keyboard's element than `endGap`.
    private static let suggestionBar: CGFloat = 44

    /// Today scrolled to its end with no keyboard: the Done strip ends `endGap` above the screen's bottom.
    func testEndWithoutTheKeyboard() {
        open("/view/" + Self.today)
        scrollToTheEnd()
        XCTAssertEqual(
            screenBottom - doneStrip().frame.maxY, Self.endGap, accuracy: 1,
            "the Done strip ends \(Self.endGap) above the screen's bottom; \(frames)"
        )
    }

    /// A new list's name being typed, then a fling to the end: the name field stays in sight above the keyboard, and
    /// the Done strip ends no further above the keyboard than it ends above the screen's bottom with none.
    func testEndWhileAListNameIsTyped() {
        open("/view/" + Self.today)
        addList(named: "Named")
        scrollToTheEnd()
        assertEndAboveTheKeyboard()
        let field = app.textFields.matching(NSPredicate(format: "value == %@", "Named")).firstMatch
        XCTAssertTrue(field.exists, "the new list's field is gone, the fields read \(fieldValues)")
        XCTAssertGreaterThanOrEqual(field.frame.minY, 0, "the new list's field went out of sight above; \(frames)")
        XCTAssertLessThanOrEqual(field.frame.maxY, keyboardTop, "the new list's field is under the keyboard; \(frames)")
    }

    /// A card's title being typed in the second-to-last row, then a fling to the end: the Done strip ends no further
    /// above the keyboard than it ends above the screen's bottom with none.
    func testEndWhileACardTitleIsTyped() {
        open("/view/" + Self.today)
        scroll(to: row("Filler 13"), "Filler 13")
        typeAtTheEnd(of: "Filler 13", " typed")
        scrollToTheEnd()
        assertEndAboveTheKeyboard()
    }

    // MARK: - Helpers

    /// The bottom of the app's window, the screen's.
    private var screenBottom: CGFloat { app.windows.firstMatch.frame.maxY }

    /// The top of the keyboard on the screen.
    private var keyboardTop: CGFloat { app.keyboards.firstMatch.frame.minY }

    /// The frames a failure names: the keyboard's, the list's scroll view's, the Done strip's and the fields'.
    private var frames: String {
        let fields = app.textFields.allElementsBoundByIndex.map { "\($0.value as? String ?? "") \($0.frame)" }
        return "keyboard \(app.keyboards.firstMatch.frame), scroll view \(app.scrollViews.firstMatch.frame), "
            + "Done strip \(row("Done today").frame), window \(app.windows.firstMatch.frame), fields \(fields)"
    }

    /// With the keyboard up and the list at its end, the Done strip is in sight above the keyboard and ends no further
    /// above it, its bar of suggestions counted, than `endGap`, which it ends above the screen's bottom with no
    /// keyboard. Before #202's fix it ended 495 above the keyboard's element, the field typed in out of sight above.
    private func assertEndAboveTheKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard went down in the fling", file: file, line: line)
        let strip = row("Done today")
        XCTAssertTrue(strip.exists, "the Done strip is not drawn; \(frames)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            strip.frame.minY, 0, "the Done strip went out of sight above; \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            keyboardTop - strip.frame.maxY, Self.endGap + Self.suggestionBar + 1,
            "the Done strip ends \(keyboardTop - strip.frame.maxY) above the keyboard, past the list's end; \(frames)",
            file: file, line: line
        )
    }
}
