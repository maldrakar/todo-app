// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingView.swift
import SwiftUI
import TaskViewListFeature
import WestronUI
#if os(iOS)
import UIKit
#endif

/// The Lists screen on a narrow window while browsing a non-empty tree (#258), built from `WestronUI` after the
/// approved prototype (`iphone-browsing.html`): flat `LazyVStack` of visible `ListRow`s, `IconTile`s,
/// `DisclosureGroup`s with `.disclosureGroupStyle(.chevron)` and `.disclosureAlignsLeaves()`, area `Rule`s, native
/// `.contextMenu`s, and the floating bottom bar (`More` menu, inert `Search` field, `Add` menu) in
/// `.safeAreaInset(edge: .bottom)`.
struct ListsBrowsingView: View {
    private let browsing: TaskViewList.Model.Browsing
    private let problem: String?
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(browsing.items) { item in
                switch item.kind {
                case .area(let rule):
                    areaRule(rule)
                case .list(let list):
                    listRow(list)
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
        // Absorb taps on the opaque Search capsule so they neither open the keyboard nor pass through `.safeAreaInset`
        // to a `ListRow` scrolled behind the bottom bar.
        .contentShape(Capsule())
        .onTapGesture {}
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.placeholder)
        .accessibilityAddTraits(.isSearchField)
    }
}

#if os(iOS)
/// Claims horizontal drags across the vertical-only browsing `ScrollView` so a horizontal swipe on the root Lists
/// screen cancels touches on `ListRow` `Button`s instead of activating the row under the release point, while leaving
/// vertical scrolling, taps, and long-press context menus untouched.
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
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let velocity = pan.velocity(in: view)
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
