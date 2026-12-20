// Sources/Features/TaskViewList/TaskViewList+Browsing.swift
import TodoCore
import WestronContract
import WestronTokens

extension TaskViewList.Model {
    /// The Lists screen's tree and bottom toolbar in westron's vocabulary, while browsing (#258), in edit mode and with
    /// a name field open (#270).
    ///
    /// Visible rows live in one flat array (`items`), built in a single pass over `shown.rows` with no recursion
    /// over tree depth (`docs/style.md`, "No recursion over data-shaped depth").
    public struct Browsing: Equatable, Sendable {
        /// One visible row of the tree: an area's rule or row, a list's row, or the name field open in place of one.
        public struct Item: Equatable, Sendable, Identifiable {
            public let id: ViewID
            public let kind: Kind
        }

        /// What a visible row of the tree is, every case drawn by the view's one switch.
        public enum Kind: Equatable, Sendable {
            /// An area's rule while browsing, with its context menu.
            case area(AreaRule)
            /// An area's pressable row in edit mode: its labelled rule, with the grip at its end.
            case areaRow(AreaRow)
            /// A list's row.
            case list(ListItem)
            /// The name field open in place of a list's row (`renaming-list-row`).
            case listField(ListField)
            /// The name field open in place of an area's rule (`renaming-area-line`).
            case areaField(Field)
        }

        /// An area's rule heading and its context menu.
        public struct AreaRule: Equatable, Sendable {
            /// Uppercased area title for `Rule(label)`, or nil for an unnamed area (`Rule()`).
            public let label: String?

            /// Context menu opened by a long press on this area's rule.
            public let menu: ContextMenu
        }

        /// An area's row in edit mode, which a tap renames.
        public struct AreaRow: Equatable, Sendable {
            /// Uppercased area title for `Rule(label)`, or "AREA" for an unnamed area, the label a tap renames it by.
            public let label: String

            /// Action sent when tapping the row.
            public let selectAction: TaskViewList.UserAction
        }

        /// One visible list row of the tree.
        public struct ListItem: Equatable, Sendable {
            public let title: String
            public let icon: Westron.Icon
            public let category: Westron.Category?

            /// Open-task count formatted as text, or nil when zero, uncounted or in edit mode.
            public let count: String?

            /// Nesting level for `WestronUI.ListRow(level:)`: 0 at the root and directly under an area, +1 per nested list.
            public let level: Int

            /// Whether this branch is unfolded when it has children (`!collapsedViews.contains(id)`).
            public let isExpanded: Bool

            /// Whether this row carries the open-list highlight (including when an open descendant is hidden inside
            /// this collapsed branch); never in edit mode.
            public let isSelected: Bool

            /// Whether the row ends with the decorative grip, which it does in edit mode.
            public let showsGrip: Bool

            /// Action sent when tapping the row: opening its list while browsing, opening its name field in edit mode.
            public let selectAction: TaskViewList.UserAction

            /// Action sent when toggling the disclosure chevron; nil on a leaf with no children.
            public let toggleAction: TaskViewList.UserAction?

            /// Context menu opened by a long press on this row, and nil in edit mode, where the long press is the drag's.
            public let menu: ContextMenu?
        }

        /// A name field open in place of a row: its text, the draft as typed, what it shows with nothing typed and what
        /// it is named to assistive technology, whether it selects its text as it opens, and what Return, Esc and a
        /// lost focus send. What a keystroke sends is `titleFieldChanged` with the text, which a model cannot hold.
        public struct Field: Equatable, Sendable {
            public let text: String
            public let placeholder: String
            public let accessibilityLabel: String
            public let selectsAllOnFocus: Bool
            public let submitted: TaskViewList.UserAction
            public let cancelled: TaskViewList.UserAction
            public let lostFocus: TaskViewList.UserAction
        }

        /// A list's name field, at the list's tile and level, with the sentence that refused an empty name under it.
        public struct ListField: Equatable, Sendable {
            public let icon: Westron.Icon
            public let category: Westron.Category?
            public let level: Int
            public let field: Field

            /// "A title cannot be empty." while the module refuses the empty name typed here, and nil otherwise.
            public let error: String?
        }

