// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsDragGesture.swift
import DesignSystemComponents
import SwiftUI
import TaskViewListFeature
import TodoCore
#if os(iOS)
// The drag's recognizer, below, is UIKit's, and iOS's alone.
import UIKit
#endif

/// A row the drag has lifted, in edit mode on iOS and at any time on the Mac, from the lift to the release (Lists
/// screen spec, sections 7 and 8), the way spike #145 answered it: which row and how deep it stood, where the finger or
/// the pointer lifted it and where it is now, and where the slot stands among the rows left in place, at which depth.
/// It is the view's own state, which nothing else can know, and it sends nothing until the release, which reports
/// `rowDropped` once; what the drop means is the module's to read. Each stage of the press moves it through one step,
/// `after(_:from:among:frames:indent:)`, which knows no platform, so that the drag is tested on the host
/// (`ListsDragTests`).
///
/// The lifted block is a list with the rows after it that are deeper than it, or an area's line alone (leaving all
/// lists stationary where they stand), so that the slot is offered among the rows the drop would land among. A list's
/// slot goes where the finger is and its depth follows the finger's sideways travel, a level per step of the tree's
/// indent, which the model's look of the drag gives (`DragStyle`), bounded as the spike bounded it: no shallower than
/// the row after the slot, or 0 at the end, and no deeper than one past the row before it, or 0 when there is none or
/// it is an area's line, where a list goes into that area. An area's slot stands at any top-level (`depth == 0`)
/// boundary — the start, the end, or between any top-level blocks — always at depth 0, treating each top-level row
/// together with its nested (`depth > 0`) descendants as one vertical block so the indicator never lands inside nested
/// sublists (Lists screen spec, section 7).
///
/// It is the tree's, which the phone's screen and the wide window's sidebar both draw (`ListsTree`): the iPad's sidebar
/// drags with the phone's long press, and the Mac's with the pointer (Lists screen spec, section 8). The drag is the
/// platform's, since only the platform has the finger and the pointer, and its look is the model's (the owner,
/// 2026-10-30).
struct ListsDrag {
    /// A stage of the press that drives the drag, the long press's or the pointer's, with the finger's or the pointer's
    /// location in the tree's own coordinates where it has one: the press begins, moves, ends once, or is cancelled
    /// once.
    enum Phase {
        case began(CGPoint)
        case changed(CGPoint)
        case ended
        case cancelled
    }

    /// The lifted row, and whether it is an area's line.
    private let id: ViewID
    private let isAreaLine: Bool

    /// The depth the row stood at when it was lifted, which the finger's sideways travel adds levels to.
    private let liftedDepth: Int

    /// Where the finger lifted the row, in the tree's own coordinates.
    private let start: CGPoint

    /// How far below the lifted row's top the finger holds it, which the card keeps under the finger.
    let grabOffset: CGFloat

    /// Where the finger is now, in the tree's own coordinates.
    private(set) var location: CGPoint

    /// Where the slot stands, before the row at this index among the rows left in place, and the depth it offers.
    private(set) var slot: Int
    private(set) var depth: Int

    /// The drag after a stage of the press, among the items the tree draws with no row lifted and the frames their last
    /// layout reported, by the tree's indent, and the drop that stage reports: the press lifts the row under the
    /// finger, or nothing where no row is; a move moves the slot; the release reports the drop once and puts the row
    /// down; and a cancel puts it down and reports nothing. A stage with no row lifted, after a press that began over
    /// no row, moves nothing.
    static func after(
        _ phase: Phase, from drag: ListsDrag?, among items: [ListsTreeItem], frames: [ListsTreeItem.ID: CGRect],
        indent: IndentStyle
    ) -> (drag: ListsDrag?, drop: TaskViewList.UserAction?) {
        switch phase {
        case .began(let point):
            (ListsDrag(liftingAt: point, among: items, frames: frames), nil)
        case .changed(let point):
            (drag?.moved(to: point, among: items, frames: frames, indent: indent), nil)
        case .ended:
            (nil, drag?.drop(among: items))
        case .cancelled:
            (nil, nil)
        }
    }

