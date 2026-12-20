// Apps/Apple/Tests/TodoAppleUITests/ListsScreenEditTests.swift
import AppKit
import FeatureModule
import Observation
import SwiftUI
import TaskViewListFeature
import Testing
import TodoCore
import WestronUI
@testable import TodoAppleUI

// The Lists screen's edit mode and name fields built from `WestronUI` (#270), end to end in the process: the narrow
// window's `ListsScreen` over a real `TaskViewList` with a phone's edit mode, in a window off the screen that never
// becomes key, keys given through `sendEvent`.

extension TypingInAWindow {
    /// In edit mode a tap on a list's row opens its westron name field, "List name", with the caret in it and its text
    /// selected, so the letters typed replace the name, and Return keeps it; Done then leaves edit mode.
    @Test func anEditModeTapOpensTheListsFieldAndTypingReplacesItsName() async throws {
        let screen = try ListsScreenWindow()
        defer { screen.close() }
        await screen.send(.editMenuItemChosen)
        #expect(screen.textField(placeholder: "List name") == nil, "no field is open in edit mode at first")

        await screen.send(.rowSelected(BuiltInTaskViews.today))
        let field = try #require(screen.textField(placeholder: "List name"), "the tap opened the westron field")
        #expect(screen.fieldHasTheCaret(field), "the field opened with the caret in it")
        #expect(field.stringValue == "Today")

        for (code, letter) in [(UInt16(45), "n"), (0, "a"), (46, "m"), (14, "e"), (2, "d")] {
            await screen.key(code, letter)
        }
        #expect(screen.model.browsing.items.contains { item in
            if case .listField(let list) = item.kind { return list.field.text == "named" }
            return false
        }, "the letters replaced the selected name instead of adding to it")
        await screen.key(36, "\r")
        #expect(screen.model.renaming == nil)
        #expect(screen.title(of: BuiltInTaskViews.today) == "named")
        #expect(screen.model.isEditing, "Return keeps edit mode")

        await screen.send(.doneButtonTapped)
        #expect(!screen.model.isEditing)
    }

    /// An empty list name is refused: the field stays open with the caret in it and the sentence under it, which the
    /// status line does not repeat, and Done keeps edit mode while it is refused.
    @Test func anEmptyListNameKeepsTheFieldOpenAndFocusedWithTheRefusalUnderIt() async throws {
        let screen = try ListsScreenWindow()
        defer { screen.close() }
        await screen.send(.editMenuItemChosen)
        await screen.send(.rowSelected(BuiltInTaskViews.today))
        let field = try #require(screen.textField(placeholder: "List name"))
        await screen.key(51, "\u{7F}")
        #expect(field.stringValue == "", "Delete emptied the selected name; this is the setup")
        await screen.key(36, "\r")

        #expect(screen.model.renaming == BuiltInTaskViews.today, "the refused field stays open")
        #expect(screen.model.problem == "A title cannot be empty.")
        #expect(screen.model.browsing.problem == nil, "the status line does not repeat the refusal")
        let refused = try #require(screen.textField(placeholder: "List name"), "the refused field is still drawn")
        #expect(screen.fieldHasTheCaret(refused), "the refused field keeps the caret")

        await screen.send(.doneButtonTapped)
        #expect(screen.model.isEditing, "Done keeps edit mode while the name is refused")
        #expect(screen.model.renaming == BuiltInTaskViews.today)

        for (code, letter) in [(UInt16(45), "n"), (0, "a")] {
            await screen.key(code, letter)
        }
        await screen.send(.doneButtonTapped)
        #expect(!screen.model.isEditing, "Done keeps a valid name and leaves edit mode")
        #expect(screen.title(of: BuiltInTaskViews.today) == "na")
    }

    /// A new area opens its westron field, "AREA" its placeholder, empty and focused, keeping the same field and caret
    /// after `.listRowAnimatesInsertion` settles (under both normal motion and Reduce Motion); Return leaves the area
    /// unnamed, which an area may be, and says nothing. A tap on a named area in edit mode opens its field on the name
    /// as it is stored.
    @Test func anAreasFieldLeftEmptyLeavesTheAreaUnnamed() async throws {
        do {
            let screen = try ListsScreenWindow(area: "Work")
            defer { screen.close() }
            await screen.send(.editMenuItemChosen)
            await screen.send(.newAreaMenuItemChosen)
            let field = try #require(screen.textField(placeholder: "AREA"), "the new area's westron field is open")
            #expect(field.stringValue == "")
            #expect(screen.fieldHasTheCaret(field), "the new area's field opened with the caret in it")
            // Pump past the full 0.85 s `.listRowAnimatesInsertion` settle window before Return so settle cannot drop focus.
            await screen.pump(turns: 45)
            let settledField = try #require(screen.textField(placeholder: "AREA"), "the new area's field stayed open after settle")
            #expect(ObjectIdentifier(settledField) == ObjectIdentifier(field), "the new area's field kept its view identity across settle")
            #expect(screen.fieldHasTheCaret(settledField), "the new area's field kept the caret after insertion settled")
            await screen.key(36, "\r")
            #expect(screen.model.renaming == nil)
            #expect(screen.model.problem == nil)
            #expect(screen.textField(placeholder: "AREA") == nil)

            await screen.send(.rowSelected(screen.area))
            let named = try #require(screen.textField(placeholder: "AREA"), "the tap opened the area's field")
            #expect(named.stringValue == "Work", "the field holds the stored name, not its capitals")
        }

        // Verify the Reduce Motion insertion path settles without dropping focus before Return as well.
        do {
            let reducedScreen = try ListsScreenWindow(area: "Work", reduceMotion: true)
            defer { reducedScreen.close() }
            await reducedScreen.send(.editMenuItemChosen)
            await reducedScreen.send(.newAreaMenuItemChosen)
            let reducedField = try #require(reducedScreen.textField(placeholder: "AREA"), "the reduced-motion area field opened")
            #expect(reducedScreen.fieldHasTheCaret(reducedField), "the reduced-motion area field opened with the caret")
            await reducedScreen.pump(turns: 15)
            let reducedSettled = try #require(reducedScreen.textField(placeholder: "AREA"), "the reduced-motion area field stayed open")
            #expect(reducedScreen.fieldHasTheCaret(reducedSettled), "the reduced-motion area field kept the caret after settle")
            await reducedScreen.key(36, "\r")
            #expect(reducedScreen.model.renaming == nil)
            #expect(reducedScreen.textField(placeholder: "AREA") == nil)
        }
    }

    /// The refusal of an empty name stands under the list's framed field, which the row grows down for, and the field
    /// keeps its tile and its width: the row with the sentence is taller than the row without it by at least a line.
    @Test func theRefusalStandsUnderTheListsField() throws {
        let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
        let module = try TaskViewList(
            store: store, route: .init(list: nil), width: .narrow, day: testDay,
            capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
        )
        func field() -> TaskViewList.Model.Browsing.ListField? {
            for item in module.model.browsing.items {
                if case .listField(let list) = item.kind { return list }
            }
            return nil
        }
        _ = module.send(.action(.renameMenuItemChosen(BuiltInTaskViews.today)))
        let open = try #require(field())
        _ = module.send(.action(.titleFieldChanged("")))
        _ = module.send(.action(.titleFieldSubmitted))
        let refused = try #require(field())
        #expect(refused.error == "A title cannot be empty.")

        func height(_ list: TaskViewList.Model.Browsing.ListField) -> CGFloat {
            let hosting = NSHostingView(rootView: ListsListNameRow(list, send: { _ in }).frame(width: 392))
            hosting.layoutSubtreeIfNeeded()
            return hosting.fittingSize.height
        }
        let plain = height(open)
        let withRefusal = height(refused)
        #expect(withRefusal >= plain + 10, "the refusal did not grow the row under the field: \(plain) → \(withRefusal)")
    }

    /// Renaming an existing list and area through persistent row identity (`.list` → `.listField` → `.list`, repeated
    /// re-entry with empty-name refusal and cancel, and `.area` → `.areaField` → `.area`) commits immediately on exit,
    /// retains `TypedText` (#250) and refusal focus (#248), and keeps `IconTile` X alignment across `animateFromRow`
    /// states (#287).
    @Test func existingRowRenameEnterAndExitTransitionsPreserveAlignmentRefusalAndTypedText() async throws {
        let screen = try ListsScreenWindow(area: "Work")
        defer { screen.close() }

        // 1. Existing list rename while browsing: .list → .listField → .list on submit.
        await screen.send(.renameMenuItemChosen(BuiltInTaskViews.today))
        let firstField = try #require(screen.textField(placeholder: "List name"), "context rename opened the field")
        #expect(screen.fieldHasTheCaret(firstField), "the field opened focused")
        #expect(firstField.stringValue == "Today")
        for (code, letter) in [(UInt16(15), "r"), (14, "e"), (45, "n"), (0, "a"), (46, "m"), (14, "e"), (2, "d")] {
            await screen.key(code, letter)
        }
        await screen.key(36, "\r")
        #expect(screen.model.renaming == nil)
        #expect(screen.textField(placeholder: "List name") == nil, "the field closed cleanly on submit")
        #expect(screen.title(of: BuiltInTaskViews.today) == "renamed", "committed title is live immediately on exit")

        // 2. Repeated re-entry on the same persistent row: empty-name refusal stays focused, Esc cancels cleanly.
        await screen.send(.renameMenuItemChosen(BuiltInTaskViews.today))
        let secondField = try #require(screen.textField(placeholder: "List name"), "re-entering rename opened the field")
        #expect(screen.fieldHasTheCaret(secondField), "re-entered field took focus")
        await screen.key(51, "\u{7F}")
        await screen.key(36, "\r")
        #expect(screen.model.renaming == BuiltInTaskViews.today, "empty name kept the field open")
        let refusedField = try #require(screen.textField(placeholder: "List name"))
        #expect(screen.fieldHasTheCaret(refusedField), "refusal kept the caret in the field")
        await screen.key(53, "\u{1B}")
        #expect(screen.model.renaming == nil)
        #expect(screen.textField(placeholder: "List name") == nil)
        #expect(screen.title(of: BuiltInTaskViews.today) == "renamed", "Esc restored the prior title")

        // 3. Existing area rename while browsing: .area → .areaField → .area on submit.
        await screen.send(.renameMenuItemChosen(screen.area))
        let areaField = try #require(screen.textField(placeholder: "AREA"), "area rename opened the inline field")
        #expect(screen.fieldHasTheCaret(areaField))
        #expect(areaField.stringValue == "Work")
        for (code, letter) in [(UInt16(4), "h"), (31, "o"), (46, "m"), (14, "e")] {
            await screen.key(code, letter)
        }
        await screen.key(36, "\r")
        #expect(screen.model.renaming == nil)
        #expect(screen.textField(placeholder: "AREA") == nil)
        #expect(screen.model.browsing.items.contains { item in
            if item.id == screen.area, case .area(let rule) = item.kind { return rule.label == "HOME" }
            return false
        }, "committed area label is live immediately on exit")

        // 4. `ListsListNameRow(animateFromRow: true)` matches `WestronUI.ListRow`'s `IconTile` leading X, and its
        //    resting text field matches `WestronUI`'s `.textFieldStyle(.framed)` leading text X (`.space250` parity).
        await screen.send(.renameMenuItemChosen(BuiltInTaskViews.today))
        let listField = try #require(screen.model.browsing.items.lazy.compactMap { item -> TaskViewList.Model.Browsing.ListField? in
            if item.id == BuiltInTaskViews.today, case .listField(let field) = item.kind { return field }
            return nil
        }.first)
        func renderTileX(of view: some View) throws -> Int {
            let pic = try Picture(
                rendering: view
                    .listRowPinsTrailing()
                    .disclosureAlignsLeaves()
                    .disclosureGroupStyle(.chevron)
                    .frame(width: 376, alignment: .leading)
                    .padding(.vertical, 8)
                    .background(.background.canvas)
                    .environment(\.colorScheme, .light),
                width: 376,
                height: 60
            )
            return try #require(pic.leadingChromaticX(y: 4..<56))
        }
        let listRowTileX = try renderTileX(of: WestronUI.ListRow(level: listField.level, action: {}) {
            Text("renamed")
        } leading: {
            IconTile(listField.icon).category(listField.category)
        })
        let animatedFieldTileX = try renderTileX(of: ListsListNameRow(listField, animateFromRow: true, send: { _ in }))
        #expect(
            abs(animatedFieldTileX - listRowTileX) <= 1,
            "ListsListNameRow(animateFromRow: true) IconTile X (\(animatedFieldTileX)) drifted from ListRow (\(listRowTileX))"
        )

        func hostedTextFieldMinX(of view: some View) throws -> CGFloat {
            let window = NSWindow(
                contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 80), styleMask: [.borderless],
                backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: view.frame(width: 392))
            window.orderFront(nil)
            defer { window.close() }
            for _ in 0..<10 {
                window.contentView?.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            var stack: [NSView] = window.contentView.map { [$0] } ?? []
            while let view = stack.popLast() {
                if let field = view as? NSTextField, field.isEditable {
                    return field.convert(field.bounds, to: nil).minX
                }
                stack.append(contentsOf: view.subviews)
            }
            throw CocoaError(.fileNoSuchFile)
        }
        let westronReferenceRow = ListsRowSpacingReader { spacing in
            HStack(alignment: .firstTextBaseline, spacing: spacing.gap) {
                IconTile(listField.icon)
                    .category(listField.category)
                    .textRole(.body.regular)
                TextField(
                    listField.field.accessibilityLabel,
                    text: .constant(listField.field.text),
                    prompt: Text(listField.field.placeholder)
                )
                .textFieldStyle(.framed)
                .frame(minWidth: .size.target.minimum)
            }
            .padding(.leading, spacing.padding + CGFloat(listField.level) * spacing.indent)
            .padding(.trailing, spacing.padding)
            .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
        }
        let fieldTextX = try hostedTextFieldMinX(of: ListsListNameRow(listField, send: { _ in }))
        let westronTextX = try hostedTextFieldMinX(of: westronReferenceRow)
        #expect(
            abs(fieldTextX - westronTextX) <= 1,
            "resting ListsListNameRow text minX (\(fieldTextX)) drifted from WestronUI .framed (\(westronTextX))"
        )
    }
}

