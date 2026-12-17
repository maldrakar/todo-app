// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingView.swift
import SwiftUI
import TaskViewListFeature
import TodoCore
import WestronUI
#if os(iOS)
import UIKit
#endif

/// The Lists screen on a narrow window, built from `WestronUI` after the approved prototype (`iphone-browsing.html`):
/// the visible `ListRow`s inside a two-axis `ScrollView` with `.listRowPinsTrailing()`, `IconTile`s, `DisclosureGroup`s
/// with `.disclosureGroupStyle(.chevron)` and `.disclosureAlignsLeaves()`, area `Rule`s, native `.contextMenu`s, and the
/// native iOS system `.bottomBar` toolbar (#258). In edit mode every row ends with the grip and no row has a menu, a tap
/// on a row opens its name field, a long press lifts a row's block for the drag, and the bar is "+" and Done (#270, #275). A
/// row being renamed is drawn as its name field (`ListsListNameRow`, `ListsAreaNameLine`), scrolled into sight as it
/// opens. Once no view is left, the empty state stands where the tree would (westron's `patterns/empty-state.md`; #269),
/// with the same bar and status line.
struct ListsBrowsingView: View {
    private let browsing: TaskViewList.Model.Browsing
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var areaPaddingVertical: CGFloat = .space75
    @State private var viewport = CGSize.zero
    @State private var naturalRowWidths: [TaskViewList.Model.Browsing.Item.ID: CGFloat] = [:]

    /// The drag in progress, from the lift to the release, and nil while no row is lifted.
    @State private var drag: ListsBrowsingDrag?

    /// Monotonic drag-session counter incremented on each `.began`, keying `openSlot` and `card` so consecutive drags
    /// always mount fresh `ReportsCopyFrame` instances even when re-lifting in place at the exact same `CGRect`.
    @State private var dragSession: UInt64 = 0

    /// The post-release floating card gliding into its landed row and fading out its accent highlight.
    @State private var settling: SettlingCard?

    /// The in-flight two-beat settle task, cancelled immediately if a new drag starts or edit mode ends.
    @State private var settleTask: Task<Void, Never>?

    /// The tree's sideways scroll captured on lift, which stays fixed while the drag holds the scroll view's pan.
    @State private var dragSidewaysOffset: CGFloat = 0

    /// The geometry the rows last reported, which the drag reads.
    @State private var geometry: ListsBrowsingDrag.Geometry

    #if os(iOS)
    /// The most recent browsing bar, retained so the Search capsule can smoothly contract while exiting browsing mode.
    @State private var lastBrowsingBar: TaskViewList.Model.Browsing.BrowsingBar?
    #endif

    /// Optional test driver that feeds drag phases on macOS host where UIKit's gesture recognizer is absent.
    private let driver: ListsBrowsingDrag.PhaseDriver?

    /// - Parameters:
    ///   - geometry: Where the rows report their frames, which a test hands in to read what the drag reads.
    ///   - driver: Optional phase driver for host tests.
    init(
        browsing: TaskViewList.Model.Browsing,
        send: @escaping (TaskViewList.UserAction) -> Void,
        geometry: ListsBrowsingDrag.Geometry = ListsBrowsingDrag.Geometry(),
        driver: ListsBrowsingDrag.PhaseDriver? = nil
    ) {
        self.browsing = browsing
        self.send = send
        _geometry = State(initialValue: geometry)
        #if os(iOS)
        if case .browsing(let bar) = browsing.bar {
            _lastBrowsingBar = State(initialValue: bar)
        } else {
            _lastBrowsingBar = State(initialValue: nil)
        }
        #endif
        self.driver = driver
    }

