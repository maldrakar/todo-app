// Sources/Features/TaskViewList/TaskViewList+Model.swift
import DesignSystemComponents
import TodoCore

extension TaskViewList {
    /// What a view draws: the tree and bottom toolbar in westron's vocabulary (`browsing`), the row being renamed,
    /// whether the tree takes the keyboard's focus back from a closed field, whether the screen is in edit mode, the
    /// "+" menu for the app's menu bar, the confirmation dialog up over the rows, and the sentence.
    public struct Model: Equatable, Sendable {
        /// The id of the row whose field is open, and nil when no row drawn has one: what a view reads to show the
        /// field as it opens, instead of searching the rows for it (the owner's 👍 on #160's thread r4415002151). It
        /// comes off the same drawn rows as the field, so the two name the same row or none, and a row a fold hides has
        /// no field drawn.
        public let renaming: ViewID?

        /// Whether the tree takes the keyboard's focus back from the field that closed last on it, which it does when
        /// that field closed by its own Return or Esc, the caret still in it (#165): true from the moment such a field
        /// closes until the next field opens, whatever is sent between, and false before any field has closed, while a
        /// field is open, a name Return could not settle keeping it open, and after a field that closed because the
        /// focus went elsewhere, which leaves the focus where it went. A view whose tree takes keys gives the tree the
        /// focus as this turns true; one whose tree takes none, the phone's Lists screen, does not read it.
        public let treeTakesKeysBack: Bool

        /// Whether the screen is in edit mode, entered from "…" and left with Done (spec section 7). Platforms without
        /// edit mode (macOS) never enter it and drag rows at any time. Session state, which no relaunch restores
        /// (ADR-0009, amendment of 2026-10-25).
        public let isEditing: Bool

        /// The menu of the bar's "+", which makes a task, a list or an area, with its shortcuts where the platform has
        /// no edit mode, named once more for the app's menu bar, which draws its items wherever the bar is, in edit
        /// mode and with the sidebar hidden too: on the Mac a closed menu's items answer no key, so ⌘N and ⇧⌘N are the
        /// menu bar's (the controller's ruling on #149's hand check, 2026-10-31).
        public let addMenu: MenuModel<UserAction>

        /// The confirmation of a delete while it is up, and nil when none is: a view draws it as an alert, its title
        /// and message with its two choices, which send `deleteConfirmed` and `deleteCancelled` (spec section 6). It
        /// is the module's state and not a screen, and no relaunch restores it (ADR-0009, amendment of 2026-10-25).
        public let confirmation: ConfirmationModel<UserAction>?

        /// What went wrong, as the finished sentence the view shows, and nil when there is nothing to say:
        /// `send` cannot throw, so a failure inside it has nowhere else to go, and a view that had to spell one
        /// would be a view holding logic (spec section 2). A list that could not be opened is said here, where
        /// the list that stays open is drawn beside it; what the list says about itself is in its own model.
        public let problem: String?

        /// The tree and bottom bar in westron's vocabulary (#258, #270, #301), drawn on both the narrow Lists screen
        /// and the wide Mac/iPad sidebar while browsing, in edit mode, with a name field open, and when empty (#269).
        public let browsing: Browsing
    }
}