    /// What the tree draws while the row is lifted: every item but the lifted block, and the slot where the row would
    /// land, under the list's row before it, whose guides it stands under as far as its depth, and under none after an
    /// area's line or at the top.
    func drawn(_ items: [ListsTreeItem]) -> [ListsTreeItem] {
        var rest = Self.rest(of: items, without: id)
        let slot = min(self.slot, rest.count)
        rest.insert(.slot(depth: depth, under: slot > 0 ? rest[slot - 1].listRow : nil), at: slot)
        return rest
    }

    /// The lifted row's item, which the card draws.
    func lifted(among items: [ListsTreeItem]) -> ListsTreeItem? {
        items.first { $0.rowID == id }
    }

    /// Lifts the row under the point, by the frames the last layout reported; nothing when no row is under the finger.
    /// A row lifts where it stands, so its slot is its own place and its depth its own.
    private init?(liftingAt point: CGPoint, among items: [ListsTreeItem], frames: [ListsTreeItem.ID: CGRect]) {
        guard let index = items.firstIndex(where: { frames[$0.id]?.contains(point) == true }),
              let id = items[index].rowID, let frame = frames[items[index].id]
        else { return nil }
        self.id = id
        isAreaLine = items[index].isAreaLine
        liftedDepth = items[index].depth
        start = point
        grabOffset = point.y - frame.minY
        location = point
        slot = index
        depth = liftedDepth
    }

    /// One contiguous top-level (`depth == 0`) block among stationary rows: the `depth == 0` row and every visible
    /// `depth > 0` descendant under it, with the vertical union of their reported frames.
    struct TopLevelBlock {
        let range: Range<Int>
        let minY: CGFloat
        let maxY: CGFloat

        var height: CGFloat { maxY - minY }
        var midY: CGFloat { (minY + maxY) / 2 }
    }

    /// Partitions stationary rows into contiguous `depth == 0` blocks whose frames were reported, in visual order.
    static func topLevelBlocks<Row>(
        in rows: [Row], depth: (Row) -> Int, frame: (Row) -> CGRect?
    ) -> [TopLevelBlock] {
        var blocks: [TopLevelBlock] = []
        var start = 0
        while start < rows.count {
            var end = start + 1
            while end < rows.count, depth(rows[end]) > 0 {
                end += 1
            }
            var minY: CGFloat?
            var maxY: CGFloat?
            for index in start..<end {
                if let rect = frame(rows[index]) {
                    minY = minY.map { min($0, rect.minY) } ?? rect.minY
                    maxY = maxY.map { max($0, rect.maxY) } ?? rect.maxY
                }
            }
            if let minY, let maxY {
                blocks.append(TopLevelBlock(range: start..<end, minY: minY, maxY: maxY))
            }
            start = end
        }
        return blocks
    }

