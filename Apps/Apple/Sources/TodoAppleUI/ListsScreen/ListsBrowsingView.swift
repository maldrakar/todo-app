// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingView.swift
import SwiftUI
import TaskViewListFeature
import TodoCore
import WestronUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Opt-in layout and body-evaluation counter attached via environment in scroll performance tests (`nil` in production
/// so production cost is a single `nil` check).
@MainActor
final class ListsScrollProbe {
    var browsingBodyEvaluations = 0
    var rowBodyEvaluations = 0
    var naturalMinWidthMeasurements = 0
    var gripFrameWrites = 0

    func reset() {
        browsingBodyEvaluations = 0
        rowBodyEvaluations = 0
        naturalMinWidthMeasurements = 0
        gripFrameWrites = 0
    }
}

extension EnvironmentValues {
    @Entry var listsScrollProbe: ListsScrollProbe? = nil
}

/// The Lists screen on a narrow window, built from `WestronUI` after the approved prototype (`iphone-browsing.html`):
/// the visible `ListRow`s inside a two-axis `ScrollView` with `.listRowPinsTrailing()` (and `.listRowNavigation()` on
/// list rows), `IconTile`s, `DisclosureGroup`s with `.disclosureGroupStyle(.chevron)` and `.disclosureAlignsLeaves()`,
/// area `Rule`s, native `.contextMenu`s, and the native iOS system `.bottomBar` toolbar (#258, #289). In edit mode
/// every row ends with the grip and no row has a menu, a tap on a row opens its name field, a long press lifts a row's
/// block for the drag, and the bar is "+" and Done (#270, #275). A row being renamed is drawn as its name field
/// (`ListsListNameRow`, `ListsAreaNameLine`), scrolled into sight as it opens. Once no view is left, the empty state
/// stands where the tree would (westron's `patterns/empty-state.md`; #269), with the same bar and status line.
struct ListsBrowsingView: View {
    private let browsing: TaskViewList.Model.Browsing
    private let isSidebar: Bool
    private let send: (TaskViewList.UserAction) -> Void

    private var usesNavigationRowStyle: Bool {
        #if os(macOS)
        !isSidebar
        #else
        true
        #endif
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.listsReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.listsScrollProbe) private var scrollProbe
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    /// Whether `.listRowAnimatesInsertion` skips vertical height unfold: true whenever either OS Reduce Motion
    /// (`accessibilityReduceMotion`, which `WestronUI` reads directly) or the test override forces Reduce Motion.
    private var insertionSkipsHeightUnfold: Bool { reduceMotion || systemReduceMotion }
    @ScaledMetric(relativeTo: .body) private var areaPaddingVertical: CGFloat = .space75
    @State private var viewport = CGSize.zero
    @State private var naturalRowWidths: [TaskViewList.Model.Browsing.Item.ID: CGFloat] = [:]
    @State private var pinnedGripWidth: CGFloat = 0

    /// Active clipped subtree curtain for a single expanding or collapsing branch (#289).
    @State private var curtain: ListsDisclosureCurtain?
    @State private var curtainProgress: CGFloat = 0
    @State private var curtainGeneration: UInt64 = 0
    @State private var animatedCurtainGeneration: UInt64 = 0
    @State private var curtainCleanupTask: Task<Void, Never>?
    @State private var pendingInteractiveToggle: InteractiveToggle?

    /// Non-observed tracker of item IDs already mounted on prior passes so Frame 0 of a newly created `.listField` or
    /// `.areaField` starts at `progress == 0` without flashing full height before `.onChange` runs.
    @State private var mountedItems: MountedItemsTracker

    /// Active single-row reveal for a newly created `.listField` or `.areaField` unfolding on `Westron.Transition.enter`
    /// (or fading in place on `Westron.Transition.fade` under Reduce Motion).
    @State private var insertion: ListsInsertedRow?
    @State private var insertionProgress: CGFloat = 0
    @State private var insertionSettled = false
    @State private var snapInsertionProgress = false
    @State private var animatedInsertionGeneration: UInt64 = 0
    @State private var insertionNaturalHeight: CGFloat = 0
    @State private var insertionCleanupTask: Task<Void, Never>?

    /// Coordinates revealing a renaming row across SwiftUI `viewport` updates and iOS `UIScrollView` safe-area inset
    /// updates so `ScrollViewProxy.scrollTo` waits until the scroll view's insets reflect a rising software keyboard
    /// and animates smoothly instead of snapping in a single frame (#287, #299).
    @State private var renamingReveal: ListsRenamingReveal
    #if os(iOS)
    @State private var scrollViewport = BrowsingScrollViewport()
    @State private var scrollInsetHeight: CGFloat = 0
    @State private var initialRevealFallbackTask: Task<Void, Never>?
    @State private var menuCreationTask: Task<Void, Never>?
    #endif
    #if os(macOS)
    @State private var macClipShrinkHeight: CGFloat = 0
    @State private var macClipShrinkCount: UInt64 = 0
    @State private var macShrinkRevealTask: Task<Void, Never>?
    @GestureState private var isPointerDown = false
    @State private var pointerLiftAttempted = false
    #endif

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

    /// Optional test driver that feeds drag phases on macOS host where UIKit's gesture recognizer is absent.
    private let driver: ListsBrowsingDrag.PhaseDriver?

    /// - Parameters:
    ///   - geometry: Where the rows report their frames, which a test hands in to read what the drag reads.
    ///   - driver: Optional phase driver for host tests.
    init(
        browsing: TaskViewList.Model.Browsing,
        isSidebar: Bool = false,
        send: @escaping (TaskViewList.UserAction) -> Void,
        geometry: ListsBrowsingDrag.Geometry = ListsBrowsingDrag.Geometry(),
        driver: ListsBrowsingDrag.PhaseDriver? = nil
    ) {
        self.browsing = browsing
        self.isSidebar = isSidebar
        self.send = send
        _mountedItems = State(initialValue: MountedItemsTracker(items: browsing.items))
        _geometry = State(initialValue: geometry)
        #if os(iOS)
        _renamingReveal = State(initialValue: ListsRenamingReveal(defersInitialRevealForKeyboard: true))
        #else
        _renamingReveal = State(initialValue: ListsRenamingReveal())
        #endif
        self.driver = driver
    }

    var body: some View {
        let _ = scrollProbe.map { probe in
            probe.browsingBodyEvaluations += 1
            if geometry.scrollProbe !== probe {
                geometry.scrollProbe = probe
            }
        }
        return content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            .onChange(of: browsing.items) { oldItems, newItems in
                let visibleIDs = Set(newItems.map(\.id))
                naturalRowWidths = naturalRowWidths.filter { visibleIDs.contains($0.key) }
                reconcileCurtain(from: oldItems, to: newItems)
                reconcileInsertion(to: newItems)
            }
            .onChange(of: browsing.dragsRows) { _, dragsRows in
                if !dragsRows {
                    #if os(macOS)
                    pointerLiftAttempted = false
                    #endif
                    settleTask?.cancel()
                    settleTask = nil
                    drag = nil
                    settling = nil
                    geometry.clearSlotFrame()
                    geometry.clearCardFrame()
                }
                clearCurtainImmediately()
            }
            .onDisappear {
                settleTask?.cancel()
                settleTask = nil
                curtainCleanupTask?.cancel()
                curtainCleanupTask = nil
                insertionCleanupTask?.cancel()
                insertionCleanupTask = nil
                #if os(iOS)
                cancelInitialRevealFallback()
                menuCreationTask?.cancel()
                menuCreationTask = nil
                #endif
                #if os(macOS)
                cancelMacShrinkReveal()
                #endif
            }
            .modifier(BrowsingCanvasBackground(isSidebar: isSidebar))
            .foregroundStyle(.text.primary)
            .textRole(.body.regular)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                #if os(macOS)
                VStack(spacing: 0) {
                    if let problem = browsing.problem {
                        BrowsingStatusLine(sentence: problem)
                            .padding(.horizontal, isSidebar ? .space150 : .space.page.narrow)
                            .padding(.vertical, .space100)
                    }
                    if isSidebar, case .browsing(let browsingBar) = browsing.bar {
                        MacSidebarBottomBar(bar: browsingBar, send: sendMenuAction)
                    }
                }
                #else
                if let problem = browsing.problem {
                    BrowsingStatusLine(sentence: problem)
                        .padding(.horizontal, .space.page.narrow)
                        .padding(.vertical, .space100)
                }
                #endif
            }
            #if os(iOS)
            .toolbar { bottomToolbar }
            .modifier(HiddenBottomBarBackground())
            #endif
    }

    private var isEditing: Bool {
        if case .editing = browsing.bar { true } else { false }
    }

    /// Pending disclosure toggle initiated interactively by tapping a branch's chevron, consumed once the synchronous
    /// `browsing.items` update arrives in `.onChange(of: browsing.items)` so Frame 0 already renders the curtain.
    private struct InteractiveToggle: Equatable {
        let parentID: ViewID
        let expanding: Bool
    }

    private func treeAnimation(isInserting: Bool) -> Animation? {
        (curtain != nil || isInserting) ? nil : (reduceMotion ? .fade : .move)
    }

    /// Structural state of the tree that drives westron motion — changes on mode switch, reorder, insert/delete,
    /// collapse/expand, and refusal display, never on inline rename open/close or keystrokes inside an open field
    /// (#287).
    private struct TreeMotion: Equatable {
        struct Row: Equatable {
            let id: ViewID
            let depth: Int
            let isArea: Bool
        }

        let rows: [Row]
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
                .onAppear {
                    performReveal(
                        renamingReveal.renamingChanged(
                            to: browsing.renaming,
                            viewport: viewport,
                            scrollVisibleHeight: currentScrollVisibleHeight
                        ),
                        with: scroller
                    )
                    #if os(iOS)
                    scheduleInitialRevealFallbackIfNeeded(with: scroller)
                    #endif
                }
                .onChange(of: browsing.renaming) { _, id in
                    #if os(macOS)
                    cancelMacShrinkReveal()
                    #endif
                    performReveal(
                        renamingReveal.renamingChanged(
                            to: id,
                            viewport: viewport,
                            scrollVisibleHeight: currentScrollVisibleHeight
                        ),
                        with: scroller
                    )
                    #if os(iOS)
                    scheduleInitialRevealFallbackIfNeeded(with: scroller)
                    #endif
                }
                .onChange(of: viewport) { oldViewport, newViewport in
                    #if os(macOS)
                    if newViewport.height != oldViewport.height {
                        cancelMacShrinkReveal()
                    }
                    #endif
                    let isWide = browsing.renaming.map { (naturalRowWidths[$0] ?? 0) > newViewport.width } ?? false
                    performReveal(
                        renamingReveal.viewportChanged(
                            from: oldViewport,
                            to: newViewport,
                            renaming: browsing.renaming,
                            isWide: isWide,
                            scrollVisibleHeight: currentScrollVisibleHeight
                        ),
                        with: scroller
                    )
                    #if os(iOS)
                    if renamingReveal.awaitsInitialKeyboardShrinkID == nil {
                        cancelInitialRevealFallback()
                    }
                    #endif
                    #if os(macOS)
                    if oldViewport.height > 0,
                       newViewport.height < oldViewport.height,
                       let id = browsing.renaming
                    {
                        scheduleMacShrinkReveal(for: id, shrunkHeight: newViewport.height, with: scroller)
                    }
                    #endif
                }
                #if os(macOS)
                .onChange(of: macClipShrinkCount) {
                    guard let id = browsing.renaming,
                          macClipShrinkHeight > 0,
                          viewport.height > 0
                    else { return }
                    let height = min(viewport.height, macClipShrinkHeight)
                    performReveal(.reveal(id, height: height), with: scroller)
                    scheduleMacShrinkReveal(for: id, shrunkHeight: height, with: scroller)
                }
                .onChange(of: insertionSettled) { _, settled in
                    guard settled,
                          let id = insertion?.id,
                          browsing.renaming == id,
                          viewport.height > 0
                    else { return }
                    performReveal(.reveal(id, height: viewport.height), with: scroller)
                }
                #endif
                #if os(iOS)
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { _ in
                    syncScrollInsetHeight(with: scroller)
                }
                .onChange(of: scrollInsetHeight) { _, newHeight in
                    performReveal(
                        renamingReveal.scrollHeightChanged(
                            to: newHeight,
                            viewport: viewport,
                            renaming: browsing.renaming
                        ),
                        with: scroller
                    )
                    if renamingReveal.awaitsInitialKeyboardShrinkID == nil {
                        cancelInitialRevealFallback()
                    }
                }
                #endif
                .onChange(of: browsing.renaming.flatMap { naturalRowWidths[$0] }) {
                    if let id = browsing.renaming,
                       renamingReveal.pendingInsetRevealID != id,
                       viewport.height > 0,
                       (naturalRowWidths[id] ?? 0) > viewport.width
                    {
                        renamingReveal.noteWideReveal(for: id)
                        scrollToRenaming(id, isWide: true, with: scroller)
                    }
                }
            }
        }
    }

    private var currentScrollVisibleHeight: CGFloat? {
        #if os(iOS)
        scrollViewport.visibleHeight
        #else
        nil
        #endif
    }

    #if os(iOS)
    private func syncScrollInsetHeight(with scroller: ScrollViewProxy) {
        guard let height = scrollViewport.visibleHeight, height > 0 else { return }
        scrollInsetHeight = height
        performReveal(
            renamingReveal.scrollHeightChanged(to: height, viewport: viewport, renaming: browsing.renaming),
            with: scroller
        )
        if renamingReveal.awaitsInitialKeyboardShrinkID == nil {
            cancelInitialRevealFallback()
        }
    }

    private func cancelInitialRevealFallback() {
        initialRevealFallbackTask?.cancel()
        initialRevealFallbackTask = nil
    }

    /// Fallback reveal for hardware-keyboard sessions where no software keyboard rises to shrink
    /// `UIScrollView.adjustedContentInset`, cancelled as soon as keyboard shrink arrives or renaming ends (#299).
    private func scheduleInitialRevealFallbackIfNeeded(with scroller: ScrollViewProxy) {
        cancelInitialRevealFallback()
        guard let id = renamingReveal.awaitsInitialKeyboardShrinkID else { return }
        let delay = Westron.Transition.enter.duration
        initialRevealFallbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            initialRevealFallbackTask = nil
            performReveal(
                renamingReveal.fallbackReveal(
                    for: id,
                    viewport: viewport,
                    scrollVisibleHeight: currentScrollVisibleHeight
                ),
                with: scroller
            )
        }
    }
    #endif

    /// Scrolls the name field that has just opened into sight, a new list's at the end of a long tree among them, by its
    /// row, to the middle of the screen, which a row of the lazy stack not yet made is scrolled to as well, the field
    /// made as it comes into sight. A field's row is as wide as the screen, and its field near its leading edge, so the
    /// scroll brings that edge to the tree's leading edge, and a field on a row already on screen with that edge in
    /// sight, one a row's menu opened, stays where it is (also when the keyboard shrinks `viewport.height` while the
    /// row remains uncovered; if the keyboard covers a lower-half row, `shows` turns false and reveals it once the
    /// scroll view's insets reflect the keyboard so the scroll animates smoothly). Where a deep level pushes the field
    /// past the screen's edge, its row is as wide as its indent and its field need, wider than the screen, and the
    /// scroll brings the row's trailing edge, the field's end, into sight, again as the row is laid out and as it grows
    /// with what is typed. A scroll to the row with no anchor slid a tree wider than the screen sideways to its end,
    /// since such a row is never wholly in view (`ListsBrowsingView`, the iOS 26.3 simulator, 2026-10-29).
    private func performReveal(_ action: ListsRenamingReveal.Action, with scroller: ScrollViewProxy) {
        guard case .reveal(let id, let height) = action else { return }
        let isWide = (naturalRowWidths[id] ?? 0) > viewport.width
        if !isWide, let frame = geometry.frames[id],
           geometry.shows(frame, in: height, layoutDirection: layoutDirection) { return }
        scrollToRenaming(id, isWide: isWide, with: scroller)
    }

    private func scrollToTarget(
        _ id: ViewID,
        useNaturalTarget: Bool,
        anchor: UnitPoint,
        with scroller: ScrollViewProxy
    ) {
        if useNaturalTarget {
            scroller.scrollTo(ListsInsertedRow.ScrollTarget(id: id), anchor: anchor)
        } else {
            scroller.scrollTo(ListsBrowsingDrag.DrawnID.row(id), anchor: anchor)
        }
    }

    private func scrollToRenaming(_ id: ViewID, isWide: Bool, with scroller: ScrollViewProxy) {
        let useNaturalTarget = drag == nil && settling == nil
            && ((insertion?.id == id && !insertionSettled) || mountedItems.pendingInsertion?.id == id)
            && (browsing.items.count <= Self.eagerStackLimit || geometry.frames[id] != nil)
        let anchor: UnitPoint = isWide ? .trailing : .leading
        #if os(iOS)
        withAnimation(reduceMotion ? nil : .move) {
            scrollToTarget(id, useNaturalTarget: useNaturalTarget, anchor: anchor, with: scroller)
        }
        #else
        scrollToTarget(id, useNaturalTarget: useNaturalTarget, anchor: anchor, with: scroller)
        #endif
    }

    #if os(macOS)
    private func cancelMacShrinkReveal() {
        macShrinkRevealTask?.cancel()
        macShrinkRevealTask = nil
        macClipShrinkHeight = 0
    }

    /// Re-verifies reveal on the next main-actor turn after `NSHostingView` commits a shrunk `viewport.height`
    /// to `NSScrollView`.
    private func scheduleMacShrinkReveal(
        for id: ViewID,
        shrunkHeight: CGFloat,
        with scroller: ScrollViewProxy
    ) {
        macShrinkRevealTask?.cancel()
        macShrinkRevealTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled,
                  browsing.renaming == id,
                  viewport.height > 0,
                  viewport.height <= shrunkHeight
            else { return }
            performReveal(.reveal(id, height: viewport.height), with: scroller)
        }
    }
    #endif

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
            Button(empty.actionTitle) {
                withAnimation(reduceMotion ? .fade : .enter) { send(empty.action) }
            }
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
        let treeRowWidth = contentWidth > 0 ? max(0, contentWidth - .space100 - .space100) : nil
        let gripWidth = pinnedGripWidth > 0 ? pinnedGripWidth : CGFloat.space200
        let cellSection = spacing.disclosureCellWidth > 0 ? spacing.trailingGap + spacing.disclosureCellWidth : 0
        let areaTrailingWidth = spacing.trailingGap + gripWidth + cellSection + spacing.padding
        let areaRuleWidth = widens
            ? treeRowWidth.map { max(0, $0 - spacing.padding - areaTrailingWidth) }
            : nil
        let entries = ListsBrowsingDrag.entries(of: browsing.items)
        let drawn: [ListsBrowsingDrag.Drawn<TaskViewList.Model.Browsing.Item>] =
            if let drag {
                drag.drawn(browsing.items, among: entries)
            } else if let curtain, settling == nil {
                curtain.drawn(in: browsing.items)
            } else {
                browsing.items.map { .row($0) }
            }
        let activeInsertion = resolvedInsertion(for: browsing.items)
        var pinnedGrips: [ViewID: ListsBrowsingDrag.Geometry.PinnedGrip] = [:]
        if widens {
            for entry in drawn {
                switch entry {
                case .row(let item):
                    switch item.kind {
                    case .list(let list) where list.showsGrip:
                        pinnedGrips[item.id] = .init(level: list.level, hasLeading: true)
                    case .areaRow:
                        pinnedGrips[item.id] = .init(level: 0, hasLeading: false)
                    case .list, .area, .listField, .areaField:
                        break
                    }
                case .curtain(_, let curtainItems, let isExpanding) where isExpanding:
                    for child in curtainItems {
                        if case .list(let list) = child.kind, list.showsGrip {
                            pinnedGrips[child.id] = .init(level: list.level, hasLeading: true)
                        }
                    }
                case .curtain, .slot:
                    break
                }
            }
        }
        geometry.setPinnedGrips(pinnedGrips, spacing: pinnedGrips.isEmpty ? nil : spacing)
        let treeMotion = TreeMotion(
            rows: entries.map { TreeMotion.Row(id: $0.id, depth: $0.depth, isArea: $0.isArea) },
            isEditing: isEditing,
            hasFieldError: ListsBrowsingDrag.hasFieldError(in: browsing.items)
        )
        let rows = ForEach(drawn) { entry in
            switch entry {
            case .row(let item):
                let rowInsertion = activeInsertion?.id == item.id ? activeInsertion : nil
                let isInsertedRow = rowInsertion != nil
                self.item(
                    item,
                    widens: widens,
                    screenRowWidth: screenRowWidth,
                    areaRuleWidth: areaRuleWidth,
                    spacing: spacing,
                    isOutgoing: false,
                    isInsertedField: isInsertedRow
                )
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if let rowInsertion, height > 0 {
                        updateInsertionNaturalHeight(height, for: rowInsertion)
                    }
                }
                // Skip insertion unfold when tests force Reduce Motion via `listsReduceMotionOverride`, since
                // `WestronUI` reads SwiftUI's read-only `accessibilityReduceMotion`, and snap settled once
                // `ListsBrowsingView`'s reveal animation settles so off-screen hosts without display links finish
                // without unmounting the row's insertion scaffolding mid-edit.
                .listRowAnimatesInsertion(isInsertedRow && !insertionSettled && reduceMotionOverride != true)
                .onAppear {
                    if let rowInsertion {
                        animateInsertion(rowInsertion)
                    }
                }
                .onChange(of: rowInsertion?.generation) { _, _ in
                    if let rowInsertion {
                        animateInsertion(rowInsertion)
                    }
                }
                .background(alignment: .topLeading) {
                    if let rowInsertion {
                        Color.clear
                            .frame(height: effectiveInsertionNaturalHeight(for: rowInsertion))
                            .id(ListsInsertedRow.ScrollTarget(id: item.id))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .opacity(settling?.id == item.id ? 0 : 1)
                .transition(.identity)
            case .slot:
                if let drag {
                    openSlot(depth: drag.depth, height: drag.liftedHeight, isArea: drag.isArea, indent: indent)
                        .id(dragSession)
                }
            case .curtain(_, let curtainItems, let isExpanding):
                SubtreeCurtain(
                    progress: curtainProgress,
                    generation: curtain?.generation ?? 0,
                    itemCount: curtainItems.count,
                    bounceRowUnit: .size.control.l,
                    isExpanded: isExpanding,
                    reduceMotion: reduceMotion,
                    onReadyToAnimate: animateCurtain(generation:)
                ) {
                    ForEach(curtainItems) { child in
                        self.item(
                            child,
                            widens: widens,
                            screenRowWidth: screenRowWidth,
                            areaRuleWidth: areaRuleWidth,
                            spacing: spacing,
                            isOutgoing: !isExpanding,
                            isInsertedField: false
                        )
                    }
                }
                .allowsHitTesting(isExpanding)
                .accessibilityHidden(!isExpanding)
                .transition(.identity)
            }
        }
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                if browsing.items.count <= Self.eagerStackLimit {
                    VStack(alignment: .leading, spacing: 0) { rows }
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) { rows }
                }
            }
            .animation(treeAnimation(isInserting: activeInsertion != nil && !insertionSettled), value: treeMotion)
            if let activeInsertion {
                InsertedRowScrollSpacer(
                    naturalHeight: effectiveInsertionNaturalHeight(for: activeInsertion),
                    progress: effectiveInsertionProgress(for: activeInsertion),
                    reduceMotion: insertionSkipsHeightUnfold
                )
                .transaction { transaction in
                    if snapInsertionProgress {
                        transaction.animation = nil
                    }
                }
            }
        }
        .padding(.top, isSidebar ? .space100 : .space300)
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
            geometry.visibleBounds = scroll.visible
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
            #if os(iOS)
            if renamingReveal.pendingInsetRevealID != nil,
               let height = scrollViewport.visibleHeight, height > 0, height != scrollInsetHeight
            {
                scrollInsetHeight = height
            }
            #endif
        }
        .background {
            if !pinnedGrips.isEmpty {
                // Single tree-wide size probe for pinned list rows (zero per-row geometry observers during scroll).
                HStack(spacing: 0) {
                    IconTile(.list)
                        .textRole(.body.regular)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { [geometry] width in
                            geometry.pinnedGripLeadingWidth = width
                        }
                    WestronUI.Icon(.grip)
                        .textRole(.body.regular)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { [geometry] size in
                            geometry.pinnedGripSize = size
                            if pinnedGripWidth != size.width {
                                pinnedGripWidth = size.width
                            }
                        }
                }
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: driver?.sequence ?? 0) {
            if let phases = driver?.drain() {
                for phase in phases {
                    pressChanged(phase, indent: indent)
                }
            }
        }
        #if os(macOS)
        .background {
            MacScrollClipHeightObserver { newHeight in
                guard browsing.renaming != nil else { return }
                macClipShrinkHeight = newHeight
                macClipShrinkCount += 1
            }
        }
        // Direct pointer drag on macOS without edit mode, activating past a small movement threshold (.space75 = 6 pt)
        // so clicks select lists, chevron clicks fold/unfold, right-clicks open context menus, and drags inside an
        // open rename field select text.
        .highPriorityGesture(pointerDrag(indent: indent), including: browsing.dragsRows ? .all : .subviews)
        .onChange(of: isPointerDown) { _, isDown in
            if !isDown {
                pointerLiftAttempted = false
                if drag != nil {
                    pressChanged(.cancelled, indent: indent)
                }
            }
        }
        #endif
        #if os(iOS)
        .background {
            BrowsingScrollViewportAnchor(viewport: scrollViewport) {
                guard browsing.renaming != nil,
                      let height = scrollViewport.visibleHeight,
                      height > 0,
                      height != scrollInsetHeight
                else { return }
                scrollInsetHeight = height
            }
        }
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

    /// Persistent row dispatch over the tree's `Kind` enum (every case mapped exhaustively with no `default`;
    /// `docs/style.md`, "Views"), grouping `.list`/`.listField` into one persistent SwiftUI branch and
    /// `.area`/`.areaRow`/`.areaField` into one persistent SwiftUI branch per `item.id` so inline rename transitions
    /// keep per-row identity and never flash blank canvas (#287).
    private enum RowSlot {
        case list(ListsBrowsingListItem.Kind)
        case area(ListsBrowsingAreaItem.Kind)

        init(_ kind: TaskViewList.Model.Browsing.Kind) {
            switch kind {
            case .area(let rule): self = .area(.rule(rule))
            case .areaRow(let row): self = .area(.row(row))
            case .areaField(let field): self = .area(.field(field))
            case .list(let list): self = .list(.row(list))
            case .listField(let list): self = .list(.field(list))
            }
        }
    }

    /// One row of the tree. Each row reports its frame as it is drawn, inside the gap above an area, so that the drag
    /// lifts a row only from the row itself and holds its card where the finger took it. A name field's row is as wide
    /// as the screen, a list's wider only where its indent and its field need it. Outgoing collapsing curtain copies
    /// skip frame, grip, and natural-width reporting so departing rows never pollute live geometry or scroll width.
    @ViewBuilder private func item(
        _ item: TaskViewList.Model.Browsing.Item,
        widens: Bool,
        screenRowWidth: CGFloat?,
        areaRuleWidth: CGFloat?,
        spacing: ListsRowSpacing,
        isOutgoing: Bool,
        isInsertedField: Bool
    ) -> some View {
        switch RowSlot(item.kind) {
        case .area(let area):
            ListsBrowsingAreaItem(
                id: item.id,
                kind: area,
                screenRowWidth: screenRowWidth,
                areaRuleWidth: areaRuleWidth,
                areaPaddingVertical: areaPaddingVertical,
                spacing: spacing,
                isDragging: drag != nil,
                reportsGeometry: !isOutgoing,
                treeSpace: Self.treeSpace,
                geometry: geometry,
                send: sendMenuAction
            )
            .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry, enabled: !isOutgoing)
            .padding(.top, .space.betweenGroups)
            .transition(.identity)
        case .list(let list):
            NaturalMinWidth(
                enabled: widens && !isOutgoing,
                minimum: list.isField ? screenRowWidth : nil,
                probe: scrollProbe
            ) {
                ListsBrowsingListItem(
                    id: item.id,
                    kind: list,
                    usesNavigationRowStyle: usesNavigationRowStyle,
                    isInsertedField: isInsertedField,
                    isDragging: drag != nil,
                    reportsGeometry: !isOutgoing,
                    treeSpace: Self.treeSpace,
                    geometry: geometry,
                    onToggleDisclosure: toggleDisclosure,
                    send: sendMenuAction
                )
                if !isOutgoing {
                    naturalWidthProbe(of: item.id)
                }
            }
            .reportsFrame(of: item.id, in: Self.treeSpace, to: geometry, enabled: !isOutgoing)
            .transition(.identity)
        }
    }

    // MARK: Disclosure curtain

    private func nextCurtainGeneration() -> UInt64 {
        curtainGeneration += 1
        return curtainGeneration
    }

    /// Handles an interactive disclosure chevron tap so the curtain mounts on Frame 0 before the model update lands.
    /// Wraps `send(action)` in a fresh `Transaction()` (`animation == nil`, `disablesAnimations == false`) to strip
    /// `WestronUI.DisclosureCell`'s outer `.fold` animation from the model mutation while allowing `DisclosureGroup`'s
    /// inner `.animation(chevronAnimation, value: list.isExpanded)` to animate the parent chevron cleanly.
    private func toggleDisclosure(of parentID: ViewID, action: TaskViewList.UserAction, expanding: Bool) {
        guard drag == nil && settling == nil else {
            withTransaction(Transaction()) {
                send(action)
            }
            return
        }
        let nextCurtain = ListsDisclosureCurtain.beginInteractiveToggle(
            of: parentID,
            expanding: expanding,
            in: browsing.items,
            maxItems: Self.eagerStackLimit,
            nextGeneration: nextCurtainGeneration
        )
        pendingInteractiveToggle = InteractiveToggle(parentID: parentID, expanding: expanding)
        setCurtainWithoutAnimation(nextCurtain)
        withTransaction(Transaction()) {
            send(action)
        }
    }

    private func reconcileCurtain(
        from oldItems: [TaskViewList.Model.Browsing.Item],
        to newItems: [TaskViewList.Model.Browsing.Item]
    ) {
        if let pending = pendingInteractiveToggle {
            pendingInteractiveToggle = nil
            if ListsDisclosureCurtain.matchesInteractiveToggle(
                from: oldItems, to: newItems, parentID: pending.parentID, expanding: pending.expanding
            ) {
                if let current = curtain, current.isExpanding,
                   !ListsDisclosureCurtain.hasValidExpandedSlice(
                       for: current.parentID, in: newItems, maxItems: Self.eagerStackLimit
                   )
                {
                    setCurtainWithoutAnimation(nil)
                }
                return
            }
        }
        let next = ListsDisclosureCurtain.reconcile(
            from: oldItems,
            to: newItems,
            currentCurtain: curtain,
            isDragging: drag != nil || settling != nil,
            maxItems: Self.eagerStackLimit,
            nextGeneration: nextCurtainGeneration
        )
        if next != curtain {
            setCurtainWithoutAnimation(next)
        }
    }

    private func setCurtainWithoutAnimation(_ next: ListsDisclosureCurtain?) {
        let previousParentID = curtain?.parentID
        curtainCleanupTask?.cancel()
        curtainCleanupTask = nil
        var transaction = Transaction()
        transaction.animation = nil
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            curtain = next
            if let next {
                if previousParentID != next.parentID {
                    curtainProgress = next.isExpanding ? 0 : 1
                }
            } else {
                curtainProgress = 0
                animatedCurtainGeneration = 0
            }
        }
        guard let next else { return }
        let token = next.generation
        let fallbackDuration = ListsDisclosureCurtain.fallbackSettleDuration(reduceMotion: reduceMotion)
        curtainCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(fallbackDuration))
            guard !Task.isCancelled else { return }
            settleCurtain(generation: token)
        }
    }

    private func animateCurtain(generation token: UInt64) {
        guard let activeCurtain = curtain,
              activeCurtain.generation == token,
              animatedCurtainGeneration != token
        else { return }
        animatedCurtainGeneration = token
        let expanded = activeCurtain.isExpanding
        let animation = ListsDisclosureCurtain.curtainAnimation(isExpanding: expanded, reduceMotion: reduceMotion)
        withAnimation(animation, completionCriteria: .removed) {
            curtainProgress = expanded ? 1 : 0
        } completion: {
            settleCurtain(generation: token)
        }
    }

    private func settleCurtain(generation token: UInt64) {
        guard curtain?.generation == token else { return }
        setCurtainWithoutAnimation(nil)
    }

    private func clearCurtainImmediately() {
        pendingInteractiveToggle = nil
        guard curtain != nil || curtainCleanupTask != nil else { return }
        setCurtainWithoutAnimation(nil)
    }

    // MARK: Inserted row reveal

    @MainActor
    private final class MountedItemsTracker {
        var knownIDs: Set<ViewID>
        var pendingInsertion: ListsInsertedRow?
        private var nextGeneration: UInt64 = 0

        init(items: [TaskViewList.Model.Browsing.Item]) {
            knownIDs = Set(items.map(\.id))
        }

        func mintGeneration() -> UInt64 {
            nextGeneration += 1
            return nextGeneration
        }
    }

    private func resolvedInsertion(for items: [TaskViewList.Model.Browsing.Item]) -> ListsInsertedRow? {
        guard drag == nil && settling == nil else { return nil }
        if let pending = mountedItems.pendingInsertion,
           items.contains(where: { $0.id == pending.id && ListsInsertedRow.isActiveField($0.kind) })
        {
            return pending
        }
        if let detected = ListsInsertedRow.detect(
            in: items,
            previouslyMountedIDs: mountedItems.knownIDs,
            isDragging: false,
            nextGeneration: mountedItems.mintGeneration
        ) {
            mountedItems.pendingInsertion = detected
            return detected
        }
        if let current = insertion,
           items.contains(where: { $0.id == current.id && ListsInsertedRow.isActiveField($0.kind) })
        {
            return current
        }
        return nil
    }

    private func effectiveInsertionProgress(for target: ListsInsertedRow) -> CGFloat {
        insertion?.generation == target.generation ? insertionProgress : 0
    }

    private func effectiveInsertionNaturalHeight(for target: ListsInsertedRow) -> CGFloat {
        if insertionNaturalHeight > 0,
           insertion?.generation == target.generation || mountedItems.pendingInsertion?.generation == target.generation
        {
            return insertionNaturalHeight
        }
        return target.isArea ? .size.target.minimum + .space.betweenGroups : .size.control.l
    }

    private func reconcileInsertion(to newItems: [TaskViewList.Model.Browsing.Item]) {
        let pending = mountedItems.pendingInsertion.flatMap { candidate in
            newItems.contains(where: { $0.id == candidate.id && ListsInsertedRow.isActiveField($0.kind) })
                ? candidate : nil
        }
        let detected = pending ?? ListsInsertedRow.detect(
            in: newItems,
            previouslyMountedIDs: mountedItems.knownIDs,
            isDragging: drag != nil || settling != nil,
            nextGeneration: mountedItems.mintGeneration
        )
        mountedItems.knownIDs = Set(newItems.map(\.id))
        mountedItems.pendingInsertion = nil
        if let detected {
            if insertion?.generation != detected.generation {
                setInsertionWithoutAnimation(detected)
            }
            return
        }
        if let current = insertion,
           !newItems.contains(where: { $0.id == current.id && ListsInsertedRow.isActiveField($0.kind) })
        {
            setInsertionWithoutAnimation(nil)
        }
    }

    private func setInsertionWithoutAnimation(_ next: ListsInsertedRow?) {
        insertionCleanupTask?.cancel()
        insertionCleanupTask = nil
        var transaction = Transaction()
        transaction.animation = nil
        transaction.disablesAnimations = true
        let preserveHeight = next != nil && insertionNaturalHeight > 0 && mountedItems.pendingInsertion == nil && insertion == nil
        withTransaction(transaction) {
            insertion = next
            insertionSettled = false
            if next != nil {
                snapInsertionProgress = true
                insertionProgress = 0
                if !preserveHeight {
                    insertionNaturalHeight = 0
                }
            } else {
                snapInsertionProgress = false
                insertionProgress = 0
                animatedInsertionGeneration = 0
                insertionNaturalHeight = 0
            }
        }
        guard let next else { return }
        let token = next.generation
        let fallbackDuration = ListsInsertedRow.fallbackSettleDuration(reduceMotion: insertionSkipsHeightUnfold)
        insertionCleanupTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(fallbackDuration))
            guard !Task.isCancelled else { return }
            settleInsertion(generation: token)
        }
    }

    private func updateInsertionNaturalHeight(_ height: CGFloat, for target: ListsInsertedRow) {
        let matchesActive = (insertion?.generation == target.generation && !insertionSettled)
            || mountedItems.pendingInsertion?.generation == target.generation
        guard matchesActive, height > 0, insertionNaturalHeight != height else { return }
        var transaction = Transaction()
        transaction.animation = nil
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            insertionNaturalHeight = height
        }
    }

    private func animateInsertion(_ target: ListsInsertedRow) {
        let token = target.generation
        guard animatedInsertionGeneration != token else { return }
        let needsReset = insertion?.generation != token && insertionProgress != 0
        if insertion?.generation != token {
            mountedItems.knownIDs = Set(browsing.items.map(\.id))
            mountedItems.pendingInsertion = nil
            setInsertionWithoutAnimation(target)
        }
        if needsReset {
            Task { @MainActor in
                await Task.yield()
                startInsertionAnimation(generation: token)
            }
        } else {
            startInsertionAnimation(generation: token)
        }
    }

    private func startInsertionAnimation(generation token: UInt64) {
        guard let activeInsertion = insertion,
              activeInsertion.generation == token,
              animatedInsertionGeneration != token
        else { return }
        animatedInsertionGeneration = token
        let animation = ListsInsertedRow.revealAnimation(reduceMotion: insertionSkipsHeightUnfold)
        withAnimation(animation, completionCriteria: .removed) {
            snapInsertionProgress = false
            insertionProgress = 1
        } completion: {
            settleInsertion(generation: token)
        }
    }

    private func settleInsertion(generation token: UInt64) {
        guard let current = insertion, current.generation == token else { return }
        guard browsing.items.contains(where: { $0.id == current.id && ListsInsertedRow.isActiveField($0.kind) }) else {
            setInsertionWithoutAnimation(nil)
            return
        }
        insertionCleanupTask?.cancel()
        insertionCleanupTask = nil
        var transaction = Transaction()
        transaction.animation = nil
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            snapInsertionProgress = false
            insertionProgress = 1
            insertionSettled = true
        }
    }

    private func clearInsertionImmediately() {
        mountedItems.pendingInsertion = nil
        guard insertion != nil || insertionCleanupTask != nil else { return }
        setInsertionWithoutAnimation(nil)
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
            let leading = active.isArea ? CGFloat.space100 : CGFloat.space100 + CGFloat(active.depth) * spacing.indent
            let trailing = min(effectiveWidth - .space100, active.sidewaysOffset + viewport.width)
            let maxCardWidth = max(0, effectiveWidth - .space100 - leading)
            let minCardWidth = min(
                maxCardWidth,
                .size.target.minimum + .size.target.minimum + .size.target.minimum + spacing.padding + spacing.padding
            )
            let cardWidth = min(maxCardWidth, max(minCardWidth, trailing - leading))
            let visualDx = layoutDirection == .rightToLeft ? -active.dx : active.dx
            ListsDragCard(
                kind: active.kind,
                isHighlighted: active.isHighlighted,
                usesNavigationRowStyle: usesNavigationRowStyle
            )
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

    /// Dispatches a menu action, delaying `.newListMenuItemChosen` and `.newAreaMenuItemChosen` on iOS by
    /// `Westron.Transition.fade.duration` so UIKit's popup menu dismisses before the new row unfolds and raises the
    /// keyboard without a pre-keyboard snap (#299).
    private func sendMenuAction(_ action: TaskViewList.UserAction) {
        #if os(iOS)
        switch action {
        case .newListMenuItemChosen, .newAreaMenuItemChosen:
            menuCreationTask?.cancel()
            let delay = Westron.Transition.fade.duration
            menuCreationTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                menuCreationTask = nil
                send(action)
            }
        default:
            send(action)
        }
        #else
        send(action)
        #endif
    }

    #if os(macOS)
    /// Direct pointer drag on macOS in tree coordinates: activates past `.space75` (6 pt) so ordinary clicks select
    /// rows and toggle chevrons immediately, lifts the row (list or named/unnamed area rule) where the press began,
    /// tracks 2D pointer motion into the live open slot, and reports `rowDropped` once on release.
    private func pointerDrag(indent: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: .space75, coordinateSpace: .named(Self.treeSpace))
            .updating($isPointerDown) { _, isDown, _ in isDown = true }
            .onChanged { value in
                if !pointerLiftAttempted {
                    pointerLiftAttempted = true
                    pressChanged(.began(value.startLocation), indent: indent)
                }
                if drag != nil {
                    pressChanged(.changed(value.location), indent: indent)
                }
            }
            .onEnded { _ in
                pointerLiftAttempted = false
                if drag != nil {
                    pressChanged(.ended, indent: indent)
                }
            }
    }
    #endif

    /// One stage of the long press, immediate grip pan, or macOS pointer drag, handed to the drag, whose release sends
    /// its drop immediately and glides the floating card smoothly into the landed slot.
    private func pressChanged(_ phase: ListsBrowsingDrag.Phase, indent: CGFloat) {
        let entries = ListsBrowsingDrag.entries(of: browsing.items)
        let previous = drag
        let (next, drop) = ListsBrowsingDrag.after(
            phase, from: drag, among: entries, frames: geometry.frames, slotFrame: geometry.slotFrame, indent: indent,
            layoutDirection: layoutDirection
        )
        switch phase {
        case .began:
            guard let next else { return }
            clearCurtainImmediately()
            clearInsertionImmediately()
            #if os(iOS)
            menuCreationTask?.cancel()
            menuCreationTask = nil
            #endif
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

    /// The bar of both modes: while browsing More, Search and the accented "+"; in edit mode the neutral "+" and the
    /// accented Done right of it at the trailing edge (Variant 1 of the prototype as the owner moved Done, #275). On
    /// iOS 26+, every control renders at westron's `L` control size (`.size.control.l`) inside a `GlassEffectContainer`
    /// using native Liquid Glass morphing across browsing ↔ edit mode (#285).
    @ToolbarContentBuilder private var bottomToolbar: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: .bottomBar) {
                ListsBottomBar(
                    bar: browsing.bar,
                    send: sendMenuAction
                )
                .frame(width: barWidth, height: .size.control.l)
                .fixedSize(horizontal: false, vertical: true)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItemGroup(placement: .bottomBar) {
                switch browsing.bar {
                case .browsing(let bar):
                    if let more = bar.more {
                        legacyToolbarMenu(more, send: legacySendInMotion)
                    }
                    legacySearchItem(bar.search)
                    legacyToolbarMenu(bar.add, send: sendMenuAction)
                case .editing(let bar):
                    Spacer()
                    legacyToolbarMenu(bar.add, send: sendMenuAction)
                    legacyDoneButton(bar.done)
                }
            }
        }
    }

    /// Sends an action of a pre-iOS 26 bar control that switches the mode, More's menu or Done, inside westron's
    /// motion, so the bar's items and the rows move together as edit mode comes or goes.
    private func legacySendInMotion(_ action: TaskViewList.UserAction) {
        withAnimation(reduceMotion ? .fade : .move) { send(action) }
    }

    /// Edit mode's Done on iOS 17–18.
    private func legacyDoneButton(_ done: TaskViewList.Model.Browsing.ToolbarButton) -> some View {
        Button { legacySendInMotion(done.action) } label: {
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

#if os(iOS)
/// The iOS 26+ Lists bottom bar inside native `.toolbar(placement: .bottomBar)`: unifies `More`, `Search`, `Add`, and
/// `Done` at westron's `L` control size inside a single `GlassEffectContainer(spacing: .space50)` (keeping resting
/// `.space.withinGroup` gaps distinct glass shapes) and morphs across browsing ↔ edit mode with iOS 26's native
/// `.glassEffectID` and `.glassEffectTransition` APIs (#285).
@available(iOS 26, *)
private struct ListsBottomBar: View {
    private enum GlassID {
        static let leadingMore = "leadingMore"
        static let morphSearchToAdd = "morphSearchToAdd"
        static let trailingPrimary = "trailingPrimary"
    }

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.listsReduceMotionOverride) private var reduceMotionOverride
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Namespace private var glassNamespace

    let bar: TaskViewList.Model.Browsing.BottomBar
    let send: (TaskViewList.UserAction) -> Void

    private var isEditing: Bool {
        if case .editing = bar { true } else { false }
    }

    private var barAnimation: Animation {
        reduceMotion ? .fade : .bouncy(duration: Westron.Transition.toggle.duration)
    }

    private var morphGlassTransition: GlassEffectTransition {
        reduceMotion ? .materialize : .matchedGeometry
    }

    private var slotContentTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    private var inPlaceContentTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.scale.combined(with: .blurReplace))
    }

    private func sendInMotion(_ action: TaskViewList.UserAction) {
        withAnimation(barAnimation) { send(action) }
    }

    var body: some View {
        GlassEffectContainer(spacing: .space50) {
            HStack(spacing: .space.withinGroup) {
                switch bar {
                case .browsing(let browsingBar):
                    if let more = browsingBar.more {
                        barMenu(more, send: sendInMotion)
                            .transition(slotContentTransition)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .glassEffectID(GlassID.leadingMore, in: glassNamespace)
                            .glassEffectTransition(.materialize)
                    }
                    searchCapsule(browsingBar.search)
                        .transition(slotContentTransition)
                        .glassEffect(.regular, in: Capsule())
                        .glassEffectID(GlassID.morphSearchToAdd, in: glassNamespace)
                        .glassEffectTransition(morphGlassTransition)
                case .editing(let editingBar):
                    Spacer(minLength: 0)
                    barMenu(editingBar.add, send: send)
                        .transition(slotContentTransition)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .glassEffectID(GlassID.morphSearchToAdd, in: glassNamespace)
                        .glassEffectTransition(morphGlassTransition)
                }
                trailingPrimaryButton
            }
            .frame(maxWidth: .infinity, minHeight: .size.control.l, maxHeight: .size.control.l)
            .foregroundStyle(.text.primary)
        }
        .animation(barAnimation, value: isEditing)
    }

    @ViewBuilder private var trailingPrimaryButton: some View {
        Group {
            switch bar {
            case .browsing(let browsingBar):
                barMenu(browsingBar.add, send: send)
                    .transition(inPlaceContentTransition)
            case .editing(let editingBar):
                barDone(editingBar.done)
                    .transition(inPlaceContentTransition)
            }
        }
        .frame(width: .size.control.l, height: .size.control.l)
        .foregroundStyle(.text.onAccent)
        .glassEffect(
            .regular.tint(Color(.background.accent)).interactive(),
            in: Capsule()
        )
        .glassEffectID(GlassID.trailingPrimary, in: glassNamespace)
    }

    private func barIconLabel(icon: Westron.Icon) -> some View {
        WestronUI.Icon(icon)
            .textRole(.body.strong)
            .frame(width: .size.control.l, height: .size.control.l)
            .contentShape(Capsule())
    }

    private func barMenu(
        _ menu: TaskViewList.Model.Browsing.ToolbarMenu,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) -> some View {
        Menu {
            BrowsingMenuItems(menu: menu.menu, send: send)
        } label: {
            barIconLabel(icon: menu.icon)
        }
        .menuOrder(.fixed)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(menu.label)
    }

    private func barDone(_ done: TaskViewList.Model.Browsing.ToolbarButton) -> some View {
        Button { sendInMotion(done.action) } label: {
            barIconLabel(icon: done.icon)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done.label)
    }

    private func searchCapsule(_ search: TaskViewList.Model.Browsing.SearchItem) -> some View {
        HStack(spacing: .space100) {
            WestronUI.Icon(search.icon)
            Text(search.placeholder)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .textRole(.body.regular)
        .foregroundStyle(.text.secondary)
        .padding(.horizontal, .space150)
        .frame(
            minWidth: .size.control.l,
            maxWidth: .infinity,
            minHeight: .size.control.l,
            maxHeight: .size.control.l,
            alignment: .leading
        )
        .clipShape(Capsule())
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(search.placeholder)
        .accessibilityAddTraits(.isSearchField)
    }
}
#endif

