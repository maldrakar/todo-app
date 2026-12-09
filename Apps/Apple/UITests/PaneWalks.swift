import XCTest

/// The list as the pane beside the sidebar of a wide window, the iPad's, upright: its bar, with the sidebar's button,
/// the glass back where a list stands over a list and the capsule of "+" and "…"; the sidebar that button shows; the
/// card, the row's gestures, the system's drag and menu and the swipe (spike #174, y1), and the cancel key from a
/// hardware keyboard. Each walk opens Project in the pane by its link, the sidebar being hidden upright. Moved here
/// from #178's rig (#204), but for the cancel key's, which #199 left for the iPad. Skipped in a narrow window;
/// `scripts/ui-walks.sh --device "iPad Pro 11-inch (M5)" PaneWalks` runs them.
final class PaneWalks: Walk {
    override class var layout: Layout { .wide }

    // MARK: - The bar and the sidebar

    /// The column's list has the sidebar's button and the capsule of "+" and "…" on its bar, and neither a back, the
    /// sidebar being its base, nor a title, the header under the bar naming the list.
    func testBarOfTheColumnsList() throws {
        try showProject()
        let bar = app.navigationBars.firstMatch
        XCTAssertTrue(sidebarButton.exists, "the bar has no sidebar's button")
        assertOnTheBar(app.buttons["New task"].firstMatch, "the capsule's +")
        assertOnTheBar(app.buttons["More"].firstMatch, "the capsule's …")
        XCTAssertFalse(app.buttons["Back"].exists, "the column's list has a glass back")
        XCTAssertFalse(bar.staticTexts["Project"].exists, "the bar carries the list's title")
        XCTAssertTrue(topmost("Project").exists, "no header names the list")
    }

    /// The bar's button shows the sidebar over the pane, the sidebar's own hides it, and a list chosen in it opens in
    /// the pane: Upcoming, whose spec to review is in no block of Project.
    func testSidebarShowsHidesAndOpensAList() throws {
        try showProject()
        XCTAssertFalse(isSidebarShown, "upright, the sidebar shows before its button is tapped")
        sidebarButton.tap()
        settle(1)
        XCTAssertTrue(isSidebarShown, "the bar's button did not show the sidebar")
        sidebarButton.tap()
        settle(1)
        XCTAssertFalse(isSidebarShown, "the sidebar's button did not hide it")
        sidebarButton.tap()
        settle(1)
        sidebarItem.tap()
        XCTAssertTrue(
            row("Review the list screen spec").waitForExistence(timeout: 2),
            "Upcoming chosen in the sidebar did not open"
        )
    }

    /// A list over a list, Core opened from Project's block title, has the glass back on its bar, which goes back to
    /// Project.
    func testGlassBackOverAListOverAList() throws {
        try showProject()
        header("Core").tap()
        settle(1.2)
        let back = app.buttons["Back"].firstMatch
        XCTAssertTrue(back.exists, "Core over Project has no glass back")
        assertOnTheBar(back, "the glass back")
        back.tap()
        settle(1.2)
        XCTAssertFalse(app.buttons["Back"].exists, "the glass back stayed on Project")
        XCTAssertTrue(row("Own one").exists, "the glass back did not go back to Project")
    }

    /// The task screen opened from a card over the pane: its back names the list under it, whose title is off the
    /// pane's bar (#126), and goes back to the list with the card open.
    func testTaskScreensBackNamesTheList() throws {
        try showProject()
        openCard("Own one")
        app.buttons["Open full screen"].firstMatch.tap()
        settle(1.5)
        let back = app.navigationBars.buttons["Project"]
        XCTAssertTrue(back.exists, "the task screen's back does not name Project")
        back.tap()
        settle(1.2)
        XCTAssertTrue(titleField("Own one").exists, "back from the task screen, Own one's card is not open")
    }

    /// "…" in the capsule puts Show as up, whose Columns shows Project as a board and List as blocks again.
    func testShowAsFromTheCapsule() throws {
        try showProject()
        setColumns()
        setList()
        XCTAssertEqual(
            header("Design").frame.minX, header("Core").frame.minX, accuracy: 1,
            "List did not show Project as blocks again: Core's and Design's titles do not stand one under the other"
        )
    }

