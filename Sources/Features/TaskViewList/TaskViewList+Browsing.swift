// Sources/Features/TaskViewList/TaskViewList+Browsing.swift
import TodoCore
import WestronContract
import WestronTokens

extension TaskViewList.Model {
    /// The Lists screen's browsing tree and floating bottom bar in westron's vocabulary (#258).
    ///
    /// List nodes live in one flat array indexed by position (`nodes`) rather than holding recursive child arrays,
    /// so Swift's synthesized `Equatable` and `deinit` never recurse over a deep synced chain on wasm32's 64 KiB
    /// stack (`docs/style.md`, "No recursion over data-shaped depth").
    public struct Browsing: Equatable, Sendable {
        /// One list row of the browsing tree, with its children referenced by index into `Browsing.nodes`.
        public struct Node: Equatable, Sendable, Identifiable {
            public let id: ViewID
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

            /// Indices into `Browsing.nodes` of this list's direct children, in tree order.
            public let childIndices: [Int]

            /// Action sent when tapping the row.
            public let selectAction: TaskViewList.UserAction

            /// Action sent when toggling the disclosure chevron; nil on a leaf with no children.
            public let toggleAction: TaskViewList.UserAction?

            /// Context menu opened by a long press on this row.
            public let menu: ContextMenu
        }

        /// An area's rule heading and its context menu.
        public struct AreaHeader: Equatable, Sendable, Identifiable {
            public let id: ViewID

            /// Uppercased area title for `Rule(label)`, or nil for an unnamed area (`Rule()`).
            public let label: String?

            /// Context menu opened by a long press on this area's rule.
            public let menu: ContextMenu
        }

        /// A top-level section of the tree: either ungrouped root lists (`header == nil`) or an area and its lists.
        public struct Group: Equatable, Sendable, Identifiable {
            public let id: String
            public let header: AreaHeader?

            /// Indices into `Browsing.nodes` of the top-level list nodes in this group, in tree order.
            public let rootNodeIndices: [Int]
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

        /// Flat storage of all list nodes in tree order, including children inside collapsed branches so a
        /// `DisclosureGroup` can unfold them.
        public let nodes: [Node]

        /// Top-level groups in store order: root lists before the first area, then each area section.
        public let groups: [Group]

        /// The floating bottom bar.
        public let bar: BottomBar
    }
}

extension TaskViewList {
    /// Maps a stored color name to `Westron.Category?` (owner decision, 2026-12-12):
    /// `"rose"` (Upcoming's seed color) → `.pink`; `"stone"` (Trash's seed color) → `nil` (neutral tile);
    /// any string matching `Westron.Category(rawValue:)` → that category; absent or unknown → `nil`.
    static func westronCategory(for colorName: String?) -> Westron.Category? {
        guard let colorName else { return nil }
        switch colorName {
        case "rose": return .pink
        case "stone": return nil
        default: return Westron.Category(rawValue: colorName)
        }
    }

    /// Maps a stored icon name to `Westron.Icon`, falling back to `.fallback` (`.bullets`) for absent or unknown names.
    static func westronIcon(for name: String?) -> Westron.Icon {
        name.flatMap(Westron.Icon.init(rawValue:)) ?? .fallback
    }

    /// Builds the browsing tree and floating bottom bar iteratively in one forward pass over `rows` (parents precede
    /// children in `TaskViewList.rows(of:)`), with no recursion over tree depth.
    static func browsing(
        _ rows: [ReadRow], counts: [ViewID: Int], collapsedViews: Set<ViewID>, highlighted: ViewID?,
        opensWindowsBeside: Bool, hasEditMode: Bool
    ) -> Model.Browsing {
        var listRows: [ReadRow] = []
        listRows.reserveCapacity(rows.count)
        var nodeIndexByID: [ViewID: Int] = [:]
        var childIndicesByNode: [[Int]] = []
        var groupHeaders: [Model.Browsing.AreaHeader?] = []
        var groupRootNodes: [[Int]] = []
        var groupIndexByAreaID: [ViewID: Int] = [:]

        func appendToUngroupedRoot(_ nodeIndex: Int) {
            if let last = groupHeaders.indices.last, groupHeaders[last] == nil {
                groupRootNodes[last].append(nodeIndex)
            } else {
                groupHeaders.append(nil)
                groupRootNodes.append([nodeIndex])
            }
        }

        for row in rows {
            switch row.kind {
            case .area:
                let header = Model.Browsing.AreaHeader(
                    id: row.id,
                    label: row.title.isEmpty ? nil : row.title.uppercased(),
                    menu: browsingAreaMenu(row.id)
                )
                groupIndexByAreaID[row.id] = groupHeaders.count
                groupHeaders.append(header)
                groupRootNodes.append([])
            case .list:
                let nodeIndex = listRows.count
                listRows.append(row)
                nodeIndexByID[row.id] = nodeIndex
                childIndicesByNode.append([])
                if let parent = row.parent {
                    if let parentNodeIndex = nodeIndexByID[parent] {
                        childIndicesByNode[parentNodeIndex].append(nodeIndex)
                    } else if let areaGroupIndex = groupIndexByAreaID[parent] {
                        groupRootNodes[areaGroupIndex].append(nodeIndex)
                    } else {
                        appendToUngroupedRoot(nodeIndex)
                    }
                } else {
                    appendToUngroupedRoot(nodeIndex)
                }
            }
        }

        let nodes = listRows.indices.map { index in
            let row = listRows[index]
            let children = childIndicesByNode[index]
            let count = counts[row.id].flatMap { $0 > 0 ? String($0) : nil }
            return Model.Browsing.Node(
                id: row.id,
                title: row.title,
                icon: westronIcon(for: row.icon),
                category: westronCategory(for: row.color?.rawValue),
                count: count,
                level: row.depth,
                isExpanded: !collapsedViews.contains(row.id),
                isSelected: row.id == highlighted,
                childIndices: children,
                selectAction: .rowSelected(row.id),
                toggleAction: children.isEmpty ? nil : .disclosureTapped(row.id),
                menu: browsingListMenu(row.id, opensWindowsBeside: opensWindowsBeside)
            )
        }

        let groups = groupHeaders.indices.map { index in
            let header = groupHeaders[index]
            return Model.Browsing.Group(
                id: header?.id.rawValue ?? "root-\(index)",
                header: header,
                rootNodeIndices: groupRootNodes[index]
            )
        }

        let bar = Model.Browsing.BottomBar(
            more: hasEditMode ? browsingMoreButton : nil,
            search: browsingSearchField,
            add: browsingAddButton
        )

        return Model.Browsing(nodes: nodes, groups: groups, bar: bar)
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