    /// The drag once the finger is at the point. Over the slot the slot stays, so that it does not flicker under the
    /// finger, the slot being taller than a row; over a row it goes before that row in the row's upper half and after
    /// it in the lower (for an area line, treating each `depth == 0` row together with its nested `depth > 0`
    /// descendants as one vertical block so the slot never lands inside nested sublists); above the first row it goes
    /// to the top, and below the last to the end. The rule reads the frames the rows reported and counts no rows, so it
    /// holds in a lazy stack too (spike #145).
    private func moved(
        to point: CGPoint, among items: [ListsTreeItem], frames: [ListsTreeItem.ID: CGRect], indent: IndentStyle
    ) -> ListsDrag {
        let rest = Self.rest(of: items, without: id)
        var previous = min(slot, rest.count)
        if isAreaLine, rest.indices.contains(previous), rest[previous].depth > 0 {
            previous = rest[..<previous].lastIndex(where: { $0.depth == 0 }) ?? 0
        }
        var slot = previous
        if let frame = frames[.slot], frame.minY <= point.y, point.y < frame.maxY {
            // Over the slot, it stays.
        } else if isAreaLine {
            let blocks = Self.topLevelBlocks(in: rest, depth: \.depth, frame: { frames[$0.id] })
            if let block = blocks.first(where: { $0.minY <= point.y && point.y < $0.maxY }) {
                slot = point.y < block.midY ? block.range.lowerBound : block.range.upperBound
            } else if let first = blocks.first, first.range.lowerBound == 0, point.y < first.minY {
                slot = 0
            } else if let last = blocks.last, last.range.upperBound == rest.count, point.y >= last.maxY {
                slot = rest.count
            }
        } else if let index = rest.firstIndex(where: { item in
            frames[item.id].map { $0.minY <= point.y && point.y < $0.maxY } ?? false
        }), let frame = frames[rest[index].id] {
            slot = point.y < frame.midY ? index : index + 1
        } else if let first = rest.first, let frame = frames[first.id], point.y < frame.minY {
            slot = 0
        } else if let last = rest.last, let frame = frames[last.id], point.y >= frame.maxY {
            slot = rest.count
        }
        var moved = self
        moved.location = point
        moved.slot = slot
        if isAreaLine {
            moved.depth = 0
        } else {
            let depths = Self.depths(
                after: slot > 0 ? rest[slot - 1] : nil, next: rest.indices.contains(slot) ? rest[slot] : nil
            )
            let levels = Int(((point.x - start.x) / indent.step).rounded())
            moved.depth = min(max(liftedDepth + levels, depths.lowerBound), depths.upperBound)
        }
        return moved
    }

    /// The drag's one report, on release: the row let go after the row before the slot, nil at the top of the tree, at
    /// the slot's depth.
    private func drop(among items: [ListsTreeItem]) -> TaskViewList.UserAction {
        let rest = Self.rest(of: items, without: id)
        let slot = min(self.slot, rest.count)
        return .rowDropped(id, after: slot > 0 ? rest[slot - 1].rowID : nil, depth: depth)
    }

    /// The items left in place while the row's block is lifted: a list lifts with every row after it deeper than it,
    /// while an area line lifts alone so every list stays stationary where it stood. A row no longer there, gone by a
    /// peer's change in the middle of the drag, lifts nothing, and its drop names a row the module does not draw, which
    /// moves nothing.
    private static func rest(of items: [ListsTreeItem], without id: ViewID) -> [ListsTreeItem] {
        guard let start = items.firstIndex(where: { $0.rowID == id }) else { return items }
        let lifted = items[start]
        if lifted.isAreaLine {
            return Array(items[..<start] + items[(start + 1)...])
        }
        let end = items[(start + 1)...].firstIndex { item in
            item.isAreaLine || item.depth <= lifted.depth
        } ?? items.endIndex
        return Array(items[..<start] + items[end...])
    }

    /// The depths a list can be let go at between two rows (spike #145).
    private static func depths(after: ListsTreeItem?, next: ListsTreeItem?) -> ClosedRange<Int> {
        let lowest = next?.depth ?? 0
        let deepest = after.map { $0.isAreaLine ? 0 : $0.depth + 1 } ?? 0
        return lowest...max(lowest, deepest)
    }
}

extension ListsDrag {
    /// The frames of the tree's items as their last layout reported them, in the tree's own coordinates, which the drag
    /// finds rows by. Kept in a class that nothing observes and held in the tree's state, so that a layout pass that
    /// reports them does not draw the tree again (spike #145).
    @MainActor
    final class ItemFrames {
        var byID: [ListsTreeItem.ID: CGRect] = [:]
    }

