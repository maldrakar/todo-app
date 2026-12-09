// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsSidebar.swift
import SwiftUI
import TaskViewListFeature

/// The list of views in the sidebar of a wide window, the Mac's and the iPad's alike, as the canvas's Mac board draws
/// it (`Mac.dc.html`; Lists screen spec, section 8): the tree (`ListsTree`) on the sidebar colour, which the phone's
/// Lists screen draws too, with the bar at the bottom of the column (`Bar`), the sentence above the bar, and the
/// confirmation of a delete as an alert and Move to… as a sheet (`ListsDialogs`, `MovePickerSheet`). The module builds
/// every model it draws for the wide window, with the sidebar's numbers, so it decides nothing the phone's screen does
/// not: where the platform has edit mode, the iPad's, its rows carry the phone's gestures and its bar is the phone's,
/// "…", the search capsule and "+", and edit mode's; where it has none, the Mac's, the bar is the board's, the search
/// field and "+" with its menu's keys, and the pointer drags a row at any time. A secondary click on the Mac and a long
/// press on the iPad open a row's menu, as `contextMenu` does on each.
///
/// The column is the container's, the view's: the board's sidebar colour behind the tree and the bar, the tree 2 pt
/// below the column's top and its last row 14 above the bar at the end of a scroll (`Mac.dc.html`, the tree's content
/// padding), and its width, which the split view's column takes (`RootView`). The board's top strip with its traffic
/// lights and button, its trailing border and its drawn sideways scroll bar are the platform's: the window's title bar
/// and the split view's own button, divider and scroll bars.
///
/// `ListsSidebar` was probed free as `DesignSystem` was: unresolved in a file importing SwiftUI, Foundation and
/// Observation for macOS 14, iOS 17 and watchOS 10 with Xcode 27.1 (2026-10-31).
struct ListsSidebar: View {
    private let model: TaskViewList.Model
    private let send: (TaskViewList.UserAction) -> Void
    #if !os(watchOS)
    @FocusState private var isTreeFocused: Bool
    /// Whether the open field's last gesture was Return or Esc, which close it with the caret still in it, rather than
    /// the caret going elsewhere, so that the tree takes the keys back once it has closed.
    @State private var isFieldClosedByKey = false
    #endif

    init(model: TaskViewList.Model, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.model = model
        self.send = send
    }

    var body: some View {
        #if os(watchOS)
        column(ListsTree(model: model, send: send))
        #else
        column(
            ListsTree(model: model) { action in
                if model.renaming == nil { isTreeFocused = true }
                switch action {
                case .titleFieldSubmitted, .titleFieldCancelled: isFieldClosedByKey = true
                case .titleFieldLostFocus: isFieldClosedByKey = false
                default: break
                }
                send(action)
            }
            .modifier(SidebarKeys(isFocused: $isTreeFocused, isFieldOpen: model.renaming != nil, send: send))
            .onChange(of: model.renaming) { _, renaming in
                guard renaming == nil, isFieldClosedByKey else { return }
                isFieldClosedByKey = false
                isTreeFocused = true
            }
        )
        #endif
    }

    /// The tree on the sidebar colour, with the bar under it and the dialogs over it.
    private func column(_ tree: some View) -> some View {
        tree
            .background(Color(.sidebar))
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear
                    .frame(height: 2)
                    .allowsHitTesting(false)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .modifier(ListsDialogs(model: model, send: send) { MovePickerSheet(model: $0, send: send) })
    }

    /// The bar at the bottom of the column, on the sidebar colour so that the rows scroll under it unseen, and the
    /// sentence under the rows above it, where it stays as the phone's does, with the root's strip under the window
    /// below both (`RootView`); the sentence's strip is the one every module's sentence shares, whose look no
    /// component's model holds yet (Lists screen plan, Task 8). The 14 pt above them are clear, so that a row scrolled
    /// under them shows, and take no touch, so that it is still tapped there.
    private var bottom: some View {
        VStack(spacing: 0) {
            if let problem = model.problem {
                Text(problem).listsSentence(on: .sidebar)
            }
            Bar(model.bar, send: send)
                .frame(maxWidth: .infinity)
                .background(Color(.sidebar))
        }
        .padding(.top, 14)
    }
}

