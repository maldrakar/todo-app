// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsBrowsingDrag.swift
import SwiftUI
import TaskViewListFeature
import TodoCore
import WestronUI

/// A row the edit mode's drag has lifted on the Lists screen built from `WestronUI` (#270), from the lift to the
/// release (`iphone-browsing.brief.md`, "Lists — Reorder & Nest Drag"): which row and how deep it stood, where the
/// finger lifted it and where it is now, and where it would land among the rows left in place, at which depth. It is the
/// view's own state and sends nothing until the release, which reports `rowDropped` once; what the drop means is the
/// module's to read. Each stage of the press moves it through one step, `after(_:from:among:frames:indent:)`, which
/// knows no platform, so that the drag is tested on the host (`ListsBrowsingDragTests`).
///
/// Its rule is the one `ListsDrag` follows for the sidebar, without the slot: the lifted block stays where it stood,
/// dimmed, and no gap opens, so the place is marked by `ListRow`'s insertion mark on the row beside it
/// (`insertion(among:)`). The block is a list with the rows after it that are deeper than it, or an area's row with every
/// row up to the next area. A list's place goes where the finger is and its depth follows the finger's sideways travel, a
/// level per step of the tree's indent, no shallower than the row after the place, or 0 at the end, and no deeper than
/// one past the row before it, or 0 when there is none or it is an area. An area's place stands only right before
/// another area or at the end of the tree, always at depth 0; elsewhere it stays where it was.
struct ListsBrowsingDrag: Equatable {
    /// What the drag reads of a visible row: its id, its depth, whether it is an area, and whether it has a disclosure
    /// chevron beside its grip.
    struct Entry: Equatable {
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

    /// The lifted row.
    let id: ViewID
    private let isArea: Bool

    /// The depth the row stood at when it was lifted, which the finger's sideways travel adds levels to.
    private let liftedDepth: Int

    /// Where the finger lifted the row, in the tree's own coordinates.
    private let start: CGPoint

    /// How far below the lifted row's top the finger holds it, which the card keeps under the finger.
    let grabOffset: CGFloat

    /// Where the finger is now, in the tree's own coordinates.
    private(set) var location: CGPoint

    /// Where the row would land, before the row at this index among the rows left in place, and the depth it takes.
    private var slot: Int
    private(set) var depth: Int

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
    /// by the tree's indent, and the drop that stage reports: the press lifts the row under the finger, or nothing where
    /// no row is; a move moves the place; the release reports the drop once and puts the row down; and a cancel puts it
    /// down and reports nothing. A stage with no row lifted moves nothing.
    static func after(
        _ phase: ListsDrag.Phase, from drag: ListsBrowsingDrag?, among entries: [Entry], frames: [ViewID: CGRect],
        indent: CGFloat
    ) -> (drag: ListsBrowsingDrag?, drop: TaskViewList.UserAction?) {
        switch phase {
        case .began(let point):
            (ListsBrowsingDrag(liftingAt: point, among: entries, frames: frames), nil)
        case .changed(let point):
            (drag?.moved(to: point, among: entries, frames: frames, indent: indent), nil)
        case .ended:
            (nil, drag?.drop(among: entries))
        case .cancelled:
            (nil, nil)
        }
    }

    /// The ids of the lifted block, which the tree dims where they stand.
    func lifted(among entries: [Entry]) -> Set<ViewID> {
        guard let block = Self.block(of: id, in: entries) else { return [] }
        return Set(entries[block].map(\.id))
    }

    /// The row that carries the insertion mark and the edge it is drawn over: the top of the first row left in place
    /// for the top of the tree, and otherwise the bottom of the row the lifted one would follow. Its level is `depth`.
    func insertion(among entries: [Entry]) -> (id: ViewID, edge: ListRowInsertionEdge)? {
        let rest = Self.rest(of: entries, without: id)
        let slot = min(slot, rest.count)
        if slot == 0 {
            return rest.first.map { ($0.id, .top) }
        }
        return (rest[slot - 1].id, .bottom)
    }

