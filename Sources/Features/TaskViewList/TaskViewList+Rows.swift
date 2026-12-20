// Sources/Features/TaskViewList/TaskViewList+Rows.swift
import DesignSystem
import TodoCore

extension TaskViewList {
    /// One row of the tree as a read of the store produced it, before anything about this person's session or this
    /// window is projected onto it. It is what the store answered and nothing else, which is what lets the same read
    /// serve a highlight that moves, a field that opens and a window that narrows without being read again.
    struct ReadRow {
        let id: ViewID
        let title: String
        let kind: TaskViewKind

        /// The store's names of the list's colour and icon, kept as the store gives them: a new list made inside this
        /// one takes its colour by the store's name, and the tile reads both as the design system's when the model is
        /// computed.
        let color: TaskViewColor?
        let icon: String?

        /// The row's parent as the walk resolved it: nil for an item of the root, and for a parent the walk has not
        /// passed, the same reading the depth makes, so that a row's parent is always a row the read holds.
        let parent: ViewID?

        /// The depth the row is drawn at (`Model.Row.depth`).
        let depth: Int
        let hasChildren: Bool
    }

    /// The tree as one read produced it. `views()` answers parents before children with the effective parent
    /// already resolved, so a row's depth is its parent's plus one and the depths the walk has passed are all
    /// it carries: one pass, no stack, and a chain a thousand deep from sync reads like a flat list
    /// (`docs/style.md`, "No recursion over data-shaped depth"). A parent the walk has not passed reads as
    /// no parent, the way the core resolves a link it cannot use, rather than as a row left out of the list.
    ///
    /// The depth is the drawn one: under an area's line the lists stand at the line's own depth, since the line and
    /// not an indent says which area a list belongs to, and their lists one deeper (Lists screen spec, section 3). The
    /// store reads an area that is nested as a list, so the walk meets an area only at the root. In tree order a row's
    /// first child follows it at once, so a row has lists inside it exactly when the next row's parent is this row.
    static func rows(of store: Store) throws(StoreError) -> [ReadRow] {
        let views = try store.views()
        var passed: [ViewID: (depth: Int, isArea: Bool)] = [:]
        return views.indices.map { index in
            let view = views[index]
            let parent = view.parent.flatMap { id in passed[id].map { (id: id, row: $0) } }
            let depth = parent.map { $0.row.isArea ? $0.row.depth : $0.row.depth + 1 } ?? 0
            passed[view.id] = (depth, view.kind == .area)
            return ReadRow(
                id: view.id, title: view.title, kind: view.kind, color: view.color, icon: view.icon,
                parent: parent?.id, depth: depth,
                hasChildren: views.indices.contains(index + 1) && views[index + 1].parent == view.id
            )
        }
    }

    /// The row and every row under it, however deep, by the parents the read resolved: a list and the lists inside it,
    /// or an area and its lists with theirs. One pass in tree order, where a parent stands before its children, so a
    /// row is under the first exactly when its parent was taken before it, the way `Store.delete(viewTree:)` takes the
    /// tree it deletes.
    static func subtree(of id: ViewID, in rows: [ReadRow]) -> Set<ViewID> {
        var taken: Set<ViewID> = [id]
        for row in rows where row.parent.map({ taken.contains($0) }) == true {
            taken.insert(row.id)
        }
        return taken
    }

    /// Where a list put at the root goes (Lists screen spec, section 3): after the last list of the root that stands
    /// before the first area, so that it stands above every line and never under the last one, or at the start of the
    /// root when no list stands there. The list itself is passed over, since a placement ranks a list among its
    /// siblings without it. The rule serves the lists of a deleted first area, and nothing else: "+" puts a list into the
    /// last area, and a drop at the top of the tree puts it at the start of the root.
    private static func rootPlacement(of id: ViewID, in rows: [ReadRow]) -> Placement {
        let last = rows.prefix { $0.kind != .area }.last { $0.parent == nil && $0.id != id }
        return last.map { .after($0.id) } ?? .start
    }

