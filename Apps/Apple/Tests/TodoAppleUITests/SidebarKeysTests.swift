import AppKit
import FeatureModule
import Observation
import SwiftUI
import Testing
import TaskViewListFeature
@testable import TodoAppleUI
import TodoCore

// The Mac sidebar's keys (#165) end to end in the process: `ListsSidebar` over a real `TaskViewList`, in a window off
// the screen that never becomes key and never activates the app, a click and the keys given to it as events through the
// window's `sendEvent`, the way AppKit hands them on. What the sidebar sends is the evidence, and what the module makes
// of it is drawn again, so that a field the module opens is a real field taking the caret.

extension TypingInAWindow {
    /// A click gives the tree the keys: ↓ and ↑ are sent, Return opens the lit row's field, which takes what is typed
    /// and whose own Return settles it, a field settled by Return or cancelled by Esc gives the keys back to the tree
    /// with no click, and ⌘⌫, the Mac's Delete key arriving as U+007F, is sent.
    @Test func theSidebarsKeysReachTheTreeAndItsField() async throws {
        let sidebar = try Sidebar()
        let window = sidebar.window
        defer { window.close() }

        await sidebar.click(sidebar.a)
        #expect(sidebar.sent == [.rowSelected(sidebar.a)])

        await sidebar.key(125, "\u{F701}", [.function, .numericPad])
        await sidebar.key(126, "\u{F700}", [.function, .numericPad])
        #expect(sidebar.sent.suffix(2) == [.downArrowKeyPressed, .upArrowKeyPressed])

        await sidebar.key(36, "\r")
        #expect(sidebar.model.renaming == sidebar.a, "Return opened no field on the lit row")
        await sidebar.key(7, "x")
        #expect(sidebar.sent.contains(.titleFieldChanged("x")), "what was typed did not reach the field Return opened")
        await sidebar.key(36, "\r")
        #expect(sidebar.sent.last == .titleFieldSubmitted, "the field's Return did not settle it")
        #expect(sidebar.model.renaming == nil)
        await sidebar.key(125, "\u{F701}", [.function, .numericPad])
        #expect(sidebar.sent.last == .downArrowKeyPressed, "the field Return settled kept the keys from the tree")

        await sidebar.key(36, "\r")
        #expect(sidebar.model.renaming != nil, "Return opened no field on the lit row")
        await sidebar.key(53, "\u{1B}")
        #expect(sidebar.sent.last == .titleFieldCancelled, "Esc did not cancel the field")
        #expect(sidebar.model.renaming == nil)
        await sidebar.key(125, "\u{F701}", [.function, .numericPad])
        #expect(sidebar.sent.last == .downArrowKeyPressed, "the field Esc cancelled kept the keys from the tree")

        await sidebar.key(51, "\u{7F}", .command)
        #expect(sidebar.sent.last == .commandDeleteKeyPressed, "⌘⌫ did not reach the tree")
    }

    /// A field whose text was cleared and that lost the caret to a click on another row stays open, the empty name
    /// refused, and takes the caret back, so that what is typed next is its name (#248).
    @Test func aFieldWhoseEmptyNameWasRefusedTakesTheCaretBack() async throws {
        let sidebar = try Sidebar()
        let window = sidebar.window
        defer { window.close() }

        await sidebar.click(sidebar.a)
        await sidebar.key(36, "\r")
        await sidebar.key(51, "\u{7F}")
        #expect(sidebar.sent.last == .titleFieldChanged(""), "Delete did not clear the field; this is the setup")

        await sidebar.click(sidebar.b)
        #expect(sidebar.sent.contains(.titleFieldLostFocus), "the click on B took no caret from the field")
        #expect(sidebar.model.renaming == sidebar.a, "the field with the empty name closed")
        #expect(sidebar.model.problem == "A title cannot be empty.")
        await sidebar.key(12, "q")
        #expect(sidebar.sent.last == .titleFieldChanged("q"), "what was typed did not reach the refused field")
    }
}

/// A sidebar on the Mac in a window of its own, over a store in memory holding the built-in views and the lists A and
/// B, and every action it sends, in order.
@MainActor @Observable private final class Sidebar {
    let a: ViewID
    let b: ViewID
    private(set) var model: TaskViewList.Model
    private(set) var sent: [TaskViewList.UserAction] = []
    @ObservationIgnored private let module: TaskViewList
    @ObservationIgnored let window: NSWindow

    init() throws {
        let store = try Store.openInMemory(device: "sidebar-keys-tests", now: Store.systemNow)
        a = try store.createView(NewTaskView(title: "A"))
        b = try store.createView(NewTaskView(title: "B"))
        module = try TaskViewList(
            store: store, route: TaskViewList.Route(list: nil), width: .wide, day: testDay,
            capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
        )
        model = module.model
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 600), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SidebarView(sidebar: self))
        window.orderFront(nil)
        settleTheRunLoop()
    }

    func send(_ action: TaskViewList.UserAction) {
        sent.append(action)
        _ = module.send(.action(action))
        model = module.model
    }

    /// A click in the middle of a row, which stands where the rows above it end, 2 pt under the column's top.
    func click(_ id: ViewID) async {
        let above = model.rows.prefix { $0.id != id }.map(Self.height).reduce(2, +)
        let row = model.rows.first { $0.id == id }.map(Self.height) ?? 0
        let point = NSPoint(x: 100, y: window.frame.height - above - row / 2)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            )!)
        }
        await settleTheRunLoopAndTheMainQueue()
    }

    /// A key pressed and let go, its code, its characters and its flags as AppKit gives them.
    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            )!)
        }
        await settleTheRunLoopAndTheMainQueue()
    }

    private static func height(_ row: TaskViewList.Model.Row) -> CGFloat {
        switch ListsTreeItem.items(of: [row]).first {
        case .list(_, let list): list.style.height
        case .area(_, let line): line.style.height
        case .slot, nil: 0
        }
    }
}

/// The sidebar drawn from the model it holds, sending to it.
private struct SidebarView: View {
    let sidebar: Sidebar

    var body: some View {
        ListsSidebar(model: sidebar.model, send: sidebar.send)
    }
}