/// The narrow window's Lists screen over a real module with a phone's edit mode, in an off-screen window.
@MainActor @Observable private final class ListsScreenWindow {
    @ObservationIgnored private let module: TaskViewList
    @ObservationIgnored private let window: NSWindow
    @ObservationIgnored let area: ViewID
    @ObservationIgnored private let reduceMotion: Bool?
    private(set) var model: TaskViewList.Model

    init(area title: String = "", reduceMotion: Bool? = nil) throws {
        self.reduceMotion = reduceMotion
        let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
        area = try store.createView(NewTaskView(title: title, kind: .area))
        _ = try store.createView(NewTaskView(title: "Home", parent: area))
        module = try TaskViewList(
            store: store, route: .init(list: nil), width: .narrow, day: testDay,
            capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
        )
        model = module.model
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 700), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HarnessView(screen: self))
        window.orderFront(nil)
        settleTheRunLoop()
    }

    func close() {
        window.close()
    }

    func pump(turns: Int) async {
        for _ in 0..<turns {
            turnRunLoopOnce()
            await Task.yield()
        }
    }

    private func turnRunLoopOnce() {
        RunLoop.main.run(until: Date.now.addingTimeInterval(0.02))
    }

    /// Sends an action as the screen does, and lets the window draw what it opened.
    func send(_ action: TaskViewList.UserAction) async {
        receive(action)
        await settleTheRunLoopAndTheMainQueue()
    }

    /// What the screen's view sends.
    func receive(_ action: TaskViewList.UserAction) {
        _ = module.send(.action(action))
        model = module.model
    }

    /// A key pressed and let go, its code and its characters as AppKit gives them.
    func key(_ code: UInt16, _ characters: String) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            )!)
        }
        await settleTheRunLoopAndTheMainQueue()
    }

    /// The title of a list's row, and nil when none holds the view.
    func title(of id: ViewID) -> String? {
        for item in model.browsing.items where item.id == id {
            if case .list(let list) = item.kind { return list.title }
        }
        return nil
    }

    /// The editable text field drawn with the placeholder, and nil when none is.
    func textField(placeholder: String) -> NSTextField? {
        guard let root = window.contentView else { return nil }
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if let field = view as? NSTextField, field.isEditable, field.placeholderString == placeholder {
                return field
            }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }

    /// Whether the window's caret is in the field: its field editor is the window's first responder.
    func fieldHasTheCaret(_ field: NSTextField) -> Bool {
        (window.firstResponder as? NSText)?.delegate === field
    }

    private struct HarnessView: View {
        let screen: ListsScreenWindow

        var body: some View {
            ListsScreen(model: screen.model, send: screen.receive)
                .frame(width: 392, height: 700)
                .environment(\.listsReduceMotionOverride, screen.reduceMotion)
        }
    }
}

// The edit mode's rows as they are drawn (#270, the review of PR #272): the area's rule across its row, the grips in the
// decorative icon's ink, and the frames the drag reads, measured on the rows and not on the gaps above them.

/// The edit mode's model of a store with a named area and an unnamed one, each with a list.
@MainActor private func editModeModule() throws -> (module: TaskViewList, work: ViewID) {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    _ = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    _ = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))
    return (module, work)
}

/// In edit mode each area's row draws its labelled rule's line across the row to the grip, "WORK" and the unnamed
/// "AREA" alike: two thin lines cross the middle of the screen, where a list's row draws only words.
@MainActor
@Test func theAreaRowsRuleCrossesTheRowToTheGrip() throws {
    let (module, _) = try editModeModule()
    let picture = try Picture(of: ListsScreen(model: module.model, send: { _ in }), width: 392, height: 700)
    let lines = picture.thinLines(across: 140..<320)
    #expect(lines.count == 2, "the two area rows drew \(lines.count) lines across their middle: \(lines)")
}

/// The lifted area's card draws its rule across the card to the grip, though the tree it is carried over pins its rows'
/// trailing ends; the lifted list's card draws its grip in the decorative icon's ink, softer than its title.
@MainActor
@Test func theLiftedCardsRuleCrossesTheCardAndItsGripIsSoft() throws {
    let (module, work) = try editModeModule()
    let items = module.model.browsing.items
    let area = try #require(items.first { $0.id == work })
    let areaCard = try Picture(
        of: ListsDragCard(kind: area.kind).listRowPinsTrailing().padding(.vertical, 20), width: 392, height: 100
    )
    let lines = areaCard.thinLines(across: 140..<320)
    #expect(lines.count == 1, "the lifted area's card drew \(lines.count) lines across its middle: \(lines)")

    let home = try #require(items.first { item in
        if case .list(let list) = item.kind { return list.title == "Home" }
        return false
    })
    let listCard = try Picture(
        of: ListsDragCard(kind: home.kind).listRowPinsTrailing().padding(16), width: 392, height: 76
    )
    // Inside the card, left of the tile, and the card's middle rows, clear of its rounded corners and its shadow.
    let ground = (x: 20, y: 38)
    let title = listCard.strongestInk(x: 56..<200, y: 30..<46, against: ground)
    let grip = listCard.strongestInk(x: 300..<370, y: 30..<46, against: ground)
    #expect(grip > 0, "the card drew its grip")
    #expect(grip * 10 < title * 8, "the card's grip is drawn as strongly as its title: \(grip) against \(title)")
}

/// In edit mode every row's grip is drawn in `icon.tertiary`, the decorative icon's ink, softer than the titles' ink.
@MainActor
@Test func theEditModesGripsAreDrawnInTheDecorativeIconsInk() throws {
    let (module, _) = try editModeModule()
    let picture = try Picture(of: ListsScreen(model: module.model, send: { _ in }), width: 392, height: 700)
    let ground = (x: 2, y: 2)
    let title = picture.strongestInk(x: 56..<200, y: 0..<700, against: ground)
    let grip = picture.strongestInk(x: 300..<360, y: 0..<700, against: ground)
    #expect(grip > 0, "the rows drew their grips")
    #expect(grip * 10 < title * 8, "the grips are drawn as strongly as the titles: \(grip) against \(title)")
}