        /// A system menu or context menu: sections separated by dividers, each holding finished items.
        public struct ContextMenu: Equatable, Sendable {
            public struct Section: Equatable, Sendable {
                public let items: [Item]
            }

            public struct Item: Equatable, Sendable {
                /// Keyboard shortcut shown beside a menu item on platforms with a keyboard (such as ⌘N on New task).
                public struct Shortcut: Equatable, Sendable {
                    public enum Modifier: Equatable, Sendable {
                        case command
                        case shift
                    }

                    public let key: Character
                    public let modifiers: [Modifier]

                    public init(key: Character, modifiers: [Modifier]) {
                        self.key = key
                        self.modifiers = modifiers
                    }
                }

                public let title: String
                public let icon: Westron.Icon
                public let isDestructive: Bool
                public let shortcut: Shortcut?
                public let action: TaskViewList.UserAction

                public init(
                    title: String,
                    icon: Westron.Icon,
                    isDestructive: Bool,
                    shortcut: Shortcut? = nil,
                    action: TaskViewList.UserAction
                ) {
                    self.title = title
                    self.icon = icon
                    self.isDestructive = isDestructive
                    self.shortcut = shortcut
                    self.action = action
                }
            }

            public let sections: [Section]
        }

        /// A menu trigger on the bottom toolbar (`More` or `Add`).
        public struct ToolbarMenu: Equatable, Sendable {
            public let label: String
            public let icon: Westron.Icon
            public let variant: ButtonVariant
            public let menu: ContextMenu
        }

        /// A button on the bottom toolbar (edit mode's `Done`).
        public struct ToolbarButton: Equatable, Sendable {
            public let label: String
            public let icon: Westron.Icon
            public let action: TaskViewList.UserAction
        }

        /// The inert search item on the bottom toolbar (until the Search epic).
        public struct SearchItem: Equatable, Sendable {
            public let placeholder: String
            public let icon: Westron.Icon
        }

        /// The bottom toolbar, as browsing or edit mode has it.
        public enum BottomBar: Equatable, Sendable {
            case browsing(BrowsingBar)
            case editing(EditingBar)
        }

        /// The bottom toolbar while browsing.
        public struct BrowsingBar: Equatable, Sendable {
            /// Present on platforms with edit mode; nil where edit mode is absent.
            public let more: ToolbarMenu?
            public let search: SearchItem
            public let add: ToolbarMenu
        }

        /// The bottom toolbar in edit mode (Variant 1 of the prototype, Done moved by the owner, #275): no More and no
        /// search, the neutral `Add` menu with New list and New area, and Done right of it at the trailing edge.
        public struct EditingBar: Equatable, Sendable {
            public let done: ToolbarButton
            public let add: ToolbarMenu
        }

        /// The screen's empty state (westron's `empty-state` pattern): the neutral tile's glyph, the title that names
        /// the state, the message that names the control, and the one action, with its title, that fills the screen.
        public struct EmptyState: Equatable, Sendable {
            public let icon: Westron.Icon
            public let title: String
            public let message: String
            public let actionTitle: String
            public let action: TaskViewList.UserAction
        }

        /// Visible rows of the tree in tree order, with descendants of collapsed folders omitted.
        public let items: [Item]

        /// The empty state while no view is left, the built-ins deleted too, and nil while any row is (#269): it stands
        /// where the tree would, and goes with the first row.
        public let empty: EmptyState?

        /// The bottom toolbar.
        public let bar: BottomBar

        /// The id of the row whose name field is open, which the view scrolls into sight, and nil when none is drawn.
        public let renaming: ViewID?

        /// Whether rows can be lifted for the drag: in edit mode, or at any time where the platform has no edit mode,
        /// while no name field is open.
        public let dragsRows: Bool

        /// The sentence of the status line, and nil when there is none or when it is the refusal shown under the
        /// open list's field (`ListField.error`), which it is not repeated beside.
        public let problem: String?
    }
}