    var body: some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            .onChange(of: browsing.items) {
                let visibleIDs = Set(browsing.items.map(\.id))
                naturalRowWidths = naturalRowWidths.filter { visibleIDs.contains($0.key) }
            }
            .onChange(of: browsing.dragsRows) { _, dragsRows in
                if !dragsRows {
                    settleTask?.cancel()
                    settleTask = nil
                    drag = nil
                    settling = nil
                    geometry.clearSlotFrame()
                    geometry.clearCardFrame()
                }
            }
            .onDisappear {
                settleTask?.cancel()
                settleTask = nil
            }
            .background(.background.canvas)
            .foregroundStyle(.text.primary)
            .textRole(.body.regular)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let problem = browsing.problem {
                    BrowsingStatusLine(sentence: problem)
                        .padding(.horizontal, .space.page.narrow)
                        .padding(.vertical, .space100)
                }
            }
            #if os(iOS)
            .onChange(of: browsing.bar) { _, bar in
                if case .browsing(let browsingBar) = bar {
                    lastBrowsingBar = browsingBar
                }
            }
            .toolbar { bottomToolbar }
            .modifier(HiddenBottomBarBackground())
            #endif
            .animation(reduceMotion ? .fade : .move, value: isEditing)
    }

    private var isEditing: Bool {
        if case .editing = browsing.bar { true } else { false }
    }

    /// Structural state of the tree that drives westron motion — changes on mode switch, reorder, insert/delete,
    /// collapse/expand, field open/close, and refusal display, never on keystrokes inside an open field.
    private struct TreeMotion: Equatable {
        let entries: [ListsBrowsingDrag.Entry]
        let renaming: ViewID?
        let isEditing: Bool
        let hasFieldError: Bool
    }

    /// The tree, or the empty state where no row is.
    @ViewBuilder private var content: some View {
        if let empty = browsing.empty {
            emptyState(empty)
        } else {
            ScrollViewReader { scroller in
                ScrollView([.horizontal, .vertical]) {
                    // `ListRow`'s horizontal metrics, which the finger's sideways travel and floating card read.
                    ListsRowSpacingReader { spacing in
                        tree(spacing: spacing)
                    }
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onAppear { reveal(browsing.renaming, with: scroller) }
                .onChange(of: browsing.renaming) { _, id in reveal(id, with: scroller) }
                .onChange(of: viewport) { reveal(browsing.renaming, with: scroller) }
                .onChange(of: browsing.renaming.flatMap { naturalRowWidths[$0] }) {
                    reveal(browsing.renaming, with: scroller)
                }
            }
        }
    }

    /// Scrolls the name field that has just opened into sight, a new list's at the end of a long tree among them, by its
    /// row, to the middle of the screen, which a row of the lazy stack not yet made is scrolled to as well, the field
    /// made as it comes into sight. A field's row is as wide as the screen, and its field near its leading edge, so the
    /// scroll brings that edge to the tree's leading edge, and a field on a row already on screen with that edge in
    /// sight, one a row's menu opened, stays where it is. Where a deep level pushes the field past the screen's edge,
    /// its row is as wide as its indent and its field need, wider than the screen, and the scroll brings the row's
    /// trailing edge, the field's end, into sight, again as the row is laid out and as it grows with what is typed. A
    /// scroll to the row with no anchor slid a tree wider than the screen sideways to its end, since such a row is never
    /// wholly in view (`ListsTree`, the iOS 26.3 simulator, 2026-10-29).
    private func reveal(_ id: ViewID?, with scroller: ScrollViewProxy) {
        guard let id, viewport.height > 0 else { return }
        let isWide = naturalRowWidths[id] ?? 0 > viewport.width
        if !isWide, let frame = geometry.frames[id],
           geometry.shows(frame, in: viewport.height, layoutDirection: layoutDirection) { return }
        #if os(iOS)
        withAnimation(reduceMotion ? nil : .move) {
            scroller.scrollTo(ListsBrowsingDrag.DrawnID.row(id), anchor: isWide ? .trailing : .leading)
        }
        #else
        scroller.scrollTo(ListsBrowsingDrag.DrawnID.row(id), anchor: isWide ? .trailing : .leading)
        #endif
    }

    /// The tree's own coordinate space, in which the rows report their frames and the drag's finger is read.
    private nonisolated static let treeSpace = "ListsBrowsingView.tree"

    /// Above this row count the tree falls back to `LazyVStack` so pathological synced chains (e.g. 1,000 deep, where
    /// `WestronUI.ListRow` draws one guide view per ancestor level) do not exhaust AttributeGraph in one layout pass,
    /// while typical trees of tens of rows lay out eagerly in a `VStack` for synchronous drag geometry and animations.
    private static let eagerStackLimit = 100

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

    /// Scroll geometry of the tree inside its enclosing `ScrollView`, read in the tree's own coordinates so inline
    /// scroll offsets match `WestronUI.ListRow` in both LTR and RTL.
    private struct TreeScrollGeometry: Equatable {
        let size: CGSize
        let visible: CGRect?
    }

    /// The tree, every row reporting its frame to the drag, with `ListRow`'s horizontal metrics.
    private func tree(spacing: ListsRowSpacing) -> some View {
        let indent = spacing.indent
        let widens = !dynamicTypeSize.isAccessibilitySize
        let widestRow = naturalRowWidths.values.max() ?? 0
        let contentWidth = widens ? max(viewport.width, widestRow) : viewport.width
        // A row's width where the tree is as wide as the screen, inside the tree's own padding.
        let screenRowWidth = viewport.width > 0 ? viewport.width - .space100 - .space100 : nil
        let entries = ListsBrowsingDrag.entries(of: browsing.items)
        let drawn: [ListsBrowsingDrag.Drawn<TaskViewList.Model.Browsing.Item>] =
            drag?.drawn(browsing.items, among: entries)
            ?? browsing.items.map { ListsBrowsingDrag.Drawn(id: .row($0.id), row: $0) }
        let treeMotion = TreeMotion(
            entries: entries,
            renaming: browsing.renaming,
            isEditing: isEditing,
            hasFieldError: ListsBrowsingDrag.hasFieldError(in: browsing.items)
        )
        let rows = ForEach(drawn) { drawnItem in
            if let item = drawnItem.row {
                self.item(item, widens: widens, screenRowWidth: screenRowWidth)
                    .opacity(settling?.id == item.id ? 0 : 1)
            } else if let drag {
                openSlot(depth: drag.depth, height: drag.liftedHeight, isArea: drag.isArea, indent: indent)
                    .id(dragSession)
            }
        }
        return Group {
            if browsing.items.count <= Self.eagerStackLimit {
                VStack(alignment: .leading, spacing: 0) { rows }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) { rows }
            }
        }
        .animation(reduceMotion ? .fade : .move, value: treeMotion)
        .padding(.top, .space300)
        .padding(.horizontal, .space100)
        .padding(.bottom, .space200)
        .frame(
            width: contentWidth > 0 ? contentWidth : nil,
            alignment: .topLeading
        )
        .frame(minHeight: viewport.height, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            card(contentWidth: contentWidth, spacing: spacing)
        }
        .listRowPinsTrailing()
        #if !os(watchOS)
        .disclosureAlignsLeaves()
        .disclosureGroupStyle(.chevron)
        #endif
        .onGeometryChange(for: TreeScrollGeometry.self) { proxy in
            TreeScrollGeometry(size: proxy.size, visible: proxy.bounds(of: .scrollView))
        } action: { [geometry] scroll in
            if let visible = scroll.visible {
                geometry.sidewaysOffset = layoutDirection == .rightToLeft
                    ? max(0, scroll.size.width - visible.maxX)
                    : max(0, visible.minX)
                geometry.contentTop = -visible.minY
            } else {
                geometry.sidewaysOffset = 0
                geometry.contentTop = 0
            }
            geometry.contentWidth = scroll.size.width
        }
        .onChange(of: driver?.sequence ?? 0) {
            if let phases = driver?.drain() {
                for phase in phases {
                    pressChanged(phase, indent: indent)
                }
            }
        }
        #if os(iOS)
        .background { BrowsingHorizontalSwipeGuard(isEnabled: !browsing.dragsRows && drag == nil) }
        // The drag is UIKit's long press on a row body or an immediate pan from a row's grip, enabled in
        // edit mode while no name field is open, where no row has a menu.
        .background {
            ListsDragGesture(
                isEnabled: browsing.dragsRows,
                isRowLifted: drag != nil,
                canStartImmediateDrag: { point in
                    ListsBrowsingDrag.isInGripTarget(
                        point,
                        among: ListsBrowsingDrag.entries(of: browsing.items),
                        frames: geometry.frames,
                        gripFrames: geometry.gripFrames(in: layoutDirection),
                        layoutDirection: layoutDirection,
                        minimumTarget: .size.target.minimum
                    )
                }
            ) { phase in
                pressChanged(phase, indent: indent)
            }
        }
        #endif
        .coordinateSpace(.named(Self.treeSpace))
    }

    /// The live open slot holding the dragged row's landing height and target-depth placeholder.
    private func openSlot(depth: Int, height: CGFloat, isArea: Bool, indent: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: .radius.row, style: .continuous)
            .fill(.background.accentSubtle)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .reportsSlotFrame(in: Self.treeSpace, to: geometry)
            .padding(.leading, CGFloat(depth) * indent)
            .padding(.top, isArea ? .space.betweenGroups : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.identity)
    }

    /// One row of the tree, through the one switch over its kinds, every case drawn and none by `default`
    /// (`docs/style.md`, "Views"). Each row reports its frame as it is drawn, inside the gap above an area, so that the
    /// drag lifts a row only from the row itself and holds its card where the finger took it. A name field's row is as
    /// wide as the screen, a list's wider only where its indent and its field need it.
    @ViewBuilder private func item(
        _ item: TaskViewList.Model.Browsing.Item, widens: Bool, screenRowWidth: CGFloat?
    ) -> some View {
        let rowTransition: AnyTransition = browsing.dragsRows ? .identity : .opacity
        switch item.kind {
        case .area(let rule):
            areaRule(rule)
                .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry)
                .padding(.top, .space.betweenGroups)
                .transition(rowTransition)
        case .areaRow(let row):
            areaRow(row, id: item.id)
                .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry)
                .padding(.top, .space.betweenGroups)
                .transition(rowTransition)
        case .list(let list):
            NaturalMinWidth(enabled: widens) {
                listRow(list, id: item.id)
                naturalWidthProbe(of: item.id)
            }
            .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry)
            .transition(rowTransition)
        case .listField(let list):
            NaturalMinWidth(enabled: widens, minimum: screenRowWidth) {
                ListsListNameRow(list, send: send)
                naturalWidthProbe(of: item.id)
            }
            .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
        case .areaField(let field):
            ListsAreaNameLine(field, send: send)
                .frame(width: screenRowWidth, alignment: .leading)
                .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry)
                .padding(.top, .space.betweenGroups)
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
        }
    }

    /// A row's second subview in `NaturalMinWidth`, which reports the row's natural width, with the tree's padding, for
    /// the tree's width. While a drag is active, removing lifted rows from the stack must not erase their widths so
    /// the tree's horizontal width stays steady under the finger.
    private func naturalWidthProbe(of id: ViewID) -> some View {
        Color.clear
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { naturalWidth in
                if naturalWidth > 0 {
                    let needed = naturalWidth + .space100 + .space100
                    if naturalRowWidths[id] != needed {
                        naturalRowWidths[id] = needed
                    }
                } else if drag == nil {
                    naturalRowWidths.removeValue(forKey: id)
                }
            }
    }

    private func areaRule(_ rule: TaskViewList.Model.Browsing.AreaRule) -> some View {
        ListsRowSpacingReader { spacing in
            Group {
                if let label = rule.label {
                    WestronUI.Rule(label)
                } else {
                    WestronUI.Rule()
                }
            }
            .padding(.horizontal, spacing.padding)
            .padding(.vertical, areaPaddingVertical)
            .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(BrowsingContextMenu(menu: rule.menu, send: send))
        }
    }

    /// An area's row in edit mode: a pressable `ListRow` whose title is the area's labelled `Rule`, the decorative grip
    /// at its end. The row lays its title out across its width, as the browsing tree's area rule spans the tree, and
    /// does not pin its end: a pinned row gives its title the title's own width, which draws the rule's line as a
    /// stub.
    private func areaRow(_ row: TaskViewList.Model.Browsing.AreaRow, id: ViewID) -> some View {
        WestronUI.ListRow(level: 0, action: {
            guard drag == nil else { return }
            send(row.selectAction)
        }) {
            WestronUI.Rule(row.label)
        } trailing: {
            WestronUI.Icon(.grip)
                .foregroundStyle(.icon.tertiary)
                .reportsGripFrame(of: id, in: Self.treeSpace, to: geometry)
        }
        .listRowPinsTrailing(false)
    }

    @ViewBuilder private func listRow(_ list: TaskViewList.Model.Browsing.ListItem, id: ViewID) -> some View {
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
                row(list, id: id)
            }
        } else {
            row(list, id: id)
        }
        #else
        row(list, id: id)
        #endif
    }

    private func row(_ list: TaskViewList.Model.Browsing.ListItem, id: ViewID) -> some View {
        rowContent(list, id: id)
            .selected(list.isSelected)
            .modifier(BrowsingContextMenu(menu: list.menu, send: send))
    }

    private func rowContent(_ list: TaskViewList.Model.Browsing.ListItem, id: ViewID) -> some View {
        WestronUI.ListRow(level: list.level, action: {
            guard drag == nil else { return }
            send(list.selectAction)
        }) {
            Text(list.title)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        } leading: {
            IconTile(list.icon)
                .category(list.category)
        } trailing: {
            ZStack {
                if let count = list.count {
                    Text(count)
                        .textRole(.subheadline.regular)
                        .foregroundStyle(.text.secondary)
                        .transition(.opacity)
                } else if list.showsGrip {
                    WestronUI.Icon(.grip)
                        .foregroundStyle(.icon.tertiary)
                        .reportsGripFrame(of: id, in: Self.treeSpace, to: geometry)
                        .transition(.opacity)
                }
            }
            .animation(.fade, value: list.showsGrip)
            .animation(.fade, value: list.count)
        }
    }

    // MARK: The drag

    /// The post-release floating card while it glides into the landed row and fades out its accent highlight.
    private struct SettlingCard {
        let token: UUID
        let id: ViewID
        let kind: TaskViewList.Model.Browsing.Kind
        let isArea: Bool
        let depth: Int
        let y: CGFloat
        let sidewaysOffset: CGFloat
        var isHighlighted: Bool
    }

    /// Unified presentation values for the floating card across active drag and post-release settle so the view keeps
    /// one SwiftUI identity and glides cleanly from release coordinates to the landed row.
    private struct ActiveCard {
        let kind: TaskViewList.Model.Browsing.Kind
        let isArea: Bool
        let depth: Int
        let dx: CGFloat
        let y: CGFloat
        let sidewaysOffset: CGFloat
        let isHighlighted: Bool
    }

    private var activeCard: ActiveCard? {
        if let drag, let item = browsing.items.first(where: { $0.id == drag.id }) {
            return ActiveCard(
                kind: item.kind,
                isArea: drag.isArea,
                depth: drag.liftedDepth,
                dx: drag.horizontalOffset,
                y: drag.location.y - drag.grabOffset,
                sidewaysOffset: dragSidewaysOffset,
                isHighlighted: true
            )
        }
        if let settling {
            return ActiveCard(
                kind: settling.kind,
                isArea: settling.isArea,
                depth: settling.depth,
                dx: 0,
                y: settling.y,
                sidewaysOffset: settling.sidewaysOffset,
                isHighlighted: settling.isHighlighted
            )
        }
        return nil
    }

    /// The lifted or settling row's floating card, aligned to the resting row at lift and tracking the finger 1:1 in
    /// both axes during drag before gliding into the landed slot on release.
    @ViewBuilder private func card(contentWidth: CGFloat, spacing: ListsRowSpacing) -> some View {
        if let active = activeCard {
            let effectiveWidth = contentWidth > 0 ? contentWidth : viewport.width
            let treeRowWidth = max(0, effectiveWidth - .space100 - .space100)
            let leading = active.isArea ? CGFloat.space100 : CGFloat.space100 + CGFloat(active.depth) * spacing.indent
            let trailing = min(effectiveWidth - .space100, active.sidewaysOffset + viewport.width)
            let maxCardWidth = max(0, effectiveWidth - .space100 - leading)
            let minCardWidth = min(
                maxCardWidth,
                .size.target.minimum + .size.target.minimum + .size.target.minimum + spacing.padding + spacing.padding
            )
            let cardWidth = active.isArea
                ? treeRowWidth
                : min(maxCardWidth, max(minCardWidth, trailing - leading))
            let visualDx = layoutDirection == .rightToLeft ? -active.dx : active.dx
            ListsDragCard(kind: active.kind, isHighlighted: active.isHighlighted)
                .frame(width: cardWidth, alignment: .leading)
                .reportsCardFrame(in: Self.treeSpace, to: geometry)
                .padding(.leading, leading)
                .offset(x: visualDx, y: active.y)
                .id(dragSession)
                .transaction { transaction in
                    if drag != nil {
                        transaction.animation = nil
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// One stage of the long press or immediate grip pan, handed to the drag, whose release sends its drop immediately
    /// and glides the floating card smoothly into the landed slot.
    private func pressChanged(_ phase: ListsDrag.Phase, indent: CGFloat) {
        let entries = ListsBrowsingDrag.entries(of: browsing.items)
        let previous = drag
        let (next, drop) = ListsBrowsingDrag.after(
            phase, from: drag, among: entries, frames: geometry.frames, slotFrame: geometry.slotFrame, indent: indent,
            layoutDirection: layoutDirection
        )
        switch phase {
        case .began:
            guard let next else { return }
            dragSession += 1
            dragSidewaysOffset = geometry.sidewaysOffset
            #if os(iOS)
            if previous == nil {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            #endif
            settleTask?.cancel()
            settleTask = nil
            settling = nil
            withAnimation(reduceMotion ? .fade : .press) {
                drag = next
            }
        case .changed:
            let slotOrDepthChanged = next?.slot != previous?.slot || next?.depth != previous?.depth
            if slotOrDepthChanged {
                #if os(iOS)
                UISelectionFeedbackGenerator().selectionChanged()
                #endif
                withAnimation(reduceMotion ? .fade : .press) {
                    drag = next
                }
            } else {
                drag = next
            }
        case .ended, .cancelled:
            let isEnded = if case .ended = phase { true } else { false }
            let slotMinY = geometry.slotFrame?.minY
            geometry.clearSlotFrame()
            guard let activeDrag = previous,
                  let liftedItem = browsing.items.first(where: { $0.id == activeDrag.id })
            else {
                drag = nil
                settling = nil
                if let drop { send(drop) }
                return
            }
            let token = UUID()
            let landed = SettlingCard(
                token: token,
                id: activeDrag.id,
                kind: liftedItem.kind,
                isArea: activeDrag.isArea,
                depth: isEnded ? activeDrag.depth : activeDrag.liftedDepth,
                y: isEnded ? (slotMinY ?? activeDrag.liftedOriginY) : activeDrag.liftedOriginY,
                sidewaysOffset: dragSidewaysOffset,
                isHighlighted: true
            )
            let glideDuration = (reduceMotion ? Westron.Transition.fade : Westron.Transition.toggle).duration
            let fadeDuration = Westron.Transition.fade.duration
            settleTask?.cancel()
            withAnimation(reduceMotion ? .fade : .toggle) {
                drag = nil
                settling = landed
                if let drop { send(drop) }
            }
            settleTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(glideDuration))
                guard !Task.isCancelled, settling?.token == token else { return }
                withAnimation(.fade) {
                    settling?.isHighlighted = false
                }
                try? await Task.sleep(for: .seconds(fadeDuration))
                guard !Task.isCancelled, settling?.token == token else { return }
                settling = nil
                settleTask = nil
            }
        }
    }

    #if os(iOS)

    // MARK: The bar

    /// The bar's explicit horizontal width on iOS 26+ after outer narrow-page margins, so `_UIButtonBar` neither
    /// collapses flexible space to zero nor overflows its horizontal margins on any iPhone width (#281).
    private var barWidth: CGFloat? {
        let margin = CGFloat.space.page.narrow + .space.page.narrow
        return viewport.width > margin ? viewport.width - margin : nil
    }

    /// The bar of both modes as one sequence, so "+" stays the same item across the switch: while browsing More, Search
    /// and the accented "+"; in edit mode the neutral "+" and the accented Done right of it at the trailing edge
    /// (Variant 1 of the prototype as the owner moved Done, #275). On iOS 26+, every control renders at westron's `L`
    /// control size (`.size.control.l`) inside a single `GlassEffectContainer` that animates the browsing ↔ edit
    /// transition continuously (Option 1a: gathering rightward into `[ + ] [ ✓ ]`, #281).
    @ToolbarContentBuilder private var bottomToolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .bottomBar) {
                ListsBottomBar(
                    bar: browsing.bar,
                    lastBrowsingBar: lastBrowsingBar,
                    width: barWidth ?? ListsBottomBarLayout.minimumWidth,
                    editProgress: isEditing ? 1 : 0,
                    reduceMotion: reduceMotion,
                    send: send,
                    sendInMotion: sendInMotion
                )
                .frame(width: barWidth, height: .size.control.l)
                .fixedSize(horizontal: false, vertical: true)
                .animation(reduceMotion ? .fade : .move, value: isEditing)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItemGroup(placement: .bottomBar) {
                switch browsing.bar {
                case .browsing(let bar):
                    if let more = bar.more {
                        legacyToolbarMenu(more, send: sendInMotion)
                    }
                    legacySearchItem(bar.search)
                    legacyToolbarMenu(bar.add, send: send)
                case .editing(let bar):
                    Spacer()
                    legacyToolbarMenu(bar.add, send: send)
                    legacyDoneButton(bar.done)
                }
            }
        }
    }

    /// Sends an action of a bar control that switches the mode, More's menu or Done, inside westron's motion, so the
    /// bar's items and the rows move together as edit mode comes or goes.
    private func sendInMotion(_ action: TaskViewList.UserAction) {
        withAnimation(reduceMotion ? .fade : .move) { send(action) }
    }

    /// Edit mode's Done on iOS 17–18.
    private func legacyDoneButton(_ done: TaskViewList.Model.Browsing.ToolbarButton) -> some View {
        Button { sendInMotion(done.action) } label: {
            Label(done.label, icon: done.icon)
        }
        .tint(.background.accent)
        .accessibilityLabel(done.label)
    }

    /// A menu of the bar on iOS 17–18, its items sending through `send`.
    @ViewBuilder private func legacyToolbarMenu(
        _ menu: TaskViewList.Model.Browsing.ToolbarMenu, send: @escaping (TaskViewList.UserAction) -> Void
    ) -> some View {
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

    /// The inert search slot on iOS 17–18: the magnifier and placeholder at the leading edge of a capsule stretching
    /// between More and "+".
    private func legacySearchItem(_ search: TaskViewList.Model.Browsing.SearchItem) -> some View {
        HStack(spacing: .space100) {
            WestronUI.Icon(search.icon)
            Text(search.placeholder)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .textRole(.body.regular)
        .foregroundStyle(.text.secondary)
        .padding(.horizontal, .space150)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.placeholder)
        .accessibilityAddTraits(.isSearchField)
    }
    #endif
}

/// Pure frame geometry for the iPhone Lists screen's iOS 26+ bottom bar across the browsing ↔ edit transition
/// (Option 1a: gathering rightward into `[ + ] [ ✓ ]`, #281). All controls share westron's `L` control height
/// (`.size.control.l`) separated by `.space.withinGroup`; `editProgress` runs from `0` (browsing) to `1` (editing)
/// and tolerates spring overshoot below `0` or above `1` without letting `search` narrow below `itemSide`.
struct ListsBottomBarLayout: Equatable, Sendable {
    let more: CGRect
    let search: CGRect
    let add: CGRect
    let done: CGRect

    /// The fallback bar width before the screen reports its viewport width: two `L` controls separated by one gap.
    static var minimumWidth: CGFloat {
        CGFloat.size.control.l + .size.control.l + .space.withinGroup
    }

    /// Computes the four control rects inside a bar of `width` and height `itemSide`, mirrored horizontally for
    /// `.rightToLeft`.
    static func frames(
        width: CGFloat,
        hasMore: Bool,
        editProgress: Double,
        layoutDirection: LayoutDirection = .leftToRight,
        itemSide: CGFloat = .size.control.l,
        gap: CGFloat = .space.withinGroup
    ) -> ListsBottomBarLayout {
        let barWidth = max(0, width)
        let clamped = CGFloat(min(max(editProgress, 0), 1))
        let progress = CGFloat(editProgress)
        let leadingStart = hasMore ? itemSide + gap : 0
        let browsingTrailing = barWidth - itemSide - gap
        let fullSearchWidth = max(itemSide, browsingTrailing - leadingStart)

        let addMinX = (barWidth - itemSide) - progress * (itemSide + gap)
        let searchWidth = fullSearchWidth - (fullSearchWidth - itemSide) * clamped
        let searchTrailing = addMinX - gap
        let searchMinX = searchTrailing - searchWidth

        let more = CGRect(x: 0, y: 0, width: itemSide, height: itemSide)
        let search = CGRect(x: searchMinX, y: 0, width: searchWidth, height: itemSide)
        let add = CGRect(x: addMinX, y: 0, width: itemSide, height: itemSide)
        let done = CGRect(x: barWidth - itemSide, y: 0, width: itemSide, height: itemSide)

        guard layoutDirection == .rightToLeft else {
            return ListsBottomBarLayout(more: more, search: search, add: add, done: done)
        }
        func mirror(_ rect: CGRect) -> CGRect {
            CGRect(x: barWidth - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
        }
        return ListsBottomBarLayout(
            more: mirror(more),
            search: mirror(search),
            add: mirror(add),
            done: mirror(done)
        )
    }
}

#if os(iOS)
/// The iOS 26+ Lists bottom bar inside native `.toolbar(placement: .bottomBar)`: unifies `More`, `Search`, `Add`, and
/// `Done` at westron's `L` control size inside a single `GlassEffectContainer(spacing: .space50)` (keeping resting
/// `.space.withinGroup` gaps distinct glass shapes) and animates the browsing ↔ edit transition continuously via
/// `editProgress` (#281).
@available(iOS 26, *)
private struct ListsBottomBar: View, Animatable {
    let bar: TaskViewList.Model.Browsing.BottomBar
    let lastBrowsingBar: TaskViewList.Model.Browsing.BrowsingBar?
    let width: CGFloat
    var editProgress: Double
    let reduceMotion: Bool
    let send: (TaskViewList.UserAction) -> Void
    let sendInMotion: (TaskViewList.UserAction) -> Void

    nonisolated var animatableData: Double {
        get { editProgress }
        set { editProgress = newValue }
    }

    private var isEditing: Bool {
        if case .editing = bar { true } else { false }
    }

    private var barAdd: TaskViewList.Model.Browsing.ToolbarMenu {
        switch bar {
        case .browsing(let browsingBar): browsingBar.add
        case .editing(let editingBar): editingBar.add
        }
    }

    private var activeBrowsingBar: TaskViewList.Model.Browsing.BrowsingBar? {
        if case .browsing(let browsingBar) = bar {
            return browsingBar
        }
        return lastBrowsingBar
    }

    var body: some View {
        let clampedProgress = min(max(editProgress, 0), 1)
        let hasMore = activeBrowsingBar?.more != nil
        let frames = ListsBottomBarLayout.frames(
            width: width,
            hasMore: hasMore,
            editProgress: editProgress,
            layoutDirection: .leftToRight
        )
        let searchFrame = reduceMotion
            ? ListsBottomBarLayout.frames(
                width: width,
                hasMore: hasMore,
                editProgress: 0,
                layoutDirection: .leftToRight
            ).search
            : frames.search
        let showsSearch = !isEditing || clampedProgress < 1
        let searchOpacity = 1 - clampedProgress

        GlassEffectContainer(spacing: .space50) {
            ListsBottomBarRowLayout(width: width, frames: frames, searchFrame: searchFrame) {
                if case .browsing(let browsingBar) = bar, let more = browsingBar.more {
                    barMenu(more, send: sendInMotion)
                        .layoutValue(key: ListsBottomBarRowLayout.Slot.self, value: .more)
                }
                if let search = activeBrowsingBar?.search, showsSearch {
                    searchCapsule(search, frame: searchFrame, opacity: searchOpacity, isEditing: isEditing)
                        .transition(.identity)
                        .layoutValue(key: ListsBottomBarRowLayout.Slot.self, value: .search)
                }
                barMenu(barAdd, send: send)
                    .layoutValue(key: ListsBottomBarRowLayout.Slot.self, value: .add)
                if case .editing(let editingBar) = bar {
                    barDone(editingBar.done)
                        .layoutValue(key: ListsBottomBarRowLayout.Slot.self, value: .done)
                }
            }
        }
    }

    private func barCircleLabel(icon: Westron.Icon, isPrimary: Bool) -> some View {
        WestronUI.Icon(icon)
            .textRole(.body.strong)
            .foregroundStyle(isPrimary ? .text.onAccent : .text.primary)
            .frame(width: .size.control.l, height: .size.control.l)
            .contentShape(Circle())
            .glassEffect(
                isPrimary
                    ? .regular.tint(Color(.background.accent)).interactive()
                    : .regular.interactive(),
                in: Circle()
            )
    }

    private func barMenu(
        _ menu: TaskViewList.Model.Browsing.ToolbarMenu,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) -> some View {
        Menu {
            BrowsingMenuItems(menu: menu.menu, send: send)
        } label: {
            barCircleLabel(icon: menu.icon, isPrimary: menu.variant == .primary)
        }
        .menuOrder(.fixed)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(menu.label)
    }

    private func barDone(_ done: TaskViewList.Model.Browsing.ToolbarButton) -> some View {
        Button { sendInMotion(done.action) } label: {
            barCircleLabel(icon: done.icon, isPrimary: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done.label)
    }

    private func searchCapsule(
        _ search: TaskViewList.Model.Browsing.SearchItem,
        frame: CGRect,
        opacity: Double,
        isEditing: Bool
    ) -> some View {
        HStack(spacing: .space100) {
            WestronUI.Icon(search.icon)
            Text(search.placeholder)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .textRole(.body.regular)
        .foregroundStyle(.text.secondary)
        .padding(.horizontal, .space150)
        .frame(width: frame.width, height: frame.height, alignment: .leading)
        .clipShape(Capsule())
        .glassEffect(.regular, in: Capsule())
        .contentShape(Capsule())
        .opacity(opacity)
        .allowsHitTesting(!isEditing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isEditing ? "" : search.placeholder)
        .accessibilityAddTraits(isEditing ? [] : .isSearchField)
        .accessibilityHidden(isEditing)
    }
}

/// Places the iOS 26+ bottom-bar controls at their exact layout frames inside `GlassEffectContainer`; SwiftUI mirrors
/// the placed coordinates automatically in right-to-left layouts.
@available(iOS 26, *)
private struct ListsBottomBarRowLayout: Layout {
    enum Slot: LayoutValueKey {
        case more, search, add, done
        static let defaultValue = Slot.add
    }

    let width: CGFloat
    let frames: ListsBottomBarLayout
    let searchFrame: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: width, height: .size.control.l)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let rect: CGRect = switch subview[Slot.self] {
            case .more: frames.more
            case .search: searchFrame
            case .add: frames.add
            case .done: frames.done
            }
            subview.place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: rect.width, height: rect.height)
            )
        }
    }
}
#endif

