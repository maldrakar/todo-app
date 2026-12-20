// Apps/Apple/Sources/TodoAppleUI/DesignSystem/TitleField.swift
import DesignSystem
import DesignSystemComponents
import SwiftUI

/// The field a row draws while it is being renamed, a view of its own so that each field watches its own focus: the
/// action a lost focus sends names no row, and one flag shared by every row could not tell the field that lost focus
/// from the one a rename moved to. A list's row and an area's line draw it in its model's look (`fieldLook(_:)`), its
/// text and its placeholder its model's, its text selected as it opens where its model says so
/// (`selectsAllOnFocus(_:)`). It sends its model's actions for Return, Esc and a lost focus, and for the text as it is
/// typed what `changed` makes of it, which a model cannot hold (`TextFieldModel`; the owner, on #163's thread
/// r4431104202).
///
/// As in `PlainField`, what is typed goes up only while the field has the focus, and what the field shows is kept in
/// `TypedText` (#250): bound to `model.text` directly, a render drawn from an earlier prefix and handed back to the field
/// after later keystrokes wrote that shorter prefix back into the field and lost the trailing letters before Return.
struct TitleField<Action: Equatable & Sendable>: View {
    private let model: TextFieldModel<Action>
    private let changed: (String) -> Action
    private let send: (Action) -> Void

    /// Whether the caret is in this field, which only the view can know (spec section 2).
    @FocusState private var isFocused: Bool

    /// Whether this field is still on screen: a lost focus settles the rename in the module, and the caret is asked
    /// back only if the field stayed open after that update, which happens when the module refused an empty name
    /// (#248).
    @State private var isOpen = true

    /// What the field shows while what it sent up comes back to it late (`TypedText`; #250).
    @State private var typed: TypedText

    init(_ model: TextFieldModel<Action>, changed: @escaping (String) -> Action, send: @escaping (Action) -> Void) {
        self.model = model
        self.changed = changed
        self.send = send
        _typed = State(initialValue: TypedText(model.text))
    }

    var body: some View {
        TextField(
            model.placeholder,
            text: Binding(get: { typed.text }, set: { text in
                if typed.typed(text, goesUp: isFocused) { send(changed(text)) }
            }),
            prompt: prompt
        )
            // Plain, its look the model's (`fieldLook(_:)`): the Mac's default style draws a bezel of its own inside
            // it, where iOS's draws none.
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onSubmit {
                send(model.submitted)
                typed.settled()
            }
            #if os(macOS)
            // Esc. iOS and watchOS lack the modifier; what cancels a rename there is decided when they arrive.
            .onExitCommand { send(model.cancelled) }
            #endif
            .selectsAllOnFocus(model)
            // A field opens for a person to type in, whether a row's menu, the bar's "+" or the File menu opened it.
            .onAppear {
                isOpen = true
                isFocused = true
            }
            .onDisappear { isOpen = false }
            .onChange(of: isFocused) { _, focused in
                guard !focused else { return }
                // Wait for the transaction `send` drives to finish before asking the caret back: a field that closes
                // on the lost focus has disappeared by then and must leave the caret on whatever took it, such as a
                // new task's card opening in the pane, while one the module kept open after refusing an empty name
                // takes it back (#248).
                var transaction = Transaction()
                transaction.addAnimationCompletion {
                    if isOpen { isFocused = true }
                }
                withTransaction(transaction) { send(model.focusLost) }
                typed.settled()
            }
            .onChange(of: model.text) { _, text in typed.modelHolds(text) }
    }

    /// What the field shows with nothing typed, in its model's colour.
    private var prompt: Text {
        Text(model.placeholder).foregroundStyle(Color(model.style.placeholder))
    }
}

extension View {
    /// A field that selects what it holds as it first takes the focus where its model says so (`TextFieldModel`), so
    /// that a list's name, "New list" or the one a rename opens on, is replaced as a name is typed (`Phone.dc.html`, the
    /// name inputs' `selectAll`; #192).
    func selectsAllOnFocus<Action>(_ field: TextFieldModel<Action>) -> some View {
        selectsAllOnFocus(field.selectsAllOnFocus)
    }

    /// A field that selects what it holds as it first takes the focus where `selects` says so, as the Lists screen's
    /// westron name fields do (#270), whose model says it in westron's vocabulary rather than a `TextFieldModel`.
    func selectsAllOnFocus(_ selects: Bool) -> some View {
        modifier(SelectingAllOnFocus(selects: selects))
    }