extension TaskViewList {
    /// Builds the visible tree and bottom toolbar in one linear pass over `shown` rows (where collapsed branches are
    /// already omitted and `highlighted` already points to any outermost collapsed ancestor), with the open rename's
    /// draft on its row's field. `refusal` is the refusal of an empty name, which stands under a list's field.
    static func browsing(
        _ shown: [ReadRow], counts: [ViewID: Int], collapsedViews: Set<ViewID>, highlighted: ViewID?,
        opensWindowsBeside: Bool, hasEditMode: Bool, isEditing: Bool, rename: (id: ViewID, draft: String)?,
        problem: String?, refusal: String?
    ) -> Model.Browsing {
        var renaming: ViewID?
        var refusalShown = false
        let items = shown.map { row in
            let kind: Model.Browsing.Kind
            if let rename, rename.id == row.id {
                renaming = row.id
                switch row.kind {
                case .area:
                    kind = .areaField(browsingField(rename.draft, placeholder: "AREA", label: "Area name"))
                case .list:
                    refusalShown = refusal != nil
                    kind = .listField(Model.Browsing.ListField(
                        icon: westronIcon(for: row.icon),
                        category: westronCategory(for: row.color?.rawValue),
                        level: row.depth,
                        field: browsingField(rename.draft, placeholder: "List name", label: "List name"),
                        error: refusal
                    ))
                }
            } else {
                switch row.kind {
                case .area where isEditing:
                    kind = .areaRow(Model.Browsing.AreaRow(
                        label: row.title.isEmpty ? "AREA" : row.title.uppercased(),
                        selectAction: .rowSelected(row.id)
                    ))
                case .area:
                    kind = .area(Model.Browsing.AreaRule(
                        label: row.title.isEmpty ? nil : row.title.uppercased(),
                        menu: browsingAreaMenu(row.id)
                    ))
                case .list:
                    kind = .list(Model.Browsing.ListItem(
                        title: row.title,
                        icon: westronIcon(for: row.icon),
                        category: westronCategory(for: row.color?.rawValue),
                        count: isEditing ? nil : counts[row.id].flatMap { $0 > 0 ? String($0) : nil },
                        level: row.depth,
                        isExpanded: !collapsedViews.contains(row.id),
                        isSelected: !isEditing && row.id == highlighted,
                        showsGrip: isEditing,
                        selectAction: .rowSelected(row.id),
                        toggleAction: row.hasChildren ? .disclosureTapped(row.id) : nil,
                        menu: isEditing ? nil : browsingListMenu(row.id, opensWindowsBeside: opensWindowsBeside)
                    ))
                }
            }
            return Model.Browsing.Item(id: row.id, kind: kind)
        }

        let bar: Model.Browsing.BottomBar = if isEditing {
            .editing(browsingEditingBar)
        } else {
            .browsing(Model.Browsing.BrowsingBar(
                more: hasEditMode ? browsingMoreMenu : nil,
                search: browsingSearchItem,
                add: hasEditMode ? browsingAddMenu : browsingAddMenuWithoutEditMode
            ))
        }

        return Model.Browsing(
            items: items, empty: items.isEmpty ? browsingEmptyState : nil, bar: bar, renaming: renaming,
            dragsRows: (isEditing || !hasEditMode) && rename == nil, problem: refusalShown ? nil : problem
        )
    }

    /// A row's name field holding the draft, its text selected as it opens, as `New list` and a rename both open.
    private static func browsingField(_ draft: String, placeholder: String, label: String) -> Model.Browsing.Field {
        Model.Browsing.Field(
            text: draft, placeholder: placeholder, accessibilityLabel: label, selectsAllOnFocus: true,
            submitted: .titleFieldSubmitted, cancelled: .titleFieldCancelled, lostFocus: .titleFieldLostFocus
        )
    }

    /// Maps a stored color name to `Westron.Category?` (owner decision, 2026-12-12):
    /// `"rose"` (Upcoming's seed color) → `.pink`; `"stone"` (Trash's seed color) → `nil` (neutral tile);
    /// any string matching `Westron.Category(rawValue:)` → that category; absent or unknown → `nil`.
    private static func westronCategory(for colorName: String?) -> Westron.Category? {
        guard let colorName else { return nil }
        switch colorName {
        case "rose": return .pink
        case "stone": return nil
        default: return Westron.Category(rawValue: colorName)
        }
    }

