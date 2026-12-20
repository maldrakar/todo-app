// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingDrag.swift
import Observation
import SwiftUI
import TaskViewListFeature
import TodoCore
import WestronUI

/// A row the edit mode's drag has lifted on the Lists screen built from `WestronUI` (#270, #277), from the lift to the
/// release: which row and how deep it stood, where the finger lifted it and where it is now, and where the live open
/// slot stands among the rows left in place, at which depth. It is the view's own state and sends nothing until the
/// release, which reports `rowDropped` once; what the drop means is the module's to read. Each stage of the press moves
/// it through one step, `after(_:from:among:frames:slotFrame:indent:)`, which knows no platform, so that the drag is
/// tested on the host (`ListsBrowsingDragTests`).
///
/// The lifted block is removed from the stationary drawn rows (`drawn(_:among:)`) and replaced by one live open slot
/// whose height matches the lifted row's rendered height (`liftedHeight`). The block is a list with the rows after it
/// that are deeper than it, or an area's row alone (leaving all lists stationary where they stand). Vertical
/// hit-testing probes by the lifted card's visual center (`point.y - grabOffset + liftedHeight / 2`) so swaps happen at
/// the same visual overlap regardless of where in the row the finger grabbed: while the card's center stays inside the
/// open slot's reported `slotFrame`, the slot stays put so neighboring rows never oscillate; over a stationary row (or,
/// for an area, over a top-level `depth == 0` block spanning the parent row and its visible `depth > 0` descendants) it
/// swaps once the card's center penetrates `travel = max(height / 4, height / 2 - liftedHeight / 4)` from the entry
/// edge (a quarter of the neighbor's height for equal or shorter rows, widening toward midpoint on tall multi-line rows
/// and expanded folder blocks so a `liftedHeight / 2` hysteresis deadband always prevents oscillation). A list's depth
/// follows the finger's sideways travel, a level per step of the tree's indent, clamped between the row after the slot
/// (or 0 at the end) and one past the row before it (or 0 when there is none or it is an area), while
/// `horizontalOffset` tracks the finger 1:1 without clamping. An area's slot stands at any top-level (`depth == 0`)
/// boundary — the top, between top-level blocks, before another area, or at the end — always at depth 0.
struct ListsBrowsingDrag: Equatable {
    /// A stage of the press that drives the drag, iOS's long press or grip pan or macOS's pointer drag, with the
    /// location in the tree's own coordinates where it has one: the press begins, moves, ends once, or is cancelled
    /// once.
    enum Phase {
        case began(CGPoint)
        case changed(CGPoint)
        case ended
        case cancelled
    }

    /// One contiguous top-level (`depth == 0`) block among stationary rows: the `depth == 0` row and every visible
    /// `depth > 0` descendant under it, with the vertical union of their reported frames.
    struct TopLevelBlock {
        let range: Range<Int>
        let minY: CGFloat
        let maxY: CGFloat

        var height: CGFloat { maxY - minY }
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

    /// What the drag reads of a visible row: its id, its depth, whether it is an area, and whether it has a disclosure
    /// chevron beside its grip.
    struct Entry: Identifiable, Equatable {
        let id: ViewID
        let depth: Int
        let isArea: Bool
        let hasDisclosure: Bool

        init(id: ViewID, depth: Int, isArea: Bool, hasDisclosure: Bool = false) {
            self.id = id
            self.depth = depth
            self.isArea = isArea
            self.hasDisclosure = hasDisclosure
        }
    }

    /// The identity of one item drawn in the browsing tree: a stationary row, the drag's live open slot, or a branch's
    /// disclosure curtain.
    enum DrawnID: Hashable {
        case row(ViewID)
        case slot
        case curtain(ViewID)
    }

    /// One element in the browsing tree's vertical stack: a stationary row, the drag's live open slot, or a branch's
    /// disclosure curtain.
    enum Drawn<Row: Identifiable>: Identifiable where Row.ID == ViewID {
        case row(Row)
        case slot
        case curtain(parentID: ViewID, items: [Row], isExpanding: Bool)

        var id: DrawnID {
            switch self {
            case .row(let row): .row(row.id)
            case .slot: .slot
            case .curtain(let parentID, _, _): .curtain(parentID)
            }
        }
    }