private extension View {
    /// Reports the grip's frame in the tree's coordinate space to the geometry the grip's immediate drag reads, where
    /// `ListRow` placed it: at the row's end or pinned in sight, mirrored right to left, or under the title at the
    /// accessibility text sizes. Each copy of the row reports its own, and a copy no longer laid out forgets it.
    @ViewBuilder
    func reportsGripFrame(
        of id: ViewID,
        in space: String,
        to geometry: ListsBrowsingDrag.Geometry,
        enabled: Bool = true
    ) -> some View {
        if enabled {
            modifier(ReportsCopyFrame(
                space: space,
                report: { geometry.reportGripFrame($0, of: id, copy: $1) },
                remove: { geometry.removeGripFrame(of: id, copy: $0) }
            ))
        } else {
            self
        }
    }

    /// Reports the row's frame in the tree's coordinate space to the geometry the drag and the scroll to a field read.
    /// Each view copy reports under its own `UUID` and forgets only itself on `.onDisappear`.
    @ViewBuilder
    func reportsFrame(
        of id: ViewID,
        in space: String,
        to geometry: ListsBrowsingDrag.Geometry,
        enabled: Bool = true
    ) -> some View {
        if enabled {
            modifier(ReportsCopyFrame(
                space: space,
                report: { geometry.reportFrame($0, of: id, copy: $1) },
                remove: { geometry.removeFrame(of: id, copy: $0) }
            ))
        } else {
            self
        }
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
    @MainActor
    private final class CopyState {
        let id = UUID()
        var lastFrame: CGRect?
    }

    let space: String
    let report: @MainActor (CGRect, UUID) -> Void
    let remove: @MainActor (UUID) -> Void
    @State private var copy = CopyState()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(space))
            } action: { frame in
                copy.lastFrame = frame
                report(frame, copy.id)
            }
            .onAppear {
                if let lastFrame = copy.lastFrame {
                    report(lastFrame, copy.id)
                }
            }
            .onDisappear { remove(copy.id) }
    }
}