    /// How each item of the tree reports its frame: every item laid out puts its own into the preference, and the
    /// tree keeps the whole of what the last layout reported.
    struct ItemFramesKey: PreferenceKey {
        static let defaultValue: [ListsTreeItem.ID: CGRect] = [:]

        static func reduce(value: inout [ListsTreeItem.ID: CGRect], nextValue: () -> [ListsTreeItem.ID: CGRect]) {
            value.merge(nextValue()) { $1 }
        }
    }

    /// The mark of the place where the lifted row would land, as the drag's look describes it (`DragStyle.Look`), drawn
    /// through the one switch over the look, both cases drawn and none by `default` (`docs/style.md`, "Views"), with
    /// the guides of the levels the row would stand under behind it, the list's row before it's own, as many as its
    /// depth, so that a branch's lines run on through it. It is the view's own feedback and sends nothing.
    ///
    /// The phone's slot (`DragStyle.Slot`; `Phone.dc.html`, the slot's row) is taller than a row, so that it is steady
    /// under the finger, its frame drawn within it from its inset before the tile of its depth to its gap short of the
    /// right edge of the screen, filled and edged as the style says. The sidebar's indicator (`DropIndicatorStyle`;
    /// `Mac.dc.html`, the drag's slot row) is a gap between the rows with the line and the circle centred in it, placed
    /// from the leading edge of the tile of its depth, and the lifted row's card at it (`IndicatorCard`).
    struct Slot: View {
        private let style: DragStyle
        private let depth: Int
        private let under: ListRowModel<TaskViewList.UserAction>?
        private let lifted: ListsTreeItem?
        private let visibleRight: CGFloat

        /// The mark at the depth, after the list's row it stands under, and nil after an area's line or at the top, for
        /// the lifted item, which the indicator's card draws.
        init(
            _ style: DragStyle, depth: Int, under: ListRowModel<TaskViewList.UserAction>?, lifted: ListsTreeItem?,
            visibleRight: CGFloat
        ) {
            self.style = style
            self.depth = depth
            self.under = under
            self.lifted = lifted
            self.visibleRight = visibleRight
        }

        var body: some View {
            mark
                .background {
                    if let under {
                        ListsTreeItem.Guides(under.style.childGuides.prefix(depth), in: under.style.guide)
                    }
                }
                .accessibilityHidden(true)
        }

        @ViewBuilder private var mark: some View {
            switch style.look {
            case .slot(let slot, _):
                slotMark(slot)
            case .indicator(let indicator, let card):
                indicatorMark(indicator, card)
            }
        }

        private func slotMark(_ slot: DragStyle.Slot) -> some View {
            let leading = style.indent.leading(atDepth: depth) - slot.inset
            let shape = RoundedRectangle(cornerRadius: slot.cornerRadius)
            return shape
                .fill(Color(slot.fill))
                .overlay { shape.stroke(slot.stroke) }
                .frame(
                    width: max(0, visibleRight - slot.trailingGap - leading),
                    height: slot.height - 2 * slot.verticalInset
                )
                .padding(.leading, leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .frame(height: slot.height)
        }

        /// The mark from the tile's leading edge at the mark's depth, and the card at it, centred on the line.
        private func indicatorMark(_ indicator: DropIndicatorStyle, _ card: DragStyle.IndicatorCard) -> some View {
            let tile = style.indent.leading(atDepth: depth)
            return DropIndicator(indicator, from: tile, visibleRight: visibleRight)
                .overlay(alignment: .leading) {
                    if let lifted {
                        IndicatorCard(lifted, card)
                            .padding(.leading, tile + card.offset)
                    }
                }
        }
    }

