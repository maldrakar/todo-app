import AppFeature
import AppKit
import FeatureModule
import SwiftUI
import TaskListFeature
import TaskViewListFeature
import Testing
@testable import TodoAppleUI
import TodoCore

/// The tests that type into a window, one at a time: run beside each other, the keys of one went to a field of
/// another's window, or none, in one run of three (2026-12-11). Here the field that takes the caret when one opens as
/// another closes (#248), end to end in the process: a wide window's `RootView` over a real host, in a window off the
/// screen that never becomes key and never activates the app, the keys given to it as events through the window's
/// `sendEvent`, the way AppKit hands them on. Where the typed letters land in the model is the evidence that a field had
/// the caret. The sidebar's own keys are in `SidebarKeysTests.swift`.
@Suite(.serialized) @MainActor struct TypingInAWindow {
    /// A new task's card opened in the pane while the sidebar's rename field has the caret takes the caret: the rename
    /// settles on the lost focus, and what is typed next is the card's title.
    @Test func aCardOpenedWhileTheSidebarRenamesTakesTheCaret() async throws {
        let window = try WideWindow()
        defer { window.close() }

        await window.sendToSidebar(.renameMenuItemChosen(window.a))
        await window.key(7, "x")
        #expect(window.sidebarField == "x", "the sidebar's field took no caret; this is the setup")

        await window.sendToPane(.addTaskButtonTapped)
        #expect(window.host.model.taskViewList.renaming == nil, "the sidebar's field stayed open")
        #expect(window.cardTitle == "", "the pane opened no new task's card")
        await window.key(16, "y")
        #expect(window.cardTitle == "y", "what was typed did not reach the new task's card")
    }

    /// The sidebar's Rename and New List, opened while a new task's card in the pane has the caret, take the caret.
    @Test func aSidebarFieldOpenedWhileACardHasTheCaretTakesIt() async throws {
        let window = try WideWindow()
        defer { window.close() }

        await window.sendToPane(.addTaskButtonTapped)
        await window.key(35, "p")
        #expect(window.cardTitle == "p", "the new task's card took no caret; this is the setup")
        await window.sendToSidebar(.renameMenuItemChosen(window.a))
        await window.key(7, "x")
        #expect(window.sidebarField == "x", "what was typed did not reach the field Rename opened")
        await window.key(36, "\r")
        #expect(window.host.model.taskViewList.renaming == nil, "Return did not settle the sidebar's field")

        await window.sendToPane(.addTaskButtonTapped)
        await window.key(35, "p")
        #expect(window.cardTitle == "p", "the new task's card took no caret; this is the setup")
        await window.sendToSidebar(.newListMenuItemChosen(in: nil))
        await window.key(6, "z")
        #expect(window.sidebarField == "z", "what was typed did not reach the field New List opened")
    }

    /// The sidebar's field moved from one row to another, by Rename on the second row or by New List, takes the caret
    /// on the row it moved to.
    @Test func aSidebarFieldMovedToAnotherRowTakesTheCaret() async throws {
        let window = try WideWindow()
        defer { window.close() }

        await window.sendToSidebar(.renameMenuItemChosen(window.a))
        await window.key(7, "x")
        #expect(window.sidebarField == "x", "the sidebar's field took no caret; this is the setup")

        await window.sendToSidebar(.renameMenuItemChosen(window.b))
        #expect(window.host.model.taskViewList.renaming == window.b, "Rename did not move the field to B")
        await window.key(16, "y")
        #expect(window.sidebarField == "y", "what was typed did not reach the field moved to B")

        await window.sendToSidebar(.newListMenuItemChosen(in: nil))
        let renaming = window.host.model.taskViewList.renaming
        #expect(renaming != nil && renaming != window.b, "New List did not move the field to the new list")
        await window.key(6, "z")
        #expect(window.sidebarField == "z", "what was typed did not reach the new list's field")
    }
}

/// A wide window on the Mac in a window of its own, over a database of its own holding the built-in views and the
/// lists A and B, the Inbox's list in its column.
@MainActor private final class WideWindow {
    let a: ViewID
    let b: ViewID
    let host: ModuleHost<AppModule>
    private let app: TodoApp
    private let window: NSWindow
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "todo-apple-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let database = directory.appending(path: "todo.sqlite").path(percentEncoded: false)
        do {
            let store = try Store.open(path: database, device: Store.newDeviceID(), now: Store.systemNow)
            a = try store.createView(NewTaskView(title: "A"))
            b = try store.createView(NewTaskView(title: "B"))
        }
        app = try TodoApp.launch(environment: ["TODO_DB": database])
        host = try app.makeWindow(
            path: nil, width: .wide, day: testDay,
            capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
        ).host
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 1_000, height: 700), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView(host: host))
        window.orderFront(nil)
        settleTheRunLoop()
    }

    /// Closes the window and removes the database's directory.
    func close() {
        window.close()
        try? FileManager.default.removeItem(at: directory)
    }

    /// The text of the sidebar's open field, a list's row's or an area's line's, and nil with none open.
    var sidebarField: String? {
        host.model.taskViewList.browsing.items.lazy.compactMap { item -> String? in
            switch item.kind {
            case .listField(let list): list.field.text
            case .areaField(let field): field.text
            case .list, .area, .areaRow: nil
            }
        }.first
    }

    /// The title of the card that stands first in the pane, a new task's, and nil with none there.
    var cardTitle: String? {
        guard case .wide(let column?, _) = host.model.layout, case .list(let list)? = host.model.screens[column],
              case .list(let blocks) = list.layout, case .card(_, let card)? = blocks.first?.rows.first
        else { return nil }
        return card.title.text
    }

    /// Sends an action of the sidebar as the sidebar does, and lets the window draw what it opened.
    func sendToSidebar(_ action: TaskViewList.UserAction) async {
        host.send(.taskViewList(action))
        await settleTheRunLoopAndTheMainQueue()
    }

    /// Sends an action of the pane's list as the pane does, and lets the window draw what it opened.
    func sendToPane(_ action: TaskList.UserAction) async {
        guard case .wide(let column?, _) = host.model.layout else {
            Issue.record("the Inbox's list stands in the wide window's column; this is the setup")
            return
        }
        host.send(.screen(column, .list(action)))
        await settleTheRunLoopAndTheMainQueue()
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
}

/// Turns the main run loop as `settleTheRunLoop()` does, and lets the main queue run between the turns: a test runs on
/// that queue, which no turn of the run loop drains under it, and SwiftUI hands work to it, the completion of a
/// transaction among them, which is where a field asks the caret back (`ListsNameFields`).
@MainActor func settleTheRunLoopAndTheMainQueue() async {
    for _ in 0..<10 {
        turnTheRunLoopOnce()
        await Task.yield()
    }
}

/// One pass of the main run loop, outside an async body since `RunLoop.run(until:)` is marked unavailable there.
@MainActor private func turnTheRunLoopOnce() {
    RunLoop.main.run(until: Date.now.addingTimeInterval(0.02))
}