/// The frame the drag reads for an area's row is the row itself and not the gap above it: a press in the gap lifts
/// nothing, and a press on the row holds the card as far below its top as the finger is below the row's top.
@MainActor
@Test func anAreaRowLiftsByItsRowAndNotByTheGapAboveIt() throws {
    let (module, work) = try editModeModule()
    let geometry = ListsBrowsingDrag.Geometry()
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 700), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(
        rootView: ListsBrowsingView(browsing: module.model.browsing, send: { _ in }, geometry: geometry)
            .frame(width: 392, height: 700)
    )
    window.orderFront(nil)
    defer { window.close() }
    for _ in 0..<10 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }

    let above = try #require(geometry.frames[BuiltInTaskViews.trash], "Trash, the row above Work, reported its frame")
    #expect(geometry.frames[work] != nil, "Work's row reported its frame")
    let entries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    func lift(at y: CGFloat) -> ListsBrowsingDrag? {
        ListsBrowsingDrag.after(
            .began(CGPoint(x: 100, y: y)), from: nil, among: entries, frames: geometry.frames, indent: .space300
        ).drag
    }

    let gap = lift(at: above.maxY + CGFloat.space.betweenGroups / 2)
    #expect(gap == nil, "a press in the gap above Work lifted \(String(describing: gap?.id))")

    let rowTop = above.maxY + CGFloat.space.betweenGroups
    let lifted = try #require(lift(at: rowTop + 10), "a press on Work's row lifts it")
    #expect(lifted.id == work)
    #expect(abs(lifted.grabOffset - 10) < 1, "the card stands \(lifted.grabOffset - 10) pt off the finger")
}

/// A long area name scrolls inside its field: the field stays inside its row and leaves the row's line on the screen.
@MainActor
@Test func aLongAreaNameStaysInsideItsRow() throws {
    let (module, work) = try editModeModule()
    _ = module.send(.action(.rowSelected(work)))
    _ = module.send(.action(.titleFieldChanged(String(repeating: "Quarterly planning ", count: 6))))
    let field = try #require(module.model.browsing.items.lazy.compactMap { item in
        if case .areaField(let field) = item.kind { return field }
        return nil
    }.first, "Work's field is open")
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 80), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: ListsAreaNameLine(field, send: { _ in }).frame(width: 392))
    window.orderFront(nil)
    defer { window.close() }
    for _ in 0..<10 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    var views: [NSView] = window.contentView.map { [$0] } ?? []
    var drawn: NSTextField?
    while let view = views.popLast() {
        if let found = view as? NSTextField, found.isEditable, found.placeholderString == "AREA" { drawn = found }
        views.append(contentsOf: view.subviews)
    }
    let textField = try #require(drawn, "the area's field is drawn")
    let frame = textField.convert(textField.bounds, to: nil)
    #expect(
        frame.maxX <= 392 - CGFloat.size.target.minimum,
        "the long name's field reaches \(frame.maxX) pt of the 392 pt row and leaves no line beside it"
    )
}

@MainActor @Observable private final class LiveBrowsingState {
    var browsing: TaskViewList.Model.Browsing
    let geometry = ListsBrowsingDrag.Geometry()
    init(_ browsing: TaskViewList.Model.Browsing) { self.browsing = browsing }
}

private struct LiveBrowsingHost: View {
    let state: LiveBrowsingState
    var body: some View {
        ListsBrowsingView(browsing: state.browsing, send: { _ in }, geometry: state.geometry)
            .frame(width: 392, height: 700)
            .transaction { $0.animation = nil }
    }
}

/// Toggling a list between `.list` and `.listField` keeps its `IconTile` at the same leading X (both in a leaf-only
/// tree and in a tree with `DisclosureGroup` branches, at level 0 and level 1) and keeps the row's vertical frame
/// steady; toggling `browsing` ↔ `edit` ↔ `.areaField` keeps named and unnamed areas and the rows beneath them at the
/// same vertical position without jumping (#275).
@MainActor
@Test func inlineRenameAndEditModeTransitionsDoNotJumpRows() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let design = try store.createView(NewTaskView(title: "Design", parent: projects, color: .violet, icon: "wrench"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let home = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )

    let state = LiveBrowsingState(module.model.browsing)
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 700), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    let hosting = NSHostingView(rootView: LiveBrowsingHost(state: state))
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.close() }

    func frames(for browsing: TaskViewList.Model.Browsing) -> [ViewID: CGRect] {
        state.browsing = browsing
        for _ in 0..<10 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return state.geometry.frames
    }

    // 1. Browsing vs Edit: named and unnamed areas, and rows below them, must not jump vertically.
    let browsingFrames = frames(for: module.model.browsing)
    _ = module.send(.action(.editMenuItemChosen))
    let editFrames = frames(for: module.model.browsing)

    for (name, id) in [("Projects (below named area)", projects), ("Home (below unnamed area)", home)] {
        let browsingFrame = try #require(browsingFrames[id])
        let editFrame = try #require(editFrames[id])
        #expect(
            abs(editFrame.minY - browsingFrame.minY) <= 1,
            "\(name) jumped vertically between browsing (\(browsingFrame.minY)) and edit (\(editFrame.minY))"
        )
    }

    // 2. Edit area row vs Area name field: rows below stay put.
    _ = module.send(.action(.rowSelected(work)))
    let areaFieldFrames = frames(for: module.model.browsing)
    let projectsInEdit = try #require(editFrames[projects])
    let projectsInAreaField = try #require(areaFieldFrames[projects])
    #expect(
        abs(projectsInAreaField.minY - projectsInEdit.minY) <= 1,
        "Projects jumped vertically when opening Work's area field: \(projectsInEdit.minY) → \(projectsInAreaField.minY)"
    )
    _ = module.send(.action(.titleFieldCancelled))

    // 3. List row vs List name field: row minY stays steady and IconTile leading X matches at level 0 and level 1,
    //    both in a tree with DisclosureGroup branches and in a leaf-only tree.
    func iconTileLeadingX(of view: some View) throws -> Int {
        let pic = try Picture(
            rendering: view
                .listRowPinsTrailing()
                .disclosureAlignsLeaves()
                .disclosureGroupStyle(.chevron)
                .frame(width: 376, alignment: .leading)
                .padding(.vertical, 8)
                .background(.background.canvas)
                .environment(\.colorScheme, .light),
            width: 376,
            height: 60
        )
        return try #require(pic.leadingChromaticX(y: 4..<56), "rendered row drew no chromatic IconTile")
    }

    for (name, id, level, hasBranch) in [
        ("Projects (level 0 branch)", projects, 0, true),
        ("Design (level 1 leaf)", design, 1, false),
        ("Home (level 0 leaf)", home, 0, false),
    ] {
        let listFrame = try #require(editFrames[id])
        let order = module.model.browsing.items.map(\.id)
        let next = order.firstIndex(of: id).flatMap { order.indices.contains($0 + 1) ? order[$0 + 1] : nil }
        _ = module.send(.action(.rowSelected(id)))
        let fieldFrames = frames(for: module.model.browsing)
        let fieldFrame = try #require(fieldFrames[id])
        #expect(
            abs(fieldFrame.minY - listFrame.minY) <= 1,
            "\(name) shifted vertically on .list → .listField: \(listFrame.minY) → \(fieldFrame.minY)"
        )
        if let next {
            let nextBefore = try #require(editFrames[next], "the row after \(name) reported its frame")
            let nextAfter = try #require(fieldFrames[next], "the row after \(name) reported its frame in the field's turn")
            // On the Mac a `ListRow` is 28 pt high and the framed field's row, `size.control.m` and `.space50` above and
            // below, about 40 pt, so the rows under it move down; on iOS both are 44 pt (#275).
            withKnownIssue("the Mac's framed field row is taller than its 28 pt ListRow") {
                #expect(
                    abs(nextAfter.minY - nextBefore.minY) <= 1,
                    "the row after \(name) shifted vertically on .list → .listField: \(nextBefore.minY) → \(nextAfter.minY)"
                )
            }
        }

        let fieldModel = try #require(module.model.browsing.items.lazy.compactMap { item -> TaskViewList.Model.Browsing.ListField? in
            if item.id == id, case .listField(let f) = item.kind { return f }
            return nil
        }.first)

        let listRowView = Group {
            if hasBranch {
                DisclosureGroup(isExpanded: .constant(true)) {
                    EmptyView()
                } label: {
                    WestronUI.ListRow(level: level, action: {}) {
                        Text(name)
                    } leading: {
                        IconTile(fieldModel.icon).category(fieldModel.category)
                    } trailing: {
                        WestronUI.Icon(.grip).foregroundStyle(.icon.tertiary)
                    }
                }
            } else {
                WestronUI.ListRow(level: level, action: {}) {
                    Text(name)
                } leading: {
                    IconTile(fieldModel.icon).category(fieldModel.category)
                } trailing: {
                    WestronUI.Icon(.grip).foregroundStyle(.icon.tertiary)
                }
            }
        }
        let listTileX = try iconTileLeadingX(of: listRowView)
        let fieldTileX = try iconTileLeadingX(of: ListsListNameRow(fieldModel, send: { _ in }))
        #expect(
            abs(fieldTileX - listTileX) <= 1,
            "\(name) IconTile shifted horizontally on .list → .listField: \(listTileX) → \(fieldTileX)"
        )
        _ = module.send(.action(.titleFieldCancelled))
    }
}

// The grip's immediate drag on the rows as `ListRow` lays them out (#275): its target follows where the grip is drawn,
// right to left, under the title at the accessibility text sizes, and pinned or not in a tree wider than the screen.

/// The edit mode's model of a store with an area, Work, holding a branch, Projects over Design, and a leaf, Home, and,
/// when `longTitle` is given, a list at the root under that title, which widens the tree past the screen.
@MainActor private func gripModule(
    longTitle: String? = nil
) throws -> (module: TaskViewList, work: ViewID, projects: ViewID, home: ViewID, long: ViewID?) {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let long = try longTitle.map { try store.createView(NewTaskView(title: $0)) }
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    _ = try store.createView(NewTaskView(title: "Design", parent: projects, color: .violet, icon: "wrench"))
    let home = try store.createView(NewTaskView(title: "Home", parent: work, color: .orange, icon: "house"))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))
    return (module, work, projects, home, long)
}

