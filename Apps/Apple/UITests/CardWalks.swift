import CoreGraphics
import XCTest

/// The card a tap opens in place: its title, its notes, its subtasks and the ways a new task is added.
final class CardWalks: Walk {
    /// Letters typed at the end of a card's title, then two subtasks each ended by Return, are what the card shows and
    /// what the store keeps.
    func testCardTitleAndSubtasks() {
        open("/view/" + Self.today)
        typeAtTheEnd(of: "Delta today", " soon")
        app.buttons["Add subtask"].firstMatch.tap()
        settle(1)
        app.typeText("First sub\n")
        app.typeText("Second sub\n")
        XCTAssertEqual(titleField("Delta today").value as? String, "Delta today soon", "the title as typed")
        XCTAssertEqual(subtasks(["First sub", "Second sub"]), ["First sub", "Second sub"], "the subtasks as typed")
        relaunch()
        open("/view/" + Self.today)
        openCard("Delta today soon")
        XCTAssertEqual(titleField("Delta today").value as? String, "Delta today soon", "the title in the store")
        XCTAssertEqual(subtasks(["First sub", "Second sub"]), ["First sub", "Second sub"], "the subtasks in the store")
    }

    /// One Return writes one subtask and opens the next subtask's field with the keyboard still up; a tap on the
    /// screen's title closes the card, and the store keeps both subtasks in their order.
    func testSubtaskReturnOpensTheNext() {
        open("/view/" + Self.today)
        openCard("Charlie today")
        app.buttons["Add subtask"].firstMatch.tap()
        settle(1)
        app.typeText("Sub one\n")
        settle(1)
        XCTAssertTrue(emptySubtaskField.exists, "a subtask's Return opened no next field, the fields read \(fieldValues)")
        XCTAssertGreaterThan(app.keyboards.count, 0, "the keyboard went down after a subtask's Return")
        app.typeText("Sub two\n")
        settle(1)
        topmost("Today").tap()
        settle()
        XCTAssertEqual(app.textFields.count, 0, "a tap on the screen's title left the card open")
        relaunch()
        open("/view/" + Self.today)
        openCard("Charlie today")
        XCTAssertEqual(subtasks(["Sub one", "Sub two"]), ["Sub one", "Sub two"], "the subtasks in the store")
    }

    /// The floating "+" writes a task first in the list's top block, a block's "+ Add task" one after its last row, and
    /// the last block's "+ Add task" one at the list's end, read back from the store.
    func testEveryAdderWritesATask() {
        open("/view/" + Self.today)
        app.buttons["New task"].firstMatch.tap()
        settle(1)
        app.typeText("From plus\n")
        XCTAssertTrue(titleField("From plus").waitForExistence(timeout: 2), "+ opened no card for the title typed")
        let add = app.buttons["Add task"].firstMatch
        scroll(to: add, "Add task")
        add.tap()
        settle(1)
        app.typeText("From add row\n")
        XCTAssertTrue(titleField("From add row").waitForExistence(timeout: 2), "+ Add task opened no card")
        open("/view/" + Self.upcoming)
        scroll(to: app.buttons["Add list"].firstMatch, "Add list")
        app.buttons.matching(identifier: "Add task").allElementsBoundByIndex.last?.tap()
        settle(1)
        app.typeText("At the list end\n")
        XCTAssertTrue(titleField("At the list end").waitForExistence(timeout: 2), "the last + Add task opened no card")
        relaunch()
        open("/view/" + Self.today)
        XCTAssertEqual(order(["From plus", "Alpha today"]), ["From plus", "Alpha today"], "+ wrote no task first")
        scroll(to: row("Filler 14"), "Filler 14")
        XCTAssertEqual(
            order(["Filler 14", "From add row"]), ["Filler 14", "From add row"], "+ Add task wrote no task last"
        )
        open("/view/" + Self.upcoming)
        scroll(to: row("At the list end"), "the task the last + Add task wrote")
        XCTAssertEqual(
            order(["Day +6 task 9", "At the list end"]), ["Day +6 task 9", "At the list end"],
            "the last + Add task wrote no task after the list's last row"
        )
    }

    /// A task added at the list's end and given two lines of notes in its card: the row is there, and the notes read
    /// back from the store as typed.
    func testNotesOfATaskAddedAtTheEnd() {
        let lines = "Line one\nLine two"
        open("/view/" + Self.upcoming)
        scroll(to: app.buttons["Add list"].firstMatch, "Add list")
        app.buttons.matching(identifier: "Add task").allElementsBoundByIndex.last?.tap()
        settle(1.2)
        app.typeText("Added at the end")
        notesField.tap()
        settle(1)
        app.typeText(lines)
        XCTAssertEqual(notes(beginning: "Line one").value as? String, lines, "the notes as typed")
        // Leaving the notes for the title writes them: Return in the notes is a new line.
        titleField("Added at the end").tap()
        settle()
        relaunch()
        open("/view/" + Self.upcoming)
        scroll(to: row("Added at the end"), "the task added at the end in the store")
        openCard("Added at the end")
        XCTAssertEqual(notes(beginning: "Line one").value as? String, lines, "the notes in the store")
    }

    /// A done task opened from the Done strip shows its own title in the card.
    func testDoneTaskOpensFromTheStrip() {
        open("/view/" + Self.today)
        let strip = row("Done today")
        scroll(to: strip, "the Done strip")
        strip.tap()
        let done = row("Water the plants")
        XCTAssertTrue(done.waitForExistence(timeout: 2), "the strip does not hold Water the plants")
        done.tap()
        let title = titleField("Water")
        XCTAssertTrue(title.waitForExistence(timeout: 2), "the done task's card did not open")
        XCTAssertEqual(title.value as? String, "Water the plants", "the done card's title")
    }

    /// A new list's name field takes its text selected, so a name typed replaces "New list", in the store too.
    func testListNameReplacesNewList() {
        open("/view/" + Self.today)
        addList(named: "Named")
        app.typeText("\n")
        settle(1)
        XCTAssertTrue(row("Named").exists, "the new list is not named Named")
        XCTAssertFalse(row("New listNamed").exists, "the name was typed after New list")
        relaunch()
        open("/view/" + Self.today)
        scroll(to: row("Named"), "the list named in the store")
    }

    /// Ten titles typed at test speed into new tasks, each ended by Return at once: every last letter is kept, on the
    /// screen and in the store.
    func testFastTitlesKeepTheirLastLetter() {
        open("/view/" + Self.today)
        let titles = (0..<10).map { "Quick \($0)x" }
        for title in titles {
            app.buttons["New task"].firstMatch.tap()
            settle(0.8)
            app.typeText(title + "\n")
            settle(0.8)
            topmost("Today").tap()
            settle(0.5)
        }
        XCTAssertEqual(titles.filter { !row($0).exists }, [], "titles that lost a letter")
        relaunch()
        open("/view/" + Self.today)
        XCTAssertEqual(titles.filter { !row($0).exists }, [], "titles the store did not keep whole")
    }

    /// Twelve subtasks of one letter each, typed with their Return at once: every Return writes one, which the store
    /// keeps, and opens the next field empty.
    func testFastSubtasksKeepEveryReturn() {
        open("/view/" + Self.today)
        openCard("Charlie today")
        app.buttons["Add subtask"].firstMatch.tap()
        settle(1)
        let field = emptySubtaskField
        var left: [String] = []
        for _ in 0..<12 {
            app.typeText("q\n")
            settle(1)
            left.append(field.exists ? field.value as? String ?? "" : "no field")
        }
        // An empty field reads its placeholder as its value.
        XCTAssertEqual(left.filter { !$0.isEmpty && $0 != "Subtask" }, [], "what the next field held after a Return")
        XCTAssertEqual(app.buttons.matching(identifier: "Complete: q").count, 12, "subtasks written")
        relaunch()
        open("/view/" + Self.today)
        openCard("Charlie today")
        XCTAssertEqual(app.buttons.matching(identifier: "Complete: q").count, 12, "subtasks in the store")
    }

