// Sources/Features/TaskViewList/TaskViewList+Browsing.swift
import TodoCore
import WestronContract
import WestronTokens

extension TaskViewList.Model {
    /// The Lists screen's browsing tree and floating bottom bar in westron's vocabulary (#258).
    ///
    /// Visible rows live in one flat array (`items`), built in a single pass over `shown.rows` with no recursion
    /// over tree depth (`docs/style.md`, "No recursion over data-shaped depth").
    public struct Browsing: Equatable, Sendable {
        /// One visible row of the browsing tree: either an area separator or a list row.
        public struct Item: Equatable, Sendable, Identifiable {
            public let id: ViewID
            public let kind: Kind
        }

        /// What a visible row of the browsing tree is: an area's rule or a list's row.
        public enum Kind: Equatable, Sendable {
            case area(AreaRule)
            case list(ListItem)
        }

        /// An area's rule heading and its context menu.
        public struct AreaRule: Equatable, Sendable {
            /// Uppercased area title for `Rule(label)`, or nil for an unnamed area (`Rule()`).
            public let label: String?

            /// Context menu opened by a long press on this area's rule.
            public let menu: ContextMenu
        }

        /// One visible list row of the browsing tree.
        public struct ListItem: Equatable, Sendable {
            public let title: String
            public let icon: Westron.Icon
            public let category: Westron.Category?

            /// Open-task count formatted as text, or nil when zero or uncounted.
            public let count: String?

            /// Nesting level for `WestronUI.ListRow(level:)`: 0 at the root and directly under an area, +1 per nested list.
            public let level: Int

            /// Whether this branch is unfolded when it has children (`!collapsedViews.contains(id)`).
            public let isExpanded: Bool

            /// Whether this row carries the open-list highlight (including when an open descendant is hidden inside
            /// this collapsed branch).
            public let isSelected: Bool

            /// Action sent when tapping the row.
            public let selectAction: TaskViewList.UserAction

            /// Action sent when toggling the disclosure chevron; nil on a leaf with no children.
            public let toggleAction: TaskViewList.UserAction?

            /// Context menu opened by a long press on this row.
            public let menu: ContextMenu
        }

        /// A system menu or context menu: sections separated by dividers, each holding finished items.
        public struct ContextMenu: Equatable, Sendable {
            public struct Section: Equatable, Sendable {
                public let items: [Item]
            }

            public struct Item: Equatable, Sendable {
                public let title: String
                public let icon: Westron.Icon
                public let isDestructive: Bool
                public let action: TaskViewList.UserAction
            }

            public let sections: [Section]
        }

        /// A floating icon-only menu trigger on the bottom bar (`More` or `Add`).
        public struct FloatingMenuButton: Equatable, Sendable {
            public let label: String
            public let icon: Westron.Icon
            public let variant: ButtonVariant
            public let size: ButtonSize
            public let menu: ContextMenu
        }

        /// The inert search field on the bottom bar (until the Search epic).
        public struct SearchField: Equatable, Sendable {
            public let placeholder: String
            public let variant: TextFieldVariant
            public let size: TextFieldSize
            public let leadingIcon: Westron.Icon
        }

        /// The floating bottom bar in browsing mode.
        public struct BottomBar: Equatable, Sendable {
            /// Present on platforms with edit mode; nil where edit mode is absent.
            public let more: FloatingMenuButton?
            public let search: SearchField
            public let add: FloatingMenuButton
        }

        /// Visible rows of the browsing tree in tree order, with descendants of collapsed folders omitted.
        public let items: [Item]

        /// The floating bottom bar.
        public let bar: BottomBar
    }
}

extension TaskViewList {
    /// Builds the visible browsing tree and floating bottom bar in one linear pass over `shown` rows (where collapsed
    /// branches are already omitted and `highlighted` already points to any outermost collapsed ancestor).
    static func browsing(
        _ shown: [ReadRow], counts: [ViewID: Int], collapsedViews: Set<ViewID>, highlighted: ViewID?,
        opensWindowsBeside: Bool, hasEditMode: Bool
    ) -> Model.Browsing {
        let items = shown.map { row in
            let kind: Model.Browsing.Kind = switch row.kind {
            case .area:
                .area(Model.Browsing.AreaRule(
                    label: row.title.isEmpty ? nil : row.title.uppercased(),
                    menu: browsingAreaMenu(row.id)
                ))
            case .list:
                .list(Model.Browsing.ListItem(
                    title: row.title,
                    icon: westronIcon(for: row.icon),
                    category: westronCategory(for: row.color?.rawValue),
                    count: counts[row.id].flatMap { $0 > 0 ? String($0) : nil },
                    level: row.depth,
                    isExpanded: !collapsedViews.contains(row.id),
                    isSelected: row.id == highlighted,
                    selectAction: .rowSelected(row.id),
                    toggleAction: row.hasChildren ? .disclosureTapped(row.id) : nil,
                    menu: browsingListMenu(row.id, opensWindowsBeside: opensWindowsBeside)
                ))
            }
            return Model.Browsing.Item(id: row.id, kind: kind)
        }

        let bar = Model.Browsing.BottomBar(
            more: hasEditMode ? browsingMoreButton : nil,
            search: browsingSearchField,
            add: browsingAddButton
        )

        return Model.Browsing(items: items, bar: bar)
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
        primary.append(.init(
            title: "Move to…", icon: .folder, isDestructive: false, action: .moveToMenuItemChosen(id)
        ))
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

    private static let browsingMoreButton = Model.Browsing.FloatingMenuButton(
        label: "More",
        icon: .ellipsis,
        variant: .secondary,
        size: .m,
        menu: .init(sections: [
            .init(items: [
                .init(title: "Edit", icon: .grip, isDestructive: false, action: .editMenuItemChosen),
            ]),
        ])
    )

    private static let browsingSearchField = Model.Browsing.SearchField(
        placeholder: "Search",
        variant: .framed,
        size: .m,
        leadingIcon: .magnifier
    )

    private static let browsingAddButton = Model.Browsing.FloatingMenuButton(
        label: "Add",
        icon: .plus,
        variant: .primary,
        size: .m,
        menu: .init(sections: [
            .init(items: [
                .init(title: "New task", icon: .checkCircle, isDestructive: false, action: .newTaskMenuItemChosen),
                .init(title: "New list", icon: .list, isDestructive: false, action: .newListMenuItemChosen(in: nil)),
                .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
            ]),
        ])
    )
}