/// The geometry the Lists screen's rows report, drawn 392 pt wide in a window off the screen, in the layout direction
/// and at the text size, scrolled sideways to `scrolledSideways` where it is given.
@MainActor private func renderedGeometry(
    of browsing: TaskViewList.Model.Browsing, height: CGFloat = 700,
    layoutDirection: LayoutDirection = .leftToRight, dynamicTypeSize: DynamicTypeSize = .large,
    scrolledSideways: CGFloat? = nil
) -> ListsBrowsingDrag.Geometry {
    let geometry = ListsBrowsingDrag.Geometry()
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: height), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(
        rootView: ListsBrowsingView(browsing: browsing, send: { _ in }, geometry: geometry)
            .frame(width: 392, height: height)
            .environment(\.layoutDirection, layoutDirection)
            .environment(\.dynamicTypeSize, dynamicTypeSize)
    )
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.close() }
    func settle() {
        for _ in 0..<10 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
    settle()
    if let scrolledSideways {
        var views: [NSView] = [hosting]
        while let view = views.popLast() {
            if let scrollView = view as? NSScrollView {
                let clip = scrollView.contentView
                clip.scroll(to: NSPoint(x: scrolledSideways, y: clip.bounds.origin.y))
                scrollView.reflectScrolledClipView(clip)
                break
            }
            views.append(contentsOf: view.subviews)
        }
        settle()
    }
    return geometry
}

/// Whether a press at the point starts the grip's immediate drag, by what the rows reported.
@MainActor private func hitsGrip(
    _ point: CGPoint, of browsing: TaskViewList.Model.Browsing, in geometry: ListsBrowsingDrag.Geometry,
    layoutDirection: LayoutDirection = .leftToRight
) -> Bool {
    ListsBrowsingDrag.isInGripTarget(
        point, among: ListsBrowsingDrag.entries(of: browsing.items), frames: geometry.frames,
        gripFrames: geometry.gripFrames(in: layoutDirection), layoutDirection: layoutDirection,
        minimumTarget: .size.target.minimum
    )
}

/// Left to right and right to left, a press on a row's grip, where `ListRow` draws it, starts the drag, and a press on
/// the row's tile and title, at its other end, does not; nor does one beside a branch's chevron, next to its grip.
@MainActor
@Test func theGripsTargetFollowsTheGripInEitherLayoutDirection() throws {
    let (module, _, projects, home, _) = try gripModule()
    let browsing = module.model.browsing
    for direction in [LayoutDirection.leftToRight, .rightToLeft] {
        let geometry = renderedGeometry(of: browsing, layoutDirection: direction)
        let mirrored = direction == .rightToLeft
        func hits(_ point: CGPoint) -> Bool {
            hitsGrip(point, of: browsing, in: geometry, layoutDirection: direction)
        }
        for (name, id) in [("Home", home), ("Projects", projects)] {
            let row = try #require(geometry.frames[id], "\(name) reported its row (\(direction))")
            let grip = try #require(geometry.gripFrames(in: direction)[id], "\(name) reported its grip (\(direction))")
            #expect(
                mirrored ? grip.maxX < row.midX : grip.minX > row.midX,
                "\(name)'s grip is drawn at \(grip) in its row \(row) (\(direction))"
            )
            #expect(hits(CGPoint(x: grip.midX, y: grip.midY)), "\(name)'s grip \(grip) starts no drag (\(direction))")
            let start = mirrored ? row.maxX - 30 : row.minX + 30
            #expect(
                !hits(CGPoint(x: start, y: row.midY)),
                "\(name)'s tile at x \(start) of \(row) starts the grip's drag (\(direction))"
            )
        }
        let grip = try #require(geometry.gripFrames(in: direction)[projects])
        let besideChevron = mirrored ? grip.minX - 4 : grip.maxX + 4
        #expect(
            !hits(CGPoint(x: besideChevron, y: grip.midY)),
            "a press at x \(besideChevron) toward Projects' chevron, beside its grip \(grip), starts the drag (\(direction))"
        )
    }
}

/// At the accessibility text sizes `ListRow` stacks the grip under the title, at the row's start: a press there starts
/// the drag, and one on the empty end of the row beside it does not.
@MainActor
@Test func theGripsTargetFollowsTheGripUnderTheTitleAtTheAccessibilitySizes() throws {
    let (module, _, _, home, _) = try gripModule()
    let browsing = module.model.browsing
    let geometry = renderedGeometry(of: browsing, height: 3000, dynamicTypeSize: .accessibility3)
    let row = try #require(geometry.frames[home], "Home reported its row")
    let grip = try #require(geometry.gripFrames(in: .leftToRight)[home], "Home reported its grip")
    #expect(grip.midY > row.midY && grip.maxX < row.midX, "Home's grip \(grip) is not under its title in \(row)")
    #expect(hitsGrip(CGPoint(x: grip.midX, y: grip.midY), of: browsing, in: geometry), "Home's grip starts no drag")
    #expect(
        !hitsGrip(CGPoint(x: row.maxX - 30, y: grip.midY), of: browsing, in: geometry),
        "the empty end of Home's row \(row) beside its grip \(grip) starts the grip's drag"
    )
}

/// In a tree wider than the screen both a list's grip and an area row's grip stay pinned inside the visible viewport
/// and follow horizontal scroll, while pressing on the row's body or the area rule's line left of the pinned grip
/// starts no immediate drag (#295).
@MainActor
@Test func theGripsTargetFollowsPinnedAndUnpinnedGripsInATreeWiderThanTheScreen() throws {
    let (module, work, _, _, long) = try gripModule(
        longTitle: "A list whose title runs far past the width of a phone's screen and on"
    )
    let browsing = module.model.browsing
    let longID = try #require(long)
    let atStart = renderedGeometry(of: browsing, scrolledSideways: 0)
    #expect(abs(atStart.sidewaysOffset) <= 1, "the tree did not scroll to its start: \(atStart.sidewaysOffset)")
    let longRow = try #require(atStart.frames[longID], "the long list reported its row")
    let longGrip = try #require(atStart.gripFrames(in: .leftToRight)[longID], "the long list reported its grip")
    let workRow = try #require(atStart.frames[work], "Work reported its row")
    let workGrip = try #require(atStart.gripFrames(in: .leftToRight)[work], "Work reported its grip")
    #expect(longRow.width > 392, "the long title did not widen the tree: \(longRow)")
    #expect(longGrip.maxX <= 392, "the long list's grip \(longGrip) is not pinned in sight of its row \(longRow)")
    #expect(hitsGrip(CGPoint(x: longGrip.midX, y: longGrip.midY), of: browsing, in: atStart))
    #expect(workGrip.maxX <= 392, "Work's grip \(workGrip) is not pinned in sight of its wide row \(workRow)")
    #expect(
        abs(workGrip.midX - longGrip.midX) <= 1,
        "Work's pinned grip \(workGrip) should align with list grip \(longGrip)"
    )
    #expect(hitsGrip(CGPoint(x: workGrip.midX, y: workGrip.midY), of: browsing, in: atStart))
    #expect(
        !hitsGrip(CGPoint(x: workGrip.minX - 40, y: workRow.midY), of: browsing, in: atStart),
        "Work's rule line left of its pinned grip \(workGrip) starts the grip's drag"
    )

    let scrolled = renderedGeometry(of: browsing, scrolledSideways: 100)
    #expect(abs(scrolled.sidewaysOffset - 100) <= 1, "the tree did not scroll sideways: \(scrolled.sidewaysOffset)")
    let pinned = try #require(scrolled.gripFrames(in: .leftToRight)[longID], "the long list reported its grip scrolled")
    let scrolledWorkGrip = try #require(scrolled.gripFrames(in: .leftToRight)[work], "Work reported its grip scrolled")
    #expect(
        abs(pinned.midX - (longGrip.midX + scrolled.sidewaysOffset)) <= 1,
        "the long list's grip \(pinned) did not follow the scroll of \(scrolled.sidewaysOffset) from \(longGrip)"
    )
    #expect(
        abs(scrolledWorkGrip.midX - (workGrip.midX + scrolled.sidewaysOffset)) <= 1,
        "Work's grip \(scrolledWorkGrip) did not follow the scroll of \(scrolled.sidewaysOffset) from \(workGrip)"
    )
    #expect(hitsGrip(CGPoint(x: pinned.midX, y: pinned.midY), of: browsing, in: scrolled))
    #expect(hitsGrip(CGPoint(x: scrolledWorkGrip.midX, y: scrolledWorkGrip.midY), of: browsing, in: scrolled))
    #expect(
        !hitsGrip(CGPoint(x: pinned.minX - 40, y: pinned.midY), of: browsing, in: scrolled),
        "the long list's title, left of its pinned grip \(pinned), starts the grip's drag"
    )
    #expect(
        !hitsGrip(CGPoint(x: scrolledWorkGrip.minX - 40, y: scrolledWorkGrip.midY), of: browsing, in: scrolled),
        "Work's rule line, left of its pinned grip \(scrolledWorkGrip), starts the grip's drag"
    )
}

// Live-slot 2D edit-mode drag on the hosted `ListsBrowsingView` (#277): lifted block removal, depth-indented slot
// placeholder with matching height, horizontal tree-width stability when lifting deep/wide branches, zero lift jump
// across root/nested/area/scrolled/RTL rows, and smooth drop/settle handoff.

@MainActor @Observable private final class LiveDragHarness {
    var browsing: TaskViewList.Model.Browsing
    let geometry = ListsBrowsingDrag.Geometry()
    let driver = ListsBrowsingDrag.PhaseDriver()
    var sentActions: [TaskViewList.UserAction] = []
    private let module: TaskViewList

    init(module: TaskViewList) {
        self.module = module
        self.browsing = module.model.browsing
    }

    func receive(_ action: TaskViewList.UserAction) {
        sentActions.append(action)
        _ = module.send(.action(action))
        browsing = module.model.browsing
    }
}

private struct LiveDragHostView: View {
    let harness: LiveDragHarness
    var layoutDirection: LayoutDirection = .leftToRight
    var disableAnimations: Bool = true

    var body: some View {
        ListsBrowsingView(
            browsing: harness.browsing,
            send: harness.receive,
            geometry: harness.geometry,
            driver: harness.driver
        )
        .frame(width: 392, height: 700)
        .environment(\.layoutDirection, layoutDirection)
        .transaction { if disableAnimations { $0.animation = nil } }
    }
}

@MainActor private func openDragHost(
    module: TaskViewList,
    layoutDirection: LayoutDirection = .leftToRight,
    scrolledSideways: CGFloat? = nil,
    disableAnimations: Bool = true
) -> (harness: LiveDragHarness, window: NSWindow, hosting: NSHostingView<LiveDragHostView>, settle: () -> Void) {
    let harness = LiveDragHarness(module: module)
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 700), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    let hosting = NSHostingView(
        rootView: LiveDragHostView(
            harness: harness, layoutDirection: layoutDirection, disableAnimations: disableAnimations
        )
    )
    window.contentView = hosting
    window.orderFront(nil)

    let settle = {
        for _ in 0..<12 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
    settle()

    if let scrolledSideways {
        var views: [NSView] = [hosting]
        while let view = views.popLast() {
            if let scrollView = view as? NSScrollView {
                let clip = scrollView.contentView
                clip.scroll(to: NSPoint(x: scrolledSideways, y: clip.bounds.origin.y))
                scrollView.reflectScrolledClipView(clip)
                break
            }
            views.append(contentsOf: view.subviews)
        }
        settle()
    }
    return (harness, window, hosting, settle)
}