/// Applies `.background(.background.canvas)` on narrow phone screens while leaving wide `NavigationSplitView` sidebars
/// transparent so macOS and iPadOS draw their native system sidebar material.
private struct BrowsingCanvasBackground: ViewModifier {
    let isSidebar: Bool

    func body(content: Content) -> some View {
        if isSidebar {
            content
        } else {
            content.background(.background.canvas)
        }
    }
}

#if os(macOS)
/// Compact Westron bottom bar pinned at the foot of the Mac sidebar: an inert framed search field beside a secondary
/// icon-only "+" menu carrying New task (⌘N), New list (⇧⌘N), and New area (#301).
private struct MacSidebarBottomBar: View {
    let bar: TaskViewList.Model.Browsing.BrowsingBar
    let send: (TaskViewList.UserAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            WestronUI.Rule()
            HStack(spacing: .space100) {
                TextField(
                    bar.search.placeholder,
                    text: .constant(""),
                    prompt: Text(bar.search.placeholder)
                )
                .textFieldStyle(.framed, size: .m, leadingIcon: bar.search.icon)
                .allowsHitTesting(false)
                .focusable(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bar.search.placeholder)
                .accessibilityAddTraits(.isSearchField)

                Menu {
                    BrowsingMenuItems(menu: bar.add.menu, send: send)
                } label: {
                    Label(bar.add.label, icon: bar.add.icon)
                }
                .menuOrder(.fixed)
                .buttonStyle(bar.add.variant, size: .m, iconOnly: true)
            }
            .padding(.horizontal, .space200)
            .padding(.vertical, .space150)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .background(.bar)
    }
}
#endif