    /// The lifted row and whether it is an area row.
    let id: ViewID
    let isArea: Bool

    /// The depth the row stood at when it was lifted, which the finger's sideways travel adds levels to.
    let liftedDepth: Int

    /// The lifted row's rendered height and resting top Y in the tree's coordinates, captured on lift.
    let liftedHeight: CGFloat
    let liftedOriginY: CGFloat

    /// Where the finger lifted the row, in the tree's own coordinates.
    private let start: CGPoint

    /// How far below the lifted row's top the finger holds it, which the card keeps under the finger.
    let grabOffset: CGFloat

    /// Where the finger is now, in the tree's own coordinates.
    private(set) var location: CGPoint

    /// Where the open slot stands among the rows left in place, and the target depth it offers.
    private(set) var slot: Int
    private(set) var depth: Int

    /// The finger's unclamped 1:1 horizontal travel from lift in physical tree coordinates.
    var horizontalOffset: CGFloat {
        location.x - start.x
    }

    /// What the drag reads of the tree's visible rows, through one switch over their kinds: a list's row or field at its
    /// level, an area's rule, row or field at 0.
    static func entries(of items: [TaskViewList.Model.Browsing.Item]) -> [Entry] {
        items.map { item in
            switch item.kind {
            case .list(let list):
                Entry(id: item.id, depth: list.level, isArea: false, hasDisclosure: list.toggleAction != nil)
            case .listField(let list):
                Entry(id: item.id, depth: list.level, isArea: false)
            case .area, .areaRow, .areaField:
                Entry(id: item.id, depth: 0, isArea: true)
            }
        }
    }

    /// Whether any visible list field currently displays an inline refusal sentence.
    static func hasFieldError(in items: [TaskViewList.Model.Browsing.Item]) -> Bool {
        items.contains { item in
            if case .listField(let list) = item.kind { return list.error != nil }
            return false
        }
    }

    /// Whether `point` (in the tree's coordinates) falls within a draggable row's grip target: the grip as `ListRow` drew
    /// it and its row reported it, at the row's end or pinned in sight, mirrored right to left, or under the title at the
    /// accessibility text sizes, widened about its middle to at least `minimumTarget` each way inside its row. On a
    /// branch the target stops at the grip's edge toward the disclosure chevron, which follows the grip in the layout
    /// direction, and widens away from it instead.
    static func isInGripTarget(
        _ point: CGPoint, among entries: [Entry], frames: [ViewID: CGRect], gripFrames: [ViewID: CGRect],
        layoutDirection: LayoutDirection, minimumTarget: CGFloat
    ) -> Bool {
        entries.contains { entry in
            guard let row = frames[entry.id], let grip = gripFrames[entry.id] else { return false }
            let width = max(grip.width, minimumTarget)
            let height = max(grip.height, minimumTarget)
            let minX = if entry.hasDisclosure {
                layoutDirection == .rightToLeft ? grip.minX : grip.maxX - width
            } else {
                grip.midX - width / 2
            }
            let target = CGRect(x: minX, y: grip.midY - height / 2, width: width, height: height).intersection(row)
            return target.contains(point)
        }
    }

    /// The drag after a stage of the press, among the rows the tree draws and the frames their last layout reported,
    /// with the live open slot's reported `slotFrame` and the tree's `indent`, and the drop that stage reports: the press
    /// lifts the row under the finger, or nothing where no row is; a move moves the slot; the release reports the drop
    /// once and puts the row down; and a cancel puts it down and reports nothing. A stage with no row lifted moves
    /// nothing.
    static func after(
        _ phase: Phase, from drag: ListsBrowsingDrag?, among entries: [Entry], frames: [ViewID: CGRect],
        slotFrame: CGRect? = nil, indent: CGFloat, layoutDirection: LayoutDirection = .leftToRight
    ) -> (drag: ListsBrowsingDrag?, drop: TaskViewList.UserAction?) {
        switch phase {
        case .began(let point):
            (ListsBrowsingDrag(liftingAt: point, among: entries, frames: frames), nil)
        case .changed(let point):
            (
                drag?.moved(
                    to: point, among: entries, frames: frames, slotFrame: slotFrame, indent: indent,
                    layoutDirection: layoutDirection
                ),
                nil
            )
        case .ended:
            (nil, drag?.drop(among: entries))
        case .cancelled:
            (nil, nil)
        }
    }

