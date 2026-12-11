import AppKit
import DesignSystem
import DesignSystemComponents
import Observation
import SwiftUI
import Testing
@testable import TodoAppleUI

// Fast typing into `TitleField` under a lagging model (#250), end to end in the process: a real `TitleField` in a
// window off the screen that never becomes key and never activates the app, keys given through `sendEvent`, and the
// model's text driven behind the keystrokes the way a slow render hands an older model back to the field.

extension TypingInAWindow {
    /// Keystrokes followed by a lagging model drawn at an earlier prefix, and then Return at once, keep every letter
    /// typed: the older model does not write the shorter prefix back into the field before Return commits (#250).
    @Test func aLaggingModelBeforeReturnTakesNoLetterBackFromTitleField() async {
        let harness = TitleFieldHarness(text: "Spare")
        defer { harness.close() }

        await harness.key(3, "F")
        await harness.key(31, "o")
        await harness.key(31, "o")
        await harness.key(2, "d")
        #expect(harness.draft == "Food", "typing did not reach TitleField; this is the setup")

        // A render drawn after "F" arrives after "o", "o" and "d" have already been typed, right before Return.
        await harness.deliverModel("F")
        await harness.key(36, "\r")
        #expect(harness.draft == "Food", "the lagging model wrote \"F\" back before Return")
        #expect(harness.sent.last == .submitted, "Return did not submit TitleField")
    }

    /// Keystrokes followed by a lagging model and more keystrokes before Return keep every letter typed (#250).
    @Test func aLaggingModelMidWordTakesNoLetterBackFromTitleField() async {
        let harness = TitleFieldHarness(text: "New list")
        defer { harness.close() }

        await harness.key(5, "G")
        await harness.key(15, "r")
        await harness.key(31, "o")
        #expect(harness.draft == "Gro", "initial typing did not reach TitleField; this is the setup")

        // A render drawn after "G" arrives after "r" and "o" have already been typed.
        await harness.deliverModel("G")
        await harness.key(8, "c")
        await harness.key(36, "\r")
        #expect(harness.draft == "Groc", "the lagging model wiped letters before the next keystroke and Return")
        #expect(harness.sent.last == .submitted, "Return did not submit TitleField")
    }
}

/// A real `TitleField` in an off-screen window whose model updates only when the test calls `deliverModel(_:)`, so a
/// test can deliver an older prefix after later keystrokes have arrived.
@MainActor @Observable private final class TitleFieldHarness {
    enum Action: Equatable, Sendable {
        case changed(String)
        case submitted
        case cancelled
        case focusLost
    }

    private(set) var modelText: String
    private(set) var isOpen = true
    private(set) var draft: String
    private(set) var sent: [Action] = []
    @ObservationIgnored private let window: NSWindow

    init(text: String) {
        modelText = text
        draft = text
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 300, height: 100), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HarnessView(harness: self))
        window.orderFront(nil)
        settleTheRunLoop()
    }

    func close() {
        isOpen = false
        window.close()
    }

    var fieldModel: TextFieldModel<Action> {
        TextFieldModel(
            text: modelText,
            placeholder: "List name",
            style: FieldStyle(
                font: .rowTitle,
                color: .ink,
                placeholder: .placeholder,
                background: .surface,
                minimumWidth: 140,
                height: 30,
                padding: 6,
                cornerRadius: 6,
                ring: LineStyle(color: .accent, width: 1, dash: [])
            ),
            submitted: .submitted,
            cancelled: .cancelled,
            focusLost: .focusLost,
            selectsAllOnFocus: true
        )
    }

    func send(_ action: Action) {
        sent.append(action)
        switch action {
        case .changed(let text):
            draft = text
        case .submitted, .cancelled, .focusLost:
            isOpen = false
        }
    }

    /// Hands `text` to the view as `model.text` and lets SwiftUI finish its render pass.
    func deliverModel(_ text: String) async {
        modelText = text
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

/// The harness's `TitleField`, re-evaluated whenever `harness.modelText` changes and removed once closed.
private struct HarnessView: View {
    let harness: TitleFieldHarness

    var body: some View {
        if harness.isOpen {
            TitleField(harness.fieldModel, changed: TitleFieldHarness.Action.changed, send: harness.send)
                .frame(width: 240, height: 40)
        }
    }
}