private extension View {
    /// Reports the grip's frame in the tree's coordinate space to the geometry the grip's immediate drag reads, where
    /// `ListRow` placed it: at the row's end or pinned in sight, mirrored right to left, or under the title at the
    /// accessibility text sizes. Each copy of the row reports its own, and a copy no longer laid out forgets it.
    func reportsGripFrame(of id: ViewID, in space: String, to geometry: ListsBrowsingDrag.Geometry) -> some View {
        modifier(ReportsCopyFrame(
            space: space,
            report: { geometry.reportGripFrame($0, of: id, copy: $1) },
            remove: { geometry.removeGripFrame(of: id, copy: $0) }
        ))
    }

    /// Reports the row's frame in the tree's coordinate space to the geometry the drag and the scroll to a field read.
    /// Each view copy reports under its own `UUID` and forgets only itself on `.onDisappear`.
    func reportsFrame(of id: ViewID, in space: String, to geometry: ListsBrowsingDrag.Geometry) -> some View {
        modifier(ReportsCopyFrame(
            space: space,
            report: { geometry.reportFrame($0, of: id, copy: $1) },
            remove: { geometry.removeFrame(of: id, copy: $0) }
        ))
    }

    /// Reports the live open slot's frame in the tree's coordinate space for anti-oscillation hit-testing.
    /// Each view copy reports under its own `UUID` and forgets only itself on `.onDisappear`.
    func reportsSlotFrame(in space: String, to geometry: ListsBrowsingDrag.Geometry) -> some View {
        modifier(ReportsCopyFrame(
            space: space,
            report: { geometry.reportSlotFrame($0, copy: $1) },
            remove: { geometry.removeSlotFrame(copy: $0) }
        ))
    }

