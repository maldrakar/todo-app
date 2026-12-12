// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingView.swift
import SwiftUI
import TaskViewListFeature
import WestronUI

/// The Lists screen on a narrow window while browsing a non-empty tree (#258), built from `WestronUI` after the
/// approved prototype (`iphone-browsing.html`): vertical scrolling tree of `ListRow`s, `IconTile`s, `DisclosureGroup`s
/// with `.disclosureGroupStyle(.chevron)` and `.disclosureAlignsLeaves()`, area `Rule`s, native `.contextMenu`s, and
/// the floating bottom bar (`More` menu, inert `Search` field, `Add` menu) in `.safeAreaInset(edge: .bottom)`.
struct ListsBrowsingView: View {
    private let browsing: TaskViewList.Model.Browsing
    private let problem: String?
    private let send: (TaskViewList.UserAction) -> Void

    init(
        browsing: TaskViewList.Model.Browsing,
        problem: String?,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.browsing = browsing
        self.problem = problem
        self.send = send
    }

    var body: some View {
        ScrollView {
            tree
        }
        .background(.background.canvas)
        .foregroundStyle(.text.primary)
        .textRole(.body.regular)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
    }

    private var tree: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(browsing.groups) { group in
                if let header = group.header {
                    areaRule(header)
                }
                ForEach(group.rootNodeIndices.map { browsing.nodes[$0] }) { node in
                    BrowsingBranch(nodes: browsing.nodes, node: node, send: send)
                }
            }
        }
        .padding(.top, .space300)
        .padding(.horizontal, .space100)
        .padding(.bottom, .space200)
        #if !os(watchOS)
        .disclosureAlignsLeaves()
        .disclosureGroupStyle(.chevron)
        #endif
    }

    private func areaRule(_ header: TaskViewList.Model.Browsing.AreaHeader) -> some View {
        Group {
            if let label = header.label {
                WestronUI.Rule(label)
            } else {
                WestronUI.Rule()
            }
        }
        .padding(.top, .space.betweenGroups)
        .padding(.horizontal, .space150)
        .padding(.bottom, .space100)
        .contentShape(Rectangle())
        #if !os(watchOS)
        .contextMenu {
            BrowsingMenuItems(menu: header.menu, send: send)
        }
        #endif
    }

    private var bottom: some View {
        VStack(spacing: 0) {
            if let problem {
                BrowsingStatusLine(sentence: problem)
                    .padding(.horizontal, .space.page.narrow)
                    .padding(.top, .space100)
            }
            bottomBar
        }
    }

    private var bottomBar: some View {
        HStack(spacing: .space200) {
            if let more = browsing.bar.more {
                menuButton(more)
            }
            searchField
            menuButton(browsing.bar.add)
        }
        .padding(.vertical, .space200)
        .padding(.horizontal, .space.page.narrow)
    }

    @ViewBuilder private func menuButton(_ button: TaskViewList.Model.Browsing.FloatingMenuButton) -> some View {
        #if !os(watchOS)
        Menu {
            BrowsingMenuItems(menu: button.menu, send: send)
        } label: {
            // SwiftUI's `Menu` on iOS does not apply a custom `PrimitiveButtonStyle` (`ButtonVariantStyle`), so the
            // floating westron `Button` renders the trigger while the outer `Menu` owns the tap and menu presentation.
            Button {} label: {
                Label(button.label, icon: button.icon)
            }
            .buttonStyle(button.variant, size: button.size, iconOnly: true, floating: true)
            .allowsHitTesting(false)
        }
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        #endif
        .menuOrder(.fixed)
        .accessibilityLabel(button.label)
        #else
        EmptyView()
        #endif
    }

    private var searchField: some View {
        let search = browsing.bar.search
        return TextField(
            search.placeholder,
            text: .constant(""),
            prompt: Text(search.placeholder).foregroundStyle(.text.placeholder)
        )
        .textFieldStyle(search.variant, size: search.size, leadingIcon: search.leadingIcon)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.placeholder)
        .accessibilityAddTraits(.isSearchField)
    }
}

/// One node of the browsing tree: a `ListRow` for a leaf, or a `DisclosureGroup` wrapping the `ListRow` and its
/// children for a folder.
private struct BrowsingBranch: View {
    let nodes: [TaskViewList.Model.Browsing.Node]
    let node: TaskViewList.Model.Browsing.Node
    let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if node.childIndices.isEmpty {
            row
        } else {
            #if !os(watchOS)
            DisclosureGroup(
                isExpanded: Binding(
                    get: { node.isExpanded },
                    set: { expanded in
                        if expanded != node.isExpanded, let action = node.toggleAction {
                            send(action)
                        }
                    }
                )
            ) {
                children
            } label: {
                row
            }
            #else
            row
            if node.isExpanded {
                children
            }
            #endif
        }
    }

    private var children: some View {
        ForEach(node.childIndices.map { nodes[$0] }) { child in
            BrowsingBranch(nodes: nodes, node: child, send: send)
        }
    }

    private var rowTitle: some View {
        Text(node.title)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
    }

    @ViewBuilder private var row: some View {
        rowContent
            .selected(node.isSelected)
            #if !os(watchOS)
            .contextMenu {
                BrowsingMenuItems(menu: node.menu, send: send)
            }
            #endif
    }

    @ViewBuilder private var rowContent: some View {
        if let count = node.count {
            WestronUI.ListRow(level: node.level, action: { send(node.selectAction) }) {
                rowTitle
            } leading: {
                IconTile(node.icon)
                    .category(node.category)
            } trailing: {
                Text(count)
                    .textRole(.subheadline.regular)
                    .foregroundStyle(.text.secondary)
            }
        } else {
            WestronUI.ListRow(level: node.level, action: { send(node.selectAction) }) {
                rowTitle
            } leading: {
                IconTile(node.icon)
                    .category(node.category)
            }
        }
    }
}

#if !os(watchOS)
/// Native system menu items built from `Label(_:icon:)`, keeping every item reachable by assistive technology.
private struct BrowsingMenuItems: View {
    let menu: TaskViewList.Model.Browsing.ContextMenu
    let send: (TaskViewList.UserAction) -> Void

    var body: some View {
        ForEach(menu.sections.indices, id: \.self) { sectionIndex in
            if sectionIndex > 0 {
                Divider()
            }
            ForEach(menu.sections[sectionIndex].items.indices, id: \.self) { itemIndex in
                let item = menu.sections[sectionIndex].items[itemIndex]
                Button(role: item.isDestructive ? .destructive : nil) {
                    send(item.action)
                } label: {
                    Label(item.title, icon: item.icon)
                }
            }
        }
    }
}
#endif

/// Westron status line for a failure sentence above the floating bottom bar (`patterns/errors.md`).
private struct BrowsingStatusLine: View {
    let sentence: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: .space100) {
            WestronUI.Icon(.xmarkCircleFill)
                .foregroundStyle(.status.danger.icon)
            Text(sentence)
                .foregroundStyle(.status.danger.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textRole(.body.regular)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.space.card)
        .background(
            .status.danger.background,
            in: RoundedRectangle(cornerRadius: .radius.card, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: .radius.card, style: .continuous)
                .strokeBorder(.status.danger.border, lineWidth: .stroke.thin)
        }
        .onAppear(perform: announce)
        .onChange(of: sentence) { announce() }
    }

    private func announce() {
        AccessibilityNotification.Announcement(sentence).post()
    }
}