/// Lifting a wide/deep branch removes the whole lifted block from the stationary rows, opens a slot placeholder at the
/// target depth with the lifted row's height, keeps the tree's horizontal `contentWidth` steady under the finger,
/// tracks 2D card offsets without clamping, and delivers `rowDropped` synchronously on `.ended` with clean settle.
@MainActor
@Test func liveSlotDragRemovesLiftedBlockOpensDepthIndentedSlotAndPreservesTreeWidth() async throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let deepWide = try store.createView(
        NewTaskView(
            title: "A deeply nested list whose title widens the horizontal tree well past the phone screen",
            parent: projects, color: .violet, icon: "wrench"
        )
    )
    let home = try store.createView(NewTaskView(title: "Home", kind: .area))
    let reading = try store.createView(NewTaskView(title: "Reading", parent: home, color: .orange, icon: "book"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))

    let (harness, window, _, settle) = openDragHost(module: module)
    defer { window.close() }

    let baselineWidth = harness.geometry.contentWidth
    #expect(baselineWidth > 392, "expected wide tree from deepWide child, got \(baselineWidth)")
    let projectsFrame = try #require(harness.geometry.frames[projects])
    let readingFrame = try #require(harness.geometry.frames[reading])
    #expect(harness.geometry.frames[deepWide] != nil, "deepWide is initially rendered")

    // 1. Lift Projects (block = [Projects, deepWide]).
    let start = CGPoint(x: projectsFrame.minX + 60, y: projectsFrame.midY)
    harness.driver.send(.began(start))
    settle()

    #expect(harness.geometry.frames[projects] == nil, "lifted root row should leave stationary frames")
    #expect(harness.geometry.frames[deepWide] == nil, "lifted subtree child should leave stationary frames")
    #expect(
        abs(harness.geometry.contentWidth - baselineWidth) <= 1,
        "lifting the widest branch shrank tree contentWidth: \(baselineWidth) → \(harness.geometry.contentWidth)"
    )

    let initialSlot = try #require(harness.geometry.slotFrame, "open slot should be rendered on lift")
    #expect(
        abs(initialSlot.height - projectsFrame.height) <= 1,
        "slot height \(initialSlot.height) should match lifted row height \(projectsFrame.height)"
    )
    #expect(
        abs(initialSlot.minY - projectsFrame.minY) <= 1,
        "slot minY \(initialSlot.minY) should match lifted row minY \(projectsFrame.minY)"
    )

    let initialCard = try #require(harness.geometry.cardFrame, "floating card should be rendered on lift")
    #expect(
        abs(initialCard.minY - projectsFrame.minY) <= 1,
        "floating card jumped vertically on lift: \(projectsFrame.minY) → \(initialCard.minY)"
    )

    // 2. Drag down below Reading and far right (+120 pt) so depth nests to 1 under Reading while card tracks 2D 1:1.
    let readingNow = try #require(harness.geometry.frames[reading])
    let targetPoint = CGPoint(x: start.x + 120, y: readingNow.maxY - 2)
    harness.driver.send(.changed(targetPoint))
    settle()

    let movedSlot = try #require(harness.geometry.slotFrame, "open slot should remain rendered after move")
    let readingAfterMove = try #require(harness.geometry.frames[reading], "Reading should report its slid-up frame")
    #expect(movedSlot.minY > readingAfterMove.minY, "open slot should move below Reading")
    #expect(
        abs(movedSlot.minY - readingAfterMove.maxY) <= 1,
        "open slot minY (\(movedSlot.minY)) should abut Reading's maxY (\(readingAfterMove.maxY))"
    )
    #expect(
        movedSlot.minX > initialSlot.minX + 16,
        "open slot should indent for depth 1: initial minX=\(initialSlot.minX), moved minX=\(movedSlot.minX)"
    )

    let movedCard = try #require(harness.geometry.cardFrame)
    #expect(
        abs((movedCard.minX - initialCard.minX) - 120) <= 2,
        "floating card should track 2D horizontal offset 1:1 (+120): \(initialCard.minX) → \(movedCard.minX)"
    )
    #expect(
        abs((movedCard.minY - initialCard.minY) - (targetPoint.y - start.y)) <= 2,
        "floating card should track 2D vertical offset 1:1"
    )

    // Also pull far left past the leading edge (-90 pt): card tracks freely to negative X delta.
    let leftPoint = CGPoint(x: start.x - 90, y: readingNow.maxY - 2)
    harness.driver.send(.changed(leftPoint))
    settle()
    let leftCard = try #require(harness.geometry.cardFrame)
    #expect(
        abs((leftCard.minX - initialCard.minX) - (-90)) <= 2,
        "floating card should track negative left offset 1:1 (-90): \(initialCard.minX) → \(leftCard.minX)"
    )
    // Pull back right to drop nested at depth 1 under Reading.
    harness.driver.send(.changed(targetPoint))
    settle()

    // 3. Release: `rowDropped` is delivered immediately and settle finishes cleanly.
    harness.driver.send(.ended)
    settle()

    #expect(
        harness.sentActions == [.rowDropped(projects, after: reading, depth: 1)],
        "expected immediate rowDropped on .ended, got \(harness.sentActions)"
    )
    #expect(harness.geometry.slotFrame == nil, "open slot should be removed after drop")
    for _ in 0..<30 where harness.geometry.cardFrame != nil {
        try await Task.sleep(for: .milliseconds(50))
        settle()
    }
    #expect(harness.geometry.cardFrame == nil, "floating card should clear after settle completes")
    #expect(harness.geometry.frames[projects] != nil, "dropped row should report resting frame after drop")
    #expect(harness.geometry.frames[deepWide] != nil, "dropped subtree child should reappear after drop")
    _ = readingFrame
}

/// Lifting a root list, a nested sub-list (with sibling DisclosureGroup branches), an area row, a row in a
/// horizontally scrolled wide tree, or a row in RTL aligns the floating card to the resting row with zero jump;
/// in RTL dragging physically right/left moves the card in the physical finger direction.
@MainActor
@Test func liftingNestedListAreaAndScrolledRowsHasZeroAlignmentJump() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let design = try store.createView(NewTaskView(title: "Design", parent: projects, color: .violet, icon: "wrench"))
    let home = try store.createView(NewTaskView(title: "Home", parent: work, color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))

    // 1. LTR: root list (Home), nested sub-list (Design, level 1), and area row (Work).
    do {
        let (harness, window, _, settle) = openDragHost(module: module, layoutDirection: .leftToRight)
        defer { window.close() }

        let homeFrame = try #require(harness.geometry.frames[home])
        let designFrame = try #require(harness.geometry.frames[design])
        let workFrame = try #require(harness.geometry.frames[work])

        for (name, id, frame, expectedIndentMultiple) in [
            ("Home (level 0)", home, homeFrame, 0),
            ("Design (level 1)", design, designFrame, 1),
            ("Work (areaRow)", work, workFrame, 0),
        ] {
            harness.driver.send(.began(CGPoint(x: frame.minX + 40, y: frame.midY)))
            settle()
            let card = try #require(harness.geometry.cardFrame, "\(name) rendered no floating card")
            let slot = try #require(harness.geometry.slotFrame, "\(name) rendered no open slot")
            #expect(
                abs(card.minY - frame.minY) <= 1,
                "\(name) card jumped vertically on lift: resting=\(frame.minY), card=\(card.minY)"
            )
            #expect(
                abs(slot.minY - frame.minY) <= 1,
                "\(name) open slot jumped vertically on lift: resting=\(frame.minY), slot=\(slot.minY)"
            )
            #expect(
                abs(card.minX - slot.minX) <= 1,
                "\(name) card minX (\(card.minX)) did not align with slot minX (\(slot.minX))"
            )
            if expectedIndentMultiple > 0 {
                #expect(card.minX > frame.minX + 16, "\(name) nested card should start indented from row minX")
            } else {
                #expect(abs(card.minX - frame.minX) <= 1, "\(name) root/area card minX should match row minX")
            }
            #expect(
                abs(card.maxX - frame.maxX) <= 1,
                "\(name) card trailing edge (\(card.maxX)) should align with row trailing edge (\(frame.maxX))"
            )
            harness.driver.send(.cancelled)
            settle()
            _ = id
        }
    }

    // 2. RTL: root list & nested list align with resting row and physical 2D drag follows finger direction.
    do {
        let (harness, window, _, settle) = openDragHost(module: module, layoutDirection: .rightToLeft)
        defer { window.close() }

        let designFrame = try #require(harness.geometry.frames[design])
        let start = CGPoint(x: designFrame.midX, y: designFrame.midY)
        harness.driver.send(.began(start))
        settle()
        let initialCard = try #require(harness.geometry.cardFrame)
        let initialSlot = try #require(harness.geometry.slotFrame)
        #expect(
            abs(initialCard.minY - designFrame.minY) <= 1,
            "RTL nested card jumped vertically: \(designFrame.minY) → \(initialCard.minY)"
        )
        #expect(
            abs(initialCard.maxX - initialSlot.maxX) <= 1,
            "RTL nested card leading(right) edge \(initialCard.maxX) did not match slot \(initialSlot.maxX)"
        )
        #expect(
            abs(initialCard.minX - designFrame.minX) <= 1,
            "RTL nested card trailing(left) edge \(initialCard.minX) did not match row \(designFrame.minX)"
        )

        // Drag physically right (+50 pt) in RTL: card must move physically right (+50 pt), and because Design is at
        // depth 1 under Projects with Home (depth 0) below, dragging right outward un-nests Design's slot to depth 0.
        harness.driver.send(.changed(CGPoint(x: start.x + 50, y: start.y)))
        settle()
        let movedCard = try #require(harness.geometry.cardFrame)
        let unnestedSlot = try #require(harness.geometry.slotFrame)
        #expect(
            abs((movedCard.minX - initialCard.minX) - 50) <= 2,
            "RTL card moved wrong way on physical +50 drag: \(initialCard.minX) → \(movedCard.minX)"
        )
        #expect(
            unnestedSlot.maxX > initialSlot.maxX + 16,
            "RTL outward right drag should un-nest slot toward right edge: \(initialSlot.maxX) → \(unnestedSlot.maxX)"
        )
        harness.driver.send(.cancelled)
        settle()

        // Lift Home (depth 0) and drag physically left (-50 pt, inward in RTL) below Projects: slot indents leftward
        // and releasing drops Home nested at depth 1 under Projects.
        let homeFrame = try #require(harness.geometry.frames[home])
        let projectsFrame = try #require(harness.geometry.frames[projects])
        let homeStart = CGPoint(x: homeFrame.midX, y: homeFrame.midY)
        harness.driver.send(.began(homeStart))
        settle()
        let homeSlotInitial = try #require(harness.geometry.slotFrame)
        harness.driver.send(.changed(CGPoint(x: homeStart.x - 50, y: projectsFrame.maxY - 2)))
        settle()
        let homeSlotNested = try #require(harness.geometry.slotFrame)
        #expect(
            homeSlotNested.maxX < homeSlotInitial.maxX - 16,
            "RTL inward left drag should nest slot leftward: \(homeSlotInitial.maxX) → \(homeSlotNested.maxX)"
        )
        harness.driver.send(.ended)
        settle()
        #expect(harness.sentActions.last == .rowDropped(home, after: projects, depth: 1))
    }

    // 3. Horizontally scrolled wide tree: lifted list and area cards align their trailing edge with the visible scrolled edge.
    do {
        let (wideModule, work, _, _, long) = try gripModule(
            longTitle: "A list whose title runs far past the width of a phone's screen and on"
        )
        let longID = try #require(long)
        let (harness, window, _, settle) = openDragHost(module: wideModule, scrolledSideways: 100)
        defer { window.close() }

        #expect(abs(harness.geometry.sidewaysOffset - 100) <= 1)
        let longFrame = try #require(harness.geometry.frames[longID])
        let longGrip = try #require(harness.geometry.gripFrames(in: .leftToRight)[longID])
        harness.driver.send(.began(CGPoint(x: longGrip.midX, y: longFrame.midY)))
        settle()
        let card = try #require(harness.geometry.cardFrame)
        #expect(abs(card.minY - longFrame.minY) <= 1, "scrolled card jumped vertically")
        #expect(abs(card.minX - longFrame.minX) <= 1, "scrolled level-0 card leading edge jumped")
        #expect(
            card.maxX >= longGrip.maxX && card.maxX <= harness.geometry.sidewaysOffset + 392 + 1,
            "scrolled card trailing edge \(card.maxX) should match pinned viewport edge around \(harness.geometry.sidewaysOffset + 392)"
        )
        harness.driver.send(.cancelled)
        settle()

        let workFrame = try #require(harness.geometry.frames[work])
        let workGrip = try #require(harness.geometry.gripFrames(in: .leftToRight)[work])
        harness.driver.send(.began(CGPoint(x: workGrip.midX, y: workFrame.midY)))
        settle()
        let areaCard = try #require(harness.geometry.cardFrame)
        #expect(abs(areaCard.minY - workFrame.minY) <= 1, "scrolled area card jumped vertically")
        #expect(abs(areaCard.minX - workFrame.minX) <= 1, "scrolled area card leading edge jumped")
        #expect(
            areaCard.maxX >= workGrip.maxX && areaCard.maxX <= harness.geometry.sidewaysOffset + 392 + 1,
            "scrolled area card trailing edge \(areaCard.maxX) should match pinned viewport edge around \(harness.geometry.sidewaysOffset + 392)"
        )
        harness.driver.send(.cancelled)
        settle()
    }
}