    /// The lifted row on the sidebar's card, as the indicator's card describes it (`DragStyle.IndicatorCard`;
    /// `Mac.dc.html`, `.drag-ghost`): its size, on its background with its corners, casting its shadow, turned by its
    /// rotation and at its opacity, grown by nothing. A list's card holds the lifted row's tile, in its own colour and
    /// with its own icon at the card's sizes, and its title in the card's font, its padding in, its gap apart. A line's
    /// card holds the lifted line as the line draws itself, at its own leading and its own end inside the card, since
    /// the canvas draws no line's card and the card's style carries no numbers of its own for one: its label, or the
    /// line alone, across the card. It takes no touch.
    fileprivate struct IndicatorCard: View {
        private let item: ListsTreeItem
        private let card: DragStyle.IndicatorCard

        init(_ item: ListsTreeItem, _ card: DragStyle.IndicatorCard) {
            self.item = item
            self.card = card
        }

        var body: some View {
            content
                .frame(width: card.width, height: card.height)
                // Circular corners, as the canvas's `border-radius` draws them (`ListTile`).
                .background(Color(card.background), in: .rect(cornerRadius: card.cornerRadius, style: .circular))
                .shadow(card.shadow)
                .rotationEffect(.degrees(card.rotation))
                .opacity(card.opacity)
                .allowsHitTesting(false)
        }

        /// The card's content of the lifted row's kind. The slot is never lifted, so its case draws nothing.
        @ViewBuilder private var content: some View {
            switch item {
            case .list(_, let list):
                HStack(spacing: card.tileToTitle) {
                    ListTile(
                        TileModel(
                            icon: list.tile.icon,
                            style: TileStyle(
                                color: list.tile.style.color, side: card.tileSide, cornerRadius: card.tileCornerRadius,
                                glyphSize: card.glyphSize, glyphWeight: list.tile.style.glyphWeight
                            )
                        )
                    )
                    Text(TextModel(
                        text: list.title.text,
                        style: TextStyle(font: card.titleFont, color: list.title.style.color)
                    ))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, card.padding)
            case .area(_, let line):
                AreaLine(lifted: line)
            case .slot:
                EmptyView()
            }
        }
    }

    /// The lifted row, carried under the finger, as the phone's card describes it (`DragStyle.Card`; `Phone.dc.html`,
    /// the drag's card): on its background with its shadow, grown to its scale on the drag's motion once it appears and
    /// turned by its rotation. A list's card stands at the tile of the slot's depth, the lifted row's tile and title on
    /// it with the grip at its end, out to its gap short of the right edge of the screen; an area's is the lifted line
    /// across the screen. The canvas's overshoot and bob have no motion of the look and are left out; with Reduce
    /// Motion the card is at its scale at once.
    struct Card: View {
        private let item: ListsTreeItem
        private let card: DragStyle.Card
        private let style: DragStyle
        private let depth: Int
        private let visibleRight: CGFloat

        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        /// Whether the card has grown to its lifted scale, which it does once it appears.
        @State private var isLifted = false

        /// The card of the drag's look for the lifted item, placed by the drag's indent and grown on its motion.
        init(_ item: ListsTreeItem, _ card: DragStyle.Card, of style: DragStyle, depth: Int, visibleRight: CGFloat) {
            self.item = item
            self.card = card
            self.style = style
            self.depth = depth
            self.visibleRight = visibleRight
        }