    /// The rows left in place while the lifted block is out of the tree, with one live open slot inserted at `slot`.
    func drawn<Row: Identifiable>(_ rows: [Row], among entries: [Entry]) -> [Drawn<Row>] where Row.ID == ViewID {
        guard let block = Self.block(of: id, in: entries) else {
            return rows.map { .row($0) }
        }
        let liftedIDs = Set(entries[block].map(\.id))
        var result = rows.compactMap { row in
            liftedIDs.contains(row.id) ? nil : Drawn.row(row)
        }
        result.insert(.slot, at: min(slot, result.count))
        return result
    }

    /// Lifts the row under the point, by the frames the last layout reported; nothing when no row is under the finger.
    /// A row lifts where it stands, so its slot is its own place and its depth its own.
    private init?(liftingAt point: CGPoint, among entries: [Entry], frames: [ViewID: CGRect]) {
        guard let index = entries.firstIndex(where: { frames[$0.id]?.contains(point) == true }),
              let frame = frames[entries[index].id]
        else { return nil }
        let entry = entries[index]
        id = entry.id
        isArea = entry.isArea
        liftedDepth = entry.depth
        liftedHeight = frame.height
        liftedOriginY = frame.minY
        start = point
        grabOffset = point.y - frame.minY
        location = point
        slot = index
        depth = entry.depth
    }

    /// The drag once the finger is at the point. Probing uses the lifted card's visual center (`cardMidY`): over the
    /// open slot (`slotFrame`) the slot stays put so neighboring rows never oscillate; over a stationary row with
    /// penetration depth `travel = max(frame.height / 4, frame.height / 2 - liftedHeight / 4)`, a row above the slot
    /// swaps before it once `cardMidY < frame.maxY - travel` and a row below swaps after it once
    /// `cardMidY >= frame.minY + travel` (preserving at least a `liftedHeight / 2` deadband even across tall wrapped
    /// rows); above the first row it goes to the top, and below the last to the end.
    private func moved(
        to point: CGPoint, among entries: [Entry], frames: [ViewID: CGRect], slotFrame: CGRect?, indent: CGFloat,
        layoutDirection: LayoutDirection
    ) -> ListsBrowsingDrag {
        guard let block = Self.block(of: id, in: entries) else { return self }
        let rest = Array(entries[..<block.lowerBound] + entries[block.upperBound...])
        var previous = min(slot, rest.count)
        if isArea, rest.indices.contains(previous), rest[previous].depth > 0 {
            previous = rest[..<previous].lastIndex(where: { $0.depth == 0 }) ?? 0
        }
        let cardMidY = point.y - grabOffset + liftedHeight / 2
        let spans: (CGRect) -> Bool = { $0.minY <= cardMidY && cardMidY < $0.maxY }
        var slot = previous
        if let slotFrame, spans(slotFrame) {
            // Over the open slot, it stays put so neighbors never oscillate.
        } else if isArea {
            let blocks = Self.topLevelBlocks(in: rest, depth: \.depth, frame: { frames[$0.id] })
            if let hit = blocks.first(where: { $0.minY <= cardMidY && cardMidY < $0.maxY }) {
                let travel = max(hit.height / 4, hit.height / 2 - liftedHeight / 4)
                if hit.range.lowerBound < previous {
                    slot = cardMidY < hit.maxY - travel ? hit.range.lowerBound : hit.range.upperBound
                } else {
                    slot = cardMidY >= hit.minY + travel ? hit.range.upperBound : hit.range.lowerBound
                }
            } else if let first = blocks.first, first.range.lowerBound == 0, cardMidY < first.minY {
                slot = 0
            } else if let last = blocks.last, last.range.upperBound == rest.count, cardMidY >= last.maxY {
                slot = rest.count
            }
        } else if let index = rest.firstIndex(where: { frames[$0.id].map(spans) ?? false }),
                  let frame = frames[rest[index].id] {
            let travel = max(frame.height / 4, frame.height / 2 - liftedHeight / 4)
            if index < previous {
                slot = cardMidY < frame.maxY - travel ? index : index + 1
            } else {
                slot = cardMidY >= frame.minY + travel ? index + 1 : index
            }
        } else if let first = rest.first, let frame = frames[first.id], cardMidY < frame.minY {
            slot = 0
        } else if let last = rest.last, let frame = frames[last.id], cardMidY >= frame.maxY {
            slot = rest.count
        }
        var moved = self
        moved.location = point
        moved.slot = slot
        if isArea {
            moved.depth = 0
        } else {
            let depths = Self.depths(
                after: slot > 0 ? rest[slot - 1] : nil, next: rest.indices.contains(slot) ? rest[slot] : nil
            )
            let inlineTravel = layoutDirection == .rightToLeft ? start.x - point.x : point.x - start.x
            let levels = indent > 0 ? Int((inlineTravel / indent).rounded()) : 0
            moved.depth = min(max(liftedDepth + levels, depths.lowerBound), depths.upperBound)
        }
        return moved
    }