    /// Reports the floating card's frame in the tree's coordinate space.
    /// Each view copy reports under its own `UUID` and forgets only itself on `.onDisappear`.
    func reportsCardFrame(in space: String, to geometry: ListsBrowsingDrag.Geometry) -> some View {
        modifier(ReportsCopyFrame(
            space: space,
            report: { geometry.reportCardFrame($0, copy: $1) },
            remove: { geometry.removeCardFrame(copy: $0) }
        ))
    }
}

/// One copy of a view reporting its frame under its own key, which it forgets as it goes so a delayed `.onDisappear`
/// from an outgoing transition copy never wipes a newer live copy's geometry. Restores its last reported frame on
/// `.onAppear` so popping back to the screen in a `NavigationStack` repopulates geometry even when frames are unchanged.
private struct ReportsCopyFrame: ViewModifier {
    let space: String
    let report: @MainActor (CGRect, UUID) -> Void
    let remove: @MainActor (UUID) -> Void
    @State private var copy = UUID()
    @State private var lastFrame: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(space))
            } action: { frame in
                lastFrame = frame
                report(frame, copy)
            }
            .onAppear {
                if let lastFrame {
                    report(lastFrame, copy)
                }
            }
            .onDisappear { remove(copy) }
    }
}

/// The card the edit mode's drag carries under the finger: a static `ListRow` styled with westron's accent selection
/// pill and dragged shadow (both fading cleanly out during post-drop settle), carrying the list's tile, title and
/// decorative grip, or the area's labelled rule and grip.
struct ListsDragCard: View {
    let kind: TaskViewList.Model.Browsing.Kind
    var isHighlighted: Bool = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            switch kind {
            case .list(let list):
                WestronUI.ListRow(level: 0, guides: false) {
                    Text(list.title)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                } leading: {
                    IconTile(list.icon)
                        .category(list.category)
                } trailing: {
                    WestronUI.Icon(.grip)
                        .foregroundStyle(.icon.tertiary)
                }
            case .areaRow(let row):
                WestronUI.ListRow(level: 0, guides: false) {
                    WestronUI.Rule(row.label)
                } trailing: {
                    WestronUI.Icon(.grip)
                        .foregroundStyle(.icon.tertiary)
                }
            case .area, .listField, .areaField:
                EmptyView()
            }
        }
        .listRowPinsTrailing(false)
        .background {
            RoundedRectangle(cornerRadius: .radius.row, style: .continuous)
                .fill(.background.selected)
                .shadow(.dragged)
                .opacity(isHighlighted ? 1 : 0)
        }
    }
}