    /// Lifts the row under the point, by the frames the last layout reported; nothing when no row is under the finger.
    /// A row lifts where it stands, so its place is its own and its depth its own.
    private init?(liftingAt point: CGPoint, among entries: [Entry], frames: [ViewID: CGRect]) {
        guard let index = entries.firstIndex(where: { frames[$0.id]?.contains(point) == true }),
              let frame = frames[entries[index].id]
        else { return nil }
        let entry = entries[index]
        id = entry.id
        isArea = entry.isArea
        liftedDepth = entry.depth
        start = point
        grabOffset = point.y - frame.minY
        location = point
        slot = index
        depth = entry.depth
    }

    /// The drag once the finger is at the point. Over the lifted block, which stays where it stood, the place is the
    /// block's own; over a row left in place it goes before that row in the row's upper half and after it in the lower;
    /// above the first row it goes to the top, and below the last to the end. The rule reads the frames the rows
    /// reported and counts no rows.
    private func moved(
        to point: CGPoint, among entries: [Entry], frames: [ViewID: CGRect], indent: CGFloat
    ) -> ListsBrowsingDrag {
        guard let block = Self.block(of: id, in: entries) else { return self }
        let rest = Array(entries[..<block.lowerBound] + entries[block.upperBound...])
        let previous = min(slot, rest.count)
        let spans: (CGRect) -> Bool = { $0.minY <= point.y && point.y < $0.maxY }
        var slot = previous
        if entries[block].contains(where: { frames[$0.id].map(spans) ?? false }) {
            slot = block.lowerBound
        } else if let index = rest.firstIndex(where: { frames[$0.id].map(spans) ?? false }),
                  let frame = frames[rest[index].id] {
            slot = point.y < frame.midY ? index : index + 1
        } else if let first = rest.first, let frame = frames[first.id], point.y < frame.minY {
            slot = 0
        } else if let last = rest.last, let frame = frames[last.id], point.y >= frame.maxY {
            slot = rest.count
        }
        if isArea, rest.indices.contains(slot), !rest[slot].isArea { slot = previous }
        var moved = self
        moved.location = point
        moved.slot = slot
        if isArea {
            moved.depth = 0
        } else {
            let depths = Self.depths(
                after: slot > 0 ? rest[slot - 1] : nil, next: rest.indices.contains(slot) ? rest[slot] : nil
            )
            let levels = indent > 0 ? Int(((point.x - start.x) / indent).rounded()) : 0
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
    /// change in the middle of the drag: a list with every row after it deeper than it, or an area with every row up to
    /// the next area.
    private static func block(of id: ViewID, in entries: [Entry]) -> Range<Int>? {
        guard let start = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let lifted = entries[start]
        let end = entries[(start + 1)...].firstIndex { entry in
            entry.isArea || (!lifted.isArea && entry.depth <= lifted.depth)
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
    /// each row's frame in the tree's own coordinates, how far the tree stood scrolled sideways, where the card is
    /// placed as a row lifts, and where its top stands in the scroll view, which says what is on screen. Kept in a class
    /// that nothing observes and held in the view's state, so that a layout pass or a scroll that reports them does not
    /// draw the tree again (spike #145).
    @MainActor
    final class Geometry {
        var frames: [ViewID: CGRect] = [:]
        /// Each drawn grip's frames in the tree's own coordinates, where `ListRow` placed it, by the copy of the row
        /// that reported it: `ListRow` lays its trailing slot out twice, in the drawn row and in its accessibility
        /// representation, which assistive technology and UI tests build and tear down, and each copy reports and
        /// forgets its own frame.
        var gripCopies: [ViewID: [UUID: CGRect]] = [:]
        var sidewaysOffset: CGFloat = 0
        var contentTop: CGFloat = 0

        /// Whether a frame of the tree stands wholly in a viewport of the height, with its leading edge in sight.
        func shows(_ frame: CGRect, in height: CGFloat) -> Bool {
            frame.minY + contentTop >= 0 && frame.maxY + contentTop <= height && frame.minX >= sidewaysOffset
        }

        /// Each row's drawn grip: of the copies that reported it, the one furthest toward the row's end in the layout
        /// direction, where the drawn row pins its trailing slot; the representation's copy stands in its words, at
        /// or before it, and in the same place where the row stacks or pins nothing.
        func gripFrames(in layoutDirection: LayoutDirection) -> [ViewID: CGRect] {
            gripCopies.compactMapValues { copies in
                copies.values.max { first, second in
                    layoutDirection == .rightToLeft ? first.midX > second.midX : first.midX < second.midX
                }
            }
        }
    }
}