    /// The drag's one report, on release: the row let go after the row before its place, nil at the top of the tree, at
    /// its depth.
    private func drop(among entries: [Entry]) -> TaskViewList.UserAction {
        let rest = Self.rest(of: entries, without: id)
        let slot = min(slot, rest.count)
        return .rowDropped(id, after: slot > 0 ? rest[slot - 1].id : nil, depth: depth)
    }

    /// Where the lifted row's block stands among the rows, and nil when the row is no longer there, gone by a peer's
    /// change in the middle of the drag: a list with every row after it deeper than it, or an area row alone (leaving
    /// all lists stationary where they stand).
    private static func block(of id: ViewID, in entries: [Entry]) -> Range<Int>? {
        guard let start = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let lifted = entries[start]
        if lifted.isArea { return start..<(start + 1) }
        let end = entries[(start + 1)...].firstIndex { entry in
            entry.isArea || entry.depth <= lifted.depth
        } ?? entries.endIndex
        return start..<end
    }

    /// The rows left in place while the row's block is lifted. A row no longer there lifts nothing, and its drop names
    /// a row the module does not draw, which moves nothing.
    private static func rest(of entries: [Entry], without id: ViewID) -> [Entry] {
        guard let block = block(of: id, in: entries) else { return entries }
        return Array(entries[..<block.lowerBound] + entries[block.upperBound...])
    }

    /// The depths a list can be let go at between two rows (spike #145).
    private static func depths(after: Entry?, next: Entry?) -> ClosedRange<Int> {
        let lowest = next?.depth ?? 0
        let deepest = after.map { $0.isArea ? 0 : $0.depth + 1 } ?? 0
        return lowest...max(lowest, deepest)
    }
}

extension ListsBrowsingDrag {
    /// What the tree's rows last reported of their geometry, which the drag and the scroll to an opening field read:
    /// each stationary row's frame and the live open slot's frame in the tree's own coordinates, how far the tree stood
    /// scrolled sideways, where its top stands in the scroll view, and the tree's width and floating card frame. Kept
    /// in a class that nothing observes and held in the view's state, so that a layout pass or a scroll that reports
    /// them does not draw the tree again (spike #145).
    @MainActor
    final class Geometry {
        /// One view instance's latest reported frame, keeping its first-seen monotonic order so a newer live copy
        /// always wins over an outgoing copy still finishing its removal transition.
        private struct CopyFrame {
            let order: UInt64
            let rect: CGRect
        }

        /// Active view-instance copies of one reported frame, resolving deterministically to the newest live copy and
        /// removing only the disappearing copy's `UUID` on `.onDisappear`. Clearing advances a watermark while keeping
        /// mounted copies' birth orders until `.onDisappear`, so a dying pre-clear copy can neither resurrect a cleared
        /// frame nor mint a higher order than a subsequent drag's live copy.
        private struct CopySet {
            private var birthOrder: [UUID: UInt64] = [:]
            private var active: [UUID: CGRect] = [:]
            private var minimumActiveOrder: UInt64 = 0
            private(set) var latest: CGRect?

            var isEmpty: Bool { active.isEmpty && birthOrder.isEmpty }