/// The card the drag carries under the finger or pointer: a static `ListRow` styled with westron's accent selection
/// pill and dragged shadow (both fading cleanly out during post-drop settle), carrying the list's tile, title and
/// trailing count or grip, or the area's rule (named or unnamed).
struct ListsDragCard: View {
    let kind: TaskViewList.Model.Browsing.Kind
    var isHighlighted: Bool = true
    var usesNavigationRowStyle: Bool = true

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
                    if let count = list.count {
                        Text(count)
                            .textRole(.subheadline.regular)
                            .foregroundStyle(.text.secondary)
                    } else if list.showsGrip {
                        WestronUI.Icon(.grip)
                            .foregroundStyle(.icon.tertiary)
                    }
                }
                .listRowNavigation(usesNavigationRowStyle)
            case .areaRow(let row):
                WestronUI.ListRow(level: 0, guides: false) {
                    WestronUI.Rule(row.label)
                } trailing: {
                    WestronUI.Icon(.grip)
                        .foregroundStyle(.icon.tertiary)
                }
            case .area(let rule):
                WestronUI.ListRow(level: 0, guides: false) {
                    if let label = rule.label {
                        WestronUI.Rule(label)
                    } else {
                        WestronUI.Rule()
                    }
                }
            case .listField, .areaField:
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
    struct Cache {
        var idealHeight: CGFloat?
        var idealSize: CGSize?
        var fittedEnabled: Bool?
        var fittedProposal: ProposedViewSize?
        var fittedSize: CGSize?
    }

    let enabled: Bool
    var minimum: CGFloat?
    let probe: ListsScrollProbe?

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache = Cache()
    }

    private func recordMeasurement() {
        if let probe {
            MainActor.assumeIsolated { probe.naturalMinWidthMeasurements += 1 }
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard let child = subviews.first else { return .zero }
        guard enabled else {
            cache.idealSize = nil
            cache.idealHeight = nil
            if cache.fittedEnabled == false, cache.fittedProposal == proposal, let size = cache.fittedSize {
                return size
            }
            recordMeasurement()
            let size = child.sizeThatFits(proposal)
            cache.fittedEnabled = false
            cache.fittedProposal = proposal
            cache.fittedSize = size
            return size
        }
        let ideal: CGSize
        if let cached = cache.idealSize, cache.idealHeight == proposal.height {
            ideal = cached
        } else {
            recordMeasurement()
            ideal = child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
            cache.idealSize = ideal
            cache.idealHeight = proposal.height
        }
        let targetWidth = max(minimum ?? proposal.width ?? 0, ideal.width)
        let target = ProposedViewSize(width: targetWidth, height: proposal.height)
        if targetWidth == ideal.width {
            cache.fittedEnabled = true
            cache.fittedProposal = target
            cache.fittedSize = ideal
            return ideal
        }
        if cache.fittedEnabled == true, cache.fittedProposal == target, let size = cache.fittedSize {
            return size
        }
        recordMeasurement()
        let size = child.sizeThatFits(target)
        cache.fittedEnabled = true
        cache.fittedProposal = target
        cache.fittedSize = size
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
        guard let probeSubview = subviews.dropFirst().first else { return }
        let probeWidth: CGFloat
        if enabled {
            if let cached = cache.idealSize, cache.idealHeight == proposal.height {
                probeWidth = cached.width
            } else {
                recordMeasurement()
                let ideal = child.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
                probeWidth = ideal.width
                cache.idealSize = ideal
                cache.idealHeight = proposal.height
            }
        } else {
            probeWidth = 0
        }
        probeSubview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: probeWidth, height: 0)
        )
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
                .keyboardShortcut(item.shortcut.map(KeyboardShortcut.init))
            }
        }
    }
}

