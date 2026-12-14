// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingDragTests.swift
import CoreGraphics
import FeatureModule
import TaskViewListFeature
import Testing
import TodoCore
import WestronUI
@testable import TodoAppleUI

// The edit mode's drag of the Lists screen built from `WestronUI` (#270), on the host: the rows' frames given as a
// layout would report them, 44 pt apart, and the press driven through each stage (`ListsBrowsingDrag`).

private let rowHeight: CGFloat = 44
private let indentStep: CGFloat = 24

private func entry(_ id: ViewID, _ depth: Int, area: Bool = false, hasDisclosure: Bool = false) -> ListsBrowsingDrag.Entry {
    ListsBrowsingDrag.Entry(id: id, depth: depth, isArea: area, hasDisclosure: hasDisclosure)
}

/// One row per entry, top to bottom, 44 pt high, as wide as a phone.
private func frames(_ entries: [ListsBrowsingDrag.Entry]) -> [ViewID: CGRect] {
    var frames: [ViewID: CGRect] = [:]
    for (index, entry) in entries.enumerated() {
        frames[entry.id] = CGRect(x: 0, y: CGFloat(index) * rowHeight, width: 392, height: rowHeight)
    }
    return frames
}

/// The middle of a row's upper or lower half.
private func y(_ index: Int, lower: Bool) -> CGFloat {
    CGFloat(index) * rowHeight + (lower ? rowHeight * 0.75 : rowHeight * 0.25)
}

/// The tree: Inbox, Today, Work (area), Projects, Design system (in Projects), Tokens (in Design system), Mobile app
/// (in Projects), Home (area), Reading.
private struct Tree {
    let inbox = ViewID("inbox")
    let today = ViewID("today")
    let work = ViewID("work")
    let projects = ViewID("projects")
    let design = ViewID("design")
    let tokens = ViewID("tokens")
    let mobile = ViewID("mobile")
    let home = ViewID("home")
    let reading = ViewID("reading")

    var entries: [ListsBrowsingDrag.Entry] {
        [
            entry(inbox, 0), entry(today, 0), entry(work, 0, area: true), entry(projects, 0), entry(design, 1),
            entry(tokens, 2), entry(mobile, 1), entry(home, 0, area: true), entry(reading, 0),
        ]
    }

    func drag(
        _ phases: [ListsDrag.Phase]
    ) -> (drag: ListsBrowsingDrag?, drops: [TaskViewList.UserAction]) {
        var drag: ListsBrowsingDrag?
        var drops: [TaskViewList.UserAction] = []
        for phase in phases {
            let next = ListsBrowsingDrag.after(
                phase, from: drag, among: entries, frames: frames(entries), indent: indentStep
            )
            drag = next.drag
            if let drop = next.drop { drops.append(drop) }
        }
        return (drag, drops)
    }
}

/// A long press over a list lifts its block, the list and every row deeper than it after it, which stays where it
/// stood and is dimmed; the place starts as its own, marked under the row before it, and a press over no row lifts
/// nothing.
@Test func aPressLiftsTheListsBlockWhereItStands() throws {
    let tree = Tree()
    let lifted = try #require(tree.drag([.began(CGPoint(x: 100, y: y(4, lower: false)))]).drag)
    #expect(lifted.id == tree.design)
    #expect(lifted.lifted(among: tree.entries) == [tree.design, tree.tokens])
    #expect(lifted.grabOffset == rowHeight * 0.25)
    #expect(lifted.depth == 1)
    let mark = try #require(lifted.insertion(among: tree.entries))
    #expect(mark.id == tree.projects && mark.edge == .bottom)

    #expect(tree.drag([.began(CGPoint(x: 100, y: 20 * rowHeight))]).drag == nil)
}

/// A list moved down over a row's lower half lands after that row at its depth, marked over that row's bottom edge,
/// and its release reports `rowDropped` once; a cancel reports nothing.
@Test func aListMovedDownLandsAfterTheRowAndIsReportedOnce() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(1, lower: false))
    let moved = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true)))])
    let drag = try #require(moved.drag)
    #expect(drag.depth == 0)
    let mark = try #require(drag.insertion(among: tree.entries))
    #expect(mark.id == tree.reading && mark.edge == .bottom)
    #expect(moved.drops.isEmpty, "nothing is sent before the release")

    let released = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))), .ended])
    #expect(released.drag == nil)
    #expect(released.drops == [.rowDropped(tree.today, after: tree.reading, depth: 0)])

    let cancelled = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))), .cancelled, .ended])
    #expect(cancelled.drops.isEmpty)
}

/// A list moved to the top of the tree lands there, marked over the first row's top edge, after nothing.
@Test func aListMovedAboveTheFirstRowLandsAtTheTop() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(1, lower: false))
    let moved = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(0, lower: false)))])
    let mark = try #require(moved.drag?.insertion(among: tree.entries))
    #expect(mark.id == tree.inbox && mark.edge == .top)
    let released = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(0, lower: false))), .ended])
    #expect(released.drops == [.rowDropped(tree.today, after: nil, depth: 0)])
}

