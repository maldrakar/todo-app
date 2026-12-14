// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingView.swift
import SwiftUI
import TaskViewListFeature
import WestronUI
#if os(iOS)
import UIKit
#endif

/// The Lists screen on a narrow window while browsing (#258), built from `WestronUI` after the approved prototype
/// (`iphone-browsing.html`): flat `LazyVStack` of visible `ListRow`s inside a two-axis `ScrollView` with
/// `.listRowPinsTrailing()`, `IconTile`s, `DisclosureGroup`s with `.disclosureGroupStyle(.chevron)` and
/// `.disclosureAlignsLeaves()`, area `Rule`s, native `.contextMenu`s, and the native iOS system `.bottomBar` toolbar
/// (`More` menu, inert `Search` item, `Add` menu). Once no view is left, the empty state stands where the tree would
/// (westron's `patterns/empty-state.md`; #269), with the same bar and status line.
struct ListsBrowsingView: View {
    private let browsing: TaskViewList.Model.Browsing
    private let problem: String?
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var viewport = CGSize.zero
    @State private var naturalRowWidths: [TaskViewList.Model.Browsing.Item.ID: CGFloat] = [:]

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
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            .onChange(of: browsing.items) {
                let visibleIDs = Set(browsing.items.map(\.id))
                naturalRowWidths = naturalRowWidths.filter { visibleIDs.contains($0.key) }
            }
            .background(.background.canvas)
            .foregroundStyle(.text.primary)
            .textRole(.body.regular)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let problem {
                    BrowsingStatusLine(sentence: problem)
                        .padding(.horizontal, .space.page.narrow)
                        .padding(.vertical, .space100)
                }
            }
            #if os(iOS)
            .toolbar { bottomToolbar }
            .modifier(HiddenBottomBarBackground())
            #endif
    }

    /// The tree, or the empty state where no row is.
    @ViewBuilder private var content: some View {
        if let empty = browsing.empty {
            emptyState(empty)
        } else {
            ScrollView([.horizontal, .vertical]) {
                tree
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    /// westron's empty state (`patterns/empty-state.md`): the system's `ContentUnavailableView` with the neutral tile at
    /// the large scale, the title, the message and the one primary action, each `Text` writing its role and its color.
    /// It is centred in the room the screen gives it and scrolls where the accessibility text sizes make it taller than
    /// that room, so that no word is clipped (rule 6). `ViewThatFits` chooses between the two in the layout pass itself,
    /// so the first frame, and a one-pass render, already stand it in the middle.
    private func emptyState(_ empty: TaskViewList.Model.Browsing.EmptyState) -> some View {
        let state = ContentUnavailableView {
            Label {
                Text(empty.title)
                    .textRole(.heading.medium)
                    .foregroundStyle(.text.primary)
            } icon: {
                IconTile(empty.icon)
                    .imageScale(.large)
            }
        } description: {
            Text(empty.message)
                .textRole(.subheadline.regular)
                .foregroundStyle(.text.secondary)
        } actions: {
            Button(empty.actionTitle) { send(empty.action) }
                .buttonStyle(.primary, size: .m)
        }
        return ViewThatFits(in: .vertical) {
            state
            ScrollView {
                state
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var tree: some View {
        let widens = !dynamicTypeSize.isAccessibilitySize
        let widestRow = naturalRowWidths.values.max() ?? 0
        let contentWidth = widens ? max(viewport.width, widestRow) : viewport.width
        return LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(browsing.items) { item in
                switch item.kind {
                case .area(let rule):
                    areaRule(rule)
                case .list(let list):
                    NaturalMinWidth(enabled: widens) {
                        listRow(list)
                        Color.clear
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { naturalWidth in
                                if naturalWidth > 0 {
                                    let needed = naturalWidth + .space100 + .space100
                                    if naturalRowWidths[item.id] != needed {
                                        naturalRowWidths[item.id] = needed
                                    }
                                } else {
                                    naturalRowWidths.removeValue(forKey: item.id)
                                }
                            }
                    }
                }
            }
        }
        .padding(.top, .space300)
        .padding(.horizontal, .space100)
        .padding(.bottom, .space200)
        .frame(
            width: contentWidth > 0 ? contentWidth : nil,
            alignment: .topLeading
        )
        .frame(minHeight: viewport.height, alignment: .topLeading)
        .listRowPinsTrailing()
        #if !os(watchOS)
        .disclosureAlignsLeaves()
        .disclosureGroupStyle(.chevron)
        #endif
        #if os(iOS)
        .background { BrowsingHorizontalSwipeGuard() }
        #endif
    }

    private func areaRule(_ rule: TaskViewList.Model.Browsing.AreaRule) -> some View {
        Group {
            if let label = rule.label {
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
            BrowsingMenuItems(menu: rule.menu, send: send)
        }
        #endif
    }

    @ViewBuilder private func listRow(_ list: TaskViewList.Model.Browsing.ListItem) -> some View {
        #if !os(watchOS)
        if let toggleAction = list.toggleAction {
            DisclosureGroup(
                isExpanded: Binding(
                    get: { list.isExpanded },
                    set: { expanded in
                        if expanded != list.isExpanded {
                            send(toggleAction)
                        }
                    }
                )
            ) {
                EmptyView()
            } label: {
                row(list)
            }
        } else {
            row(list)
        }
        #else
        row(list)
        #endif
    }

    private func row(_ list: TaskViewList.Model.Browsing.ListItem) -> some View {
        rowContent(list)
            .selected(list.isSelected)
            #if !os(watchOS)
            .contextMenu {
                BrowsingMenuItems(menu: list.menu, send: send)
            }
            #endif
    }

    @ViewBuilder private func rowContent(_ list: TaskViewList.Model.Browsing.ListItem) -> some View {
        let title = Text(list.title)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        if let count = list.count {
            WestronUI.ListRow(level: list.level, action: { send(list.selectAction) }) {
                title
            } leading: {
                IconTile(list.icon)
                    .category(list.category)
            } trailing: {
                Text(count)
                    .textRole(.subheadline.regular)
                    .foregroundStyle(.text.secondary)
            }
        } else {
            WestronUI.ListRow(level: list.level, action: { send(list.selectAction) }) {
                title
            } leading: {
                IconTile(list.icon)
                    .category(list.category)
            }
        }
    }

    #if os(iOS)
    @ToolbarContentBuilder private var bottomToolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            if let more = browsing.bar.more {
                ToolbarItem(placement: .bottomBar) {
                    toolbarMenu(more)
                }
                ToolbarSpacer(.fixed, placement: .bottomBar)
            }
            ToolbarItem(placement: .bottomBar) {
                searchItem
            }
            ToolbarSpacer(.fixed, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                toolbarMenu(browsing.bar.add)
            }
            .sharedBackgroundVisibility(browsing.bar.add.variant == .primary ? .hidden : .automatic)
        } else {
            ToolbarItemGroup(placement: .bottomBar) {
                if let more = browsing.bar.more {
                    toolbarMenu(more)
                }
                searchItem
                toolbarMenu(browsing.bar.add)
            }
        }
    }

    @ViewBuilder private func toolbarMenu(_ menu: TaskViewList.Model.Browsing.ToolbarMenu) -> some View {
        if menu.variant == .primary, #available(iOS 26, *) {
            Menu {
                BrowsingMenuItems(menu: menu.menu, send: send)
            } label: {
                WestronUI.Icon(menu.icon)
                    .textRole(.body.strong)
                    .foregroundStyle(.text.onAccent)
                    .frame(width: .size.target.minimum, height: .size.target.minimum)
                    .contentShape(Circle())
                    .glassEffect(.regular.tint(Color(.background.accent)).interactive(), in: Circle())
            }
            .menuOrder(.fixed)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(menu.label)
        } else {
            let control = Menu {
                BrowsingMenuItems(menu: menu.menu, send: send)
            } label: {
                Label(menu.label, icon: menu.icon)
            }
            .menuOrder(.fixed)
            .accessibilityLabel(menu.label)

            if menu.variant == .primary {
                control
                    .tint(.background.accent)
            } else {
                control
            }
        }
    }

    private var searchItem: some View {
        let search = browsing.bar.search
        return HStack(spacing: .space100) {
            WestronUI.Icon(search.icon)
            Text(search.placeholder)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .textRole(.body.regular)
        .foregroundStyle(.text.secondary)
        .padding(.horizontal, .space150)
        .frame(
            minWidth: 0,
            idealWidth: viewport.width > 0 ? viewport.width : nil,
            maxWidth: .infinity,
            alignment: .leading
        )
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.placeholder)
        .accessibilityAddTraits(.isSearchField)
    }
    #endif
}

#if os(iOS)
/// On iOS 26+, where floating Liquid Glass platters wrap each toolbar item, hides the system `.bottomBar` rectangular
/// background, top hairline separator, and bottom scroll edge effect across all scroll states while keeping the
/// floating controls intact. On iOS 17–18, leaves the system bar unchanged so its standard scroll-under blur separates
/// bare toolbar items from scrolling rows.
private struct HiddenBottomBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
                .scrollEdgeEffectHidden(true, for: .bottom)
        } else {
            content
        }
    }
}
#endif