private extension KeyboardShortcut {
    init(_ shortcut: TaskViewList.Model.Browsing.ContextMenu.Item.Shortcut) {
        self.init(
            KeyEquivalent(shortcut.key),
            modifiers: shortcut.modifiers.reduce(into: EventModifiers()) { $0.insert(EventModifiers($1)) }
        )
    }
}

private extension EventModifiers {
    init(_ modifier: TaskViewList.Model.Browsing.ContextMenu.Item.Shortcut.Modifier) {
        self = switch modifier {
        case .command: .command
        case .shift: .shift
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

/// Persistent per-list row across `.list` and `.listField`: keeps `IconTile` and ancestor guides stationary across
/// inline rename transitions, delegates row-to-field entry animation to `WestronUI`'s `.textFieldAnimatesFromRow(_:)`
/// (enabled both for existing rows entering rename and for newly inserted `+ → New list` rows, while suppressed on
/// initial screen mount), and delegates field-to-row exit animation to `WestronUI`'s `.listRowAnimatesFromField(_:)`
/// (#287).
private struct ListsBrowsingListItem: View {
    enum Kind {
        case row(TaskViewList.Model.Browsing.ListItem)
        case field(TaskViewList.Model.Browsing.ListField)

        var isField: Bool {
            if case .field = self { true } else { false }
        }
    }

    private let id: ViewID
    private let kind: Kind
    private let usesNavigationRowStyle: Bool
    private let isInsertedField: Bool
    private let isDragging: Bool
    private let reportsGeometry: Bool
    private let treeSpace: String
    private let geometry: ListsBrowsingDrag.Geometry
    private let onToggleDisclosure: (ViewID, TaskViewList.UserAction, Bool) -> Void
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.listsCurtainRowExtraVerticalPadding) private var curtainExtraVerticalPadding
    @Environment(\.listsScrollProbe) private var scrollProbe
    #if !os(watchOS)
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.listsReduceMotionOverride) private var reduceMotionOverride
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    #endif

    /// True once this row has been rendered in its `.row` state or mounted as a newly inserted row, so existing rows
    /// entering rename and newly created `+ → New list` rows bloom smoothly into the framed capsule while screens
    /// mounted directly in `.field` state open immediately in resting pose.
    @State private var sawRow: Bool

    /// Primed `true` while `.field` is active so that on the very frame `.field` swaps to `.row`, the freshly mounted
    /// `WestronUI.ListRow` reads `listRowAnimatesFromField == true` in its initializer and runs its `.leave` exit
    /// animation; cleared on `.row` appear so later branch/leaf remounts do not replay the exit.
    @State private var exitedFromField: Bool

    init(
        id: ViewID,
        kind: Kind,
        usesNavigationRowStyle: Bool,
        isInsertedField: Bool,
        isDragging: Bool,
        reportsGeometry: Bool,
        treeSpace: String,
        geometry: ListsBrowsingDrag.Geometry,
        onToggleDisclosure: @escaping (ViewID, TaskViewList.UserAction, Bool) -> Void,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.id = id
        self.kind = kind
        self.usesNavigationRowStyle = usesNavigationRowStyle
        self.isInsertedField = isInsertedField
        self.isDragging = isDragging
        self.reportsGeometry = reportsGeometry
        self.treeSpace = treeSpace
        self.geometry = geometry
        self.onToggleDisclosure = onToggleDisclosure
        self.send = send
        _sawRow = State(initialValue: !kind.isField)
        _exitedFromField = State(initialValue: kind.isField)
    }

    var body: some View {
        let _ = scrollProbe.map { $0.rowBodyEvaluations += 1 }
        return Group {
            switch kind {
            case .row(let list):
                listRow(list)
                    .transition(.identity)
            case .field(let list):
                ListsListNameRow(
                    list,
                    animateFromRow: sawRow || isInsertedField,
                    send: send
                )
                .transition(.identity)
            }
        }
        .onChange(of: kind.isField) { wasField, isField in
            if isField {
                exitedFromField = true
            } else if wasField {
                sawRow = true
            }
        }
    }

    @ViewBuilder private func listRow(_ list: TaskViewList.Model.Browsing.ListItem) -> some View {
        #if !os(watchOS)
        if let toggleAction = list.toggleAction {
            DisclosureGroup(
                isExpanded: Binding(
                    get: { list.isExpanded },
                    set: { expanded in
                        if expanded != list.isExpanded {
                            onToggleDisclosure(id, toggleAction, expanded)
                        }
                    }
                )
            ) {
                EmptyView()
            } label: {
                row(list)
            }
            .animation(
                ListsDisclosureCurtain.chevronAnimation(isExpanding: list.isExpanded, reduceMotion: reduceMotion),
                value: list.isExpanded
            )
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
            .modifier(BrowsingContextMenu(menu: list.menu, send: send))
    }

    private func rowContent(_ list: TaskViewList.Model.Browsing.ListItem) -> some View {
        WestronUI.ListRow(level: list.level, action: {
            guard !isDragging else { return }
            send(list.selectAction)
        }) {
            Text(list.title)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .padding(.vertical, curtainExtraVerticalPadding)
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
                        .reportsGripFrame(
                            of: id,
                            in: treeSpace,
                            to: geometry,
                            enabled: reportsGeometry && dynamicTypeSize.isAccessibilitySize
                        )
                        .transition(.opacity)
                }
            }
            .animation(.fade, value: list.showsGrip)
            .animation(.fade, value: list.count)
        }
        .listRowNavigation(usesNavigationRowStyle)
        .listRowAnimatesFromField(exitedFromField)
        .onAppear {
            if exitedFromField {
                exitedFromField = false
            }
        }
    }
}