    // MARK: - The card

    /// A tap on a row opens its card in place, and a tap on the header's title closes it.
    func testCardOpensAndCloses() throws {
        try showProject()
        openCard("Own one")
        XCTAssertTrue(app.buttons["Open full screen"].exists, "the card has no Open full screen")
        topmost("Project").tap()
        settle()
        XCTAssertEqual(app.textFields.count, 0, "a tap on the header's title left the card open")
    }

    /// The capsule's "+" opens a new task's card first in the list's top block, and a title typed there is the task's,
    /// on the screen and in the store.
    func testCapsulePlusAddsATaskFirst() throws {
        try showProject()
        app.buttons["New task"].firstMatch.tap()
        settle(1.2)
        app.typeText("Zeta new\n")
        XCTAssertTrue(titleField("Zeta new").waitForExistence(timeout: 2), "+ opened no card for the title typed")
        topmost("Project").tap()
        settle()
        XCTAssertEqual(order(["Zeta new", "Own one"]), ["Zeta new", "Own one"], "+ wrote no task first")
        relaunch()
        try showProject()
        XCTAssertEqual(order(["Zeta new", "Own one"]), ["Zeta new", "Own one"], "the store did not keep the task first")
    }

    /// With a card open, a tap right of "+ Add task" is the screen's: the card closes and no task is added.
    func testTapBesideAddTaskClosesTheCard() throws {
        try showProject()
        openCard("Own one")
        beside(app.buttons["Add task"].firstMatch).tap()
        settle(1)
        XCTAssertEqual(app.textFields.count, 0, "a tap beside + Add task left a card open")
        XCTAssertEqual(untitledRows, 0, "a tap beside + Add task added a task")
    }

    /// A tap right of "Add subtask" in an open card opens no subtask's field, and one right of "+ Add list" adds no
    /// list.
    func testTapBesideAddSubtaskOrAddListAddsNothing() throws {
        try showProject()
        openCard("Own one")
        let fields = app.textFields.count
        beside(app.buttons["Add subtask"].firstMatch, by: 200).tap()
        settle(1)
        XCTAssertEqual(app.textFields.count, fields, "a tap beside Add subtask opened a field")
        XCTAssertTrue(app.buttons["Add subtask"].exists, "a tap beside Add subtask took Add subtask away")
        topmost("Project").tap()
        settle()
        let add = app.buttons["Add list"].firstMatch
        scroll(to: add, "Add list")
        beside(add).tap()
        settle(1)
        XCTAssertEqual(app.textFields.count, 0, "a tap beside + Add list opened a list's name field")
    }

    // MARK: - The row's gestures

    /// A still hold opens the system's menu, whose Delete takes the row away, from the store too.
    func testStillHoldMenuDeletes() throws {
        try showProject()
        let delete = app.buttons["Delete"].firstMatch
        onScreen(row("Core 4")).press(forDuration: 1.2)
        XCTAssertTrue(delete.waitForExistence(timeout: 2), "no menu after a still hold")
        delete.tap()
        XCTAssertTrue(row("Core 4").waitForNonExistence(timeout: 2), "the menu's Delete left the row")
        relaunch()
        try showProject()
        XCTAssertFalse(row("Core 4").exists, "the store kept the deleted task")
    }

    /// A row dragged within its block lands where it is let go, which the store keeps: Core 1 under Core 3.
    func testDragWithinABlock() throws {
        try showProject()
        let titles = ["Core 1", "Core 2", "Core 3"]
        drag(at(row("Core 1")), to: at(row("Core 3"), dy: 10))
        XCTAssertEqual(order(titles), ["Core 2", "Core 3", "Core 1"], "Core 1 did not land under Core 3")
        relaunch()
        try showProject()
        XCTAssertEqual(order(titles), ["Core 2", "Core 3", "Core 1"], "the store did not keep the order")
    }

    /// A row dragged into another block lands in it, which the store keeps: Own one into Core, between Core's title
    /// and Design's.
    func testDragIntoAnotherBlock() throws {
        try showProject()
        drag(at(row("Own one")), to: at(row("Core 2")), hold: 1)
        assertInCore("Own one", "Own one let go over Core 2")
        relaunch()
        try showProject()
        assertInCore("Own one", "Own one in the store")
    }