/// The finger's sideways travel picks the depth, a level per indent, no deeper than one past the row before the place
/// and no shallower than the row after it: Tokens held below Mobile app a step to the left lands inside Projects at 1,
/// as the prototype's frame shows; two steps to the right reach only 2, under Mobile app.
@Test func theSidewaysTravelPicksTheDepthWithinTheRowsAroundThePlace() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(5, lower: false))
    let left = tree.drag([.began(start), .changed(CGPoint(x: 100 - indentStep, y: y(6, lower: true))), .ended])
    #expect(left.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 1)])

    let right = tree.drag([.began(start), .changed(CGPoint(x: 100 + 3 * indentStep, y: y(6, lower: true)))])
    let drag = try #require(right.drag)
    #expect(drag.depth == 2)
    let mark = try #require(drag.insertion(among: tree.entries))
    #expect(mark.id == tree.mobile && mark.edge == .bottom)

    // Before Home's area, a list can go no deeper than one past Mobile app, and no shallower than 0.
    let farLeft = tree.drag([.began(start), .changed(CGPoint(x: 100 - 9 * indentStep, y: y(6, lower: true))), .ended])
    #expect(farLeft.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 0)])
}

/// Over the lifted block, which stays where it stood, the place is the block's own.
@Test func overTheLiftedBlockThePlaceIsItsOwn() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(4, lower: false))
    let moved = tree.drag([
        .began(start), .changed(CGPoint(x: 100, y: y(0, lower: false))), .changed(CGPoint(x: 100, y: y(5, lower: true))),
    ])
    let mark = try #require(moved.drag?.insertion(among: tree.entries))
    #expect(mark.id == tree.projects && mark.edge == .bottom)
    let released = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(5, lower: true))), .ended])
    #expect(released.drops == [.rowDropped(tree.design, after: tree.projects, depth: 1)])
}

/// An area lifts with every row up to the next area, lands only before another area or at the end, at depth 0, and
/// stays where it was over the lists of another area or the root's.
@Test func anAreaMovesItsBlockOnlyBeforeAnAreaOrToTheEnd() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(2, lower: false))
    let lifted = try #require(tree.drag([.began(start)]).drag)
    #expect(lifted.lifted(among: tree.entries) == [tree.work, tree.projects, tree.design, tree.tokens, tree.mobile])

    let toEnd = tree.drag([.began(start), .changed(CGPoint(x: 100 + indentStep, y: y(8, lower: true))), .ended])
    #expect(toEnd.drops == [.rowDropped(tree.work, after: tree.reading, depth: 0)])

    let amongLists = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(0, lower: true)))])
    let mark = try #require(amongLists.drag?.insertion(among: tree.entries))
    #expect(mark.id == tree.today && mark.edge == .bottom, "over the root's lists the area stays where it was")
    #expect(amongLists.drag?.depth == 0)

    let beforeHome = tree.drag([
        .began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))),
        .changed(CGPoint(x: 100, y: y(7, lower: false))), .ended,
    ])
    #expect(beforeHome.drops == [.rowDropped(tree.work, after: tree.today, depth: 0)])
}

/// What the drag reads of the model's rows: in edit mode a list's row at its level and an area's row at 0.
@Test func theDragReadsTheModelsRowsInEditMode() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow,
        day: DeviceDay(day: try Day("2026-12-12"), began: 0),
        capabilities: WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)
    )
    _ = module.send(.action(.editMenuItemChosen))
    let entries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    #expect(entries.suffix(3) == [entry(work, 0, area: true), entry(projects, 0, hasDisclosure: true), entry(design, 1)])
}

/// Immediate grip drag hit-testing matches a minimum 44 pt wide target at a row's visible trailing grip column (clear
/// of a branch's disclosure chevron, pinned to the viewport when scrolled sideways) and rejects touches on the row body
/// or gaps (#275).
@Test func gripHitTargetCoversMinimumTargetAroundTrailingGripAndRejectsRowBody() {
    let tree = Tree()
    var entries = tree.entries
    // Mark Projects as a branch with a disclosure chevron beside its grip.
    entries[3] = ListsBrowsingDrag.Entry(id: tree.projects, depth: 0, isArea: false, hasDisclosure: true)
    let rowFrames = frames(entries)
    let todayFrame = rowFrames[tree.today]!
    let projectsFrame = rowFrames[tree.projects]!
    let workFrame = rowFrames[tree.work]!
    // Viewport 402 pt wide, tree padding 8 pt -> visibleTrailing 394; rowPadding 12, target 44, gap 8 -> gripTrailing 330.
    func inGrip(_ point: CGPoint, sidewaysOffset: CGFloat = 0) -> Bool {
        ListsBrowsingDrag.isInGripTarget(
            point, among: entries, frames: rowFrames, viewportWidth: 402, sidewaysOffset: sidewaysOffset,
            treeHorizontalPadding: 8, rowTrailingPadding: 12, trailingGap: 8, minimumTarget: 44
        )
    }

    // Leaf row grip target spans [286, 394]: center of grip (316) and edges match.
    #expect(inGrip(CGPoint(x: 316, y: todayFrame.midY)))
    #expect(inGrip(CGPoint(x: 288, y: todayFrame.minY + 1)))
    #expect(inGrip(CGPoint(x: 370, y: todayFrame.maxY - 1)))

    // Row body / leading tile does not trigger immediate grip drag (so normal vertical scrolling works).
    #expect(!inGrip(CGPoint(x: 100, y: todayFrame.midY)))
    #expect(!inGrip(CGPoint(x: 250, y: todayFrame.midY)))

    // Branch row grip target stops before the disclosure chevron cell (338...382).
    #expect(inGrip(CGPoint(x: 316, y: projectsFrame.midY)))
    #expect(!inGrip(CGPoint(x: 360, y: projectsFrame.midY)))

    // Area row's grip also supports immediate drag.
    #expect(inGrip(CGPoint(x: 316, y: workFrame.midY)))

    // Gap outside any row frame does not match.
    #expect(!inGrip(CGPoint(x: 316, y: -10)))
}