/// Persistent per-area row across `.area`, `.areaRow`, and `.areaField`: keeps `WestronUI.Rule` continuous without
/// blinking the row out, using genuine `WestronUI` `.textFieldStyle(.inline)` for editing while fading edit mode's
/// trailing grip in cleanly on `.fade` on exit (#287).
private struct ListsBrowsingAreaItem: View {
    enum Kind {
        case rule(TaskViewList.Model.Browsing.AreaRule)
        case row(TaskViewList.Model.Browsing.AreaRow)
        case field(TaskViewList.Model.Browsing.Field)

        var isField: Bool {
            if case .field = self { true } else { false }
        }
    }

    private let id: ViewID
    private let kind: Kind
    private let screenRowWidth: CGFloat?
    private let areaRuleWidth: CGFloat?
    private let areaPaddingVertical: CGFloat
    private let spacing: ListsRowSpacing
    private let isDragging: Bool
    private let reportsGeometry: Bool
    private let treeSpace: String
    private let geometry: ListsBrowsingDrag.Geometry
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.listsScrollProbe) private var scrollProbe
    @State private var isExitPoseActive: Bool

    init(
        id: ViewID,
        kind: Kind,
        screenRowWidth: CGFloat?,
        areaRuleWidth: CGFloat?,
        areaPaddingVertical: CGFloat,
        spacing: ListsRowSpacing,
        isDragging: Bool,
        reportsGeometry: Bool,
        treeSpace: String,
        geometry: ListsBrowsingDrag.Geometry,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.id = id
        self.kind = kind
        self.screenRowWidth = screenRowWidth
        self.areaRuleWidth = areaRuleWidth
        self.areaPaddingVertical = areaPaddingVertical
        self.spacing = spacing
        self.isDragging = isDragging
        self.reportsGeometry = reportsGeometry
        self.treeSpace = treeSpace
        self.geometry = geometry
        self.send = send
        _isExitPoseActive = State(initialValue: kind.isField)
    }

    var body: some View {
        let _ = scrollProbe.map { $0.rowBodyEvaluations += 1 }
        return Group {
            switch kind {
            case .rule(let rule):
                areaRule(rule)
                    .transition(.identity)
            case .row(let row):
                areaRow(row)
                    .transition(.identity)
            case .field(let field):
                ListsAreaNameLine(field, send: send)
                    .frame(width: screenRowWidth, alignment: .leading)
                    .transition(.identity)
            }
        }
        .onChange(of: kind.isField) { wasField, isField in
            if isField {
                isExitPoseActive = true
            } else if wasField {
                withAnimation(.fade) {
                    isExitPoseActive = false
                }
            }
        }
    }

    private func areaRule(_ rule: TaskViewList.Model.Browsing.AreaRule) -> some View {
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

    /// An area's row in edit mode: a pressable `ListRow` whose title is the area's labelled `Rule`, inheriting the
    /// tree's `.listRowPinsTrailing()` so the trailing grip stays visible and hit-testable inside the viewport when
    /// deep lists widen the scroll content. Below accessibility sizes, `areaRuleWidth` gives `Rule` an explicit ideal
    /// width spanning the row up to the trailing cluster so `ListRow`'s horizontal `fixedSize` measurement never
    /// collapses the rule line into a short stub.
    private func areaRow(_ row: TaskViewList.Model.Browsing.AreaRow) -> some View {
        WestronUI.ListRow(level: 0, action: {
            guard !isDragging else { return }
            send(row.selectAction)
        }) {
            WestronUI.Rule(row.label)
                .frame(idealWidth: areaRuleWidth, maxWidth: .infinity, alignment: .leading)
        } trailing: {
            WestronUI.Icon(.grip)
                .foregroundStyle(.icon.tertiary)
                .opacity(isExitPoseActive ? 0 : 1)
                .animation(.fade, value: isExitPoseActive)
                .reportsGripFrame(
                    of: id,
                    in: treeSpace,
                    to: geometry,
                    enabled: reportsGeometry && dynamicTypeSize.isAccessibilitySize
                )
        }
    }
}

/// Tracks a single-branch disclosure expand/collapse curtain animation over `ListsBrowsingView`'s flat item array
/// without recursive SwiftUI view nesting (`docs/style.md`, "No recursion over data-shaped depth"; #289).
struct ListsDisclosureCurtain: Equatable {
    enum Direction: Equatable {
        case expanding
        case collapsing(outgoing: [TaskViewList.Model.Browsing.Item])
    }

    struct LayoutMetrics: Equatable {
        let height: CGFloat
        let rowOffsetsY: [CGFloat]
    }

    let parentID: ViewID
    let direction: Direction
    let generation: UInt64

    var isExpanding: Bool {
        switch direction {
        case .expanding: true
        case .collapsing: false
        }
    }

    /// Animation driving the parent's `DisclosureChevron` for a branch toggle: westron's bouncy `.unfold` spring when
    /// expanding, westron's non-spring `.fold` curve when collapsing, and `nil` (instant chevron change) under Reduce
    /// Motion (#294).
    static func chevronAnimation(isExpanding: Bool, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : foldAnimation(isExpanding: isExpanding)
    }

    /// Animation driving the curtain `progress`: westron's bouncy `.unfold` spring when expanding, westron's non-spring
    /// `.fold` curve when collapsing (finishing crisply at 200 ms with zero spring settling tail), and `.fade` for
    /// opacity under Reduce Motion (#294).
    static func curtainAnimation(isExpanding: Bool, reduceMotion: Bool) -> Animation {
        reduceMotion ? .fade : foldAnimation(isExpanding: isExpanding)
    }

    private static func foldAnimation(isExpanding: Bool) -> Animation {
        isExpanding ? .unfold : .fold
    }

    /// Fallback cleanup delay when a host without live display-link animations does not deliver `withAnimation`
    /// completion callbacks, composed strictly from westron transition tokens and longer than the full `.removed`
    /// `motion.unfold` settle tail.
    static func fallbackSettleDuration(reduceMotion: Bool) -> Double {
        reduceMotion
            ? Westron.Transition.fade.duration
            : Westron.Transition.unfold.duration + Westron.Transition.reveal.duration
    }

    /// Computes curtain opacity from `progress`: linear under Reduce Motion, and full solid opacity (`1`) whenever
    /// `progress > 0` under normal motion (`0` at `progress <= 0` to prevent subpixel bleed at zero height) so
    /// continuous ancestor `border.guide` lines crossing the curtain never dim.
    static func opacity(progress: CGFloat, reduceMotion: Bool) -> Double {
        let clamped = min(max(progress, 0), 1)
        if reduceMotion {
            return Double(clamped)
        }
        return progress > 0 ? 1 : 0
    }

    /// Computes per-row top and bottom vertical padding added during the bouncy expand overshoot (`progress > 1`) so
    /// child rows absorb the elastic bounce inside their own contiguous frames (`sum(rowHeights) == restFullHeight +
    /// overshoot`) without opening vertical breaks in `ListRow`'s `border.guide` lines.
    static func extraRowVerticalPadding(
        progress: CGFloat,
        rowCount: Int,
        rowUnit: CGFloat,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion, progress > 1, rowCount > 0, rowUnit > 0 else { return 0 }
        let clampedRows = min(max(rowCount, 3), 4)
        let bounceSpan = CGFloat(clampedRows) * rowUnit
        let overshoot = (progress - 1) * bounceSpan
        return overshoot / CGFloat(rowCount * 2)
    }

    /// Computes clipped curtain height and per-row vertical drawer positions for a given interpolated `progress`.
    /// For `progress <= 1`, rows glide downward by at most half of the first row's height so row 0 always emerges first
    /// from `y = 0` and deeper rows emerge/tuck sequentially in strict hierarchical order at the bottom seam without
    /// clipping above `y = 0`; for `progress > 1`, child rows already include `extraRowVerticalPadding` in their
    /// measured heights, so `layoutMetrics` keeps rows strictly edge-to-edge contiguous with zero gaps in ancestor
    /// `border.guide` lines; under Reduce Motion, height snaps immediately with zero vertical slide.
    static func layoutMetrics(
        rowHeights: [CGFloat],
        progress: CGFloat,
        isExpanded: Bool,
        reduceMotion: Bool
    ) -> LayoutMetrics {
        guard !rowHeights.isEmpty else {
            return LayoutMetrics(height: 0, rowOffsetsY: [])
        }
        var naturalOffsetsY: [CGFloat] = []
        naturalOffsetsY.reserveCapacity(rowHeights.count)
        var fullHeight: CGFloat = 0
        for rowHeight in rowHeights {
            naturalOffsetsY.append(fullHeight)
            fullHeight += max(0, rowHeight)
        }
        if reduceMotion {
            return LayoutMetrics(
                height: isExpanded ? fullHeight : 0,
                rowOffsetsY: naturalOffsetsY
            )
        }
        if progress > 1 {
            return LayoutMetrics(height: fullHeight, rowOffsetsY: naturalOffsetsY)
        }
        let firstHeight = max(0, rowHeights[0])
        let pullTravel = min(fullHeight, firstHeight / 2)
        let clampedProgress = max(0, progress)
        let height = fullHeight * clampedProgress
        let drawerShift = -(1 - clampedProgress) * pullTravel
        var rowOffsetsY: [CGFloat] = []
        rowOffsetsY.reserveCapacity(rowHeights.count)
        for naturalY in naturalOffsetsY {
            rowOffsetsY.append(naturalY + drawerShift)
        }
        return LayoutMetrics(height: height, rowOffsetsY: rowOffsetsY)
    }

    /// Iteratively finds the contiguous range of descendants immediately following `parentIndex` at `parentLevel`.
    static func descendantRange(
        of parentIndex: Int,
        level parentLevel: Int,
        in items: [TaskViewList.Model.Browsing.Item]
    ) -> Range<Int> {
        let start = parentIndex + 1
        var end = start
        while end < items.count {
            switch items[end].kind {
            case .area, .areaRow, .areaField:
                return start..<end
            case .list(let list):
                if list.level <= parentLevel { return start..<end }
            case .listField(let field):
                if field.level <= parentLevel { return start..<end }
            }
            end += 1
        }
        return start..<end
    }

    /// Prepares a curtain synchronously before `send(toggleAction)` runs on an interactive chevron tap.
    static func beginInteractiveToggle(
        of parentID: ViewID,
        expanding: Bool,
        in items: [TaskViewList.Model.Browsing.Item],
        maxItems: Int,
        nextGeneration: () -> UInt64
    ) -> ListsDisclosureCurtain? {
        guard let parentIndex = items.firstIndex(where: { $0.id == parentID }),
              case .list(let parent) = items[parentIndex].kind
        else { return nil }
        if expanding {
            return ListsDisclosureCurtain(
                parentID: parentID,
                direction: .expanding,
                generation: nextGeneration()
            )
        }
        let range = descendantRange(of: parentIndex, level: parent.level, in: items)
        guard !range.isEmpty, range.count <= maxItems, !containsActiveField(items[range]) else { return nil }
        return ListsDisclosureCurtain(
            parentID: parentID,
            direction: .collapsing(outgoing: Array(items[range])),
            generation: nextGeneration()
        )
    }