/// Grabbing another row immediately after releasing the first drag cancels any in-flight settle and lifts cleanly.
@MainActor
@Test func aSecondDragImmediatelyAfterReleaseCancelsSettleAndLiftsCleanly() throws {
    let (module, _, projects, home, _) = try gripModule()
    let (harness, window, _, settle) = openDragHost(module: module, disableAnimations: false)
    defer { window.close() }

    let homeFrame = try #require(harness.geometry.frames[home])
    let projectsFrame = try #require(harness.geometry.frames[projects])

    // First drag: lift Home and release above Projects.
    harness.driver.send(.began(CGPoint(x: homeFrame.minX + 40, y: homeFrame.midY)))
    settle()
    harness.driver.send(.changed(CGPoint(x: homeFrame.minX + 40, y: projectsFrame.minY + 2)))
    settle()
    harness.driver.send(.ended)
    // Immediately grab Projects on the next tick without waiting for settle animations to finish.
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    let projectsNow = try #require(harness.geometry.frames[projects])
    harness.driver.send(.began(CGPoint(x: projectsNow.minX + 40, y: projectsNow.midY)))
    settle()

    #expect(harness.geometry.frames[projects] == nil, "second drag should lift Projects cleanly")
    #expect(harness.geometry.slotFrame != nil, "second drag should open a live slot")
    harness.driver.send(.cancelled)
    settle()
    #expect(harness.geometry.slotFrame == nil)
    #expect(harness.geometry.frames[projects] != nil)
}

/// In a wide horizontally scrollable tree under RTL, `sidewaysOffset` is measured from the RTL leading (right) edge:
/// at initial RTL rest (rightmost viewport) and when scrolled left to the RTL trailing end, lifting the wide row keeps
/// `ListsDragCard` aligned with the resting row's leading edge and pinned trailing grip with zero jump.
@MainActor
@Test func rtlWideHorizontallyScrollableTreeAlignsCardWithoutJumpAtRestAndScrolled() throws {
    let (wideModule, _, _, _, long) = try gripModule(
        longTitle: "A list whose title runs far past the width of a phone's screen and keeps going well past 700 pt"
    )
    let longID = try #require(long)

    // 1. RTL leading rest: scroll to the rightmost end (`contentWidth - 392`) where an RTL scroll view rests.
    do {
        let (harness, window, hosting, settle) = openDragHost(
            module: wideModule, layoutDirection: .rightToLeft
        )
        defer { window.close() }

        let contentWidth = harness.geometry.contentWidth
        #expect(contentWidth > 500, "expected wide tree > 500 pt, got \(contentWidth)")
        // Explicitly scroll NSScrollView to the RTL leading (rightmost) edge so rest position is deterministic.
        let restScrollX = contentWidth - 392
        var views: [NSView] = [hosting]
        while let view = views.popLast() {
            if let scrollView = view as? NSScrollView {
                let clip = scrollView.contentView
                clip.scroll(to: NSPoint(x: restScrollX, y: clip.bounds.origin.y))
                scrollView.reflectScrolledClipView(clip)
                break
            }
            views.append(contentsOf: view.subviews)
        }
        settle()

        #expect(
            abs(harness.geometry.sidewaysOffset) <= 1,
            "at RTL leading rest (x=\(restScrollX)), sidewaysOffset should be 0, got \(harness.geometry.sidewaysOffset)"
        )
        let longFrame = try #require(harness.geometry.frames[longID])
        let longGrip = try #require(harness.geometry.gripFrames(in: .rightToLeft)[longID])
        harness.driver.send(.began(CGPoint(x: longGrip.midX, y: longFrame.midY)))
        settle()
        let card = try #require(harness.geometry.cardFrame)
        #expect(
            abs(card.maxX - longFrame.maxX) <= 1,
            "RTL wide card leading(right) edge \(card.maxX) jumped from row \(longFrame.maxX)"
        )
        #expect(
            abs(card.minX - restScrollX) <= 2,
            "RTL wide card trailing(left) edge \(card.minX) did not align with visible left viewport edge \(restScrollX)"
        )
        #expect(
            card.minX <= longGrip.minX + 1,
            "RTL wide card left edge \(card.minX) clipped past pinned grip \(longGrip.minX)"
        )
        harness.driver.send(.cancelled)
        settle()
    }

    // 2. RTL scrolled to the trailing (leftmost, x = 0) end: lifted card spans to the left end on screen (not off-screen right).
    do {
        let (harness, window, _, settle) = openDragHost(
            module: wideModule, layoutDirection: .rightToLeft, scrolledSideways: 0
        )
        defer { window.close() }

        let contentWidth = harness.geometry.contentWidth
        #expect(
            abs(harness.geometry.sidewaysOffset - (contentWidth - 392)) <= 2,
            "at RTL trailing end (x=0), sidewaysOffset should be \(contentWidth - 392), got \(harness.geometry.sidewaysOffset)"
        )
        let longFrame = try #require(harness.geometry.frames[longID])
        let longGrip = try #require(harness.geometry.gripFrames(in: .rightToLeft)[longID])
        harness.driver.send(.began(CGPoint(x: longGrip.midX, y: longFrame.midY)))
        settle()
        let card = try #require(harness.geometry.cardFrame)
        #expect(
            abs(card.minX - longFrame.minX) <= 1,
            "RTL trailing-end card minX \(card.minX) should stay on-screen at row minX \(longFrame.minX)"
        )
        #expect(
            abs(card.maxX - longFrame.maxX) <= 1,
            "RTL trailing-end card maxX \(card.maxX) should align with row maxX \(longFrame.maxX)"
        )
        harness.driver.send(.cancelled)
        settle()
    }
}

/// Lifting a deeply nested row whose leading edge approaches or exceeds the viewport width in a wide tree keeps a
/// non-crushed `ListsDragCard` width so its tile and grip never collapse to zero width.
@MainActor
@Test func liftingDeeplyNestedRowNearViewportEdgeInWideTreeClampsCardWidth() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    var parent: ViewID?
    var deepLeaf = ViewID("deep")
    for depth in 0..<15 {
        let id = try store.createView(
            NewTaskView(
                title: depth == 14 ? "Deep leaf near viewport edge with long title to widen tree" : "Level \(depth)",
                parent: parent, color: .indigo, icon: "folder"
            )
        )
        parent = id
        deepLeaf = id
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))

    let (harness, window, _, settle) = openDragHost(module: module, scrolledSideways: 0)
    defer { window.close() }

    let contentWidth = harness.geometry.contentWidth
    #expect(contentWidth > 500, "expected wide tree from 15-level nesting, got \(contentWidth)")
    let deepFrame = try #require(harness.geometry.frames[deepLeaf])
    // Lift while scrolled to sidewaysOffset = 0, where leading (8 + 14 * indent >= 344) is near/past viewport 392.
    harness.driver.send(.began(CGPoint(x: deepFrame.minX + 350, y: deepFrame.midY)))
    settle()

    let card = try #require(harness.geometry.cardFrame, "deeply nested row should still render a floating card")
    let minimumReadableWidth = CGFloat.size.target.minimum + CGFloat.size.target.minimum
    #expect(
        card.width >= minimumReadableWidth,
        "deeply nested card width \(card.width) crushed below \(minimumReadableWidth)"
    )
    #expect(
        card.maxX <= contentWidth - CGFloat.space100 + 1,
        "clamped card maxX \(card.maxX) overflowed tree trailing padding \(contentWidth - CGFloat.space100)"
    )
    harness.driver.send(.cancelled)
    settle()
}