#if !os(watchOS)
/// The keys of the sidebar's tree, the Mac's and the iPad's with a hardware keyboard (#165): ↑, ↓, ←, → and Return with
/// none of the modifiers a shortcut is made of, and ⌘⌫, each sent as the action named for it, and held down an arrow
/// repeats. Which row a key is about and what it does there is the module's: the view reads the key and nothing else.
///
/// The tree takes the keyboard's focus as a sidebar does, from a click or a tap on it, and draws no ring for it, the lit
/// row being what the keys move. Each action the tree sends asks for the focus by hand (`ListsSidebar`), since the rows'
/// buttons, and on the Mac the pointer's drag, take a click or a tap before a focusable tree would
/// (`FocusInteractions.edit`). A field opened in the tree asks for the focus after that and keeps it, and while it is
/// open the keys are the field's, Return settling it and the arrows moving its caret, so the tree lets them through and
/// asks for no focus: the field's own actions, its text written back as it takes the caret among them, would take the
/// caret from it, and the field opened by Return would take no key (`SidebarKeysTests`). A field that Return settles or
/// Esc cancels gives the tree the focus back as it closes, so that the keys go on without a click; one that closes
/// because the caret went elsewhere leaves the focus where it went. The phone's Lists screen has none of this: a key there would push a list over the screen it was pressed on. Left out
/// on the watch, which has no `onKeyPress`.
///
/// `SidebarKeys` was probed free as `DesignSystem` was: unresolved in a file importing SwiftUI, Foundation and
/// Observation for macOS 14, iOS 17 and watchOS 10 with Xcode 27.2 (2026-12-09).
private struct SidebarKeys: ViewModifier {
    let isFocused: FocusState<Bool>.Binding
    let isFieldOpen: Bool
    let send: (TaskViewList.UserAction) -> Void

    func body(content: Content) -> some View {
        content
            .focusable(interactions: .edit)
            .focused(isFocused)
            .focusEffectDisabled()
            .onKeyPress(.upArrow, phases: Self.repeating, action: pressed(.upArrowKeyPressed))
            .onKeyPress(.downArrow, phases: Self.repeating, action: pressed(.downArrowKeyPressed))
            .onKeyPress(.leftArrow, phases: Self.repeating, action: pressed(.leftArrowKeyPressed))
            .onKeyPress(.rightArrow, phases: Self.repeating, action: pressed(.rightArrowKeyPressed))
            .onKeyPress(.return, phases: .down, action: pressed(.returnKeyPressed))
            .onKeyPress(keys: Self.delete, phases: .down, action: pressed(.commandDeleteKeyPressed, with: .command))
    }

    /// The Delete key: `KeyEquivalent.delete` is U+0008, and the Mac's key arrives as U+007F (`SidebarKeysTests`).
    private static let delete: Set<KeyEquivalent> = [.delete, KeyEquivalent("\u{7F}")]

    /// Sends the action of a key pressed with exactly the shortcut's modifiers given, and lets any other press through,
    /// a field's among them. Caps Lock and the flags a key carries of itself, the arrows' function and keypad flags on
    /// the Mac, leave it the same key.
    private func pressed(
        _ action: TaskViewList.UserAction, with modifiers: EventModifiers = []
    ) -> (KeyPress) -> KeyPress.Result {
        { press in
            guard !isFieldOpen, press.modifiers.intersection([.command, .option, .control, .shift]) == modifiers else {
                return .ignored
            }
            send(action)
            return .handled
        }
    }

    /// A press and its repeats while the key is held.
    private static let repeating: KeyPress.Phases = [.down, .repeat]
}
#endif