    /// A field in its model's look (`TextFieldModel`): its text in the model's font and colour, or the colour given, as
    /// a task's title has while its row leaves (`TaskLeavingStyle`), `padding` in from either end, at least `height`
    /// high, more for a field that grows down as it is typed in, on its background rounded by `cornerRadius`, with the
    /// ring along that edge. How wide it is is the row's or the line's that it stands in, by the model's minimum width.
    func fieldLook<Action>(_ field: TextFieldModel<Action>, color: DesignSystem.Color? = nil) -> some View {
        font(Font(field.style.font))
            .foregroundStyle(Color(color ?? field.style.color))
            .padding(.horizontal, field.style.padding)
            .frame(minHeight: field.style.height)
            .background(Color(field.style.background), in: .rect(cornerRadius: field.style.cornerRadius))
            .overlay { RoundedRectangle(cornerRadius: field.style.cornerRadius).stroke(field.style.ring) }
    }
}

/// What `selectsAllOnFocus(_:)` does. SwiftUI can select a field's text from iOS 18 and the app runs on 17, so the
/// selection is UIKit's, and on the next turn, since a field beginning to edit sets its own caret after this. While
/// that initial programmatic select-all is active on iOS, `InitialSelectionTintGuard` temporarily clears
/// `UITextField.tintColor` so UIKit does not pop bright floating lollipop grabber handles (`UITextEffectsWindow`) above
/// and below `"New list"` on Frame 1, restoring the field's tint immediately on first keystroke, touch, or end-editing
/// (#299). The Mac's field selects its text as it takes the focus, so there it adds nothing. Once: the notification
/// names any field, and the first to begin after this one appears is this one, where the field's focus cannot tell,
/// being false through its own notification and true through another's, so that a card's title tapped after it lost its
/// text to the next letter (the iOS 26.3 simulator, 2026-11-07); and a field that asks the caret back after a lost
/// focus (`TitleField`) would select again what the person has typed.
private struct SelectingAllOnFocus: ViewModifier {
    let selects: Bool

    #if os(iOS)
    /// Whether the field has selected its text on taking the focus, which it does once.
    @State private var hasSelectedAll = false
    /// Temporarily clears `UITextField.tintColor` during initial programmatic select-all so floating grabber handles
    /// stay invisible until the user types, touches the field, or ends editing (#299).
    @State private var tintGuard: InitialSelectionTintGuard?
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
                guard selects, !hasSelectedAll, let field = note.object as? UITextField else { return }
                hasSelectedAll = true
                DispatchQueue.main.async {
                    guard field.isFirstResponder else { return }
                    tintGuard?.restore()
                    tintGuard = InitialSelectionTintGuard(field: field)
                    field.selectedTextRange = field.textRange(
                        from: field.beginningOfDocument,
                        to: field.endOfDocument
                    )
                }
            }
            .onDisappear {
                tintGuard?.restore()
                tintGuard = nil
            }
        #else
        content
        #endif
    }
}

#if os(iOS)
/// Temporarily sets `UITextField.tintColor = .clear` during the field's one-time programmatic select-all on focus so
/// UIKit's floating selection lollipop grabber handles stay invisible while `"New list"` remains genuinely selected
/// for immediate keystroke replacement, then restores the field's original `tintColor` as soon as the person edits
/// text, touches the field, or ends editing (#299).
@MainActor
private final class InitialSelectionTintGuard: NSObject, UIGestureRecognizerDelegate {
    private weak var field: UITextField?
    private let savedTintColor: UIColor?
    private var touchObserver: TouchObserverRecognizer?
    private var notificationTokens: [NSObjectProtocol] = []
    private var isRestored = false

    init(field: UITextField) {
        self.field = field
        self.savedTintColor = field.tintColor
        super.init()
        field.tintColor = .clear

        let observer = TouchObserverRecognizer { [weak self] in
            self?.restore()
        }
        observer.delegate = self
        field.addGestureRecognizer(observer)
        touchObserver = observer

        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(
                forName: UITextField.textDidChangeNotification,
                object: field,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.restore() }
            }
        )
        notificationTokens.append(
            center.addObserver(
                forName: UITextField.textDidEndEditingNotification,
                object: field,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.restore() }
            }
        )
    }

    func restore() {
        guard !isRestored else { return }
        isRestored = true
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        if let touchObserver, let field {
            field.removeGestureRecognizer(touchObserver)
        }
        touchObserver = nil
        field?.tintColor = savedTintColor
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private final class TouchObserverRecognizer: UIGestureRecognizer {
        private let onTouch: @MainActor () -> Void

        init(onTouch: @escaping @MainActor () -> Void) {
            self.onTouch = onTouch
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            onTouch()
            state = .failed
        }
    }
}
#endif