    /// Whether `previous → current` matches the single interactive toggle already prepared for `parentID`.
    static func matchesInteractiveToggle(
        from previous: [TaskViewList.Model.Browsing.Item],
        to current: [TaskViewList.Model.Browsing.Item],
        parentID: ViewID,
        expanding: Bool
    ) -> Bool {
        guard let toggle = singleBranchToggle(from: previous, to: current) else { return false }
        return toggle.parentID == parentID && toggle.isExpanding == expanding
    }

    /// Whether an expanding parent's live descendant slice in `items` is non-empty, within `maxItems`, and holds no
    /// active rename field (which must keep top-level `.row(id)` identity for `scrollTo` and focus stability).
    static func hasValidExpandedSlice(
        for parentID: ViewID,
        in items: [TaskViewList.Model.Browsing.Item],
        maxItems: Int
    ) -> Bool {
        guard let parentIndex = items.firstIndex(where: { $0.id == parentID }),
              case .list(let parent) = items[parentIndex].kind,
              parent.isExpanded
        else { return false }
        let range = descendantRange(of: parentIndex, level: parent.level, in: items)
        return !range.isEmpty && range.count <= maxItems && !containsActiveField(items[range])
    }

    /// Iteratively reconciles the active curtain across a `previous → current` update of `browsing.items`.
    static func reconcile(
        from previous: [TaskViewList.Model.Browsing.Item],
        to current: [TaskViewList.Model.Browsing.Item],
        currentCurtain: ListsDisclosureCurtain?,
        isDragging: Bool,
        maxItems: Int,
        nextGeneration: () -> UInt64
    ) -> ListsDisclosureCurtain? {
        guard !isDragging else { return nil }
        if let toggle = singleBranchToggle(from: previous, to: current) {
            if toggle.isExpanding {
                let range = descendantRange(of: toggle.currentIndex, level: toggle.currentLevel, in: current)
                guard !range.isEmpty, range.count <= maxItems, !containsActiveField(current[range]) else { return nil }
                return ListsDisclosureCurtain(
                    parentID: toggle.parentID,
                    direction: .expanding,
                    generation: nextGeneration()
                )
            } else {
                let range = descendantRange(of: toggle.previousIndex, level: toggle.previousLevel, in: previous)
                guard !range.isEmpty, range.count <= maxItems, !containsActiveField(previous[range]) else { return nil }
                return ListsDisclosureCurtain(
                    parentID: toggle.parentID,
                    direction: .collapsing(outgoing: Array(previous[range])),
                    generation: nextGeneration()
                )
            }
        }
        guard let currentCurtain else { return nil }
        guard let parentIndex = current.firstIndex(where: { $0.id == currentCurtain.parentID }),
              case .list(let parent) = current[parentIndex].kind
        else { return nil }
        let modeChanged = previous.first(where: { $0.id == currentCurtain.parentID }).map { prevItem in
            if case .list(let prevParent) = prevItem.kind { return prevParent.showsGrip != parent.showsGrip }
            return true
        } ?? true
        guard !modeChanged else { return nil }
        switch currentCurtain.direction {
        case .expanding:
            guard parent.isExpanded else { return nil }
            let range = descendantRange(of: parentIndex, level: parent.level, in: current)
            guard !range.isEmpty, range.count <= maxItems, !containsActiveField(current[range]) else { return nil }
            return currentCurtain
        case .collapsing(let outgoing):
            guard !parent.isExpanded else { return nil }
            let visibleIDs = Set(current.map(\.id))
            guard !outgoing.contains(where: { visibleIDs.contains($0.id) }) else { return nil }
            return currentCurtain
        }
    }

    /// Partitions `items` iteratively into flat rows plus one `.curtain` slot directly beneath `parentID`.
    func drawn(
        in items: [TaskViewList.Model.Browsing.Item]
    ) -> [ListsBrowsingDrag.Drawn<TaskViewList.Model.Browsing.Item>] {
        guard let parentIndex = items.firstIndex(where: { $0.id == parentID }),
              case .list(let parent) = items[parentIndex].kind
        else {
            return items.map { .row($0) }
        }
        switch direction {
        case .expanding:
            guard parent.isExpanded else { return items.map { .row($0) } }
            let range = Self.descendantRange(of: parentIndex, level: parent.level, in: items)
            guard !range.isEmpty else { return items.map { .row($0) } }
            var result: [ListsBrowsingDrag.Drawn<TaskViewList.Model.Browsing.Item>] = []
            result.reserveCapacity(items.count - range.count + 1)
            for index in 0...parentIndex {
                result.append(.row(items[index]))
            }
            result.append(.curtain(parentID: parentID, items: Array(items[range]), isExpanding: true))
            for index in range.upperBound..<items.count {
                result.append(.row(items[index]))
            }
            return result
        case .collapsing(let outgoing):
            guard !parent.isExpanded, !outgoing.isEmpty else { return items.map { .row($0) } }
            var result: [ListsBrowsingDrag.Drawn<TaskViewList.Model.Browsing.Item>] = []
            result.reserveCapacity(items.count + 1)
            for index in 0...parentIndex {
                result.append(.row(items[index]))
            }
            result.append(.curtain(parentID: parentID, items: outgoing, isExpanding: false))
            for index in (parentIndex + 1)..<items.count {
                result.append(.row(items[index]))
            }
            return result
        }
    }

    private static func containsActiveField(_ slice: ArraySlice<TaskViewList.Model.Browsing.Item>) -> Bool {
        slice.contains { item in
            switch item.kind {
            case .listField, .areaField:
                true
            case .list, .area, .areaRow:
                false
            }
        }
    }

    private struct BranchToggle {
        let parentID: ViewID
        let isExpanding: Bool
        let previousIndex: Int
        let previousLevel: Int
        let currentIndex: Int
        let currentLevel: Int
    }

    /// Detects a single `.list` item whose `isExpanded` flag flipped between `previous` and `current` in O(N).
    private static func singleBranchToggle(
        from previous: [TaskViewList.Model.Browsing.Item],
        to current: [TaskViewList.Model.Browsing.Item]
    ) -> BranchToggle? {
        var previousLists: [ViewID: (index: Int, level: Int, isExpanded: Bool)] = [:]
        previousLists.reserveCapacity(previous.count)
        for (index, item) in previous.enumerated() {
            if case .list(let list) = item.kind {
                previousLists[item.id] = (index, list.level, list.isExpanded)
            }
        }
        var found: BranchToggle?
        for (index, item) in current.enumerated() {
            guard case .list(let list) = item.kind,
                  let prev = previousLists[item.id],
                  prev.isExpanded != list.isExpanded
            else { continue }
            if found != nil { return nil }
            found = BranchToggle(
                parentID: item.id,
                isExpanding: list.isExpanded,
                previousIndex: prev.index,
                previousLevel: prev.level,
                currentIndex: index,
                currentLevel: list.level
            )
        }
        return found
    }
}

private extension EnvironmentValues {
    @Entry var listsCurtainRowExtraVerticalPadding: CGFloat = 0
}

extension EnvironmentValues {
    @Entry var listsReduceMotionOverride: Bool? = nil
}

/// Clipped subtree curtain container rendered directly beneath an expanding or collapsing branch parent (#289).
private struct SubtreeCurtain<Content: View>: View, Animatable {
    nonisolated var progress: CGFloat
    let generation: UInt64
    let itemCount: Int
    let bounceRowUnit: CGFloat
    let isExpanded: Bool
    let reduceMotion: Bool
    let onReadyToAnimate: (UInt64) -> Void
    let content: Content

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    init(
        progress: CGFloat,
        generation: UInt64,
        itemCount: Int,
        bounceRowUnit: CGFloat,
        isExpanded: Bool,
        reduceMotion: Bool,
        onReadyToAnimate: @escaping (UInt64) -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.progress = progress
        self.generation = generation
        self.itemCount = itemCount
        self.bounceRowUnit = bounceRowUnit
        self.isExpanded = isExpanded
        self.reduceMotion = reduceMotion
        self.onReadyToAnimate = onReadyToAnimate
        self.content = content()
    }

    var body: some View {
        let extraVerticalPadding = ListsDisclosureCurtain.extraRowVerticalPadding(
            progress: progress,
            rowCount: itemCount,
            rowUnit: bounceRowUnit,
            reduceMotion: reduceMotion
        )
        SubtreeCurtainLayout(
            progress: progress,
            isExpanded: isExpanded,
            reduceMotion: reduceMotion
        ) {
            content
                .environment(\.listsCurtainRowExtraVerticalPadding, extraVerticalPadding)
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
        }
        .clipped()
        .opacity(ListsDisclosureCurtain.opacity(progress: progress, reduceMotion: reduceMotion))
        .onAppear {
            onReadyToAnimate(generation)
        }
        .onChange(of: generation) { _, newGeneration in
            onReadyToAnimate(newGeneration)
        }
    }
}

private struct SubtreeCurtainLayout: Layout {
    struct Cache {
        var width: CGFloat?
        var rowHeights: [CGFloat] = []
        var maxWidth: CGFloat = 0
    }

    let progress: CGFloat
    let isExpanded: Bool
    let reduceMotion: Bool

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache = Cache()
    }

    private func measure(width: CGFloat?, subviews: Subviews, cache: inout Cache) {
        if cache.rowHeights.count == subviews.count, cache.width == width {
            return
        }
        let childProposal = ProposedViewSize(width: width, height: nil)
        var rowHeights: [CGFloat] = []
        rowHeights.reserveCapacity(subviews.count)
        var maxWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(childProposal)
            rowHeights.append(size.height)
            if size.width > maxWidth {
                maxWidth = size.width
            }
        }
        cache.width = width
        cache.rowHeights = rowHeights
        cache.maxWidth = maxWidth
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        measure(width: proposal.width, subviews: subviews, cache: &cache)
        let metrics = ListsDisclosureCurtain.layoutMetrics(
            rowHeights: cache.rowHeights,
            progress: progress,
            isExpanded: isExpanded,
            reduceMotion: reduceMotion
        )
        let width = isExpanded ? cache.maxWidth : (proposal.width ?? cache.maxWidth)
        return CGSize(width: width, height: metrics.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard !subviews.isEmpty else { return }
        measure(width: bounds.width, subviews: subviews, cache: &cache)
        let metrics = ListsDisclosureCurtain.layoutMetrics(
            rowHeights: cache.rowHeights,
            progress: progress,
            isExpanded: isExpanded,
            reduceMotion: reduceMotion
        )
        for index in subviews.indices {
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + metrics.rowOffsetsY[index]),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: cache.rowHeights[index])
            )
        }
    }
}

/// Tracks a single newly created active-field row (`.listField` or `.areaField`) unfolding into the tree on
/// `Westron.Transition.enter` (or fading in place on `Westron.Transition.fade` under Reduce Motion).
struct ListsInsertedRow: Equatable {
    /// Scroll anchor placed on the unclipped full-natural-height inner view of an inserting row so
    /// `ScrollViewProxy.scrollTo` targets `[minY, minY + naturalHeight]` from Frame 0 even while revealed height is 0.
    struct ScrollTarget: Hashable {
        let id: ViewID
    }

    let id: ViewID
    let isArea: Bool
    let generation: UInt64

