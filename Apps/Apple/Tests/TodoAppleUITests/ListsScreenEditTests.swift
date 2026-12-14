// Apps/Apple/Tests/TodoAppleUITests/ListsScreenEditTests.swift
import AppKit
import FeatureModule
import Observation
import SwiftUI
import TaskViewListFeature
import Testing
import TodoCore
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

    /// A new area opens its westron field, "AREA" its placeholder, empty; Return leaves the area unnamed, which an
    /// area may be, and says nothing. A tap on a named area in edit mode opens its field on the name as it is stored.
    @Test func anAreasFieldLeftEmptyLeavesTheAreaUnnamed() async throws {
        let screen = try ListsScreenWindow(area: "Work")
        defer { screen.close() }
        await screen.send(.editMenuItemChosen)
        await screen.send(.newAreaMenuItemChosen)
        let field = try #require(screen.textField(placeholder: "AREA"), "the new area's westron field is open")
        #expect(field.stringValue == "")
        await screen.key(36, "\r")
        #expect(screen.model.renaming == nil)
        #expect(screen.model.problem == nil)
        #expect(screen.textField(placeholder: "AREA") == nil)

        await screen.send(.rowSelected(screen.area))
        let named = try #require(screen.textField(placeholder: "AREA"), "the tap opened the area's field")
        #expect(named.stringValue == "Work", "the field holds the stored name, not its capitals")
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
}

/// The narrow window's Lists screen over a real module with a phone's edit mode, in an off-screen window.
@MainActor @Observable private final class ListsScreenWindow {
    @ObservationIgnored private let module: TaskViewList
    @ObservationIgnored private let window: NSWindow
    @ObservationIgnored let area: ViewID
    private(set) var model: TaskViewList.Model

    init(area title: String = "") throws {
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
        }
    }
}