/// Ensures a row in a `LazyVStack` never shrinks below its natural ideal width under `.listRowPinsTrailing()`,
/// while still expanding to fill any wider width the stack proposes. Places an optional zero-height second subview
/// at the unexpanded ideal width so the caller can observe natural width changes without re-rendering the row.
/// At accessibility text sizes (`enabled == false`), passes the stack's proposal through unchanged so titles wrap
/// to the viewport width and sizes the probe to zero.
private struct NaturalMinWidth: Layout {
    let enabled: Bool

    func makeCache(subviews: Subviews) -> CGFloat? { nil }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout CGFloat?) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard enabled else {
            cache = 0
            return child.sizeThatFits(proposal)
        }
        let ideal = child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
        cache = ideal.width
        let width = max(proposal.width ?? 0, ideal.width)
        return child.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout CGFloat?) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
        guard let probe = subviews.dropFirst().first else { return }
        let probeWidth = enabled
            ? (cache ?? child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height)).width)
            : 0
        probe.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: probeWidth, height: 0))
    }
}

#if os(iOS)
/// Claims horizontal drags across the browsing `ScrollView` only when the tree fits horizontally inside the viewport
/// (`contentSize.width <= bounds.width + 1`), so a horizontal swipe on a shallow root Lists screen cancels touches on
/// `ListRow` `Button`s instead of activating the row under the release point, while wide/deep trees keep smooth
/// horizontal scrolling untouched.
private struct BrowsingHorizontalSwipeGuard: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {}

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                coordinator?.attach(to: enclosingScrollView)
            } else {
                coordinator?.detach()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var scrollView: UIScrollView?
        private var recognizer: UIPanGestureRecognizer?

        func attach(to scrollView: UIScrollView?) {
            guard self.scrollView !== scrollView else { return }
            detach()
            guard let scrollView else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            scrollView.addGestureRecognizer(pan)
            self.scrollView = scrollView
            self.recognizer = pan
        }

        func detach() {
            if let recognizer, let scrollView {
                scrollView.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
            scrollView = nil
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {}

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let scrollView,
                  scrollView.contentSize.width <= scrollView.bounds.width + 1
            else { return false }
            let velocity = pan.velocity(in: scrollView)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }
    }
}
#endif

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

/// Westron status line for a failure sentence above the bottom toolbar (`patterns/errors.md`).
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