        var body: some View {
            content
                .scaleEffect(isLifted ? card.scale : 1)
                .rotationEffect(.degrees(card.rotation))
                .shadow(card.shadow)
                .onAppear {
                    withAnimation(reduceMotion ? nil : Animation(style.animation)) { isLifted = true }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }

        /// The card of the lifted row's kind. The slot is never lifted, so its case draws nothing.
        @ViewBuilder private var content: some View {
            switch item {
            case .list(_, let list):
                let leading = style.indent.leading(atDepth: depth) - card.listInset
                HStack(spacing: list.style.tileToTitle) {
                    ListTile(list.tile)
                    Text(list.title)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Icon(card.grip)
                        .frame(width: card.gripCellWidth, height: card.listHeight)
                }
                .padding(.leading, card.listPadding)
                .frame(
                    width: max(card.minimumWidth, visibleRight - card.listTrailingGap - leading),
                    height: card.listHeight
                )
                .background(Color(card.background), in: .rect(cornerRadius: card.listCornerRadius))
                .offset(x: leading)
            case .area(_, let line):
                AreaLine(lifted: line)
                    .frame(
                        width: max(card.minimumWidth, visibleRight - card.lineInset - card.lineTrailingGap),
                        height: card.lineHeight
                    )
                    .background(Color(card.background), in: .rect(cornerRadius: card.lineCornerRadius))
                    .offset(x: card.lineInset)
            case .slot:
                EmptyView()
            }
        }
    }
}

#if os(iOS)
/// The drag's long press, which only UIKit can give the tree (spike #145, approach B2): one
/// `UILongPressGestureRecognizer` of 0.4 s on the `UIScrollView` behind the tree's `ScrollView`, found from a plain
/// view placed as the tree's background by walking up its superviews. SwiftUI's own long press sequenced before a drag
/// took the touch from the scroll view, and the tree scrolled on neither axis; this recognizer and the scroll view's
/// pan share the touch through UIKit's defaults alone: a finger that moves 10 pt before 0.4 s fails the press and
/// scrolls, and once the press has begun the pan cannot, so the tree does not slide under a drag. A location in the
/// background view is a location in the tree's own coordinates, the space the rows report their frames in.
///
/// It is enabled in edit mode only, where the rows' context menus are off, so that outside it the long press is the
/// menu's (the controller's ruling on #148). The touch it is handed is its own unless it lands in a text field, whose
/// long press is the caret's loupe. While a row is lifted and the finger is within 60 pt of the top or the bottom of
/// the scroll view, the tree scrolls toward it, up to 12 pt a frame, as the spike's tried and the bottom edge checked.
/// It is iOS's alone: UIKit's recognizers are unavailable on macOS, where the pointer drags at any time
/// (`ListsTree`), and on watchOS, where the tree has no drag.
struct ListsDragGesture: UIViewRepresentable {
    private let isEnabled: Bool
    private let isRowLifted: Bool
    private let canStartImmediateDrag: ((CGPoint) -> Bool)?
    private let onPhase: (ListsDrag.Phase) -> Void

    /// A recognizer enabled or not, scrolling near the edges while the tree says a row is lifted, which hands each
    /// stage of the press to the tree. When `canStartImmediateDrag` is provided, a pan starting where it returns true
    /// (such as a row's grip target) lifts the row immediately without waiting for the 0.4 s long press.
    init(
        isEnabled: Bool,
        isRowLifted: Bool,
        canStartImmediateDrag: ((CGPoint) -> Bool)? = nil,
        onPhase: @escaping (ListsDrag.Phase) -> Void
    ) {
        self.isEnabled = isEnabled
        self.isRowLifted = isRowLifted
        self.canStartImmediateDrag = canStartImmediateDrag
        self.onPhase = onPhase
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ScrollViewFinder {
        let finder = ScrollViewFinder()
        // The view only places the recognizer and measures the finger; the rows under it take the touches.
        finder.isUserInteractionEnabled = false
        finder.coordinator = context.coordinator
        context.coordinator.finder = finder
        return finder
    }

    func updateUIView(_ finder: ScrollViewFinder, context: Context) {
        context.coordinator.onPhase = onPhase
        context.coordinator.canStartImmediateDrag = canStartImmediateDrag
        context.coordinator.recognizer.isEnabled = isEnabled
        context.coordinator.gripPan.isEnabled = isEnabled && canStartImmediateDrag != nil
        context.coordinator.scrollsNearTheEdges(isRowLifted)
        finder.attachIfNeeded()
    }

    static func dismantleUIView(_ finder: ScrollViewFinder, coordinator: Coordinator) {
        coordinator.scrollsNearTheEdges(false)
        coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
        coordinator.gripPan.view?.removeGestureRecognizer(coordinator.gripPan)
    }

    /// The recognizers' target and delegate, which hands each stage of the long press or immediate grip pan to the
    /// tree, cancels competing button-press recognizers once a row lifts so release never fires tap-to-rename, and
    /// scrolls near the edges while a row is lifted.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private struct WeakRecognizer {
            weak var value: UIGestureRecognizer?
        }