/// Grabbing a row near its bottom edge and dragging upward swaps the live open slot above the neighbor row as soon as
/// the floating card's visual center crosses the neighbor's bottom-quarter threshold, even while the finger itself is
/// still below the neighbor's vertical midpoint.
@MainActor
@Test func offCenterBottomGrabSwapsOpenSlotEarlyByCardVisualCenter() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let first = try store.createView(NewTaskView(title: "First", parent: work, color: .indigo, icon: "folder"))
    let second = try store.createView(NewTaskView(title: "Second", parent: work, color: .orange, icon: "house"))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))

    let (harness, window, _, settle) = openDragHost(module: module)
    defer { window.close() }

    let firstFrame = try #require(harness.geometry.frames[first])
    let secondFrame = try #require(harness.geometry.frames[second])
    let grabOffset = secondFrame.height - 3
    let start = CGPoint(x: secondFrame.minX + 40, y: secondFrame.minY + grabOffset)

    harness.driver.send(.began(start))
    settle()
    let initialSlot = try #require(harness.geometry.slotFrame)
    #expect(abs(initialSlot.minY - secondFrame.minY) <= 1)

    // Move upward so the card's visual center crosses 1 pt above firstFrame's bottom-quarter threshold
    // ((midY + maxY) / 2), while the finger itself is still below firstFrame.maxY (inside the original row's space!).
    let targetCardMidY = (firstFrame.midY + firstFrame.maxY) / 2 - 1
    let fingerY = targetCardMidY + grabOffset - secondFrame.height / 2
    #expect(fingerY > firstFrame.midY, "finger should still be below First's midpoint")
    harness.driver.send(.changed(CGPoint(x: start.x, y: fingerY)))
    settle()

    let swappedSlot = try #require(harness.geometry.slotFrame)
    let firstAfter = try #require(harness.geometry.frames[first])
    #expect(
        swappedSlot.minY < firstAfter.minY,
        "open slot (\(swappedSlot.minY)) should have swapped above First (\(firstAfter.minY)) on cardMidY threshold"
    )
    harness.driver.send(.ended)
    settle()
    #expect(harness.sentActions == [.rowDropped(second, after: work, depth: 0)])
}

/// When an outgoing view copy disappears after a newer live view copy has already reported its frame, per-copy tracking
/// keeps the newer live frame for rows, grips, the open slot, and the floating card — and even a late report from the
/// dying older copy cannot overwrite the live copy (#279).
@MainActor
@Test func delayedOnDisappearFromOlderViewCopyNeverWipesLiveGeometry() {
    let geometry = ListsBrowsingDrag.Geometry()
    let row = ViewID("alpha")
    let oldCopy = UUID()
    let newCopy = UUID()

    // 1. Row frame: old copy mounts, new copy mounts, dying old copy reports stale rect and disappears → live rect stays.
    let oldRowRect = CGRect(x: 8, y: 100, width: 376, height: 44)
    let newRowRect = CGRect(x: 8, y: 144, width: 376, height: 44)
    let staleRowRect = CGRect(x: 8, y: 120, width: 376, height: 44)
    geometry.reportFrame(oldRowRect, of: row, copy: oldCopy)
    geometry.reportFrame(newRowRect, of: row, copy: newCopy)
    #expect(geometry.frames[row] == newRowRect, "newest row copy should win while both copies coexist")
    geometry.reportFrame(staleRowRect, of: row, copy: oldCopy)
    #expect(geometry.frames[row] == newRowRect, "a late layout report from an outgoing copy must not clobber the live copy")
    geometry.removeFrame(of: row, copy: oldCopy)
    #expect(geometry.frames[row] == newRowRect, "delayed .onDisappear from old row copy must not wipe live row frame")
    geometry.removeFrame(of: row, copy: newCopy)
    #expect(geometry.frames[row] == nil, "removing the last active row copy clears its frame")

    // 2. Grip frame: old copy and new copy share the same trailing midX; newest copy wins and survives old copy's removal.
    let oldGripRect = CGRect(x: 340, y: 118, width: 16, height: 8.5)
    let newGripRect = CGRect(x: 340, y: 162, width: 16, height: 8.5)
    geometry.reportGripFrame(oldGripRect, of: row, copy: oldCopy)
    geometry.reportGripFrame(newGripRect, of: row, copy: newCopy)
    #expect(geometry.gripFrames(in: .leftToRight)[row] == newGripRect, "newest grip copy should win on midX tie")
    geometry.removeGripFrame(of: row, copy: oldCopy)
    #expect(geometry.gripFrames(in: .leftToRight)[row] == newGripRect, "old grip copy removal must leave live grip intact")
    geometry.removeGripFrame(of: row, copy: newCopy)
    #expect(geometry.gripFrames(in: .leftToRight)[row] == nil)

    // 3. Open slot frame: consecutive drags overlap old slot teardown with new slot mount.
    let oldSlotRect = CGRect(x: 8, y: 100, width: 376, height: 44)
    let newSlotRect = CGRect(x: 8, y: 188, width: 376, height: 44)
    geometry.reportSlotFrame(oldSlotRect, copy: oldCopy)
    geometry.reportSlotFrame(newSlotRect, copy: newCopy)
    #expect(geometry.slotFrame == newSlotRect)
    geometry.removeSlotFrame(copy: oldCopy)
    #expect(geometry.slotFrame == newSlotRect, "delayed .onDisappear from old slot copy must not wipe live slot frame")
    geometry.removeSlotFrame(copy: newCopy)
    #expect(geometry.slotFrame == nil)

    // 4. Floating card frame: consecutive drags overlap old card teardown with new card mount.
    let oldCardRect = CGRect(x: 8, y: 100, width: 376, height: 44)
    let newCardRect = CGRect(x: 8, y: 232, width: 376, height: 44)
    geometry.reportCardFrame(oldCardRect, copy: oldCopy)
    geometry.reportCardFrame(newCardRect, copy: newCopy)
    #expect(geometry.cardFrame == newCardRect)
    geometry.removeCardFrame(copy: oldCopy)
    #expect(geometry.cardFrame == newCardRect, "delayed .onDisappear from old card copy must not wipe live card frame")
    geometry.removeCardFrame(copy: newCopy)
    #expect(geometry.cardFrame == nil)
}

/// After `clearSlotFrame()` or `clearCardFrame()` ends a drag, a late geometry update from a still-mounted outgoing
/// transition copy must neither resurrect a cleared frame nor outrank a subsequent drag's live copy (#279).
@MainActor
@Test func clearedSlotAndCardCopyCannotResurrectOrOutrankNewDrag() {
    let geometry = ListsBrowsingDrag.Geometry()
    let oldSlotCopy = UUID()
    let newSlotCopy = UUID()
    let oldSlot = CGRect(x: 8, y: 100, width: 376, height: 44)
    let shiftedOldSlot = CGRect(x: 8, y: 144, width: 376, height: 44)
    let newSlot = CGRect(x: 8, y: 188, width: 376, height: 44)

    // Drag 1 mounts openSlot and ends (clearing slotFrame before outgoing removal finishes).
    geometry.reportSlotFrame(oldSlot, copy: oldSlotCopy)
    #expect(geometry.slotFrame == oldSlot)
    geometry.clearSlotFrame()
    #expect(geometry.slotFrame == nil)

    // A layout shift during settle fires onGeometryChange on Drag 1's outgoing slot copy: must NOT resurrect slotFrame.
    geometry.reportSlotFrame(shiftedOldSlot, copy: oldSlotCopy)
    #expect(geometry.slotFrame == nil, "late report from a cleared outgoing slot copy must not resurrect slotFrame")

    // Drag 2 starts and mounts a new slot copy; another late shift on Drag 1's outgoing copy must NOT outrank Drag 2.
    geometry.reportSlotFrame(newSlot, copy: newSlotCopy)
    #expect(geometry.slotFrame == newSlot)
    geometry.reportSlotFrame(CGRect(x: 8, y: 160, width: 376, height: 44), copy: oldSlotCopy)
    #expect(geometry.slotFrame == newSlot, "cleared outgoing slot copy must not outrank a new drag's live slot copy")
    geometry.removeSlotFrame(copy: oldSlotCopy)
    #expect(geometry.slotFrame == newSlot)
    geometry.removeSlotFrame(copy: newSlotCopy)
    #expect(geometry.slotFrame == nil)

    // Same watermark guarantee for cardFrame after exiting edit mode (`clearCardFrame()`).
    let oldCardCopy = UUID()
    let newCardCopy = UUID()
    let oldCard = CGRect(x: 8, y: 100, width: 376, height: 44)
    let newCard = CGRect(x: 8, y: 232, width: 376, height: 44)
    geometry.reportCardFrame(oldCard, copy: oldCardCopy)
    geometry.clearCardFrame()
    geometry.reportCardFrame(CGRect(x: 8, y: 120, width: 376, height: 44), copy: oldCardCopy)
    #expect(geometry.cardFrame == nil, "late report from a cleared outgoing card copy must not resurrect cardFrame")
    geometry.reportCardFrame(newCard, copy: newCardCopy)
    geometry.reportCardFrame(CGRect(x: 8, y: 130, width: 376, height: 44), copy: oldCardCopy)
    #expect(geometry.cardFrame == newCard, "cleared outgoing card copy must not outrank a new drag's live card copy")
    geometry.removeCardFrame(copy: oldCardCopy)
    #expect(geometry.cardFrame == newCard)
    geometry.removeCardFrame(copy: newCardCopy)
    #expect(geometry.cardFrame == nil)
}

@MainActor @Observable private final class PushPopHostState {
    var path: [Int] = []
    let browsing: TaskViewList.Model.Browsing
    let geometry = ListsBrowsingDrag.Geometry()
    init(browsing: TaskViewList.Model.Browsing) { self.browsing = browsing }
}