            mutating func report(_ rect: CGRect, for copy: UUID, nextOrder: () -> UInt64) {
                let order = birthOrder[copy] ?? {
                    let minted = nextOrder()
                    birthOrder[copy] = minted
                    return minted
                }()
                guard order > minimumActiveOrder else { return }
                active[copy] = rect
                recomputeLatest()
            }

            mutating func remove(_ copy: UUID) {
                birthOrder.removeValue(forKey: copy)
                guard active.removeValue(forKey: copy) != nil else { return }
                recomputeLatest()
            }

            mutating func clear(through watermark: UInt64) {
                minimumActiveOrder = max(minimumActiveOrder, watermark)
                active.removeAll()
                latest = nil
            }

            private mutating func recomputeLatest() {
                latest = active.max { (birthOrder[$0.key] ?? 0) < (birthOrder[$1.key] ?? 0) }?.value
            }
        }

        /// Layout metadata for one row whose trailing grip is pinned analytically below accessibility sizes: its
        /// nesting level and whether it has a leading slot (`IconTile` on list rows, none on area rows).
        struct PinnedGrip: Equatable {
            let level: Int
            let hasLeading: Bool
        }

        private var nextOrder: UInt64 = 0
        private var rowCopies: [ViewID: CopySet] = [:]
        private var slotCopies = CopySet()
        private var cardCopies = CopySet()
        /// Unpinned grips reported directly by view copies (accessibility-size stacked rows and unit tests): `ListRow`
        /// lays its trailing slot out twice, in the drawn row and in its accessibility representation, and each copy
        /// reports and forgets its own frame. Pinned list and area rows below accessibility sizes are instead resolved
        /// analytically from `frames`, `visibleBounds`, and one shared `pinnedGrip*` measurement so horizontal
        /// scrolling triggers zero per-row grip writes.
        private var gripCopies: [ViewID: [UUID: CopyFrame]] = [:]
        private var pinnedGrips: [ViewID: PinnedGrip] = [:]
        private var pinnedGripSpacing: ListsRowSpacing?

        private(set) var frames: [ViewID: CGRect] = [:]
        var slotFrame: CGRect? { slotCopies.latest }
        var cardFrame: CGRect? { cardCopies.latest }
        var contentWidth: CGFloat = 0
        var sidewaysOffset: CGFloat = 0
        var contentTop: CGFloat = 0
        var visibleBounds: CGRect?
        var pinnedGripLeadingWidth: CGFloat = 0
        var pinnedGripSize: CGSize = .zero
        weak var scrollProbe: ListsScrollProbe?

        private func mintOrder() -> UInt64 {
            nextOrder += 1
            return nextOrder
        }

        func reportFrame(_ rect: CGRect, of id: ViewID, copy: UUID) {
            var set = rowCopies[id] ?? CopySet()
            set.report(rect, for: copy, nextOrder: mintOrder)
            rowCopies[id] = set
            frames[id] = set.latest
        }

        func removeFrame(of id: ViewID, copy: UUID) {
            guard var set = rowCopies[id] else { return }
            set.remove(copy)
            if set.isEmpty {
                rowCopies[id] = nil
                frames[id] = nil
            } else {
                rowCopies[id] = set
                frames[id] = set.latest
            }
        }

        func reportSlotFrame(_ rect: CGRect, copy: UUID) {
            slotCopies.report(rect, for: copy, nextOrder: mintOrder)
        }

        func removeSlotFrame(copy: UUID) {
            slotCopies.remove(copy)
        }

        func clearSlotFrame() {
            slotCopies.clear(through: nextOrder)
        }

        func reportCardFrame(_ rect: CGRect, copy: UUID) {
            cardCopies.report(rect, for: copy, nextOrder: mintOrder)
        }

        func removeCardFrame(copy: UUID) {
            cardCopies.remove(copy)
        }

        func clearCardFrame() {
            cardCopies.clear(through: nextOrder)
        }

        func reportGripFrame(_ rect: CGRect, of id: ViewID, copy: UUID) {
            let order = gripCopies[id]?[copy]?.order ?? mintOrder()
            gripCopies[id, default: [:]][copy] = CopyFrame(order: order, rect: rect)
            scrollProbe?.gripFrameWrites += 1
        }