        var onPhase: (ListsDrag.Phase) -> Void = { _ in }
        var canStartImmediateDrag: ((CGPoint) -> Bool)?
        weak var finder: UIView?
        private var autoScroll: CADisplayLink?
        private var gripStartPoint: CGPoint?
        private weak var activeRecognizer: UIGestureRecognizer?
        private var simultaneousRecognizers: [WeakRecognizer] = []

        private(set) lazy var recognizer: UILongPressGestureRecognizer = {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(recognizerChanged(_:)))
            recognizer.minimumPressDuration = 0.4
            recognizer.cancelsTouchesInView = true
            recognizer.delegate = self
            return recognizer
        }()

        private(set) lazy var gripPan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(gripPanChanged(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            pan.delegate = self
            return pan
        }()

        @objc private func recognizerChanged(_ recognizer: UILongPressGestureRecognizer) {
            guard let finder else { return }
            switch recognizer.state {
            case .began:
                cancelSimultaneousRecognizers()
                activeRecognizer = recognizer
                gripStartPoint = nil
                onPhase(.began(recognizer.location(in: finder)))
            case .changed:
                guard activeRecognizer === recognizer else { return }
                onPhase(.changed(recognizer.location(in: finder)))
            case .ended:
                guard activeRecognizer === recognizer else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.ended)
            case .cancelled, .failed:
                guard activeRecognizer === recognizer else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.cancelled)
            case .possible:
                break
            @unknown default:
                break
            }
        }

        @objc private func gripPanChanged(_ pan: UIPanGestureRecognizer) {
            guard let finder else { return }
            let current = pan.location(in: finder)
            switch pan.state {
            case .began:
                cancelSimultaneousRecognizers()
                activeRecognizer = pan
                let translation = pan.translation(in: finder)
                let start = gripStartPoint ?? CGPoint(x: current.x - translation.x, y: current.y - translation.y)
                gripStartPoint = nil
                onPhase(.began(start))
                onPhase(.changed(current))
            case .changed:
                guard activeRecognizer === pan else { return }
                onPhase(.changed(current))
            case .ended:
                guard activeRecognizer === pan else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.ended)
            case .cancelled, .failed:
                gripStartPoint = nil
                guard activeRecognizer === pan else { return }
                activeRecognizer = nil
                simultaneousRecognizers.removeAll()
                onPhase(.cancelled)
            case .possible:
                break
            @unknown default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is UITextInput { return false }
                view = current.superview
            }
            if gestureRecognizer === gripPan {
                guard let finder, let canStartImmediateDrag else { return false }
                let point = touch.location(in: finder)
                guard canStartImmediateDrag(point) else { return false }
                gripStartPoint = point
                return true
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === gripPan,
               !(otherGestureRecognizer is UIScreenEdgePanGestureRecognizer),
               let scrollView = gripPan.view as? UIScrollView,
               otherGestureRecognizer === scrollView.panGestureRecognizer || otherGestureRecognizer is UIPanGestureRecognizer
            {
                return true
            }
            return false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Keep our own long press and immediate grip pan mutually exclusive.
            if (gestureRecognizer === recognizer && otherGestureRecognizer === gripPan)
                || (gestureRecognizer === gripPan && otherGestureRecognizer === recognizer)
            {
                return false
            }
            // Never run simultaneously with scroll-view or edge-pan recognizers so scrolling and dragging stay distinct.
            if let scrollView = gestureRecognizer.view as? UIScrollView,
               otherGestureRecognizer === scrollView.panGestureRecognizer
            {
                return false
            }
            if otherGestureRecognizer is UIPanGestureRecognizer
                || otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
            {
                return false
            }
            // Allow simultaneous tracking with SwiftUI's Button/ListRow press recognizer so our drag can recognize,
            // then cancel it the moment a row lifts so releasing never fires tap-to-rename.
            recordSimultaneous(otherGestureRecognizer)
            return true
        }