    /// Animation driving the row's reveal `progress` (`0 -> 1`): westron's `.enter` spring under normal motion and
    /// `.fade` under Reduce Motion.
    static func revealAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .fade : .enter
    }

    /// Fallback cleanup delay when a host without live display-link animations does not deliver `withAnimation`
    /// completion callbacks, composed strictly from westron transition tokens and longer than the full `.removed`
    /// `motion.enter` settle tail.
    static func fallbackSettleDuration(reduceMotion: Bool) -> Double {
        reduceMotion
            ? Westron.Transition.fade.duration
            : Westron.Transition.enter.duration + Westron.Transition.reveal.duration
    }

    /// Bottom scroll-content spacer height compensating for the unrevealed portion of an inserting row so
    /// `UIScrollView.contentSize` immediately holds the full final scrollable headroom from Frame 0 (`0` under
    /// Reduce Motion or once `progress >= 1`).
    static func scrollCompensationHeight(naturalHeight: CGFloat, progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let clampedNatural = max(0, naturalHeight)
        let clampedProgress = min(max(progress, 0), 1)
        return clampedNatural * (1 - clampedProgress)
    }

    /// Whether `kind` is an open inline name field (`.listField` or `.areaField`).
    fileprivate static func isActiveField(_ kind: TaskViewList.Model.Browsing.Kind) -> Bool {
        switch kind {
        case .listField, .areaField:
            true
        case .list, .area, .areaRow:
            false
        }
    }

    /// Detects a newly created active-field item (`.listField` or `.areaField`) in `items` whose `id` was absent from
    /// `previouslyMountedIDs`. Returns `nil` on initial mount, existing row rename, non-field insertion, or active drag.
    static func detect(
        in items: [TaskViewList.Model.Browsing.Item],
        previouslyMountedIDs: Set<ViewID>,
        isDragging: Bool,
        nextGeneration: () -> UInt64
    ) -> ListsInsertedRow? {
        guard !isDragging else { return nil }
        for item in items where !previouslyMountedIDs.contains(item.id) {
            switch item.kind {
            case .listField:
                return ListsInsertedRow(id: item.id, isArea: false, generation: nextGeneration())
            case .areaField:
                return ListsInsertedRow(id: item.id, isArea: true, generation: nextGeneration())
            case .list, .area, .areaRow:
                continue
            }
        }
        return nil
    }
}

/// Compensates the tree's bottom scroll content height by `naturalHeight * (1 - clampedProgress)` while an insertion is
/// unfolding so `UIScrollView.contentSize` holds full final scrollable headroom from Frame 0.
private struct InsertedRowScrollSpacer: View, Animatable {
    let naturalHeight: CGFloat
    nonisolated var progress: CGFloat
    let reduceMotion: Bool

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let height = ListsInsertedRow.scrollCompensationHeight(
            naturalHeight: naturalHeight,
            progress: progress,
            reduceMotion: reduceMotion
        )
        Color.clear
            .frame(width: 0, height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Coordinates revealing a renaming row across SwiftUI `viewport` updates and iOS `UIScrollView` safe-area inset
/// updates so iOS never calls `ScrollViewProxy.scrollTo` while `UIScrollView.adjustedContentInset` still holds its
/// pre-keyboard height (which causes `SwiftUI.HostingScrollView.updateAnimationTarget` to snap `contentOffset` in a
/// single un-animated frame, or snaps a newly created row onto the pre-keyboard bottom before the keyboard rises;
/// #287, #299).
struct ListsRenamingReveal {
    enum Action: Equatable {
        case none
        case reveal(ViewID, height: CGFloat)
    }

    private enum Pending: Equatable {
        case awaitingKeyboardShrink(id: ViewID, baselineHeight: CGFloat)
        case awaitingInsetCatchUp(id: ViewID)

        var id: ViewID {
            switch self {
            case .awaitingKeyboardShrink(let id, _), .awaitingInsetCatchUp(let id):
                id
            }
        }
    }

    private let defersInitialRevealForKeyboard: Bool
    private var activeRenamingID: ViewID?
    private var revealedID: ViewID?
    private var pending: Pending?
    private var lastObservedScrollHeight: CGFloat = 0
    private var lastScrollTriggeredHeight: CGFloat?

    init(defersInitialRevealForKeyboard: Bool = false) {
        self.defersInitialRevealForKeyboard = defersInitialRevealForKeyboard
    }

    var pendingInsetRevealID: ViewID? {
        pending?.id
    }

    var awaitsInitialKeyboardShrinkID: ViewID? {
        if case .awaitingKeyboardShrink(let id, _) = pending {
            return id
        }
        return nil
    }

    mutating func renamingChanged(to id: ViewID?, viewport: CGSize, scrollVisibleHeight: CGFloat?) -> Action {
        guard let id else {
            activeRenamingID = nil
            revealedID = nil
            pending = nil
            lastScrollTriggeredHeight = nil
            return .none
        }
        let hadSettledKeyboard = activeRenamingID != nil && revealedID != nil && pending == nil
        activeRenamingID = id
        if let scrollVisibleHeight, scrollVisibleHeight > 0 {
            lastObservedScrollHeight = scrollVisibleHeight
        }
        let height = effectiveHeight(viewportHeight: viewport.height, scrollVisibleHeight: scrollVisibleHeight)
        if defersInitialRevealForKeyboard && !hadSettledKeyboard {
            revealedID = nil
            pending = .awaitingKeyboardShrink(id: id, baselineHeight: height)
            lastScrollTriggeredHeight = nil
            return .none
        }
        guard height > 0 else { return .none }
        revealedID = id
        pending = nil
        lastScrollTriggeredHeight = nil
        return .reveal(id, height: height)
    }

    mutating func viewportChanged(
        from oldViewport: CGSize,
        to newViewport: CGSize,
        renaming id: ViewID?,
        isWide: Bool,
        scrollVisibleHeight: CGFloat?
    ) -> Action {
        guard let id, newViewport.height > 0 else { return .none }
        let heightShrank = oldViewport.height > 0 && newViewport.height < oldViewport.height - 1
        let widthChangedWhileWide = newViewport.width != oldViewport.width && isWide

        if case .awaitingKeyboardShrink(let pendingID, let baseline) = pending, pendingID == id {
            let shrankFromBaseline = baseline > 0 && newViewport.height < baseline - 1
            if heightShrank || shrankFromBaseline {
                if let scrollVisibleHeight, scrollVisibleHeight > newViewport.height + 1 {
                    pending = .awaitingInsetCatchUp(id: id)
                    return .none
                }
                revealedID = id
                pending = nil
                lastScrollTriggeredHeight = newViewport.height
                return .reveal(id, height: newViewport.height)
            }
            if baseline <= 0 {
                let nextBaseline = effectiveHeight(
                    viewportHeight: newViewport.height,
                    scrollVisibleHeight: scrollVisibleHeight
                )
                pending = .awaitingKeyboardShrink(id: id, baselineHeight: nextBaseline)
            }
            return .none
        }

        let needsInitialReveal = revealedID != id
        guard needsInitialReveal || heightShrank || widthChangedWhileWide else { return .none }

        if heightShrank && !widthChangedWhileWide {
            if let scrollVisibleHeight, scrollVisibleHeight > newViewport.height + 1 {
                pending = .awaitingInsetCatchUp(id: id)
                return .none
            }
            if let triggered = lastScrollTriggeredHeight, abs(triggered - newViewport.height) <= 1 {
                return .none
            }
        }
        revealedID = id
        pending = nil
        lastScrollTriggeredHeight = newViewport.height
        return .reveal(id, height: newViewport.height)
    }

    mutating func scrollHeightChanged(
        to scrollVisibleHeight: CGFloat,
        viewport: CGSize,
        renaming id: ViewID?
    ) -> Action {
        guard scrollVisibleHeight > 0 else { return .none }
        let shrank = lastObservedScrollHeight > 0 && scrollVisibleHeight < lastObservedScrollHeight - 1
        lastObservedScrollHeight = scrollVisibleHeight
        guard let id else {
            pending = nil
            return .none
        }
        switch pending {
        case .awaitingKeyboardShrink(let pendingID, let baseline) where pendingID == id:
            let shrankBelowBaseline = baseline > 0 && scrollVisibleHeight < baseline - 1
            guard shrank || shrankBelowBaseline else { return .none }
        case .awaitingInsetCatchUp(let pendingID) where pendingID == id:
            let caughtUp = viewport.height <= 0 || scrollVisibleHeight <= viewport.height + 1
            guard caughtUp || shrank else { return .none }
        default:
            guard shrank else { return .none }
        }
        revealedID = id
        pending = nil
        lastScrollTriggeredHeight = scrollVisibleHeight
        return .reveal(id, height: scrollVisibleHeight)
    }

    /// Reveals `id` if it is still awaiting an initial keyboard shrink (e.g. when a hardware keyboard is attached and
    /// no software keyboard rises to shrink the viewport).
    mutating func fallbackReveal(for id: ViewID, viewport: CGSize, scrollVisibleHeight: CGFloat?) -> Action {
        guard case .awaitingKeyboardShrink(let pendingID, _) = pending, pendingID == id else { return .none }
        let height = effectiveHeight(viewportHeight: viewport.height, scrollVisibleHeight: scrollVisibleHeight)
        guard height > 0 else { return .none }
        revealedID = id
        pending = nil
        lastScrollTriggeredHeight = height
        return .reveal(id, height: height)
    }

    mutating func noteWideReveal(for id: ViewID) {
        revealedID = id
    }

    private func effectiveHeight(viewportHeight: CGFloat, scrollVisibleHeight: CGFloat?) -> CGFloat {
        if let scrollVisibleHeight, scrollVisibleHeight > 0, viewportHeight > 0 {
            return min(viewportHeight, scrollVisibleHeight)
        }
        if viewportHeight > 0 { return viewportHeight }
        return scrollVisibleHeight ?? 0
    }
}

#if os(iOS)
/// Weak reference to `ListsBrowsingView`'s enclosing `UIScrollView`, exposing its live inset-adjusted visible height
/// without retaining the view hierarchy (#287).
@MainActor
private final class BrowsingScrollViewport {
    weak var scrollView: UIScrollView?

    var visibleHeight: CGFloat? {
        guard let scrollView else { return nil }
        return scrollView.bounds.height
            - scrollView.adjustedContentInset.top
            - scrollView.adjustedContentInset.bottom
    }
}

/// Attaches `BrowsingScrollViewport` to the tree's enclosing `UIScrollView` once mounted in a window and forwards
/// safe-area inset updates (such as the rising iOS software keyboard) without firing during steady-state scrolling.
private struct BrowsingScrollViewportAnchor: UIViewRepresentable {
    let viewport: BrowsingScrollViewport
    let onInsetChange: () -> Void

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.viewport = viewport
        view.onInsetChange = onInsetChange
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        uiView.viewport = viewport
        uiView.onInsetChange = onInsetChange
        if uiView.window != nil {
            viewport.scrollView = uiView.enclosingScrollView
        }
    }

    final class AnchorView: UIView {
        var viewport: BrowsingScrollViewport?
        var onInsetChange: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            viewport?.scrollView = window != nil ? enclosingScrollView : nil
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            onInsetChange?()
        }
    }
}
#elseif os(macOS)
/// Observes `NSView.frameDidChangeNotification` on `ListsBrowsingView`'s enclosing `NSScrollView.contentView` so macOS
/// can re-verify renaming-row reveal once AppKit finishes shrinking the clip view (for example when a shallow tree
/// clamped by `.frame(minHeight: viewport.height)` becomes scrollable only after resize). Never fires on steady-state
/// scroll or viewport growth.
private struct MacScrollClipHeightObserver: NSViewRepresentable {
    let onShrink: @MainActor (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.onShrink = onShrink
        if nsView.window != nil {
            context.coordinator.attach(to: nsView.enclosingScrollView)
        }
    }

    static func dismantleNSView(_ nsView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                coordinator?.attach(to: enclosingScrollView)
            } else {
                coordinator?.detach()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var onShrink: (@MainActor (CGFloat) -> Void)?
        private weak var contentView: NSView?
        private var lastHeight: CGFloat = 0

        func attach(to scrollView: NSScrollView?) {
            let clipView = scrollView?.contentView
            guard contentView !== clipView else { return }
            detach()
            guard let clipView else { return }
            clipView.postsFrameChangedNotifications = true
            contentView = clipView
            lastHeight = clipView.bounds.height
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleFrameChange),
                name: NSView.frameDidChangeNotification,
                object: clipView
            )
        }

        func detach() {
            NotificationCenter.default.removeObserver(self)
            contentView = nil
            lastHeight = 0
        }

        @objc private func handleFrameChange(_ notification: Notification) {
            guard let clipView = contentView else { return }
            let height = clipView.bounds.height
            guard height > 0 else { return }
            let shrank = lastHeight > 0 && height < lastHeight
            lastHeight = height
            if shrank {
                onShrink?(height)
            }
        }
    }
}
#endif