        func removeGripFrame(of id: ViewID, copy: UUID) {
            gripCopies[id]?[copy] = nil
            if gripCopies[id]?.isEmpty == true {
                gripCopies[id] = nil
            }
        }

        /// Whether a frame of the tree stands wholly in a viewport of the height, with its leading edge in sight.
        func shows(_ frame: CGRect, in height: CGFloat, layoutDirection: LayoutDirection) -> Bool {
            let leadingInSight = layoutDirection == .rightToLeft
                ? frame.maxX <= contentWidth - sidewaysOffset
                : frame.minX >= sidewaysOffset
            return frame.minY + contentTop >= 0 && frame.maxY + contentTop <= height && leadingInSight
        }

        func setPinnedGrips(_ grips: [ViewID: PinnedGrip], spacing: ListsRowSpacing?) {
            pinnedGrips = grips
            pinnedGripSpacing = spacing
        }

        /// Each row's drawn grip: for unpinned rows (accessibility-size stacked rows and unit tests), the reported copy
        /// furthest toward the row's end in the layout direction (ties broken by newest active copy); for pinned list
        /// and area rows below accessibility sizes, computed directly from the row's stationary frame, `visibleBounds`,
        /// `pinnedGripSpacing`, and the shared tile/grip metrics using the exact `WestronUI.ListRow` pinning rule so
        /// horizontal scrolling causes zero per-row grip frame writes (#290).
        func gripFrames(in layoutDirection: LayoutDirection) -> [ViewID: CGRect] {
            var resolved = gripCopies.compactMapValues { copies in
                copies.values.max { first, second in
                    if first.rect.midX != second.rect.midX {
                        return layoutDirection == .rightToLeft
                            ? first.rect.midX > second.rect.midX
                            : first.rect.midX < second.rect.midX
                    }
                    return first.order < second.order
                }?.rect
            }
            guard let spacing = pinnedGripSpacing,
                  pinnedGripSize.width > 0,
                  pinnedGripSize.height > 0,
                  !pinnedGrips.isEmpty
            else {
                return resolved
            }
            let hasCell = spacing.disclosureCellWidth > 0
            let cellSection = hasCell ? spacing.trailingGap + spacing.disclosureCellWidth : 0
            let trailingClusterWidth = spacing.trailingGap + pinnedGripSize.width + cellSection + spacing.padding
            let gripTrailingInset = spacing.padding + cellSection
            for (id, grip) in pinnedGrips where resolved[id] == nil {
                guard let row = frames[id], row.width > 0 else { continue }
                let visibleInlineEnd: CGFloat? = visibleBounds.map { visible in
                    layoutDirection == .rightToLeft ? row.maxX - visible.minX : visible.maxX - row.minX
                }
                let slotStart = spacing.padding + CGFloat(max(0, grip.level)) * spacing.indent
                let leadingEnd = slotStart + (grip.hasLeading ? pinnedGripLeadingWidth + spacing.gap : 0)
                let minEnd = min(row.width, leadingEnd + trailingClusterWidth)
                let pinnedEnd = visibleInlineEnd.map { min(row.width, max(minEnd, $0)) } ?? row.width
                let gripMinX = layoutDirection == .rightToLeft
                    ? row.maxX - pinnedEnd + gripTrailingInset
                    : row.minX + pinnedEnd - gripTrailingInset - pinnedGripSize.width
                resolved[id] = CGRect(
                    x: gripMinX,
                    y: row.midY - pinnedGripSize.height / 2,
                    width: pinnedGripSize.width,
                    height: pinnedGripSize.height
                )
            }
            return resolved
        }
    }

    /// Drives drag phases into `ListsBrowsingView` on macOS host tests where UIKit's gesture recognizer is absent.
    @MainActor @Observable
    final class PhaseDriver {
        private(set) var sequence: Int = 0
        @ObservationIgnored private var pending: [ListsBrowsingDrag.Phase] = []

        func send(_ phase: ListsBrowsingDrag.Phase) {
            pending.append(phase)
            sequence += 1
        }

        func drain() -> [ListsBrowsingDrag.Phase] {
            let phases = pending
            pending.removeAll()
            return phases
        }
    }
}