        private func recordSimultaneous(_ other: UIGestureRecognizer) {
            simultaneousRecognizers.removeAll { $0.value == nil }
            if !simultaneousRecognizers.contains(where: { $0.value === other }) {
                simultaneousRecognizers.append(WeakRecognizer(value: other))
            }
        }

        private func cancelSimultaneousRecognizers() {
            for box in simultaneousRecognizers {
                guard let other = box.value, other.isEnabled else { continue }
                other.isEnabled = false
                other.isEnabled = true
            }
            simultaneousRecognizers.removeAll()
        }

        /// Starts the scroll near the edges when a row is lifted, and stops it when none is, from the tree's drag and
        /// not the press, so that a press over no row scrolls nothing.
        func scrollsNearTheEdges(_ isRowLifted: Bool) {
            if isRowLifted, autoScroll == nil {
                let link = CADisplayLink(target: self, selector: #selector(autoScrollTick))
                link.add(to: .main, forMode: .common)
                autoScroll = link
            } else if !isRowLifted {
                autoScroll?.invalidate()
                autoScroll = nil
            }
        }

        /// One frame of the scroll toward the edge the finger is near, faster the nearer it is, and a `changed` after
        /// it, so that the slot follows the rows moving under a finger that stands still.
        @objc private func autoScrollTick() {
            guard let active = activeRecognizer,
                  let scrollView = active.view as? UIScrollView, let finder,
                  active.state == .began || active.state == .changed
            else { return }
            let finger = active.location(in: scrollView.superview)
            let top = scrollView.frame.minY + scrollView.adjustedContentInset.top
            let bottom = scrollView.frame.maxY - scrollView.adjustedContentInset.bottom
            let zone: CGFloat = 60
            let nearness = if finger.y < top + zone {
                -(top + zone - finger.y) / zone
            } else if finger.y > bottom - zone {
                (finger.y - (bottom - zone)) / zone
            } else {
                CGFloat(0)
            }
            guard nearness != 0 else { return }
            let highest = -scrollView.adjustedContentInset.top
            let lowest = max(
                highest,
                scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
            )
            let offset = min(max(scrollView.contentOffset.y + min(max(nearness, -1), 1) * 12, highest), lowest)
            guard offset != scrollView.contentOffset.y else { return }
            scrollView.contentOffset.y = offset
            onPhase(.changed(active.location(in: finder)))
        }
    }

    /// The plain view placed as the tree's background, which finds the scroll view above it once it is in a window and
    /// puts the recognizers on it. It depends on SwiftUI building a `ScrollView` as a `UIScrollView` above its content,
    /// which iOS 26.3 does as `HostingScrollView` (spike #145); iOS 18's `UIGestureRecognizerRepresentable` is the
    /// official route, and iOS 17 needs this one.
    final class ScrollViewFinder: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachIfNeeded()
        }

        func attachIfNeeded() {
            guard window != nil, let coordinator, let scrollView = enclosingScrollView else { return }
            if coordinator.recognizer.view !== scrollView {
                coordinator.recognizer.view?.removeGestureRecognizer(coordinator.recognizer)
                scrollView.addGestureRecognizer(coordinator.recognizer)
            }
            if coordinator.gripPan.view !== scrollView {
                coordinator.gripPan.view?.removeGestureRecognizer(coordinator.gripPan)
                scrollView.addGestureRecognizer(coordinator.gripPan)
            }
        }
    }
}
#endif