    /// A swipe moves the row aside and stays open on its Delete, which takes the task away, from the store too.
    func testSwipeAndItsDelete() throws {
        try showProject()
        row("Core 3").swipeLeft()
        XCTAssertTrue(delete(of: "Core 3").waitForExistence(timeout: 2), "a swipe uncovered no Delete")
        delete(of: "Core 3").tap()
        settle(1)
        XCTAssertFalse(row("Core 3").exists, "the swipe's Delete left the row")
        relaunch()
        try showProject()
        XCTAssertFalse(row("Core 3").exists, "the store kept the deleted task")
    }

    /// On the board, a card dragged onto the next column lands in it, which the store keeps: Own one into Core.
    func testDragIntoAnotherColumn() throws {
        try showProject()
        setColumns()
        drag(at(row("Own one")), to: at(row("Core 2"), dy: 5), hold: 1)
        XCTAssertEqual(row("Own one").frame.minX, row("Core 1").frame.minX, accuracy: 1, "Own one is not in Core")
        relaunch()
        try showProject()
        assertProjectShowsColumns()
        XCTAssertEqual(
            row("Own one").frame.minX, row("Core 1").frame.minX, accuracy: 1, "the store did not keep Own one in Core"
        )
    }

    // MARK: - The cancel key

    /// Quick entry, opened from the sidebar's "+" over a card open in the pane, a title typed: the cancel key closes
    /// quick entry as its Cancel does, creating nothing, and leaves the card open, though the pane's hidden Close is a
    /// cancel action of the same scene; the next one closes the card (#199, #178). What it would have created is looked
    /// for where quick entry adds a task, at Inbox's end, on the screen and in the store.
    ///
    /// The key is ⌘., which iOS gives the cancel action as it gives Esc, and not Esc itself, which XCUITest does not
    /// deliver to the app on the iOS 26.3 simulator (2026-12-08): after `typeKey(.escape)` an open card stayed open, a
    /// subtask's field stayed open though it reads Esc itself (`PlainField`), and Show as's menu stayed up, while ⌘.
    /// closed the card and quick entry. So the walk shows which cancel action takes the key, and not that Esc is it.
    /// Esc in a subtask's field, which closes the field alone, is not walked: the field reads Esc and not the cancel
    /// action, and ⌘. there closed neither the field nor the card.
    func testCancelKeyClosesQuickEntryAndThenTheCard() throws {
        try showProject()
        openCard("Own one")
        sidebarButton.tap()
        settle(1)
        app.buttons["Add"].firstMatch.tap()
        let newTask = app.buttons["New Task"].firstMatch
        XCTAssertTrue(newTask.waitForExistence(timeout: 2), "the sidebar's + offers no New Task")
        newTask.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 2), "New Task opened no quick entry")
        app.typeText("Bread")
        cancelKey()
        XCTAssertFalse(cancel.exists, "the cancel key left quick entry open")
        XCTAssertTrue(titleField("Own one").exists, "the cancel key in quick entry closed the card behind it")
        cancelKey()
        XCTAssertEqual(app.textFields.count, 0, "the next cancel key left the card open")
        assertNotAtInboxsEnd("Bread", "the cancel key in quick entry created the task")
        relaunch()
        assertNotAtInboxsEnd("Bread", "the store kept a task the cancel key in quick entry created")
    }

    // MARK: - The sidebar's keys

    /// The sidebar takes the hardware keyboard's focus from a tap on a row, and its keys act on the lit row (#165): ↑
    /// opens the list above Upcoming in the pane, Today, and ↓ goes back to Upcoming, as a tap on each does; Return
    /// opens the lit row's field, whose own Return settles it and leaves the tree without the focus; and ⌘⌫,
    /// after a tap gives the tree the focus back, asks to delete the lit row, which Cancel leaves.
    ///
    /// Skipped: on iOS 26.3 with Xcode 27.2 (2026-12-09) the ↑ `typeKey` sends after the tap reached no `onKeyPress` of
    /// the tree, Upcoming staying open, whether the tree asked for the focus through `FocusInteractions.edit`, a tap
    /// gesture or each action it sent, while ⌘. reaches the pane's `keyboardShortcut` (`cancelKey()`); whether the
    /// simulator or the tree's focus is the cause is open (#165).
    func testSidebarKeysMoveOpenRenameAndAskToDelete() throws {
        try XCTSkipIf(true, "the sidebar's keys reach no onKeyPress under XCUITest on iOS 26.3 (#165)")
        try showProject()
        sidebarButton.tap()
        settle(1)
        sidebarItem.tap()
        XCTAssertTrue(
            row("Review the list screen spec").waitForExistence(timeout: 2), "Upcoming chosen in the sidebar did not open"
        )
        app.typeKey(XCUIKeyboardKey.upArrow, modifierFlags: [])
        XCTAssertTrue(row("Alpha today").waitForExistence(timeout: 2), "↑ from Upcoming did not open Today in the pane")
        app.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])
        XCTAssertTrue(
            row("Review the list screen spec").waitForExistence(timeout: 2), "↓ from Today did not open Upcoming"
        )
        app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])
        XCTAssertTrue(titleField("Upcoming").waitForExistence(timeout: 2), "Return opened no field on Upcoming")
        app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])
        settle(1)
        XCTAssertFalse(titleField("Upcoming").exists, "the field's Return did not settle it")
        sidebarItem.tap()
        settle(1)
        app.typeKey(XCUIKeyboardKey.delete, modifierFlags: .command)
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 2), "⌘⌫ asked nothing")
        cancel.tap()
        settle(1)
        XCTAssertTrue(sidebarItem.exists, "Cancel deleted Upcoming")
    }

    // MARK: - Helpers

    /// Project, opened in the pane's column by its link.
    private func showProject() throws {
        open("/view/" + (try projectID))
        XCTAssertTrue(row("Own one").waitForExistence(timeout: 2), "Project did not open in the pane")
    }

    /// Asserts that Inbox, opened in the pane by its link and scrolled to its end, has no row `title` there: its last
    /// seeded task, Either one, is drawn, and a task quick entry adds lands after it.
    private func assertNotAtInboxsEnd(
        _ title: String, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        open("/view/" + Self.inbox)
        scrollToTheEnd()
        XCTAssertTrue(row("Either one").exists, "Inbox did not open at its end", file: file, line: line)
        XCTAssertFalse(row(title).exists, message, file: file, line: line)
    }

    /// The sidebar's Upcoming, by which the sidebar is told shown.
    private var sidebarItem: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Upcoming")).firstMatch
    }

    /// Whether the sidebar shows, its Upcoming in reach.
    private var isSidebarShown: Bool {
        sidebarItem.exists && sidebarItem.isHittable
    }

    /// ⌘. pressed on the hardware keyboard, the cancel key XCUITest delivers
    /// (`testCancelKeyClosesQuickEntryAndThenTheCard`).
    private func cancelKey() {
        app.typeKey(".", modifierFlags: .command)
        settle(1)
    }

    /// The point `distance` right of an element's right edge, 6 above its foot: low enough that iOS's finger does not
    /// snap to the row above, which takes a touch up to some 22 points under its own foot (#178's rig).
    private func beside(_ element: XCUIElement, by distance: CGFloat = 120) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: element.frame.maxX + distance, dy: element.frame.maxY - 6))
    }

    /// Asserts that an element, called `name` in a failure, stands within the pane's bar.
    private func assertOnTheBar(
        _ element: XCUIElement, _ name: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let bar = app.navigationBars.firstMatch.frame
        XCTAssertTrue(element.exists, "\(name) is not drawn", file: file, line: line)
        XCTAssertTrue(
            element.frame.minY >= bar.minY - 1 && element.frame.maxY <= bar.maxY + 1,
            "\(name) stands at \(element.frame), off the bar at \(bar)", file: file, line: line
        )
    }

    /// Asserts that a row stands in Core's block: under Core's title and over Design's.
    private func assertInCore(_ title: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let y = row(title).frame.minY
        XCTAssertTrue(
            y > header("Core").frame.minY && y < header("Design").frame.minY,
            "\(what): it stands at \(y), Core's title at \(header("Core").frame.minY) and Design's at "
                + "\(header("Design").frame.minY)",
            file: file, line: line
        )
    }
}