    /// The rows a person sees: every read row but the lists inside a folded one, however deep (Lists screen spec,
    /// section 5). One pass in tree order, like the read, carrying the folded row whose branch is hidden, with its
    /// depth: a folded list hides the rows deeper than itself that follow it, and the first row at its depth or above
    /// ends the branch and clears it. The depth is the drawn one, so an area's line folds nothing even with its id in
    /// the set, which no chevron on the line could take out: the lists under the line stand at its own depth, and the
    /// first of them ends the branch. That is what a list folded on this device comes to when a peer's move makes it
    /// read as an area again, an area that had arrived nested (ADR-0004, amendment of 2026-10-25).
    ///
    /// It answers in the same pass the row the highlight is on: the declared view's own row when it is shown, and the
    /// folded row that hides it when it is not, as the Finder lights a folder that closes over the selection (the
    /// owner, 2026-10-29, #158). A row inside a hidden branch is skipped before it is asked whether it folds, so of two
    /// folds above the declared row the one that hides it is the outer, which is the one drawn.
    static func unfolded(
        _ rows: [ReadRow], collapsedViews: Set<ViewID>, declared: ViewID?
    ) -> (rows: [ReadRow], highlighted: ViewID?) {
        var fold: (id: ViewID, depth: Int)?
        var shown: [ReadRow] = []
        var highlighted: ViewID?
        for row in rows {
            let hiddenBy = fold.flatMap { row.depth > $0.depth ? $0.id : nil }
            if row.id == declared { highlighted = hiddenBy ?? row.id }
            guard hiddenBy == nil else { continue }
            fold = collapsedViews.contains(row.id) ? (row.id, row.depth) : nil
            shown.append(row)
        }
        return (shown, highlighted)
    }

    /// Where an area's lists go when the area is deleted, in rank order, each with its new parent and its place, so
    /// that they stand where they stood (Lists screen spec, sections 3 and 6): the line goes, so each goes to the end
    /// of the area above, or, when the area was the first, to the root above every line, the first where the root rule
    /// puts a list and each next one after the one before it, which is where the rule puts it once that one stands
    /// there. It is read from the rows once, before any of the moves is written, so that they keep their order.
    static func listMoves(
        deletingArea id: ViewID, in rows: [ReadRow]
    ) -> [(list: ViewID, parent: ViewID?, placement: Placement)] {
        let above = rows.prefix { $0.id != id }.last { $0.kind == .area }
        var moves: [(list: ViewID, parent: ViewID?, placement: Placement)] = []
        for list in rows where list.parent == id {
            let placement: Placement = if above != nil {
                .end
            } else if let previous = moves.last {
                .after(previous.list)
            } else {
                rootPlacement(of: list.id, in: rows)
            }
            moves.append((list.id, above?.id, placement))
        }
        return moves
    }

    /// Where a list let go after another row at a depth goes: its new parent and its place among that parent's lists
    /// (Lists screen spec, sections 5 and 7). The rows are the drawn ones, the folds applied, since the slot a view
    /// draws stands between drawn rows, and the answer is nil when the drop names a row they do not hold, names an
    /// area, or would put a list inside itself, `after` being the list moved or a list under it.
    ///
    /// A list's depth is clamped to what the rows allow, since a number a view sends is never trusted: no shallower
    /// than the row that follows `after` once the row moved and the rows under it are passed over, 0 when none follows,
    /// and no deeper than one past `after`. Then no `after` is the start of the root, and an area's line is the start
    /// of that area, whatever the depth; one past `after` is the start of `after`; and `after`'s depth or shallower is
    /// right after `after`'s ancestor at that depth, `after` itself at its own, in the ancestor's parent. Under an area
    /// the drawn depths start at its line's, so the ancestor at depth 0 there is a list of the area, never the line.
    ///
    /// The walk up the parents ends, since a row's parent is a row read before it (`rows(of:)`), and never recurses.
    static func dropTarget(
        of id: ViewID, after: ViewID?, depth: Int, in rows: [ReadRow]
    ) -> (parent: ViewID?, placement: Placement)? {
        guard let moved = rows.first(where: { $0.id == id }), moved.kind == .list else { return nil }
        guard let after else { return (nil, .start) }
        let inside = subtree(of: id, in: rows)
        guard let index = rows.firstIndex(where: { $0.id == after }), !inside.contains(after) else { return nil }
        let rowsByID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let above = rows[index]
        if above.kind == .area { return (above.id, .start) }
        var ancestor = above
        let below = rows[(index + 1)...].first { !inside.contains($0.id) }
        let clamped = min(max(depth, below?.depth ?? 0), above.depth + 1)
        if clamped > above.depth { return (above.id, .start) }
        while ancestor.depth > clamped, let parent = ancestor.parent.flatMap({ rowsByID[$0] }) { ancestor = parent }
        return (ancestor.parent, .after(ancestor.id))
    }

