// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsSidebar.swift
import SwiftUI
import TaskViewListFeature

/// The list of views in the sidebar of a wide window, on macOS and regular-width iPad (`NavigationSplitView` sidebar),
/// built from `WestronUI` (`ListsBrowsingView`; #301):
/// - On iPad (`#if !os(macOS)`), comfortable touch rows (`.listRowNavigation()`), edit-mode drag-and-drop via
///   `ListsDragGesture`, and the size-L Liquid Glass bottom toolbar (`.toolbar(placement: .bottomBar)`), keeping the
///   column's top navigation bar visible so `NavigationSplitView`'s system Hide/Show Sidebar control stays reachable.
/// - On macOS (`#if os(macOS)`), compact native 28 pt `WestronUI.ListRow` rows (without `.listRowNavigation()`),
///   direct pointer drag-and-drop at any time without edit mode (including named and unnamed area dividers), and the
///   compact Westron bottom bar (inert framed search field + secondary icon-only "+" menu with ⌘N / ⇧⌘N).
/// - Keyboard navigation (`SidebarKeys`: ↑, ↓, ←, →, Return, ⌘⌫) and delete confirmation alert (`ListsDialogs`).
struct ListsSidebar: View {
    private let model: TaskViewList.Model
    private let send: (TaskViewList.UserAction) -> Void
    private let geometry: ListsBrowsingDrag.Geometry
    private let driver: ListsBrowsingDrag.PhaseDriver?
    #if !os(watchOS)
    /// Whether the tree has the keyboard's focus, which the view alone can know: asked for by every action the tree
    /// sends while no field is open, and when the module says the tree takes the keys back from a field that closed
    /// (`TaskViewList.Model.treeTakesKeysBack`), as `SidebarKeys` tells.
    @FocusState private var isTreeFocused: Bool
    #endif

    init(
        model: TaskViewList.Model,
        send: @escaping (TaskViewList.UserAction) -> Void,
        geometry: ListsBrowsingDrag.Geometry = ListsBrowsingDrag.Geometry(),
        driver: ListsBrowsingDrag.PhaseDriver? = nil
    ) {
        self.model = model
        self.send = send
        self.geometry = geometry
        self.driver = driver
    }

    var body: some View {
        #if os(watchOS)
        ListsBrowsingView(
            browsing: model.browsing,
            isSidebar: true,
            send: send,
            geometry: geometry,
            driver: driver
        )
        .modifier(ListsDialogs(model: model, send: send))
        #else
        ListsBrowsingView(
            browsing: model.browsing,
            isSidebar: true,
            send: { action in
                if model.renaming == nil { isTreeFocused = true }
                send(action)
            },
            geometry: geometry,
            driver: driver
        )
        .modifier(SidebarKeys(isFocused: $isTreeFocused, isFieldOpen: model.renaming != nil, send: send))
        .onChange(of: model.treeTakesKeysBack) { _, takesKeysBack in
            if takesKeysBack { isTreeFocused = true }
        }
        .modifier(ListsDialogs(model: model, send: send))
        #endif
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
/// caret from it, and the field opened by Return would take no key (`SidebarKeysTests`). Which field gives the keys back
/// as it closes is the module's to say (`TaskViewList.Model.treeTakesKeysBack`): one that its Return settles or Esc
/// cancels, so that the keys go on without a click, and not one that closes because the caret went elsewhere, which
/// leaves the focus where it went; the tree asks for the focus as that value turns true. The phone's Lists screen has
/// none of this: a key there would push a list over the screen it was pressed on. Left out on the watch, which has no
/// `onKeyPress`.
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