/// A row's or a rule's native context menu where the model gives one, and none in edit mode, where the long press is
/// the drag's.
private struct BrowsingContextMenu: ViewModifier {
    let menu: TaskViewList.Model.Browsing.ContextMenu?
    let send: (TaskViewList.UserAction) -> Void

    func body(content: Content) -> some View {
        #if os(watchOS)
        content
        #else
        if let menu {
            content
                .contextMenu {
                    BrowsingMenuItems(menu: menu, send: send)
                }
        } else {
            content
        }
        #endif
    }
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

/// Ensures a row in the tree's stack never shrinks below its natural ideal width under `.listRowPinsTrailing()`,
/// while still expanding to fill any wider width the stack proposes, or the `minimum` width where one is given in
/// place of what the stack proposes. Places an optional zero-height second subview at the unexpanded ideal width so
/// the caller can observe natural width changes without re-rendering the row.
/// At accessibility text sizes (`enabled == false`), passes the stack's proposal through unchanged so titles wrap
/// to the viewport width and sizes the probe to zero.
private struct NaturalMinWidth: Layout {
    let enabled: Bool
    var minimum: CGFloat?

    func makeCache(subviews: Subviews) -> CGFloat? { nil }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout CGFloat?) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard enabled else {
            cache = 0
            return child.sizeThatFits(proposal)
        }
        let ideal = child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
        cache = ideal.width
        let width = max(minimum ?? proposal.width ?? 0, ideal.width)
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
    let isEnabled: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.setEnabled(isEnabled)
    }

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
        private var isEnabled = true

        func setEnabled(_ enabled: Bool) {
            isEnabled = enabled
            recognizer?.isEnabled = enabled
        }

        func attach(to scrollView: UIScrollView?) {
            guard self.scrollView !== scrollView else { return }
            detach()
            guard let scrollView else { return }
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.isEnabled = isEnabled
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