    /// The minimal ordered moves that reposition an area's divider line after `after` (or to the start when `after` is
    /// nil) while every list stays in its visual order (Lists screen spec, sections 3 and 7): the line defines the
    /// area, so top-level (`depth == 0`) lists above the first line belong to the root (`nil`) and top-level lists
    /// under each line down to the next belong to that area.
    ///
    /// `rows` are the drawn rows (folds applied): `unfolded` never hides `depth == 0` rows, and validating `after`
    /// against `rows` rejects unknown or folded rows. An `after` inside `id`'s current lists is valid (dragging the
    /// line down across its own lists); only `after == id` or an absent row returns nil. When `after` is nested
    /// (`depth >= 1`), walking up to its `depth == 0` ancestor places the line right after that parent list's whole
    /// subtree so a parent list is never split from its nested sublists. Returning `[]` means the line already stands
    /// there and nothing needs to be written.
    static func areaDropMoves(
        of id: ViewID, after: ViewID?, in rows: [ReadRow]
    ) -> [(view: ViewID, parent: ViewID?, placement: Placement)]? {
        guard let moved = rows.first(where: { $0.id == id }), moved.kind == .area else { return nil }
        let rowsByID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var targetAnchor: ViewID?
        if let after {
            guard after != id, var ancestor = rowsByID[after] else { return nil }
            while ancestor.depth > 0, let parent = ancestor.parent.flatMap({ rowsByID[$0] }) { ancestor = parent }
            targetAnchor = ancestor.id
        }

        let topLevel = rows.filter { $0.depth == 0 }
        var target = topLevel.filter { $0.id != id }
        if let targetAnchor {
            guard let anchorIndex = target.firstIndex(where: { $0.id == targetAnchor }) else { return nil }
            target.insert(moved, at: anchorIndex + 1)
        } else {
            target.insert(moved, at: 0)
        }

        var currentSiblings: [ViewID?: [ViewID]] = [:]
        for row in topLevel {
            currentSiblings[row.parent, default: []].append(row.id)
        }

        var desiredSiblings: [ViewID?: [ViewID]] = [:]
        var desiredParent: [ViewID: ViewID?] = [:]
        var parentOrder: [ViewID?] = [nil]
        var currentArea: ViewID?
        for row in target {
            if row.kind == .area {
                desiredParent[row.id] = .some(nil)
                desiredSiblings[nil, default: []].append(row.id)
                currentArea = row.id
                parentOrder.append(row.id)
            } else {
                desiredParent[row.id] = .some(currentArea)
                desiredSiblings[currentArea, default: []].append(row.id)
            }
        }

        var moves: [(view: ViewID, parent: ViewID?, placement: Placement)] = []
        for parent in parentOrder {
            guard let desired = desiredSiblings[parent], !desired.isEmpty else { continue }
            let position = Dictionary(uniqueKeysWithValues: desired.enumerated().map { ($0.element, $0.offset) })
            let staying = (currentSiblings[parent] ?? []).filter { desiredParent[$0] == .some(parent) }
            let kept = keptSiblings(staying, excluding: id, position: position)
            for index in desired.indices {
                let view = desired[index]
                guard !kept.contains(view) else { continue }
                let placement: Placement = index == 0 ? .start : .after(desired[index - 1])
                moves.append((view: view, parent: parent, placement: placement))
            }
        }
        return moves
    }

    /// The subset of `staying` siblings already in monotonically increasing `position` order that need no move.
    /// Keeps every staying sibling when all are in order; otherwise drops `movedID` first so an area dragged past
    /// another moves itself while untouched areas stay put, falling back to a monotonic prefix if external sync left
    /// earlier siblings out of order.
    private static func keptSiblings(
        _ staying: [ViewID], excluding movedID: ViewID, position: [ViewID: Int]
    ) -> Set<ViewID> {
        func isIncreasing(_ ids: [ViewID]) -> Bool {
            var last = -1
            for id in ids {
                guard let pos = position[id], pos > last else { return false }
                last = pos
            }
            return true
        }
        if isIncreasing(staying) { return Set(staying) }
        let withoutMoved = staying.filter { $0 != movedID }
        if isIncreasing(withoutMoved) { return Set(withoutMoved) }
        var kept: Set<ViewID> = []
        var last = -1
        for id in withoutMoved {
            if let pos = position[id], pos > last {
                kept.insert(id)
                last = pos
            }
        }
        return kept
    }
}

extension TaskViewList.ReadRow {
    /// The tile's colour, the store's name read as the design system's by its raw value, and stone for a list with
    /// none or with one the design system does not know, so that a platform draws every value it is given and picks no
    /// default of its own (ADR-0007, amendment of 2026-10-26). The tile's sizes and the title's font are the width's,
    /// which the components' builders give it whenever the model is computed, so that a window that narrows or widens
    /// moves them with no read of the store.
    var tileColor: DesignSystem.Color.Components.Tile {
        color.flatMap { DesignSystem.Color.Components.Tile(rawValue: $0.rawValue) } ?? .stone
    }

    /// The tile's glyph, the store's name of the icon read as the design system's, and the default glyph, bullets, for
    /// a list with none or with a name this app does not know, for the same reason.
    var tileIcon: DesignSystem.Icon {
        icon.flatMap(DesignSystem.Icon.init(rawValue:)) ?? .bullets
    }
}