private struct PushPopHostView: View {
    @Bindable var state: PushPopHostState
    var body: some View {
        NavigationStack(path: $state.path) {
            ListsBrowsingView(browsing: state.browsing, send: { _ in }, geometry: state.geometry)
                .navigationDestination(for: Int.self) { _ in
                    Text("Detail")
                }
        }
        .frame(width: 392, height: 700)
        .transaction { $0.animation = nil }
    }
}

/// Pushing a detail screen over `ListsBrowsingView` in a `NavigationStack` (firing `.onDisappear`) and popping back
/// while the view's `@State` and geometry stay unchanged restores every row's and grip's reported frame on `.onAppear`
/// (#279).
@MainActor
@Test func navigationStackPushAndPopRestoresRowAndGripFrames() throws {
    let (module, work, projects, home, _) = try gripModule()
    let state = PushPopHostState(browsing: module.model.browsing)
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 700), styleMask: [.borderless],
        backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(rootView: PushPopHostView(state: state))
    window.contentView = hosting
    window.orderFront(nil)
    defer { window.close() }

    func settle() {
        for _ in 0..<12 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
    settle()

    let initialWork = try #require(state.geometry.frames[work])
    let initialProjects = try #require(state.geometry.frames[projects])
    let initialHome = try #require(state.geometry.frames[home])
    #expect(state.geometry.gripFrames(in: .leftToRight)[home] != nil)

    // Push a destination over ListsBrowsingView, then pop back with identical layout.
    state.path.append(1)
    settle()
    state.path.removeAll()
    settle()

    #expect(state.geometry.frames[work] == initialWork, "Work's row frame should be restored after NavigationStack pop")
    #expect(state.geometry.frames[projects] == initialProjects, "Projects' row frame should be restored after pop")
    #expect(state.geometry.frames[home] == initialHome, "Home's row frame should be restored after pop")
    #expect(
        state.geometry.gripFrames(in: .leftToRight)[home] != nil,
        "Home's grip frame should be restored after NavigationStack pop"
    )
}

/// Fast consecutive animated lift → drop → re-lift cycles across multiple rows never lose any stationary row's frame or
/// grip geometry to a delayed `.onDisappear` from an outgoing removal animation, so subsequent drags across and of
/// those rows keep hit-testing and swapping cleanly (#279).
@MainActor
@Test func rapidAnimatedLiftDropCyclesPreserveStationaryRowAndGripFrames() async throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let rowA = try store.createView(NewTaskView(title: "Alpha", parent: work, color: .indigo, icon: "folder"))
    let rowB = try store.createView(NewTaskView(title: "Beta", parent: work, color: .orange, icon: "house"))
    let rowC = try store.createView(NewTaskView(title: "Gamma", parent: work, color: .green, icon: "leaf"))
    let rowD = try store.createView(NewTaskView(title: "Delta", parent: work, color: .blue, icon: "star"))
    let rows = [rowA, rowB, rowC, rowD]

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay,
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))

    let (harness, window, hosting, settle) = openDragHost(module: module, disableAnimations: false)
    defer { window.close() }

    func tickOnce() {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }

    // Immediately re-lift Alpha in place twice within 1 tick while the previous openSlot's removal transition is still
    // in flight: `.id(dragSession)` must mount a fresh slot copy and keep `slotFrame` non-nil at the same CGRect.
    let alphaFrame = try #require(harness.geometry.frames[rowA])
    harness.driver.send(.began(CGPoint(x: alphaFrame.minX + 40, y: alphaFrame.midY)))
    settle()
    #expect(harness.geometry.slotFrame != nil)
    harness.driver.send(.ended)
    tickOnce()
    harness.driver.send(.began(CGPoint(x: alphaFrame.minX + 40, y: alphaFrame.midY)))
    settle()
    #expect(harness.geometry.slotFrame != nil, "immediate in-place re-lift must populate a fresh slotFrame")
    harness.driver.send(.cancelled)
    settle()

    // Rapidly lift and immediately drop A, B, and C before SwiftUI's animated removal tear-down finishes.
    for (name, id) in [("Alpha", rowA), ("Beta", rowB), ("Gamma", rowC)] {
        let frame = try #require(harness.geometry.frames[id], "\(name) should have a resting frame before lift")
        harness.driver.send(.began(CGPoint(x: frame.minX + 40, y: frame.midY)))
        tickOnce()
        harness.driver.send(.ended)
        tickOnce()
    }

    // Let every in-flight spring animation and delayed `.onDisappear` finish completely.
    for _ in 0..<15 {
        try await Task.sleep(for: .milliseconds(40))
        settle()
    }

    let grips = harness.geometry.gripFrames(in: .leftToRight)
    for (name, id) in [("Alpha", rowA), ("Beta", rowB), ("Gamma", rowC), ("Delta", rowD)] {
        #expect(harness.geometry.frames[id] != nil, "\(name)'s stationary frame was wiped by a delayed .onDisappear")
        #expect(grips[id] != nil, "\(name)'s grip frame was wiped by a delayed .onDisappear")
    }

    // Lift D and drag across C, B, and A to the top of Work, then drop: every neighbor must still hit-test.
    let frameD = try #require(harness.geometry.frames[rowD])
    let frameA = try #require(harness.geometry.frames[rowA])
    harness.driver.send(.began(CGPoint(x: frameD.minX + 40, y: frameD.midY)))
    settle()
    harness.driver.send(.changed(CGPoint(x: frameD.minX + 40, y: frameA.minY + 2)))
    settle()
    let swappedSlot = try #require(harness.geometry.slotFrame)
    let frameAAfter = try #require(harness.geometry.frames[rowA])
    #expect(swappedSlot.minY < frameAAfter.minY, "Delta should swap above Alpha after rapid lift/drop cycles")
    harness.driver.send(.ended)
    settle()
    #expect(harness.sentActions.last == .rowDropped(rowD, after: work, depth: 0))

    // Immediately re-lift C by its grip target and cancel cleanly.
    let gripC = try #require(harness.geometry.gripFrames(in: .leftToRight)[rowC], "Gamma's grip should remain hittable")
    let frameC = try #require(harness.geometry.frames[rowC], "Gamma's frame should remain hittable")
    #expect(
        hitsGrip(CGPoint(x: gripC.midX, y: gripC.midY), of: harness.browsing, in: harness.geometry),
        "Gamma's grip target should remain active for immediate re-lift"
    )
    harness.driver.send(.began(CGPoint(x: frameC.minX + 40, y: frameC.midY)))
    settle()
    #expect(harness.geometry.frames[rowC] == nil, "Gamma should lift cleanly on re-lift")
    #expect(harness.geometry.slotFrame != nil)
    harness.driver.send(.cancelled)
    for _ in 0..<15 {
        try await Task.sleep(for: .milliseconds(40))
        settle()
    }
    for id in rows {
        #expect(harness.geometry.frames[id] != nil, "row \(id) should retain its stationary frame after re-lift cancel")
        #expect(harness.geometry.gripFrames(in: .leftToRight)[id] != nil, "row \(id) should retain its grip frame")
    }
}

/// What a view draws in a window off the screen, in its light appearance, at the window's scale, read pixel by pixel.
@MainActor private struct Picture {
    private let width: Int
    private let height: Int
    private let scale: Int
    private let bytes: [UInt8]

    init(of view: some View, width: CGFloat, height: CGFloat) throws {
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let hosting = NSHostingView(rootView: view.frame(width: width, height: height))
        window.contentView = hosting
        window.orderFront(nil)
        defer {
            window.makeFirstResponder(nil)
            window.close()
        }
        for _ in 0..<10 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let image = try #require(rep.cgImage)
        self.init(image: image, width: width)
    }

    init(rendering view: some View, width: CGFloat, height: CGFloat) throws {
        let renderer = ImageRenderer(content: view.frame(width: width, height: height))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        self.init(image: image, width: width)
    }

    private init(image: CGImage, width: CGFloat) {
        self.width = image.width
        self.height = image.height
        scale = max(1, image.width / Int(width))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        self.bytes = bytes
    }

    /// How far two pixels stand apart, the largest difference of a channel; a pixel's row counts from the top.
    private func distance(_ a: (x: Int, y: Int), _ b: (x: Int, y: Int)) -> Int {
        let first = (a.y * width + a.x) * 4
        let second = (b.y * width + b.x) * 4
        return (0..<3).map { abs(Int(bytes[first + $0]) - Int(bytes[second + $0])) }.max() ?? 0
    }

    /// The strongest ink in the region, in points, against the ground at the point.
    func strongestInk(x: Range<Int>, y: Range<Int>, against ground: (x: Int, y: Int)) -> Int {
        let ground = (x: ground.x * scale, y: ground.y * scale)
        var strongest = 0
        for row in (y.lowerBound * scale)..<min(height, y.upperBound * scale) {
            for column in (x.lowerBound * scale)..<min(width, x.upperBound * scale) {
                strongest = max(strongest, distance((column, row), ground))
            }
        }
        return strongest
    }

    /// The leftmost x coordinate (in points) within `y` carrying a chromatic pixel (such as a colored `IconTile`),
    /// ignoring neutral guide lines.
    func leadingChromaticX(y: Range<Int>) -> Int? {
        let low = max(0, y.lowerBound * scale)
        let high = min(height, y.upperBound * scale)
        guard low < high else { return nil }
        for column in 0..<width {
            for row in low..<high {
                let offset = (row * width + column) * 4
                let r = Int(bytes[offset]), g = Int(bytes[offset + 1]), b = Int(bytes[offset + 2])
                if max(r, g, b) - min(r, g, b) > 35 {
                    return column / scale
                }
            }
        }
        return nil
    }

    /// Where a thin line crosses the whole span, in points: the pixel rows that differ across the span from the pixels
    /// four points above them, which match those four points below, gathered into one line per run of rows.
    func thinLines(across span: Range<Int>) -> [Int] {
        let reach = 4 * scale
        var lines: [Int] = []
        var previous: Int?
        for row in reach..<(height - reach) {
            let columns = (span.lowerBound * scale)..<(span.upperBound * scale)
            let crossed = columns.filter { column in
                distance((column, row), (column, row - reach)) > 6
                    && distance((column, row - reach), (column, row + reach)) < 4
            }.count
            if crossed * 10 >= columns.count * 9 {
                if previous.map({ $0 + 1 }) != row { lines.append(row / scale) }
                previous = row
            }
        }
        return lines
    }
}