    /// Maps a stored icon name to `Westron.Icon`, falling back to `.fallback` (`.bullets`) for absent or unknown names.
    private static func westronIcon(for name: String?) -> Westron.Icon {
        name.flatMap(Westron.Icon.init(rawValue:)) ?? .fallback
    }

    private static func browsingListMenu(_ id: ViewID, opensWindowsBeside: Bool) -> Model.Browsing.ContextMenu {
        var primary: [Model.Browsing.ContextMenu.Item] = [
            .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(id)),
            .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: id)),
        ]
        if opensWindowsBeside {
            primary.append(.init(
                title: "Open in new window", icon: .newWindow, isDestructive: false,
                action: .openInNewWindowMenuItemChosen(id)
            ))
        }
        return Model.Browsing.ContextMenu(sections: [
            .init(items: primary),
            .init(items: [
                .init(title: "Delete", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(id)),
            ]),
        ])
    }

    private static func browsingAreaMenu(_ id: ViewID) -> Model.Browsing.ContextMenu {
        Model.Browsing.ContextMenu(sections: [
            .init(items: [
                .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(id)),
                .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: id)),
            ]),
            .init(items: [
                .init(title: "Delete area", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(id)),
            ]),
        ])
    }

    /// The empty state of `iphone-browsing.brief.md`, `Screen "Lists", empty`: the neutral `bullets` tile, and New
    /// list, which runs "+" → New list's action, since every other way to make a list is behind a menu (westron's
    /// `patterns/empty-state.md`, rule 4).
    private static let browsingEmptyState = Model.Browsing.EmptyState(
        icon: .bullets,
        title: "No lists yet",
        message: "Lists you make with New list will show up here.",
        actionTitle: "New list",
        action: .newListMenuItemChosen(in: nil)
    )

    private static let browsingMoreMenu = Model.Browsing.ToolbarMenu(
        label: "More",
        icon: .ellipsis,
        variant: .secondary,
        menu: .init(sections: [
            .init(items: [
                .init(title: "Edit", icon: .grip, isDestructive: false, action: .editMenuItemChosen),
            ]),
        ])
    )

    private static let browsingSearchItem = Model.Browsing.SearchItem(
        placeholder: "Search",
        icon: .magnifier
    )

    private static let browsingAddMenu = makeBrowsingAddMenu(
        variant: .primary,
        newTaskShortcut: nil,
        newListShortcut: nil
    )

    private static let browsingAddMenuWithoutEditMode = makeBrowsingAddMenu(
        variant: .secondary,
        newTaskShortcut: .init(key: "n", modifiers: [.command]),
        newListShortcut: .init(key: "n", modifiers: [.shift, .command])
    )

    private static func makeBrowsingAddMenu(
        variant: ButtonVariant,
        newTaskShortcut: Model.Browsing.ContextMenu.Item.Shortcut?,
        newListShortcut: Model.Browsing.ContextMenu.Item.Shortcut?
    ) -> Model.Browsing.ToolbarMenu {
        Model.Browsing.ToolbarMenu(
            label: "Add",
            icon: .plus,
            variant: variant,
            menu: .init(sections: [
                .init(items: [
                    .init(
                        title: "New task", icon: .checkCircle, isDestructive: false, shortcut: newTaskShortcut,
                        action: .newTaskMenuItemChosen
                    ),
                    .init(
                        title: "New list", icon: .list, isDestructive: false, shortcut: newListShortcut,
                        action: .newListMenuItemChosen(in: nil)
                    ),
                    .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
                ]),
            ])
        )
    }

    /// Edit mode's bar, Variant 1 of `iphone-browsing.brief.md` ("Lists — Edit mode & Rename") with Done at the trailing
    /// edge (#275): the neutral "+" menu, without New task while editing, and Done, the check that ends edit mode.
    private static let browsingEditingBar = Model.Browsing.EditingBar(
        done: Model.Browsing.ToolbarButton(label: "Done", icon: .check, action: .doneButtonTapped),
        add: Model.Browsing.ToolbarMenu(
            label: "Add",
            icon: .plus,
            variant: .secondary,
            menu: .init(sections: [
                .init(items: [
                    .init(title: "New list", icon: .list, isDestructive: false, action: .newListMenuItemChosen(in: nil)),
                    .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
                ]),
            ])
        )
    )
}