    /// On iOS 26+, the Lists screen's primary Add (`+`) toolbar button renders as a circular full-size touch target
    /// with a prominent accent fill while More (`…`) stays neutral glass.
    func testListsScreenAddButtonHasProminentAccentFill() throws {
        guard #available(iOS 26, *) else {
            throw XCTSkip("prominent Liquid Glass bar buttons start in iOS 26")
        }
        let add = app.buttons["Add"].firstMatch
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 2), "Lists screen shows no Add button")
        XCTAssertTrue(more.waitForExistence(timeout: 2), "Lists screen shows no More button")
        XCTAssertGreaterThanOrEqual(
            add.frame.height, 48,
            "Add button height \(add.frame.height) is below westron size L (More height is \(more.frame.height))"
        )
        XCTAssertGreaterThanOrEqual(
            more.frame.height, 48,
            "More button height \(more.frame.height) is below westron size L (Add height is \(add.frame.height))"
        )
        XCTAssertEqual(
            add.frame.height, more.frame.height, accuracy: 3,
            "Add (\(add.frame.size)) and More (\(more.frame.size)) heights do not match"
        )
        XCTAssertEqual(
            add.frame.width, add.frame.height, accuracy: 3,
            "Add button \(add.frame.size) is not circular"
        )
        XCTAssertEqual(
            more.frame.width, more.frame.height, accuracy: 3,
            "More button \(more.frame.size) is not circular"
        )
        let addRGB = try backgroundRGB(of: add, named: "Add")
        let moreRGB = try backgroundRGB(of: more, named: "More")
        XCTAssertGreaterThan(
            Int(addRGB.b) - Int(addRGB.r), 40,
            "Add button background is not blue-dominant, sampled rgb=\(addRGB)"
        )
        XCTAssertLessThan(
            abs(Int(moreRGB.b) - Int(moreRGB.r)), 25,
            "More button background is not neutral glass, sampled rgb=\(moreRGB)"
        )
    }

    /// On the Lists browsing screen with an overflowing 23-row tree in dark mode, More sits near the leading edge, Add
    /// sits near the trailing edge, the inert Search pill stretches across the available horizontal width between them
    /// without opening a keyboard on tap, scrolling to the bottom end keeps the bottom-most row above the floating
    /// controls, and on iOS 26+ no rectangular toolbar backing or top hairline appears behind the bottom bar either with
    /// rows beneath it or scrolled to the bottom end (#261). Edit mode's bar holds "+" and, right of it at the trailing
    /// edge, the accented Done, with no More or Search; Done brings the browsing bar back as it was, Search stretched
    /// between More and "+" with its label unclipped (#275).
    func testListsScreenBottomBarLayout() throws {
        let more = app.buttons["More"].firstMatch
        let search = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Search"))
            .firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 2), "Lists screen shows no More button")
        try enterEditMode(more: more)
        try assertEditingBarLayout(more: more, search: search, phase: "first entry into edit mode")
        // Edit mode's bar is "+" and Done, whose "+" menu holds New list and New area (#270).
        let editAdd = app.buttons["Add"].firstMatch
        XCTAssertTrue(editAdd.waitForExistence(timeout: 2), "Edit bar shows no Add menu")
        for index in 0..<10 {
            editAdd.tap()
            let newList = app.buttons["New list"].firstMatch
            XCTAssertTrue(newList.waitForExistence(timeout: 2), "Edit bar's + offers no New list")
            newList.tap()
            settle(0.5)
            app.typeText("Extra \(index)\n")
            settle(0.3)
        }
        app.buttons["Done"].firstMatch.tap()
        settle(0.6)

        app.launchEnvironment["TODO_APPEARANCE"] = "dark"
        defer {
            app.launchEnvironment.removeValue(forKey: "TODO_APPEARANCE")
        }
        relaunch()
        settle(0.6)

        let add = app.buttons["Add"].firstMatch
        let windowFrame = app.windows.firstMatch.frame
        let screenWidth = windowFrame.width
        let frames = assertBrowsingBarLayout(more: more, search: search, add: add, phase: "after relaunch")

        search.tap()
        settle(0.5)
        XCTAssertEqual(app.keyboards.count, 0, "tapping inert Search opened a keyboard")
        let openEditorFields = app.textFields.matching(
            NSPredicate(format: "NOT (label == %@ OR placeholderValue == %@)", "Search", "Search")
        ).count
        XCTAssertEqual(openEditorFields, 0, "tapping inert Search opened a text field")

        let inbox = listNamed("Inbox")
        let lastExtra = listNamed("Extra 9")
        XCTAssertTrue(inbox.exists, "Lists screen shows no Inbox row at top")
        XCTAssertLessThan(
            inbox.frame.maxY, windowFrame.height * 0.5,
            "Inbox is not in the upper half of the screen at top: \(inbox.frame)"
        )
        XCTAssertTrue(
            !lastExtra.exists || lastExtra.frame.maxY > add.frame.minY,
            "23-row tree does not overflow past the bottom bar: Extra 9=\(lastExtra.frame), Add=\(add.frame)"
        )

        if #available(iOS 26, *) {
            try assertNoBottomBarBacking(
                more: more, add: add, screenWidth: screenWidth, phase: "at top with rows beneath bottomBar"
            )
        }

        scrollToTheEnd()
        settle(0.6)

        XCTAssertTrue(
            !inbox.exists || inbox.frame.maxY <= 0,
            "scrolling to the end did not move Inbox off the top of the screen: \(inbox.frame)"
        )
        XCTAssertTrue(lastExtra.exists, "bottom-most row Extra 9 is not visible after scrolling to the end")
        XCTAssertLessThanOrEqual(
            lastExtra.frame.maxY, add.frame.minY,
            "bottom-most row Extra 9 (\(lastExtra.frame)) is obscured behind the bottom bar \(add.frame)"
        )

        if #available(iOS 26, *) {
            try assertNoBottomBarBacking(
                more: more, add: add, screenWidth: screenWidth, phase: "scrolled to bottom end"
            )
            try assertSearchLabelInsideCapsule(search: search, more: more, add: add, frames: frames)
        }

        // Three back-to-back raw-coordinate round trips without a relaunch: scrolled entry over the leading "Edit"
        // label, center-tapped re-entry, and a rapid post-Done re-entry while the return spring tail is still
        // settling (#275, #285).
        try enterEditMode(more: more, xRatio: 0.25)
        try assertEditingBarLayout(more: more, search: search, phase: "edit mode entered from the scrolled tree")
        tapWindowCoordinate(of: app.buttons["Done"].firstMatch)
        XCTAssertTrue(more.waitForExistence(timeout: 2), "More did not reappear after Done")
        settle(0.6)
        try enterEditMode(more: more, xRatio: 0.5)
        try assertEditingBarLayout(more: more, search: search, phase: "second round-trip into edit mode")
        tapWindowCoordinate(of: app.buttons["Done"].firstMatch)
        XCTAssertTrue(more.waitForExistence(timeout: 2), "More did not reappear after second Done")
        settle(0.25)
        try enterEditMode(more: more, xRatio: 0.25)
        try assertEditingBarLayout(more: more, search: search, phase: "rapid re-entry into edit mode")
        tapWindowCoordinate(of: app.buttons["Done"].firstMatch)
        settle(0.8)
        let backFrames = assertBrowsingBarLayout(more: more, search: search, add: add, phase: "back from edit mode")
        if #available(iOS 26, *) {
            scrollToTheEnd()
            settle(0.6)
            try assertSearchLabelInsideCapsule(search: search, more: more, add: add, frames: backFrames)
        }
    }

    /// Taps an element through raw window coordinate synthesis (finger-style HID touch) rather than AX targeting.
    private func tapWindowCoordinate(
        of element: XCUIElement,
        xRatio: CGFloat = 0.5,
        yRatio: CGFloat = 0.5
    ) {
        let frame = element.frame
        app.windows.firstMatch
            .coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.minX + frame.width * xRatio, dy: frame.minY + frame.height * yRatio))
            .tap()
    }

    /// More, then Edit via a single raw window-coordinate tap, asserting Done appears immediately without retry.
    private func enterEditMode(
        more: XCUIElement,
        xRatio: CGFloat = 0.3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        tapWindowCoordinate(of: more)
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 2), "More menu offers no Edit item", file: file, line: line)
        tapWindowCoordinate(of: edit, xRatio: xRatio)
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(
            done.waitForExistence(timeout: 2),
            "single raw-coordinate tap on Edit (xRatio=\(xRatio)) did not enter edit mode",
            file: file, line: line
        )
        settle(0.8)
    }

    /// Edit mode's bar: "+" in the trailing half of the bar, right before the accented Done at the trailing edge, both on
    /// one line, and neither More nor Search (#275).
    private func assertEditingBarLayout(
        more: XCUIElement,
        search: XCUIElement,
        phase: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let add = app.buttons["Add"].firstMatch
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 2), "Edit bar shows no Add menu (\(phase))", file: file, line: line)
        XCTAssertTrue(done.waitForExistence(timeout: 2), "Edit bar shows no Done (\(phase))", file: file, line: line)
        XCTAssertTrue(
            more.waitForNonExistence(timeout: 2), "Edit bar still shows More (\(phase))", file: file, line: line
        )
        XCTAssertTrue(
            search.waitForNonExistence(timeout: 2), "Edit bar still shows Search (\(phase))", file: file, line: line
        )
        let screenWidth = app.windows.firstMatch.frame.width
        let frames = "screenWidth=\(screenWidth), Add=\(add.frame), Done=\(done.frame)"
        XCTContext.runActivity(named: "Edit bar frames (\(phase)): \(frames)") { _ in }
        XCTAssertGreaterThan(
            add.frame.minX, screenWidth / 2,
            "Add is not in the trailing half of the edit bar (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            add.frame.maxX, done.frame.minX,
            "Add does not stand left of Done (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            done.frame.minX - add.frame.maxX, 36,
            "Add does not stand right before Done (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            screenWidth - done.frame.maxX, 36,
            "Done is not near the trailing edge (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            done.frame.maxX, screenWidth, "Done overflows the trailing edge (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertEqual(
            add.frame.midY, done.frame.midY, accuracy: 6,
            "Add is not aligned with Done (\(phase)): \(frames)", file: file, line: line
        )
        if #available(iOS 26, *) {
            XCTAssertGreaterThanOrEqual(
                done.frame.height, 48,
                "Done height \(done.frame.height) is below westron size L (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                add.frame.height, done.frame.height, accuracy: 3,
                "Add and Done heights do not match (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                add.frame.width, done.frame.width, accuracy: 3,
                "Add and Done widths do not match (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                add.frame.width, add.frame.height, accuracy: 3,
                "Edit Add \(add.frame.size) is not circular (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                done.frame.width, done.frame.height, accuracy: 3,
                "Done \(done.frame.size) is not circular (\(phase)): \(frames)", file: file, line: line
            )
            let doneRGB = try backgroundRGB(of: done, named: "Done")
            XCTAssertGreaterThan(
                Int(doneRGB.b) - Int(doneRGB.r), 40,
                "Done's background is not the accent (\(phase)), sampled rgb=\(doneRGB): \(frames)", file: file, line: line
            )
            let doneGlyph = try centerBrightPixelStats(of: done, named: "Done")
            XCTAssertGreaterThan(
                doneGlyph.brightCount, 0,
                "Done shows no bright onAccent checkmark glyph inside the blue circle (\(phase)), max rgb=\(doneGlyph.brightest): \(frames)",
                file: file, line: line
            )
            let addRGB = try backgroundRGB(of: add, named: "Add")
            XCTAssertLessThan(
                abs(Int(addRGB.b) - Int(addRGB.r)), 25,
                "Edit Add's background is not neutral glass (\(phase)), sampled rgb=\(addRGB): \(frames)",
                file: file, line: line
            )
        }
    }

    /// The browsing bar: More near the leading edge, "+" near the trailing one, and Search between them on their line,
    /// stretched across most of the bar. Returns the frames it read, for the messages of later checks.
    @discardableResult
    private func assertBrowsingBarLayout(
        more: XCUIElement,
        search: XCUIElement,
        add: XCUIElement,
        phase: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        XCTAssertTrue(more.waitForExistence(timeout: 2), "Lists screen shows no More button (\(phase))", file: file, line: line)
        XCTAssertTrue(search.waitForExistence(timeout: 2), "Lists screen shows no Search item (\(phase))", file: file, line: line)
        XCTAssertTrue(add.waitForExistence(timeout: 2), "Lists screen shows no Add button (\(phase))", file: file, line: line)
        XCTAssertFalse(app.buttons["Done"].exists, "browsing bar still shows Done (\(phase))", file: file, line: line)

        let screenWidth = app.windows.firstMatch.frame.width
        let frames = "screenWidth=\(screenWidth), More=\(more.frame), Search=\(search.frame), Add=\(add.frame)"
        XCTContext.runActivity(named: "Bottom bar frames (\(phase)): \(frames)") { _ in }
        XCTAssertLessThanOrEqual(
            more.frame.minX, 36, "More is not near the leading edge (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            screenWidth - add.frame.maxX, 36,
            "Add is not near the trailing edge (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            add.frame.maxX, screenWidth, "Add overflows the trailing edge (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertGreaterThanOrEqual(
            search.frame.minX, more.frame.maxX, "Search overlaps More (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertLessThanOrEqual(
            search.frame.maxX, add.frame.minX, "Search overlaps Add (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertEqual(
            search.frame.midY, more.frame.midY, accuracy: 6,
            "Search is not aligned with More (\(phase)): \(frames)", file: file, line: line
        )
        XCTAssertEqual(
            search.frame.midY, add.frame.midY, accuracy: 6,
            "Search is not aligned with Add (\(phase)): \(frames)", file: file, line: line
        )

        let availableGap = add.frame.minX - more.frame.maxX
        XCTAssertGreaterThanOrEqual(
            search.frame.width, availableGap - 48,
            "Search does not stretch across the space between More and Add (gap=\(availableGap), \(phase)): \(frames)",
            file: file, line: line
        )
        XCTAssertGreaterThanOrEqual(
            search.frame.width, screenWidth * 0.5,
            "Search does not span the majority of the bar width (\(phase)): \(frames)", file: file, line: line
        )
        if #available(iOS 26, *) {
            XCTAssertGreaterThanOrEqual(
                add.frame.height, 48,
                "Add height \(add.frame.height) is below westron size L (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                more.frame.height, add.frame.height, accuracy: 3,
                "More and Add heights do not match (\(phase)): \(frames)", file: file, line: line
            )
            XCTAssertEqual(
                search.frame.height, add.frame.height, accuracy: 3,
                "Search and Add heights do not match (\(phase)): \(frames)", file: file, line: line
            )
        }
        return frames
    }

    /// Renaming a lower-half list row (`Spare`) via its context menu when the iOS software keyboard slides up scrolls
    /// the list upward smoothly with animation (never a 1-frame jump) so the field stands uncovered above the keyboard,
    /// renaming an upper row (`Today`) leaves the scroll position stationary (#287), and creating a lower-row list
    /// (`Tall 8`) via `+ -> New list` reveals the unfolding field above the keyboard (#293).
    func testListsScreenLowerRowRenameScrollsSmoothlyWithKeyboard() throws {
        let inbox = listNamed("Inbox")
        let spare = listNamed("Spare")
        XCTAssertTrue(inbox.waitForExistence(timeout: 2), "Inbox row is missing")
        XCTAssertTrue(spare.waitForExistence(timeout: 2), "Spare row is missing")
        let inboxBefore = inbox.frame

        // Capture a vertical RGB strip down the leading IconTile column (x = 28..<40 pt) covering Logbook, Trash, and
        // Project (y = 218..<350 pt), which stay visible below the top safe area throughout the upward scroll.
        let beforeStrip = try captureLeadingTileStrip(from: XCUIScreen.main.screenshot().image)

        // Long-press Spare -> tap Rename via SpringBoard so XCUITest does not block waiting for animations to finish.
        onScreen(spare).press(forDuration: 0.7)
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 3), "Spare context menu offers no Rename")
        let renamePoint = onScreen(rename)
        renamePoint.tap()

        var samples: [(ms: Int, dy: Int)] = []
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < 0.9 {
            let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            let strip = try captureLeadingTileStrip(from: XCUIScreen.main.screenshot().image)
            let dy = bestVerticalScrollOffset(from: beforeStrip, to: strip)
            samples.append((elapsedMs, dy))
        }

        let field = app.textFields.matching(NSPredicate(format: "label == %@", "List name")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 2), "Rename did not open Spare's List name field")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 2), "Rename did not raise the software keyboard")
        XCTAssertLessThanOrEqual(
            field.frame.maxY, keyboard.frame.minY,
            "Spare's field \(field.frame) stayed covered by keyboard \(keyboard.frame)"
        )

        let finalDy = Int((inboxBefore.minY - inbox.frame.minY).rounded())
        let trace = samples.map { "\($0.ms)ms:\($0.dy)" }.joined(separator: ", ")
        XCTContext.runActivity(named: "Keyboard scroll samples (finalDy=\(finalDy)): \(trace)") { _ in }
        XCTAssertGreaterThanOrEqual(finalDy, 80, "Spare rename did not scroll the list upward: finalDy=\(finalDy)")

        let lowerBound = Int((Double(finalDy) * 0.1).rounded())
        let upperBound = Int((Double(finalDy) * 0.9).rounded())
        let intermediate = samples.filter { $0.dy > lowerBound && $0.dy < upperBound }
        XCTAssertFalse(
            intermediate.isEmpty,
            "list scroll jumped without animation (0 intermediate frames strictly between \(lowerBound) and \(upperBound) pt, finalDy=\(finalDy)): [\(trace)]"
        )

        // Commit Spare and confirm renaming an upper row (Today) stays stationary when the keyboard appears.
        app.typeText("\n")
        settle(0.6)
        let inboxAfterClose = inbox.frame
        let today = listNamed("Today")
        XCTAssertTrue(today.waitForExistence(timeout: 2), "Today row is missing after closing Spare rename")
        onScreen(today).press(forDuration: 0.7)
        XCTAssertTrue(rename.waitForExistence(timeout: 3), "Today context menu offers no Rename")
        rename.tap()
        settle(0.8)
        XCTAssertEqual(
            inbox.frame.minY, inboxAfterClose.minY, accuracy: 2,
            "renaming uncovered upper row Today shifted Inbox from \(inboxAfterClose.minY) to \(inbox.frame.minY)"
        )
        app.typeText("\n")
        settle(0.4)

        // Grow the tree taller than the screen (8 more lists on top of the 13 seeded rows = 21 rows > 874 pt screen),
        // then rename the bottom-most row (sitting above the bottom bar where the keyboard will cover it) and confirm
        // it still reveals cleanly above the keyboard when the tree height exceeds the screen height (#287).
        let add = app.buttons["Add"].firstMatch
        let newList = app.buttons["New list"].firstMatch
        for index in 1...8 {
            XCTAssertTrue(add.waitForExistence(timeout: 2), "Add button missing before creating Tall \(index)")
            add.tap()
            XCTAssertTrue(newList.waitForExistence(timeout: 2), "Add menu offers no New list for Tall \(index)")
            newList.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 2), "New list did not open field for Tall \(index)")
            if index == 8 {
                XCTAssertTrue(
                    keyboard.waitForExistence(timeout: 2),
                    "New list for Tall 8 did not raise the software keyboard"
                )
                settle(0.8)
                XCTAssertLessThanOrEqual(
                    field.frame.maxY, keyboard.frame.minY,
                    "Newly created Tall 8 field \(field.frame) stayed covered by keyboard \(keyboard.frame)"
                )
                XCTAssertTrue(field.isHittable, "Newly created Tall 8 field is not hittable above keyboard")
            }
            app.typeText("Tall \(index)\n")
            XCTAssertTrue(listNamed("Tall \(index)").waitForExistence(timeout: 3), "Tall \(index) row did not appear")
        }
        settle(0.6)

        let tallRow = listNamed("Tall 8")
        XCTAssertTrue(tallRow.waitForExistence(timeout: 2), "Tall 8 row is missing")
        let tallSpan = tallRow.frame.maxY - inbox.frame.minY
        XCTAssertGreaterThan(
            tallSpan, app.frame.height,
            "tree height (\(tallSpan) pt) must exceed screen height (\(app.frame.height) pt) to exercise tall-tree reveal"
        )
        let tallBefore = tallRow.frame
        XCTAssertGreaterThan(
            tallBefore.midY, app.frame.height * 0.55,
            "Tall 8 (\(tallBefore)) was not in the lower half of the screen before rename"
        )

        onScreen(tallRow).press(forDuration: 0.7)
        XCTAssertTrue(rename.waitForExistence(timeout: 3), "Tall 8 context menu offers no Rename")
        onScreen(rename).tap()
        XCTAssertTrue(field.waitForExistence(timeout: 2), "Tall 8 Rename did not open List name field")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 2), "Tall 8 Rename did not raise the software keyboard")
        settle(0.8)
        XCTAssertLessThanOrEqual(
            field.frame.maxY, keyboard.frame.minY,
            "Tall 8's field \(field.frame) stayed covered by keyboard \(keyboard.frame) in tall tree"
        )
        XCTAssertTrue(field.isHittable, "Tall 8's revealed field is not hittable in tall tree")
        XCTAssertGreaterThanOrEqual(
            tallBefore.minY - field.frame.minY, 80,
            "Tall 8 rename did not scroll upward in tall tree: before=\(tallBefore.minY), after=\(field.frame.minY)"
        )
        app.typeText("\n")
        settle(0.4)
    }

    /// On a screenful (15+ rows) Lists screen, tapping bottom-right `+ -> New list` must scroll the newly created row
    /// upward smoothly in one motion synchronized with the rising software keyboard — never snapping onto the bottom
    /// of the pre-keyboard viewport first and pausing before rising with the keyboard — and must not display floating
    /// blue UIKit selection grabber handles above/below `"New list"` after programmatic select-all (#299).
    func testListsScreenNewListScrollsWithKeyboardWithoutSnapOrSelectionHandles() throws {
        let inbox = listNamed("Inbox")
        XCTAssertTrue(inbox.waitForExistence(timeout: 2), "Inbox row is missing")

        let add = app.buttons["Add"].firstMatch
        let newList = app.buttons["New list"].firstMatch
        let field = app.textFields.matching(NSPredicate(format: "label == %@", "List name")).firstMatch
        let keyboard = app.keyboards.firstMatch

        // Default seed has 13 rows; add 2 more lists so 15 rows fill the iPhone screen down to the bottom toolbar.
        for index in 1...2 {
            XCTAssertTrue(add.waitForExistence(timeout: 2), "Add button missing before Fill \(index)")
            add.tap()
            XCTAssertTrue(newList.waitForExistence(timeout: 2), "Add menu missing New list before Fill \(index)")
            newList.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 2), "New list field missing for Fill \(index)")
            app.typeText("Fill \(index)\n")
            XCTAssertTrue(listNamed("Fill \(index)").waitForExistence(timeout: 3), "Fill \(index) row missing")
        }
        settle(0.6)

        // Ensure scrolled to top so row #16 will be created right at the bottom edge of the screen.
        if !inbox.isHittable || inbox.frame.minY < 40 {
            app.swipeDown()
            settle(0.5)
        }
        let inboxBefore = inbox.frame
        let screenHeight = app.windows.firstMatch.frame.height
        let screenWidth = app.windows.firstMatch.frame.width
        let beforeImage = XCUIScreen.main.screenshot().image
        let beforeStrip = try captureDeepTileStrip(from: beforeImage)

        // Tap `+` -> wait for menu -> tap `New list` via SpringBoard coordinates so XCUITest does not wait for
        // animations before our frame sampler begins.
        XCTAssertTrue(add.waitForExistence(timeout: 2), "Add button missing")
        add.tap()
        XCTAssertTrue(newList.waitForExistence(timeout: 2), "Add menu offers no New list")
        let menuOpenImage = XCUIScreen.main.screenshot().image
        let newListPoint = onScreen(newList)
        newListPoint.tap()

        struct FrameSample {
            let ms: Int
            let dy: Int
            let kbVisible: Bool
        }
        var samples: [FrameSample] = []
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < 1.1 {
            let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - start) * 1000)
            let shot = XCUIScreen.main.screenshot().image
            let strip = try captureDeepTileStrip(from: shot)
            let dy = bestDeepVerticalScrollOffset(from: beforeStrip, to: strip)
            let kbVisible = try isKeyboardVisibleInBottomStrip(
                of: shot,
                comparedTo: menuOpenImage,
                screenWidth: screenWidth,
                screenHeight: screenHeight
            )
            samples.append(FrameSample(ms: elapsedMs, dy: dy, kbVisible: kbVisible))
        }

        XCTAssertTrue(field.waitForExistence(timeout: 2), "New list did not open List name field")
        XCTAssertTrue(keyboard.waitForExistence(timeout: 2), "New list did not raise software keyboard")
        settle(0.2)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "new-list-settled-above-keyboard"
        attachment.lifetime = .keepAlways
        self.add(attachment)

        let fieldFrame = field.frame
        let keyboardFrame = keyboard.frame
        XCTAssertLessThanOrEqual(
            fieldFrame.maxY, keyboardFrame.minY,
            "New list field \(fieldFrame) stayed covered by keyboard \(keyboardFrame)"
        )
        XCTAssertTrue(field.isHittable, "New list field is not hittable above keyboard")

        let finalDy = Int((inboxBefore.minY - inbox.frame.minY).rounded())
        let trace = samples.map { "\($0.ms)ms:dy=\($0.dy),kb=\($0.kbVisible ? 1 : 0)" }.joined(separator: ", ")
        XCTContext.runActivity(named: "New list scroll samples (finalDy=\(finalDy), field=\(fieldFrame), kb=\(keyboardFrame)): \(trace)") { _ in }
        XCTAssertGreaterThanOrEqual(finalDy, 80, "New list at bottom of screenful did not scroll upward: finalDy=\(finalDy)")

        // (a) Zero pre-keyboard snap while the popup menu is still dismissing (first sample stays stationary).
        let firstDy = samples.first?.dy ?? 0
        XCTAssertLessThanOrEqual(
            firstDy, 5,
            "list snapped upward by \(firstDy) pt immediately on menu tap before keyboard could rise: [\(trace)]"
        )

        // (b) Smooth single-phase animated scroll (multiple intermediate frames strictly between 10% and 90% of
        //     finalDy, monotonic progression without bouncing backward, and completing within one motion window once
        //     upward movement begins).
        let lowerBound = Int((Double(finalDy) * 0.1).rounded())
        let upperBound = Int((Double(finalDy) * 0.9).rounded())
        let intermediate = samples.filter { $0.dy > lowerBound && $0.dy < upperBound }
        XCTAssertFalse(
            intermediate.isEmpty,
            "new list scroll jumped without animation (0 intermediate frames strictly between \(lowerBound) and \(upperBound) pt, finalDy=\(finalDy)): [\(trace)]"
        )
        var maxSeenDy = 0
        for sample in samples {
            XCTAssertGreaterThanOrEqual(
                sample.dy, maxSeenDy - 8,
                "new list scroll regressed backward from \(maxSeenDy) to \(sample.dy) pt at \(sample.ms)ms: [\(trace)]"
            )
            maxSeenDy = max(maxSeenDy, sample.dy)
        }
        if let firstMove = samples.first(where: { $0.dy >= 10 }),
           let settledMove = samples.first(where: { $0.dy >= upperBound })
        {
            XCTAssertLessThanOrEqual(
                settledMove.ms - firstMove.ms, 550,
                "new list scroll stalled in two phases (started at \(firstMove.ms)ms, reached 90% at \(settledMove.ms)ms): [\(trace)]"
            )
        }

        // (c) No floating blue UIKit lollipop grabber handles protruding above/below the "New list" field.
        let settledImage = XCUIScreen.main.screenshot().image
        let grabber = try selectionHandleBluePixels(around: fieldFrame, in: settledImage)
        XCTContext.runActivity(named: "Selection handle blue pixels around field \(fieldFrame) kb \(keyboardFrame): \(grabber.count) \(grabber.samples)") { _ in }
        XCTAssertEqual(
            grabber.count, 0,
            "found \(grabber.count) floating blue selection grabber pixels protruding above/below field \(fieldFrame) (kb=\(keyboardFrame)): \(grabber.samples)"
        )

        // Confirm immediate typing still replaces "New list" cleanly.
        app.typeText("Synced\n")
        XCTAssertTrue(listNamed("Synced").waitForExistence(timeout: 3), "typing after New list did not replace default name")
    }

    /// On the Lists screen, single-line list rows render at the comfortable ~48 pt height at default Dynamic Type,
    /// collapsing a branch (`Project`) hides its 6 descendants cleanly beneath the clipped curtain without stranding
    /// ghost buttons so `Spare` moves right below `Project`, re-expanding restores all 6 descendants in order above
    /// `Spare`, and rapid double-tapping mid-flight reverses cleanly leaving the tree consistent (#289).
    func testListsScreenDisclosureCurtainAndRowHeight() {
        let inbox = listNamed("Inbox")
        let today = listNamed("Today")
        let project = listNamed("Project")
        let spare = listNamed("Spare")
        let children = ["Core", "Design", "Ops", "Docs", "Either", "Weekly"]

        XCTAssertTrue(inbox.waitForExistence(timeout: 2), "Inbox row is missing")
        XCTAssertTrue(today.waitForExistence(timeout: 2), "Today row is missing")
        XCTAssertTrue(project.waitForExistence(timeout: 2), "Project row is missing")
        XCTAssertTrue(spare.waitForExistence(timeout: 2), "Spare row is missing")

        // (a) Comfortable ~48 pt iOS single-line list row height at default Dynamic Type, plus zero vertical jump on
        //     inline list rename open/close (Upcoming directly below Today stays put).
        for (name, element) in [("Inbox", inbox), ("Today", today), ("Project", project)] {
            let height = element.frame.height
            XCTAssertGreaterThanOrEqual(
                height, 47,
                "\(name) row height \(height) pt is below comfortable ~48 pt target (frame=\(element.frame))"
            )
            XCTAssertLessThanOrEqual(
                height, 51,
                "\(name) row height \(height) pt exceeds comfortable ~48 pt target (frame=\(element.frame))"
            )
        }

        let upcoming = listNamed("Upcoming")
        XCTAssertTrue(upcoming.waitForExistence(timeout: 2), "Upcoming row is missing")
        let upcomingBeforeRename = upcoming.frame
        onScreen(today).press(forDuration: 0.7)
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(timeout: 3), "Today context menu offers no Rename")
        rename.tap()
        let listNameField = app.textFields.matching(NSPredicate(format: "label == %@", "List name")).firstMatch
        XCTAssertTrue(listNameField.waitForExistence(timeout: 2), "Rename did not open Today's List name field")
        settle(0.5)
        let upcomingDuringRename = upcoming.frame
        XCTAssertEqual(
            upcomingDuringRename.minY, upcomingBeforeRename.minY, accuracy: 2,
            "Upcoming jumped vertically when Today opened inline rename: \(upcomingBeforeRename) → \(upcomingDuringRename)"
        )
        app.typeText("\n")
        settle(0.5)
        let upcomingAfterRename = upcoming.frame
        XCTAssertEqual(
            upcomingAfterRename.minY, upcomingBeforeRename.minY, accuracy: 2,
            "Upcoming jumped vertically when Today closed inline rename: \(upcomingBeforeRename) → \(upcomingAfterRename)"
        )

        let projectDisclosure = app.buttons.matching(
            NSPredicate(
                format: "(label == %@ OR label BEGINSWITH %@) AND value IN %@",
                "Project", "Project, ", ["Expanded", "Collapsed"]
            )
        ).firstMatch
        XCTAssertTrue(projectDisclosure.waitForExistence(timeout: 2), "Project disclosure chevron button is missing")
        XCTAssertEqual(projectDisclosure.value as? String, "Expanded", "Project should start expanded")

        func assertChildrenExpandedInOrder(phase: String) {
            var previousMaxY = project.frame.maxY
            for name in children {
                let matches = app.buttons.matching(
                    NSPredicate(
                        format: "(label == %@ OR label BEGINSWITH %@) AND (value == nil OR NOT (value IN %@))",
                        name, "\(name), ", ["Expanded", "Collapsed"]
                    )
                )
                XCTAssertEqual(
                    matches.count, 1,
                    "expected exactly 1 row button for \(name) (\(phase)), found \(matches.count)"
                )
                let row = matches.firstMatch
                XCTAssertTrue(row.exists, "\(name) row is missing (\(phase))")
                XCTAssertGreaterThanOrEqual(
                    row.frame.minY, previousMaxY - 2,
                    "\(name) (\(row.frame)) is out of vertical order below previousMaxY=\(previousMaxY) (\(phase))"
                )
                previousMaxY = row.frame.maxY
            }
            XCTAssertGreaterThanOrEqual(
                spare.frame.minY, previousMaxY - 2,
                "Spare (\(spare.frame)) does not stand below Weekly (maxY=\(previousMaxY)) (\(phase))"
            )
        }

        func assertChildrenCollapsedCleanly(phase: String) {
            XCTAssertEqual(
                projectDisclosure.value as? String, "Collapsed",
                "Project disclosure value did not update to Collapsed (\(phase))"
            )
            for name in children {
                XCTAssertFalse(
                    listNamed(name).exists,
                    "collapsed child \(name) left a stranded ghost element (\(phase))"
                )
            }
            XCTAssertLessThanOrEqual(
                abs(spare.frame.minY - project.frame.maxY), 4,
                "Spare (\(spare.frame)) did not move up right below Project (\(project.frame)) (\(phase))"
            )
        }

        assertChildrenExpandedInOrder(phase: "initial state")

        // (b) Collapse Project cleanly.
        projectDisclosure.tap()
        settle(0.9)
        assertChildrenCollapsedCleanly(phase: "after collapse")

        // (c) Expand Project cleanly back in order above Spare.
        projectDisclosure.tap()
        settle(0.9)
        XCTAssertEqual(projectDisclosure.value as? String, "Expanded", "Project did not re-expand")
        assertChildrenExpandedInOrder(phase: "after expand")

        // (d) Rapid double-tap mid-flight interruption from expanded -> collapse -> reverse back to expanded.
        projectDisclosure.tap()
        settle(0.08)
        projectDisclosure.tap()
        settle(1.0)
        XCTAssertEqual(projectDisclosure.value as? String, "Expanded", "rapid double-tap did not settle Expanded")
        assertChildrenExpandedInOrder(phase: "after rapid double-tap from expanded")

        // (e) Rapid double-tap mid-flight interruption from collapsed -> expand -> reverse back to collapsed.
        projectDisclosure.tap()
        settle(0.9)
        assertChildrenCollapsedCleanly(phase: "collapsed before second double-tap")
        projectDisclosure.tap()
        settle(0.08)
        projectDisclosure.tap()
        settle(0.9)
        assertChildrenCollapsedCleanly(phase: "after rapid double-tap from collapsed")

        // (f) Nested sub-branch inside an upper branch (`Core` L1 -> `Alpha` L2, `Sub` L2 [expanded] -> `Leaf 1` L3,
        //     `Leaf 2` L3) directly above an expanded lower sibling (`Design` L1 -> `Sibling 1` L2, `Sibling 2` L2),
        //     all sharing `Project` (L0)'s continuous ancestor guide line (#289).
        projectDisclosure.tap()
        settle(0.9)
        assertChildrenExpandedInOrder(phase: "re-expanded before nested sub-branch check")

        func disclosureButton(named name: String) -> XCUIElement {
            app.buttons.matching(
                NSPredicate(
                    format: "(label == %@ OR label BEGINSWITH %@) AND value IN %@",
                    name, "\(name), ", ["Expanded", "Collapsed"]
                )
            ).firstMatch
        }

        func attachScreenshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        func createChildList(in parentName: String, named childName: String) {
            let parentRow = listNamed(parentName)
            XCTAssertTrue(parentRow.waitForExistence(timeout: 2), "\(parentName) row missing before creating \(childName)")
            onScreen(parentRow).press(forDuration: 0.7)
            let newList = app.buttons["New list"].firstMatch
            XCTAssertTrue(newList.waitForExistence(timeout: 3), "\(parentName) context menu offers no New list")
            onScreen(newList).tap()
            XCTAssertTrue(
                listNameField.waitForExistence(timeout: 2),
                "New list inside \(parentName) opened no List name field for \(childName)"
            )
            app.typeText("\(childName)\n")
            XCTAssertTrue(
                listNamed(childName).waitForExistence(timeout: 3),
                "\(childName) did not appear inside \(parentName)"
            )
            settle(0.4)
        }

        createChildList(in: "Core", named: "Alpha")
        createChildList(in: "Core", named: "Sub")
        createChildList(in: "Sub", named: "Leaf 1")
        createChildList(in: "Sub", named: "Leaf 2")
        createChildList(in: "Design", named: "Sibling 1")
        createChildList(in: "Design", named: "Sibling 2")
        settle(0.5)

        let coreRow = listNamed("Core")
        let designRow = listNamed("Design")
        let subRow = listNamed("Sub")
        let coreDisclosure = disclosureButton(named: "Core")
        let subDisclosure = disclosureButton(named: "Sub")
        let designDisclosure = disclosureButton(named: "Design")
        XCTAssertTrue(coreDisclosure.waitForExistence(timeout: 2), "Core disclosure button is missing")
        XCTAssertTrue(subDisclosure.waitForExistence(timeout: 2), "Sub disclosure button is missing")
        XCTAssertTrue(designDisclosure.waitForExistence(timeout: 2), "Design disclosure button is missing")

        let coreDescendants = ["Alpha", "Sub", "Leaf 1", "Leaf 2"]
        let nestedOrder = ["Core", "Alpha", "Sub", "Leaf 1", "Leaf 2", "Design", "Sibling 1", "Sibling 2"]

        func assertNestedHierarchyExpanded(phase: String) {
            XCTAssertEqual(coreDisclosure.value as? String, "Expanded", "Core should be Expanded (\(phase))")
            XCTAssertEqual(subDisclosure.value as? String, "Expanded", "Sub should be Expanded (\(phase))")
            XCTAssertEqual(designDisclosure.value as? String, "Expanded", "Design should be Expanded (\(phase))")
            var previousMaxY = project.frame.maxY
            for name in nestedOrder {
                let matches = app.buttons.matching(
                    NSPredicate(
                        format: "(label == %@ OR label BEGINSWITH %@) AND (value == nil OR NOT (value IN %@))",
                        name, "\(name), ", ["Expanded", "Collapsed"]
                    )
                )
                XCTAssertEqual(
                    matches.count, 1,
                    "expected exactly 1 row button for \(name) (\(phase)), found \(matches.count)"
                )
                let row = matches.firstMatch
                XCTAssertTrue(row.exists, "\(name) row is missing (\(phase))")
                XCTAssertTrue(row.isHittable, "\(name) row is not hittable (\(phase))")
                XCTAssertGreaterThanOrEqual(
                    row.frame.height, 47,
                    "\(name) row height \(row.frame.height) pt dropped below ~48 pt target (\(phase))"
                )
                XCTAssertLessThanOrEqual(
                    row.frame.height, 51,
                    "\(name) row height \(row.frame.height) pt exceeded ~48 pt target (\(phase))"
                )
                XCTAssertGreaterThanOrEqual(
                    row.frame.minY, previousMaxY - 2,
                    "\(name) (\(row.frame)) out of vertical order below previousMaxY=\(previousMaxY) (\(phase))"
                )
                previousMaxY = row.frame.maxY
            }
        }

        assertNestedHierarchyExpanded(phase: "nested initial state")
        XCTContext.runActivity(
            named: "Nested frames: Core=\(coreRow.frame) chevron=\(coreDisclosure.frame) Design=\(designRow.frame) chevron=\(designDisclosure.frame)"
        ) { _ in }
        attachScreenshot("nested-initial-expanded")

        // Collapse Core (which contains expanded Sub -> [Leaf 1, Leaf 2]) above expanded lower sibling Design.
        coreDisclosure.tap()
        settle(0.08)
        attachScreenshot("nested-core-collapsing-mid")
        settle(0.85)
        XCTAssertTrue(coreDisclosure.waitForExistence(timeout: 2), "Core disclosure button missing after collapse")
        XCTAssertEqual(coreDisclosure.value as? String, "Collapsed", "Core did not collapse")
        for name in coreDescendants {
            XCTAssertFalse(listNamed(name).exists, "collapsed nested descendant \(name) left a ghost button")
        }
        XCTAssertLessThanOrEqual(
            abs(designRow.frame.minY - coreRow.frame.maxY), 4,
            "Design (\(designRow.frame)) did not move right beneath collapsed Core (\(coreRow.frame))"
        )
        XCTAssertEqual(designDisclosure.value as? String, "Expanded", "lower sibling Design did not stay Expanded")
        XCTAssertTrue(listNamed("Sibling 1").isHittable, "Sibling 1 not hittable after Core collapsed")
        XCTAssertTrue(listNamed("Sibling 2").isHittable, "Sibling 2 not hittable after Core collapsed")
        attachScreenshot("nested-core-collapsed")

        // Toggle lower sibling Design collapse -> Design expand, then immediately tap Core expand while Design's
        // curtain is still active (reproducing the curtain-switch sequence from the owner's recording).
        designDisclosure.tap()
        settle(0.10)
        designDisclosure.tap()
        settle(0.05)
        coreDisclosure.tap()
        settle(0.04)
        attachScreenshot("nested-core-expanding-mid-1")
        settle(0.08)
        attachScreenshot("nested-core-expanding-mid-2")
        settle(0.9)

        assertNestedHierarchyExpanded(phase: "after Design toggle + immediate Core expand")
        attachScreenshot("nested-core-reexpanded")

        // Verify nested sub-branch Sub's own disclosure hit area still collapses and re-expands cleanly.
        subDisclosure.tap()
        settle(0.9)
        XCTAssertEqual(subDisclosure.value as? String, "Collapsed", "Sub did not collapse after Core re-expanded")
        XCTAssertFalse(listNamed("Leaf 1").exists, "Leaf 1 left a ghost button when Sub collapsed")
        XCTAssertFalse(listNamed("Leaf 2").exists, "Leaf 2 left a ghost button when Sub collapsed")
        XCTAssertLessThanOrEqual(
            abs(designRow.frame.minY - subRow.frame.maxY), 4,
            "Design (\(designRow.frame)) did not move right beneath collapsed Sub (\(subRow.frame))"
        )
        subDisclosure.tap()
        settle(0.9)
        assertNestedHierarchyExpanded(phase: "after Sub collapse and re-expand")
    }

    /// On the Lists screen, "+", New list and a name typed: the new list's row reads that name alone, which replaced
    /// "New list" as it was typed, on the screen and in the store (#192).
    func testListsScreenNameReplacesNewList() {
        app.buttons["Add"].firstMatch.tap()
        let newList = app.buttons["New list"].firstMatch
        XCTAssertTrue(newList.waitForExistence(timeout: 2), "+ offers no New list")
        newList.tap()
        settle(1)
        app.typeText("Groceries\n")
        XCTAssertTrue(
            listNamed("Groceries").waitForExistence(timeout: 3),
            "no list's row reads Groceries alone, the rows read \(titles(containing: "Groceries"))"
        )
        relaunch()
        for _ in 0..<4 where !listNamed("Groceries").exists {
            app.swipeUp()
            settle(0.5)
        }
        XCTAssertTrue(
            listNamed("Groceries").exists,
            "the store did not keep Groceries, the rows read \(titles(containing: "Groceries"))"
        )
    }

    /// On the Lists screen in edit mode, a tap on the list Spare and a name typed: the row reads that name alone, which
    /// replaced "Spare" as it was typed, as a rename does on the canvas (#192).
    func testListsScreenRenameReplacesTheName() {
        app.buttons["More"].firstMatch.tap()
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 2), "… offers no Edit")
        edit.tap()
        settle(1)
        let spare = listNamed("Spare")
        scroll(to: spare, "Spare")
        spare.tap()
        settle(1)
        app.typeText("Food\n")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(
            listNamed("Food").waitForExistence(timeout: 3),
            "no list's row reads Food alone, the rows read \(titles(containing: "Food"))"
        )
    }

    /// On the Lists screen in edit mode, dragging immediately from a row's grip (including 2D horizontal pull and rapid
    /// consecutive drags across post-drop settle) reorders without a 0.4 s hold or opening its rename field, and
    /// long-pressing (~0.5 s) and dragging a row's body (after scrolling, with horizontal travel to nest) reorders and
    /// nests without opening its rename field (#275, #277).
    func testListsEditModeDragByGripAndLongPress() throws {
        app.buttons["More"].firstMatch.tap()
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 2), "… offers no Edit")
        edit.tap()
        settle(0.6)

        // 1. Immediate 2D drag from the trailing grip handle (pulling left horizontally while moving down): move Today
        //    below Upcoming without opening a rename field.
        let today = listNamed("Today")
        let upcoming = listNamed("Upcoming")
        let logbook = listNamed("Logbook")
        XCTAssertTrue(today.waitForExistence(timeout: 2), "Today row is missing in edit mode")
        XCTAssertTrue(upcoming.exists && logbook.exists, "Upcoming or Logbook row is missing in edit mode")
        XCTAssertLessThan(today.frame.minY, upcoming.frame.minY, "Today starts above Upcoming")

        let grip = try gripCenter(of: today)
        // Capture Logbook's resting grip before drag 1 starts so drag 2 can fire immediately while drag 1's settle
        // shadow is still fading above Logbook (Logbook stays in the 4th row after Today moves below Upcoming).
        let logbookGrip = try gripCenter(of: logbook)
        let todayLandingTopY = upcoming.frame.minY
        let gripStart = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: grip.x, dy: grip.y))
        let dropBelowUpcoming = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: grip.x - 60, dy: upcoming.frame.maxY - 4))
        gripStart.press(forDuration: 0.02, thenDragTo: dropBelowUpcoming, withVelocity: .slow, thenHoldForDuration: 0.2)

        // 1b. Immediately perform a second grip drag while the first drop's settle animation is still in flight: move
        //     Logbook above Today to verify settle cancellation and clean consecutive drags (#277).
        let logbookStart = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: logbookGrip.x, dy: logbookGrip.y))
        let dropAboveToday = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: logbookGrip.x - 40, dy: todayLandingTopY + 4))
        logbookStart.press(forDuration: 0.02, thenDragTo: dropAboveToday, withVelocity: .slow, thenHoldForDuration: 0.2)
        settle(0.9)

        XCTAssertEqual(app.textFields.count, 0, "releasing grip drags opened a rename field: \(fieldValues)")
        XCTAssertGreaterThan(
            listNamed("Today").frame.minY, listNamed("Upcoming").frame.minY,
            "immediate grip drag did not move Today (\(listNamed("Today").frame)) below Upcoming (\(listNamed("Upcoming").frame))"
        )
        XCTAssertLessThan(
            listNamed("Logbook").frame.minY, listNamed("Today").frame.minY,
            "consecutive grip drag did not move Logbook (\(listNamed("Logbook").frame)) above Today (\(listNamed("Today").frame))"
        )

        // 2. Scroll down so the scroll view has non-zero vertical offset, then long-press (~0.5 s) and drag a row body
        //    (away from the grip) up and right to place Spare above Weekly nested inside Project.
        let spare = listNamed("Spare")
        scroll(to: spare, "Spare")
        let weekly = listNamed("Weekly")
        XCTAssertTrue(weekly.exists, "Weekly row is missing after scrolling to Spare")
        XCTAssertGreaterThan(spare.frame.minY, weekly.frame.minY, "Spare starts below Weekly")

        let bodyStart = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: spare.frame.minX + 40, dy: spare.frame.midY))
        let dropAboveWeekly = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: weekly.frame.minX + 100, dy: weekly.frame.minY + 4))
        bodyStart.press(forDuration: 0.55, thenDragTo: dropAboveWeekly, withVelocity: .slow, thenHoldForDuration: 0.2)
        settle(0.9)

        XCTAssertEqual(app.textFields.count, 0, "releasing a long-press drag opened a rename field: \(fieldValues)")
        let spareAfter = listNamed("Spare")
        let weeklyAfter = listNamed("Weekly")
        XCTAssertLessThan(
            spareAfter.frame.minY, weeklyAfter.frame.minY,
            "long-press body drag did not move Spare (\(spareAfter.frame)) above Weekly (\(weeklyAfter.frame))"
        )
        let spareTileX = try leadingIconTileX(inBand: spareAfter.frame)
        let weeklyTileX = try leadingIconTileX(inBand: weeklyAfter.frame)
        XCTAssertEqual(
            spareTileX, weeklyTileX, accuracy: 3,
            "horizontal drag did not nest Spare (\(spareTileX)) at Weekly's depth (\(weeklyTileX))"
        )

        // 3. Tapping a row in edit mode still opens its name field as expected, without shifting its IconTile
        //    horizontally or vertically (#275). Check Today (a level-0 row with a colored IconTile).
        let todayBeforeRename = listNamed("Today")
        let todayFrameBefore = todayBeforeRename.frame
        let todayTileXBefore = try leadingIconTileX(inBand: todayFrameBefore)
        todayBeforeRename.tap()
        settle(0.8)
        let listNameField = app.textFields.matching(NSPredicate(format: "label == %@", "List name")).firstMatch
        XCTAssertTrue(listNameField.waitForExistence(timeout: 2), "tapping Today in edit mode did not open its name field")
        let todayTileXDuringRename = try leadingIconTileX(inBand: listNameField.frame)
        XCTAssertEqual(
            todayTileXDuringRename, todayTileXBefore, accuracy: 2,
            "Today IconTile shifted horizontally on .list → .listField: \(todayTileXBefore) → \(todayTileXDuringRename)"
        )
        XCTAssertEqual(
            listNameField.frame.midY, todayFrameBefore.midY, accuracy: 3,
            "Today field jumped vertically on .list → .listField: row=\(todayFrameBefore), field=\(listNameField.frame)"
        )
        app.typeText("\n")
        settle(0.4)
        app.buttons["Done"].firstMatch.tap()
        settle(0.6)

        // 4. Reordered rows persist across relaunch.
        relaunch()
        XCTAssertGreaterThan(
            listNamed("Today").frame.minY, listNamed("Upcoming").frame.minY,
            "grip-dragged order of Today below Upcoming did not persist"
        )
        XCTAssertLessThan(
            listNamed("Logbook").frame.minY, listNamed("Today").frame.minY,
            "consecutive grip-dragged order of Logbook above Today did not persist"
        )
    }

    /// Ten lists named at test speed through the Lists screen's "+", New list: every letter of each name is kept, on
    /// the screen and in the store.
    func testFastListNamesKeepEveryLetter() {
        let names = (0..<10).map { "Quick \($0)x" }
        var lost: [String] = []
        for name in names {
            app.buttons["Add"].firstMatch.tap()
            let newList = app.buttons["New list"].firstMatch
            XCTAssertTrue(newList.waitForExistence(timeout: 2), "+ offers no New list")
            newList.tap()
            settle(0.8)
            app.typeText(name + "\n")
            if !listNamed(name).waitForExistence(timeout: 3) { lost.append(name) }
        }
        XCTAssertEqual(lost, [], "names that lost a letter")
        relaunch()
        for name in names {
            for _ in 0..<4 where !listNamed(name).exists {
                app.swipeUp()
                settle(0.5)
            }
            XCTAssertTrue(listNamed(name).exists, "the store did not keep \(name)")
        }
    }

    /// A new task's title ended by Return leaves the card open with the keyboard down, and the task is in the list and
    /// in the store.
    func testNewTaskReturn() {
        open("/view/" + Self.today)
        app.buttons["New task"].firstMatch.tap()
        settle(1)
        app.typeText("Buy milk\n")
        settle(1)
        XCTAssertTrue(titleField("Buy milk").exists, "Return closed the new task's card")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard stayed up after Return")
        topmost("Today").tap()
        settle()
        XCTAssertTrue(row("Buy milk").exists, "the new task has no row")
        relaunch()
        open("/view/" + Self.today)
        XCTAssertTrue(row("Buy milk").waitForExistence(timeout: 2), "the store did not keep the new task")
    }

    /// A new task left empty is taken back by Return: its card closes and no untitled row is left, on the screen or in
    /// the store.
    func testEmptyNewTaskReturn() {
        open("/view/" + Self.today)
        app.buttons["New task"].firstMatch.tap()
        settle(1)
        app.typeText("\n")
        settle(1)
        XCTAssertEqual(app.textFields.count, 0, "the empty new task's card stayed open")
        XCTAssertEqual(untitledRows, 0, "an untitled row was left")
        relaunch()
        open("/view/" + Self.today)
        XCTAssertTrue(row("Alpha today").waitForExistence(timeout: 2), "Today did not open again")
        XCTAssertEqual(untitledRows, 0, "the store kept an untitled task")
    }

    /// A day's block in Upcoming folded by its chevron hides its rows, and unfolded shows them again.
    func testFoldAndUnfoldADay() {
        open("/view/" + Self.upcoming)
        XCTAssertTrue(row("Review the list screen spec").exists, "tomorrow's block does not show its task")
        app.buttons["Fold Tomorrow"].firstMatch.tap()
        settle()
        XCTAssertFalse(row("Review the list screen spec").exists, "the folded block still shows its task")
        app.buttons["Unfold Tomorrow"].firstMatch.tap()
        settle()
        XCTAssertTrue(row("Review the list screen spec").exists, "the unfolded block does not show its task")
    }

    /// With a new list's name field on screen, a card's title tapped and a letter typed: the letter goes to the end of
    /// the title, which the name field's selection does not reach, and the store keeps it after Return.
    func testTitleTypedBesideANameField() {
        open("/view/" + Self.today)
        let add = app.buttons["Add list"].firstMatch
        scroll(to: add, "Add list")
        add.tap()
        settle(1)
        scroll(to: row("Filler 14"), "Filler 14")
        typeAtTheEnd(of: "Filler 14", "X")
        XCTAssertEqual(titleField("Filler 14").value as? String, "Filler 14X", "the title after a letter")
        app.typeText("\n")
        relaunch()
        open("/view/" + Self.today)
        scroll(to: row("Filler 14X"), "the title with its letter in the store")
    }

    // MARK: - Helpers

    /// The open card's field for a new subtask, empty, by its placeholder, which an empty field reads as its value too.
    private var emptySubtaskField: XCUIElement {
        app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Subtask")).firstMatch
    }

    /// The subtasks given that the open card shows, from the top, by their checks.
    private func subtasks(_ titles: [String]) -> [String] {
        let check = { (title: String) in self.app.buttons["Complete: " + title].firstMatch }
        return titles.filter { check($0).exists }.sorted { check($0).frame.minY < check($1).frame.minY }
    }

    /// The open card's notes, by the start of what they hold: a field with text in it reads no placeholder, by which
    /// `notesField` finds an empty one.
    private func notes(beginning prefix: String) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "value BEGINSWITH %@", prefix)).firstMatch
    }

    /// A list's line on the Lists screen, by its whole name.
    private func listNamed(_ name: String) -> XCUIElement {
        listRow(named: name)
    }

    /// The texts and list row buttons on the screen that hold `part`, for a failure to say what a row reads instead.
    private func titles(containing part: String) -> [String] {
        let predicate = NSPredicate(format: "label CONTAINS %@", part)
        return (app.buttons.matching(predicate).allElementsBoundByIndex
            + app.staticTexts.matching(predicate).allElementsBoundByIndex).map(\.label)
    }

    /// Verifies that dark mode is active and that the far-left and trailing margins (strictly inside the 8pt outer
    /// horizontal canvas margin) across the bottom bar match the canvas color above it, with no rectangular toolbar
    /// backing or 1px top hairline border.
    private func assertNoBottomBarBacking(
        more: XCUIElement,
        add: XCUIElement,
        screenWidth: CGFloat,
        phase: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let screenshot = XCUIScreen.main.screenshot().image
        let cgImage = try XCTUnwrap(screenshot.cgImage, "screen screenshot has no CGImage", file: file, line: line)
        let scale = screenshot.scale

        let leadingX: CGFloat = 4
        let trailingX: CGFloat = screenWidth - 4
        let canvasRGB = try pixelRGB(in: cgImage, at: CGPoint(x: leadingX, y: more.frame.minY - 120), scale: scale)
        XCTAssertLessThan(
            max(canvasRGB.r, canvasRGB.g, canvasRGB.b), 80,
            "dark mode is not active (\(phase)): canvas rgb=\(canvasRGB)",
            file: file,
            line: line
        )
        let topScanY = Int(more.frame.minY - 30)
        let bottomScanY = Int(add.frame.maxY + 8)
        for y in topScanY...bottomScanY {
            let sample = try pixelRGB(in: cgImage, at: CGPoint(x: leadingX, y: CGFloat(y)), scale: scale)
            let diff = max(
                abs(Int(sample.r) - Int(canvasRGB.r)),
                abs(Int(sample.g) - Int(canvasRGB.g)),
                abs(Int(sample.b) - Int(canvasRGB.b))
            )
            XCTAssertLessThanOrEqual(
                diff, 6,
                "unexpected bottom bar backing/hairline (\(phase)) at (\(Int(leadingX)), \(y)): rgb=\(sample) vs canvas=\(canvasRGB)",
                file: file,
                line: line
            )
        }

        let trailingRGB = try pixelRGB(
            in: cgImage, at: CGPoint(x: trailingX, y: add.frame.midY), scale: scale
        )
        let trailingDiff = max(
            abs(Int(trailingRGB.r) - Int(canvasRGB.r)),
            abs(Int(trailingRGB.g) - Int(canvasRGB.g)),
            abs(Int(trailingRGB.b) - Int(canvasRGB.b))
        )
        XCTAssertLessThanOrEqual(
            trailingDiff, 6,
            "unexpected bottom bar backing (\(phase)) at trailing edge (\(Int(trailingX)), \(Int(add.frame.midY))): rgb=\(trailingRGB) vs canvas=\(canvasRGB)",
            file: file,
            line: line
        )
    }

    /// Verifies, once scrolled to the bottom end so pure canvas sits behind the bar, that the magnifier and "Search"
    /// are drawn in the leading half of the Search capsule (where #273 left empty glass) and that nothing of the label
    /// spills into the gap between the capsule and "+", which matches the canvas above the bar.
    private func assertSearchLabelInsideCapsule(
        search: XCUIElement,
        more: XCUIElement,
        add: XCUIElement,
        frames: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let screenshot = XCUIScreen.main.screenshot().image
        let cgImage = try XCTUnwrap(screenshot.cgImage, "screen screenshot has no CGImage", file: file, line: line)
        let scale = screenshot.scale
        func luminance(_ rgb: (r: UInt8, g: UInt8, b: UInt8)) -> Int {
            (299 * Int(rgb.r) + 587 * Int(rgb.g) + 114 * Int(rgb.b)) / 1000
        }

        var darkest = Int.max
        var lightest = Int.min
        let leadingXs = stride(from: search.frame.minX + 10, through: search.frame.midX, by: 1)
        for y in [search.frame.midY - 2, search.frame.midY, search.frame.midY + 2] {
            for x in leadingXs {
                let level = luminance(try pixelRGB(in: cgImage, at: CGPoint(x: x, y: y), scale: scale))
                darkest = min(darkest, level)
                lightest = max(lightest, level)
            }
        }
        XCTAssertGreaterThanOrEqual(
            lightest - darkest, 40,
            "the leading half of Search shows no icon or text over its glass (luminance \(darkest)...\(lightest)): \(frames)",
            file: file,
            line: line
        )

        let canvasRGB = try pixelRGB(in: cgImage, at: CGPoint(x: 4, y: more.frame.minY - 120), scale: scale)
        let gapPoint = CGPoint(x: Int((search.frame.maxX + add.frame.minX) / 2), y: Int(search.frame.midY))
        let gapRGB = try pixelRGB(in: cgImage, at: gapPoint, scale: scale)
        let gapDiff = max(
            abs(Int(gapRGB.r) - Int(canvasRGB.r)),
            abs(Int(gapRGB.g) - Int(canvasRGB.g)),
            abs(Int(gapRGB.b) - Int(canvasRGB.b))
        )
        XCTAssertLessThanOrEqual(
            gapDiff, 10,
            "the gap between Search and Add at \(gapPoint) is not the canvas: rgb=\(gapRGB) vs canvas=\(canvasRGB): \(frames)",
            file: file,
            line: line
        )
    }

    /// Finds the leftmost non-background pixel x coordinate (in points) within the vertical band of a row (its leading
    /// `IconTile`), comparing against the canvas margin at x = 4 pt.
    private func leadingIconTileX(
        inBand band: CGRect,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> CGFloat {
        let screenshot = XCUIScreen.main.screenshot().image
        let cgImage = try XCTUnwrap(screenshot.cgImage, "screen screenshot has no CGImage", file: file, line: line)
        let scale = screenshot.scale
        let canvasRGB = try pixelRGB(in: cgImage, at: CGPoint(x: 4, y: band.midY), scale: scale)
        let minY = Int(band.minY + 6)
        let maxY = Int(band.maxY - 6)
        for x in 8..<120 {
            for y in minY...maxY {
                let sample = try pixelRGB(in: cgImage, at: CGPoint(x: CGFloat(x), y: CGFloat(y)), scale: scale)
                let diff = max(
                    abs(Int(sample.r) - Int(canvasRGB.r)),
                    abs(Int(sample.g) - Int(canvasRGB.g)),
                    abs(Int(sample.b) - Int(canvasRGB.b))
                )
                if diff > 12 {
                    return CGFloat(x)
                }
            }
        }
        XCTFail("no leading IconTile ink found in band \(band)", file: file, line: line)
        return 0
    }

    /// The middle of a row's grip, a decorative glyph and no element of its own, found on the screen: the ink in the
    /// row's middle band between the middle of the row's element, past its title, and the screen's edge, against the
    /// canvas at that edge.
    private func gripCenter(of row: XCUIElement, file: StaticString = #filePath, line: UInt = #line) throws -> CGPoint {
        let screenshot = XCUIScreen.main.screenshot().image
        let cgImage = try XCTUnwrap(screenshot.cgImage, "screen screenshot has no CGImage", file: file, line: line)
        let screenWidth = app.windows.firstMatch.frame.width
        let scale = CGFloat(cgImage.width) / screenWidth
        let canvas = try pixelRGB(in: cgImage, at: CGPoint(x: screenWidth - 2, y: row.frame.midY), scale: scale)
        var inked: [CGFloat] = []
        for x in stride(from: row.frame.midX, to: screenWidth - 2, by: 1) {
            for y in stride(from: row.frame.midY - 4, through: row.frame.midY + 4, by: 1) {
                let sample = try pixelRGB(in: cgImage, at: CGPoint(x: x, y: y), scale: scale)
                let diff = max(
                    abs(Int(sample.r) - Int(canvas.r)),
                    abs(Int(sample.g) - Int(canvas.g)),
                    abs(Int(sample.b) - Int(canvas.b))
                )
                if diff > 12 {
                    inked.append(x)
                    break
                }
            }
        }
        let first = try XCTUnwrap(inked.first, "no grip drawn in the end of \(row.frame)", file: file, line: line)
        let last = try XCTUnwrap(inked.last, file: file, line: line)
        XCTContext.runActivity(named: "Grip of \(row.frame): ink from \(first) to \(last)") { _ in }
        return CGPoint(x: (first + last) / 2, y: row.frame.midY)
    }

    /// Counts bright `onAccent` foreground pixels (`r > 180 && g > 180 && b > 180`) in the inner 40%×40% center box of
    /// an element's screenshot, along with the brightest sampled RGB for failure diagnostics.
    private func centerBrightPixelStats(
        of element: XCUIElement,
        named label: String
    ) throws -> (brightCount: Int, brightest: (r: UInt8, g: UInt8, b: UInt8)) {
        let image = element.screenshot().image
        let cgImage = try XCTUnwrap(image.cgImage, "\(label) screenshot has no CGImage")
        let insetX = Int(CGFloat(cgImage.width) * 0.3)
        let insetY = Int(CGFloat(cgImage.height) * 0.3)
        let boxWidth = max(1, cgImage.width - insetX * 2)
        let boxHeight = max(1, cgImage.height - insetY * 2)
        let cropRect = CGRect(x: insetX, y: insetY, width: boxWidth, height: boxHeight)
        let centerImage = try XCTUnwrap(
            cgImage.cropping(to: cropRect), "could not crop center region from \(label) screenshot"
        )
        var rgba = [UInt8](repeating: 0, count: boxWidth * boxHeight * 4)
        let drew = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: boxWidth,
                      height: boxHeight,
                      bitsPerComponent: 8,
                      bytesPerRow: boxWidth * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else {
                return false
            }
            context.draw(centerImage, in: CGRect(x: 0, y: 0, width: boxWidth, height: boxHeight))
            return true
        }
        XCTAssertTrue(drew, "could not sample center region from \(label) screenshot")
        var brightCount = 0
        var brightest: (r: UInt8, g: UInt8, b: UInt8) = (0, 0, 0)
        var brightestSum = -1
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            let r = rgba[offset], g = rgba[offset + 1], b = rgba[offset + 2]
            let sum = Int(r) + Int(g) + Int(b)
            if sum > brightestSum {
                brightestSum = sum
                brightest = (r, g, b)
            }
            if r > 180 && g > 180 && b > 180 {
                brightCount += 1
            }
        }
        return (brightCount, brightest)
    }

    /// Samples an interior background pixel away from the centered glyph of a toolbar button's screenshot as 8-bit RGB.
    private func backgroundRGB(of element: XCUIElement, named label: String) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let image = element.screenshot().image
        let cgImage = try XCTUnwrap(image.cgImage, "\(label) screenshot has no CGImage")
        return try pixelRGB(
            in: cgImage,
            atPixel: CGPoint(x: cgImage.width / 4, y: cgImage.height / 2),
            named: label
        )
    }

    /// Samples a single pixel at a point in UIKit points from a `CGImage` at `scale` as 8-bit RGB.
    private func pixelRGB(
        in cgImage: CGImage,
        at point: CGPoint,
        scale: CGFloat
    ) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let px = max(0, min(cgImage.width - 1, Int((point.x * scale).rounded())))
        let py = max(0, min(cgImage.height - 1, Int((point.y * scale).rounded())))
        return try pixelRGB(in: cgImage, atPixel: CGPoint(x: px, y: py), named: "screen(\(Int(point.x)),\(Int(point.y)))")
    }

    /// A 1 pt-tall vertical RGB strip sampled down the leading IconTile column (x = 28..<40 pt, y = 64..<380 pt) for
    /// measuring the list's rendered scroll offset frame-by-frame during keyboard appearance (#287).
    private struct VerticalTileStrip {
        static let originY = 64
        static let height = 316
        static let sampleMinY = 218
        static let sampleMaxY = 350
        /// Mean RGB per vertical point row (`count == height`).
        let rows: [(r: Int, g: Int, b: Int)]
    }

    private func captureLeadingTileStrip(from image: UIImage) throws -> VerticalTileStrip {
        let cgImage = try XCTUnwrap(image.cgImage, "screenshot has no CGImage")
        let scale = image.scale
        let cropX = Int((28 * scale).rounded())
        let cropW = max(1, Int((12 * scale).rounded()))
        let cropY = Int((CGFloat(VerticalTileStrip.originY) * scale).rounded())
        let cropH = Int((CGFloat(VerticalTileStrip.height) * scale).rounded())
        let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        let cropped = try XCTUnwrap(cgImage.cropping(to: rect), "could not crop leading tile strip")
        let targetW = 4
        let targetH = VerticalTileStrip.height
        var rgba = [UInt8](repeating: 0, count: targetW * targetH * 4)
        let drew = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let ctx = CGContext(
                      data: base, width: targetW, height: targetH, bitsPerComponent: 8, bytesPerRow: targetW * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            return true
        }
        XCTAssertTrue(drew, "could not render leading tile strip")
        var rows: [(r: Int, g: Int, b: Int)] = []
        rows.reserveCapacity(targetH)
        for y in 0..<targetH {
            var r = 0, g = 0, b = 0
            for x in 0..<targetW {
                let offset = (y * targetW + x) * 4
                r += Int(rgba[offset])
                g += Int(rgba[offset + 1])
                b += Int(rgba[offset + 2])
            }
            rows.append((r / targetW, g / targetW, b / targetW))
        }
        return VerticalTileStrip(rows: rows)
    }

    /// Estimates the upward scroll distance `dy` (in points, `0...180`) that best aligns `before`'s rows at
    /// `sampleMinY..<sampleMaxY` onto `current`'s shifted rows.
    private func bestVerticalScrollOffset(from before: VerticalTileStrip, to current: VerticalTileStrip) -> Int {
        let startIdx = VerticalTileStrip.sampleMinY - VerticalTileStrip.originY
        let endIdx = VerticalTileStrip.sampleMaxY - VerticalTileStrip.originY
        var bestDy = 0
        var bestScore = Int.max
        for dy in 0...min(180, startIdx) {
            var score = 0
            for idx in startIdx..<endIdx {
                let a = before.rows[idx]
                let b = current.rows[idx - dy]
                score += abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
                if score >= bestScore { break }
            }
            if score < bestScore {
                bestScore = score
                bestDy = dy
            }
        }
        return bestDy
    }

    /// A 2D vertical RGB strip (`x = 24..<184`, covering both IconTiles and row title glyphs across `y = 64..<540`)
    /// for measuring larger upward scroll distances (`0...330 pt`) without 48 pt periodic aliasing when creating a
    /// row at the bottom of a full screen (#299).
    private struct DeepTileStrip {
        static let originY = 64
        static let height = 476
        static let targetWidth = 16
        static let sampleMinY = 396
        static let sampleMaxY = 524
        /// Packed RGB bytes (`height * targetWidth * 3`).
        let rgb: [UInt8]
    }

    private func captureDeepTileStrip(from image: UIImage) throws -> DeepTileStrip {
        let cgImage = try XCTUnwrap(image.cgImage, "screenshot has no CGImage")
        let scale = image.scale
        let cropX = Int((24 * scale).rounded())
        let cropW = max(1, Int((160 * scale).rounded()))
        let cropY = Int((CGFloat(DeepTileStrip.originY) * scale).rounded())
        let cropH = Int((CGFloat(DeepTileStrip.height) * scale).rounded())
        let rect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH)
        let cropped = try XCTUnwrap(cgImage.cropping(to: rect), "could not crop deep tile strip")
        let targetW = DeepTileStrip.targetWidth
        let targetH = DeepTileStrip.height
        var rgba = [UInt8](repeating: 0, count: targetW * targetH * 4)
        let drew = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let ctx = CGContext(
                      data: base, width: targetW, height: targetH, bitsPerComponent: 8, bytesPerRow: targetW * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return false }
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            return true
        }
        XCTAssertTrue(drew, "could not render deep tile strip")
        var rgb: [UInt8] = []
        rgb.reserveCapacity(targetW * targetH * 3)
        for offset in stride(from: 0, to: rgba.count, by: 4) {
            rgb.append(rgba[offset])
            rgb.append(rgba[offset + 1])
            rgb.append(rgba[offset + 2])
        }
        return DeepTileStrip(rgb: rgb)
    }

    private func bestDeepVerticalScrollOffset(from before: DeepTileStrip, to current: DeepTileStrip) -> Int {
        let startIdx = DeepTileStrip.sampleMinY - DeepTileStrip.originY
        let endIdx = DeepTileStrip.sampleMaxY - DeepTileStrip.originY
        let rowStride = DeepTileStrip.targetWidth * 3
        var bestDy = 0
        var bestScore = Int.max
        for dy in 0...startIdx {
            var score = 0
            for idx in startIdx..<endIdx {
                let aBase = idx * rowStride
                let bBase = (idx - dy) * rowStride
                for col in 0..<rowStride {
                    score += abs(Int(before.rgb[aBase + col]) - Int(current.rgb[bBase + col]))
                }
                if score >= bestScore { break }
            }
            if score < bestScore {
                bestScore = score
                bestDy = dy
            }
        }
        return bestDy
    }

    /// Detects whether the software keyboard has risen into the lower key-cap band (`y = screenHeight - 100`) by
    /// comparing pixel RGB deltas against the menu-open baseline screenshot.
    private func isKeyboardVisibleInBottomStrip(
        of image: UIImage,
        comparedTo baseline: UIImage,
        screenWidth: CGFloat,
        screenHeight: CGFloat
    ) throws -> Bool {
        let cgCurrent = try XCTUnwrap(image.cgImage, "current screenshot has no CGImage")
        let cgBase = try XCTUnwrap(baseline.cgImage, "baseline screenshot has no CGImage")
        let scale = image.scale
        let y = screenHeight - 100
        var changed = 0
        for step in 0..<8 {
            let x = 20 + CGFloat(step) * (screenWidth * 0.04)
            let a = try pixelRGB(in: cgBase, at: CGPoint(x: x, y: y), scale: scale)
            let b = try pixelRGB(in: cgCurrent, at: CGPoint(x: x, y: y), scale: scale)
            let diff = abs(Int(a.r) - Int(b.r)) + abs(Int(a.g) - Int(b.g)) + abs(Int(a.b) - Int(b.b))
            if diff > 14 {
                changed += 1
            }
        }
        return changed >= 3
    }

    /// Counts saturated blue pixels (`b > 160 && b - r > 50`) in the exterior bands strictly outside the framed
    /// `TextField`'s 2 pt focus ring (`minY - 12 ..< minY - 4` and `maxY + 4 ..< maxY + 12`) across the leading
    /// `"New list"` text span where UIKit's floating lollipop grabber circles protrude.
    private func selectionHandleBluePixels(
        around fieldFrame: CGRect,
        in image: UIImage
    ) throws -> (count: Int, samples: [String]) {
        let cgImage = try XCTUnwrap(image.cgImage, "settled screenshot has no CGImage")
        let scale = image.scale
        let minX = Int(fieldFrame.minX.rounded())
        let maxX = Int(min(fieldFrame.maxX, fieldFrame.minX + 130).rounded())
        guard maxX > minX else { return (0, []) }
        let bands: [Range<Int>] = [
            Int((fieldFrame.minY - 12).rounded())..<Int((fieldFrame.minY - 4).rounded()),
            Int((fieldFrame.maxY + 4).rounded())..<Int((fieldFrame.maxY + 12).rounded()),
        ]
        var blueCount = 0
        var samples: [String] = []
        for yRange in bands {
            for y in yRange {
                for x in stride(from: minX, to: maxX, by: 2) {
                    let px = try pixelRGB(in: cgImage, at: CGPoint(x: CGFloat(x), y: CGFloat(y)), scale: scale)
                    if Int(px.b) > 160 && Int(px.b) - Int(px.r) > 50 {
                        blueCount += 1
                        if samples.count < 8 {
                            samples.append("(\(x),\(y):\(px.r),\(px.g),\(px.b))")
                        }
                    }
                }
            }
        }
        return (blueCount, samples)
    }

    private func pixelRGB(
        in cgImage: CGImage,
        atPixel pixelPoint: CGPoint,
        named label: String
    ) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let pixelRect = CGRect(x: Int(pixelPoint.x), y: Int(pixelPoint.y), width: 1, height: 1)
        let pixel = try XCTUnwrap(cgImage.cropping(to: pixelRect), "could not crop pixel from \(label) screenshot")
        var rgba = [UInt8](repeating: 0, count: 4)
        let drew = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: 1,
                      height: 1,
                      bitsPerComponent: 8,
                      bytesPerRow: 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else {
                return false
            }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        XCTAssertTrue(drew, "could not sample pixel from \(label) screenshot")
        return (rgba[0], rgba[1], rgba[2])
    }
}
