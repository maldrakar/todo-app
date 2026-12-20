// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingDragTests.swift
import CoreGraphics
import FeatureModule
import Foundation
import SwiftUI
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
        _ phases: [ListsBrowsingDrag.Phase],
        slotFrame: CGRect? = nil
    ) -> (drag: ListsBrowsingDrag?, drops: [TaskViewList.UserAction]) {
        var drag: ListsBrowsingDrag?
        var drops: [TaskViewList.UserAction] = []
        for phase in phases {
            let next = ListsBrowsingDrag.after(
                phase, from: drag, among: entries, frames: frames(entries), slotFrame: slotFrame, indent: indentStep
            )
            drag = next.drag
            if let drop = next.drop { drops.append(drop) }
        }
        return (drag, drops)
    }
}

/// A long press over a list lifts its block, the list and every row deeper than it after it, out of the drawn rows and
/// opens one live slot in its place; a press over no row lifts nothing.
@Test func aPressLiftsTheListsBlockWhereItStands() throws {
    let tree = Tree()
    let lifted = try #require(tree.drag([.began(CGPoint(x: 100, y: y(4, lower: false)))]).drag)
    #expect(lifted.id == tree.design)
    #expect(!lifted.isArea)
    #expect(lifted.liftedDepth == 1)
    #expect(lifted.liftedHeight == rowHeight)
    #expect(lifted.liftedOriginY == 4 * rowHeight)
    #expect(lifted.grabOffset == rowHeight * 0.25)
    #expect(lifted.horizontalOffset == 0)
    #expect(lifted.slot == 4)
    #expect(lifted.depth == 1)
    #expect(
        lifted.drawn(tree.entries, among: tree.entries).map(\.id) == [
            .row(tree.inbox), .row(tree.today), .row(tree.work), .row(tree.projects),
            .slot, .row(tree.mobile), .row(tree.home), .row(tree.reading),
        ]
    )

    #expect(tree.drag([.began(CGPoint(x: 100, y: 20 * rowHeight))]).drag == nil)
}

/// A list moved down over a row's lower half opens the slot after that row at its depth, and its release reports
/// `rowDropped` once; a cancel reports nothing.
@Test func aListMovedDownLandsAfterTheRowAndIsReportedOnce() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(1, lower: false))
    let moved = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true)))])
    let drag = try #require(moved.drag)
    #expect(drag.depth == 0)
    #expect(
        drag.drawn(tree.entries, among: tree.entries).map(\.id) == [
            .row(tree.inbox), .row(tree.work), .row(tree.projects), .row(tree.design),
            .row(tree.tokens), .row(tree.mobile), .row(tree.home), .row(tree.reading), .slot,
        ]
    )
    #expect(moved.drops.isEmpty, "nothing is sent before the release")

    let released = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))), .ended])
    #expect(released.drag == nil)
    #expect(released.drops == [.rowDropped(tree.today, after: tree.reading, depth: 0)])

    let cancelled = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))), .cancelled, .ended])
    #expect(cancelled.drops.isEmpty)
}

/// A list moved to the top of the tree opens the slot first, above the first row, and drops after nothing.
@Test func aListMovedAboveTheFirstRowLandsAtTheTop() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(1, lower: false))
    let moved = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(0, lower: false)))])
    let drag = try #require(moved.drag)
    #expect(drag.drawn(tree.entries, among: tree.entries).first?.id == .slot)
    let released = tree.drag([.began(start), .changed(CGPoint(x: 100, y: y(0, lower: false))), .ended])
    #expect(released.drops == [.rowDropped(tree.today, after: nil, depth: 0)])
}

/// The finger's sideways travel tracks 1:1 without clamping (`horizontalOffset`), even far left past the leading edge
/// or far right past the midpoint, while the target `depth` clamps within the rows around the slot.
@Test func theSidewaysTravelPicksTheDepthWithinTheRowsAroundThePlace() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(5, lower: false))
    let left = tree.drag([.began(start), .changed(CGPoint(x: 100 - indentStep, y: y(6, lower: true))), .ended])
    #expect(left.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 1)])

    let farRight = tree.drag([.began(start), .changed(CGPoint(x: 100 + 8 * indentStep, y: y(6, lower: true)))])
    let rightDrag = try #require(farRight.drag)
    #expect(rightDrag.depth == 2)
    #expect(rightDrag.horizontalOffset == 8 * indentStep)
    #expect(
        rightDrag.drawn(tree.entries, among: tree.entries).map(\.id) == [
            .row(tree.inbox), .row(tree.today), .row(tree.work), .row(tree.projects),
            .row(tree.design), .row(tree.mobile), .slot, .row(tree.home), .row(tree.reading),
        ]
    )

    // Before Home's area, a list can go no deeper than one past Mobile app, and no shallower than 0, even when pulled
    // far left past the leading screen edge.
    let farLeftMoved = tree.drag([.began(start), .changed(CGPoint(x: 100 - 9 * indentStep, y: y(6, lower: true)))])
    let leftDrag = try #require(farLeftMoved.drag)
    #expect(leftDrag.depth == 0)
    #expect(leftDrag.horizontalOffset == -9 * indentStep)
    let farLeft = tree.drag([.began(start), .changed(CGPoint(x: 100 - 9 * indentStep, y: y(6, lower: true))), .ended])
    #expect(farLeft.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 0)])
}

/// In right-to-left layout, leading is on the right so dragging physically left (negative `horizontalOffset`) nests
/// deeper while dragging physically right (positive `horizontalOffset`) un-nests toward the root edge, while
/// `horizontalOffset` still tracks physical 1:1 finger travel.
@Test func rtlSidewaysTravelNestsInwardLeftAndUnnestsOutwardRight() throws {
    let tree = Tree()
    let rowFrames = frames(tree.entries)
    func rtlDrag(_ phases: [ListsBrowsingDrag.Phase]) -> (drag: ListsBrowsingDrag?, drops: [TaskViewList.UserAction]) {
        var drag: ListsBrowsingDrag?
        var drops: [TaskViewList.UserAction] = []
        for phase in phases {
            let next = ListsBrowsingDrag.after(
                phase, from: drag, among: tree.entries, frames: rowFrames, slotFrame: nil, indent: indentStep,
                layoutDirection: .rightToLeft
            )
            drag = next.drag
            if let drop = next.drop { drops.append(drop) }
        }
        return (drag, drops)
    }

    // 1. Lift Today (depth 0) and drag down below Inbox (depth 0): physically left (-indentStep) nests to depth 1,
    //    physically right (+indentStep) stays at depth 0 (cannot nest outward).
    let startToday = CGPoint(x: 300, y: y(1, lower: false))
    let nestLeft = rtlDrag([.began(startToday), .changed(CGPoint(x: 300 - indentStep, y: y(0, lower: true)))])
    let nested = try #require(nestLeft.drag)
    #expect(nested.depth == 1, "RTL dragging physically left should nest inward to depth 1")
    #expect(nested.horizontalOffset == -indentStep)

    let nestLeftDropped = rtlDrag([
        .began(startToday), .changed(CGPoint(x: 300 - indentStep, y: y(0, lower: true))), .ended,
    ])
    #expect(nestLeftDropped.drops == [.rowDropped(tree.today, after: tree.inbox, depth: 1)])

    let pullRight = rtlDrag([.began(startToday), .changed(CGPoint(x: 300 + indentStep, y: y(0, lower: true)))])
    let pulledRight = try #require(pullRight.drag)
    #expect(pulledRight.depth == 0, "RTL dragging physically right outward must not nest")
    #expect(pulledRight.horizontalOffset == indentStep)

    // 2. Lift Tokens (depth 2) and drag below Mobile (depth 1): physically right (+2 * indentStep) un-nests to 0,
    //    physically right (+indentStep) un-nests to 1, physically left (-indentStep) stays clamped at 2.
    let startTokens = CGPoint(x: 300, y: y(5, lower: false))
    let unnestOne = rtlDrag([
        .began(startTokens), .changed(CGPoint(x: 300 + indentStep, y: y(6, lower: true))), .ended,
    ])
    #expect(unnestOne.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 1)])

    let unnestRoot = rtlDrag([
        .began(startTokens), .changed(CGPoint(x: 300 + 2 * indentStep, y: y(6, lower: true))), .ended,
    ])
    #expect(unnestRoot.drops == [.rowDropped(tree.tokens, after: tree.mobile, depth: 0)])
}

/// While the lifted card's visual center (`cardMidY`) stays inside `slotFrame`, the open slot stays put so neighboring
/// rows never oscillate, while horizontal movement inside the slot still updates `horizontalOffset` and `depth`.
@Test func overTheOpenSlotTheSlotStaysSteadyWithoutOscillating() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: 4 * rowHeight + rowHeight / 2)
    let initial = try #require(
        ListsBrowsingDrag.after(
            .began(start), from: nil, among: tree.entries, frames: frames(tree.entries), slotFrame: nil,
            indent: indentStep
        ).drag
    )

    // Lay out the drawn rows after lifting Design (+ Tokens): Inbox(0), Today(1), Work(2), Projects(3), SLOT(4),
    // Mobile(5), Home(6), Reading(7).
    let drawn = initial.drawn(tree.entries, among: tree.entries)
    var drawnFrames: [ViewID: CGRect] = [:]
    var slotFrame: CGRect?
    for (index, item) in drawn.enumerated() {
        let rect = CGRect(x: 0, y: CGFloat(index) * rowHeight, width: 392, height: rowHeight)
        if case .row(let row) = item {
            drawnFrames[row.id] = rect
        } else {
            slotFrame = rect
        }
    }
    let liveSlot = try #require(slotFrame)

    // Move across upper, middle, and lower parts of slotFrame, plus sideways: slot stays 4, depth updates freely.
    var drag = initial
    for (dx, fraction) in [(CGFloat(0), CGFloat(0.1)), (-indentStep, 0.5), (0, 0.9)] {
        let point = CGPoint(x: start.x + dx, y: liveSlot.minY + liveSlot.height * fraction)
        drag = try #require(
            ListsBrowsingDrag.after(
                .changed(point), from: drag, among: tree.entries, frames: drawnFrames, slotFrame: liveSlot,
                indent: indentStep
            ).drag
        )
        #expect(drag.slot == 4, "moving inside slotFrame oscillated the slot to \(drag.slot)")
        #expect(drag.horizontalOffset == dx)
    }
    // At index 4 (between Projects(depth 0) and Mobile(depth 1)), depth must be at least Mobile's depth (1).
    #expect(drag.depth == 1)

    // Moving down past Mobile's top-quarter threshold advances the slot past Mobile to index 5.
    let mobileFrame = try #require(drawnFrames[tree.mobile])
    let pastMobile = try #require(
        ListsBrowsingDrag.after(
            .changed(CGPoint(x: start.x, y: (mobileFrame.minY + mobileFrame.midY) / 2)), from: drag,
            among: tree.entries, frames: drawnFrames, slotFrame: liveSlot, indent: indentStep
        ).drag
    )
    #expect(pastMobile.slot == 5)
    let released = ListsBrowsingDrag.after(
        .ended, from: pastMobile, among: tree.entries, frames: drawnFrames, slotFrame: liveSlot, indent: indentStep
    )
    #expect(released.drop == .rowDropped(tree.design, after: tree.mobile, depth: 1))
}

/// Slot swaps probe by the lifted card's visual center (`cardMidY`) at early quarter-row thresholds regardless of where
/// inside the row the finger grabbed, and keep a half-row deadband after swapping so rows never oscillate.
@Test func offCenterGrabSwapsByCardVisualCenterAtQuarterThresholds() throws {
    let entries = (0..<5).map { entry(ViewID("row-\($0)"), 0) }
    let baseFrames = frames(entries)

    // Lift row 2 from near its top (grabOffset = 4) and from near its bottom (grabOffset = 40): both must swap upward
    // over row 1 and downward over row 3 at the exact same cardMidY thresholds.
    for grabOffset in [CGFloat(4), CGFloat(40)] {
        let start = CGPoint(x: 100, y: 2 * rowHeight + grabOffset)
        let lifted = try #require(
            ListsBrowsingDrag.after(
                .began(start), from: nil, among: entries, frames: baseFrames, slotFrame: nil, indent: indentStep
            ).drag
        )
        #expect(lifted.slot == 2)
        #expect(lifted.grabOffset == grabOffset)

        func fingerY(forCardMidY cardMidY: CGFloat) -> CGFloat {
            cardMidY + grabOffset - rowHeight / 2
        }

        // Drawn frames while row 2 is lifted: row-0(0), row-1(1), SLOT(2), row-3(3), row-4(4).
        let row1 = CGRect(x: 0, y: 1 * rowHeight, width: 392, height: rowHeight)
        let slot2 = CGRect(x: 0, y: 2 * rowHeight, width: 392, height: rowHeight)
        let row3 = CGRect(x: 0, y: 3 * rowHeight, width: 392, height: rowHeight)
        let activeFrames: [ViewID: CGRect] = [
            entries[0].id: CGRect(x: 0, y: 0, width: 392, height: rowHeight),
            entries[1].id: row1,
            entries[3].id: row3,
            entries[4].id: CGRect(x: 0, y: 4 * rowHeight, width: 392, height: rowHeight),
        ]

        // Moving upward over row 1: threshold is (midY + maxY) / 2 = 44 + 33 = 77.
        let upThreshold = (row1.midY + row1.maxY) / 2
        let notYetUp = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: upThreshold))), from: lifted,
                among: entries, frames: activeFrames, slotFrame: slot2, indent: indentStep
            ).drag
        )
        #expect(notYetUp.slot == 2, "at exact upward threshold (grabOffset=\(grabOffset)) slot should not swap yet")

        let swappedUp = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: upThreshold - 1))), from: lifted,
                among: entries, frames: activeFrames, slotFrame: slot2, indent: indentStep
            ).drag
        )
        #expect(
            swappedUp.slot == 1,
            "1 pt past row 1's bottom quarter (grabOffset=\(grabOffset)) should swap upward before midpoint"
        )

        // After swapping upward, layout puts SLOT at index 1 ([44, 88)) and row 1 at index 2 ([88, 132)).
        // Reversing downward stays steady across the 22 pt deadband ([77, 99)) until row 1's top quarter (99).
        let slot1 = CGRect(x: 0, y: 1 * rowHeight, width: 392, height: rowHeight)
        let row1AfterSwap = CGRect(x: 0, y: 2 * rowHeight, width: 392, height: rowHeight)
        var afterUpFrames = activeFrames
        afterUpFrames[entries[1].id] = row1AfterSwap
        let backDownThreshold = (row1AfterSwap.minY + row1AfterSwap.midY) / 2
        let insideDeadband = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: backDownThreshold - 1))), from: swappedUp,
                among: entries, frames: afterUpFrames, slotFrame: slot1, indent: indentStep
            ).drag
        )
        #expect(insideDeadband.slot == 1, "reversing inside the half-row deadband must not oscillate back")

        let backDown = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: backDownThreshold))), from: insideDeadband,
                among: entries, frames: afterUpFrames, slotFrame: slot1, indent: indentStep
            ).drag
        )
        #expect(backDown.slot == 2, "crossing the swapped row's top quarter should swap back down")

        // Moving downward over row 3: threshold is (minY + midY) / 2 = 132 + 11 = 143.
        let downThreshold = (row3.minY + row3.midY) / 2
        let notYetDown = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: downThreshold - 1))), from: lifted,
                among: entries, frames: activeFrames, slotFrame: slot2, indent: indentStep
            ).drag
        )
        #expect(notYetDown.slot == 2, "before row 3's top quarter (grabOffset=\(grabOffset)) slot should not swap yet")

        let swappedDown = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: start.x, y: fingerY(forCardMidY: downThreshold))), from: lifted,
                among: entries, frames: activeFrames, slotFrame: slot2, indent: indentStep
            ).drag
        )
        #expect(
            swappedDown.slot == 3,
            "at row 3's top quarter (grabOffset=\(grabOffset)) should swap downward before midpoint"
        )
    }
}

/// A fast multi-row flick that skips intermediate rows jumps immediately to the side of the landed row matching its
/// quarter-row threshold instead of staying stuck at the previous slot.
@Test func multiRowFlickLandsAtDirectionalQuarterSlot() throws {
    let entries = (0..<6).map { entry(ViewID("row-\($0)"), 0) }
    let baseFrames = frames(entries)

    // 1. Upward multi-row flick from row 5 (previous = 5) directly onto row 1 ([44, 88)).
    let upStart = CGPoint(x: 100, y: 5 * rowHeight + rowHeight / 2)
    let upLifted = try #require(
        ListsBrowsingDrag.after(
            .began(upStart), from: nil, among: entries, frames: baseFrames, slotFrame: nil, indent: indentStep
        ).drag
    )
    let row1 = try #require(baseFrames[entries[1].id])
    let upBottomQuarter = try #require(
        ListsBrowsingDrag.after(
            .changed(CGPoint(x: upStart.x, y: (row1.midY + row1.maxY) / 2 + 2)), from: upLifted,
            among: entries, frames: baseFrames, slotFrame: baseFrames[entries[5].id], indent: indentStep
        ).drag
    )
    #expect(upBottomQuarter.slot == 2, "upward flick into row 1's bottom quarter should jump to slot 2, not stay at 5")

    let upPastQuarter = try #require(
        ListsBrowsingDrag.after(
            .changed(CGPoint(x: upStart.x, y: (row1.midY + row1.maxY) / 2 - 2)), from: upLifted,
            among: entries, frames: baseFrames, slotFrame: baseFrames[entries[5].id], indent: indentStep
        ).drag
    )
    #expect(upPastQuarter.slot == 1, "upward flick past row 1's bottom quarter should jump to slot 1")

    // 2. Downward multi-row flick from row 0 (previous = 0) directly onto rest[3] (row 4, [176, 220)).
    let downStart = CGPoint(x: 100, y: rowHeight / 2)
    let downLifted = try #require(
        ListsBrowsingDrag.after(
            .began(downStart), from: nil, among: entries, frames: baseFrames, slotFrame: nil, indent: indentStep
        ).drag
    )
    let row4 = try #require(baseFrames[entries[4].id])
    let downTopQuarter = try #require(
        ListsBrowsingDrag.after(
            .changed(CGPoint(x: downStart.x, y: (row4.minY + row4.midY) / 2 - 2)), from: downLifted,
            among: entries, frames: baseFrames, slotFrame: baseFrames[entries[0].id], indent: indentStep
        ).drag
    )
    #expect(downTopQuarter.slot == 3, "downward flick into rest[3]'s top quarter should jump to slot 3, not stay at 0")

    let downPastQuarter = try #require(
        ListsBrowsingDrag.after(
            .changed(CGPoint(x: downStart.x, y: (row4.minY + row4.midY) / 2 + 2)), from: downLifted,
            among: entries, frames: baseFrames, slotFrame: baseFrames[entries[0].id], indent: indentStep
        ).drag
    )
    #expect(downPastQuarter.slot == 4, "downward flick past rest[3]'s top quarter should jump to slot 4")
}

/// Dragging a short row (44 pt) monotonically across a much taller wrapped neighbor row (160 pt, e.g. at accessibility
/// Dynamic Type sizes) preserves a positive `liftedHeight / 2` hysteresis deadband and never oscillates slots (#279).
@Test func draggingShortRowAcrossTallMultiLineNeighborNeverOscillates() throws {
    let tall = ViewID("tall")
    let short = ViewID("short")
    let entries = [entry(tall, 0), entry(short, 0)]
    let tallHeight: CGFloat = 160
    let shortHeight: CGFloat = 44

    let initialFrames: [ViewID: CGRect] = [
        tall: CGRect(x: 0, y: 0, width: 392, height: tallHeight),
        short: CGRect(x: 0, y: tallHeight, width: 392, height: shortHeight),
    ]

    func layout(for slot: Int) -> (frames: [ViewID: CGRect], slotFrame: CGRect) {
        if slot == 0 {
            return (
                [tall: CGRect(x: 0, y: shortHeight, width: 392, height: tallHeight)],
                CGRect(x: 0, y: 0, width: 392, height: shortHeight)
            )
        } else {
            return (
                [tall: CGRect(x: 0, y: 0, width: 392, height: tallHeight)],
                CGRect(x: 0, y: tallHeight, width: 392, height: shortHeight)
            )
        }
    }

    // 1. Lift short centered at y = 182 (cardMidY == point.y) and sweep monotonically upward to y = -10.
    let startY = tallHeight + shortHeight / 2
    var drag = try #require(
        ListsBrowsingDrag.after(
            .began(CGPoint(x: 100, y: startY)), from: nil, among: entries, frames: initialFrames, slotFrame: nil,
            indent: indentStep
        ).drag
    )
    #expect(drag.slot == 1)

    var upwardSwapY: CGFloat?
    var y = startY
    while y >= -10 {
        let previousSlot = drag.slot
        let current = layout(for: previousSlot)
        drag = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: 100, y: y)), from: drag, among: entries, frames: current.frames,
                slotFrame: current.slotFrame, indent: indentStep
            ).drag
        )
        #expect(
            drag.slot <= previousSlot,
            "monotone upward sweep at y=\(y) oscillated slot back from \(previousSlot) to \(drag.slot)"
        )
        if previousSlot == 1 && drag.slot == 0 {
            upwardSwapY = y
        }
        y -= 1
    }
    #expect(drag.slot == 0, "sweeping above tall row should land at slot 0")
    let swappedUpAt = try #require(upwardSwapY, "upward sweep should cross the swap threshold")
    // travel = max(160/4, 160/2 - 44/4) = 69, so upward threshold is 160 - 69 = 91 (triggers at 90).
    #expect(swappedUpAt == 90, "expected upward swap at y=90 (just below 91), got \(swappedUpAt)")

    // 2. Now sweep monotonically downward from y = -10 to y = 220 and verify zero oscillation and +22 pt deadband.
    var downwardSwapY: CGFloat?
    y = -10
    while y <= 220 {
        let previousSlot = drag.slot
        let current = layout(for: previousSlot)
        drag = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: 100, y: y)), from: drag, among: entries, frames: current.frames,
                slotFrame: current.slotFrame, indent: indentStep
            ).drag
        )
        #expect(
            drag.slot >= previousSlot,
            "monotone downward sweep at y=\(y) oscillated slot back from \(previousSlot) to \(drag.slot)"
        )
        if previousSlot == 0 && drag.slot == 1 {
            downwardSwapY = y
        }
        y += 1
    }
    #expect(drag.slot == 1, "sweeping below tall row should land at slot 1")
    let swappedDownAt = try #require(downwardSwapY, "downward sweep should cross the swap threshold")
    // After swap tall sits at 44..<204, so downward threshold is 44 + 69 = 113.
    #expect(swappedDownAt == 113, "expected downward swap at y=113, got \(swappedDownAt)")
    #expect(swappedDownAt - swappedUpAt >= shortHeight / 2, "hysteresis deadband must be at least liftedHeight / 2")
}

/// An area lifts only its own divider row (leaving every list stationary), always stays at depth 0, and can land at
/// the top, between any top-level (`depth == 0`) blocks, before another area, or at the end — never inside an expanded
/// parent list's nested (`depth > 0`) children, treating each expanded folder as one vertical block with hysteresis.
@Test func anAreaMovesOnlyItsDividerLineToAnyTopLevelBoundaryWithoutSplittingNestedBlocks() throws {
    let tree = Tree()
    let start = CGPoint(x: 100, y: y(2, lower: false))
    let lifted = try #require(tree.drag([.began(start)]).drag)
    #expect(lifted.isArea)
    #expect(
        lifted.drawn(tree.entries, among: tree.entries).map(\.id) == [
            .row(tree.inbox), .row(tree.today), .slot,
            .row(tree.projects), .row(tree.design), .row(tree.tokens), .row(tree.mobile),
            .row(tree.home), .row(tree.reading),
        ],
        "lifting an area removes only its divider row and leaves all list rows stationary"
    )

    // Drag up between root lists (Inbox and Today): lands at slot 1 (after Inbox), depth 0.
    let betweenRootLists = tree.drag([
        .began(start), .changed(CGPoint(x: 100 + indentStep * 2, y: y(1, lower: false))), .ended,
    ])
    #expect(betweenRootLists.drops == [.rowDropped(tree.work, after: tree.inbox, depth: 0)])

    // Drag to the very top (above Inbox): lands at slot 0 (after: nil), depth 0.
    let toTop = tree.drag([
        .began(start), .changed(CGPoint(x: 100 + indentStep, y: -10)), .ended,
    ])
    #expect(toTop.drops == [.rowDropped(tree.work, after: nil, depth: 0)])

    // Drag to the very end (below Reading): lands at slot == rest.count (after: Reading), depth 0.
    let toEnd = tree.drag([
        .began(start), .changed(CGPoint(x: 100 + indentStep, y: y(8, lower: true))), .ended,
    ])
    #expect(toEnd.drops == [.rowDropped(tree.work, after: tree.reading, depth: 0)])

    // Drag down then back before Home (another area): lands at slot 6 (after Mobile, before Home).
    let beforeHome = tree.drag([
        .began(start), .changed(CGPoint(x: 100, y: y(8, lower: true))),
        .changed(CGPoint(x: 100, y: y(7, lower: false))), .ended,
    ])
    #expect(beforeHome.drops == [.rowDropped(tree.work, after: tree.mobile, depth: 0)])

    // Monotone downward and upward sweep across the expanded Projects block (4 rows: Projects[0], Design[1], Tokens[2],
    // Mobile[1], height = 176 pt) using live re-laid-out frames: slot must NEVER land inside the nested children
    // (slots 3, 4, or 5), must stay monotone without oscillation, and must preserve >= liftedHeight / 2 deadband.
    let rest = tree.entries.filter { $0.id != tree.work }
    func layout(for slot: Int) -> (frames: [ViewID: CGRect], slotFrame: CGRect) {
        var yPos: CGFloat = 0
        var rowFrames: [ViewID: CGRect] = [:]
        var slotRect = CGRect.zero
        for index in 0...rest.count {
            if index == slot {
                slotRect = CGRect(x: 0, y: yPos, width: 392, height: rowHeight)
                yPos += rowHeight
            }
            if index < rest.count {
                rowFrames[rest[index].id] = CGRect(x: 0, y: yPos, width: 392, height: rowHeight)
                yPos += rowHeight
            }
        }
        return (rowFrames, slotRect)
    }

    let initial = layout(for: 2)
    var drag = try #require(
        ListsBrowsingDrag.after(
            .began(CGPoint(x: 100, y: initial.slotFrame.midY)), from: nil, among: tree.entries,
            frames: frames(tree.entries), indent: indentStep
        ).drag
    )
    #expect(drag.slot == 2)
    var downwardSwapY: CGFloat?
    var cursorY: CGFloat = initial.slotFrame.midY
    while cursorY <= 360 {
        let previousSlot = drag.slot
        let current = layout(for: previousSlot)
        drag = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: 100, y: cursorY)), from: drag, among: tree.entries,
                frames: current.frames, slotFrame: current.slotFrame, indent: indentStep
            ).drag
        )
        #expect(drag.depth == 0)
        #expect(
            drag.slot == rest.count || rest[drag.slot].depth == 0,
            "area slot landed inside nested subtree at slot=\(drag.slot), y=\(cursorY)"
        )
        #expect(
            drag.slot >= previousSlot,
            "monotone downward sweep oscillated slot from \(previousSlot) to \(drag.slot) at y=\(cursorY)"
        )
        if previousSlot == 2 && drag.slot == 6 {
            downwardSwapY = cursorY
        }
        cursorY += 1
    }
    let swappedDownAt = try #require(downwardSwapY, "downward sweep should jump cleanly from slot 2 to slot 6 across Projects block")

    var upwardSwapY: CGFloat?
    cursorY = 360
    while cursorY >= 0 {
        let previousSlot = drag.slot
        let current = layout(for: previousSlot)
        drag = try #require(
            ListsBrowsingDrag.after(
                .changed(CGPoint(x: 100, y: cursorY)), from: drag, among: tree.entries,
                frames: current.frames, slotFrame: current.slotFrame, indent: indentStep
            ).drag
        )
        #expect(drag.depth == 0)
        #expect(
            drag.slot == rest.count || rest[drag.slot].depth == 0,
            "area slot landed inside nested subtree on upward sweep at slot=\(drag.slot), y=\(cursorY)"
        )
        #expect(
            drag.slot <= previousSlot,
            "monotone upward sweep oscillated slot from \(previousSlot) to \(drag.slot) at y=\(cursorY)"
        )
        if previousSlot == 6 && drag.slot == 2 {
            upwardSwapY = cursorY
        }
        cursorY -= 1
    }
    let swappedUpAt = try #require(upwardSwapY, "upward sweep should jump cleanly from slot 6 to slot 2 across Projects block")
    #expect(
        swappedDownAt - swappedUpAt >= rowHeight / 2,
        "expanded folder block deadband \(swappedDownAt - swappedUpAt) must be at least \(rowHeight / 2)"
    )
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

/// A row's drawn grip is the copy furthest toward the row's end in the layout direction: `ListRow` also lays its
/// trailing slot out in its accessibility representation, among its words, which UI tests and assistive technology
/// build and tear down, so a second copy reports a frame at or before the drawn one (#275).
@MainActor
@Test func theDrawnGripIsTheCopyFurthestTowardTheRowsEnd() {
    let geometry = ListsBrowsingDrag.Geometry()
    let today = ViewID("today")
    let drawn = CGRect(x: 311, y: 18, width: 16, height: 8.5)
    let represented = CGRect(x: 96, y: 18, width: 16, height: 8.5)
    let firstCopy = UUID()
    let secondCopy = UUID()
    geometry.reportGripFrame(represented, of: today, copy: firstCopy)
    geometry.reportGripFrame(drawn, of: today, copy: secondCopy)
    #expect(geometry.gripFrames(in: .leftToRight) == [today: drawn])

    let mirroredDrawn = CGRect(x: 75, y: 18, width: 16, height: 8.5)
    let mirroredRepresented = CGRect(x: 290, y: 18, width: 16, height: 8.5)
    geometry.reportGripFrame(mirroredDrawn, of: today, copy: firstCopy)
    geometry.reportGripFrame(mirroredRepresented, of: today, copy: secondCopy)
    #expect(geometry.gripFrames(in: .rightToLeft) == [today: mirroredDrawn])

    geometry.removeGripFrame(of: today, copy: firstCopy)
    geometry.removeGripFrame(of: today, copy: secondCopy)
    #expect(geometry.gripFrames(in: .leftToRight).isEmpty, "a row whose copies all went reports no grip")
}

/// The grip's immediate drag starts only on the grip as its row reported it, widened about its middle to at least the
/// 44 pt target inside the row, clear of a branch's disclosure chevron on whichever side the layout direction puts it,
/// under the title at the accessibility sizes, or pinned in sight of a tree scrolled sideways; never on the row's body,
/// a row with no grip drawn, or a gap (#275).
@Test func gripHitTargetFollowsTheReportedGripAndRejectsTheRowsBody() {
    let tree = Tree()
    var entries = tree.entries
    // Projects is a branch with a disclosure chevron beside its grip.
    entries[3] = ListsBrowsingDrag.Entry(id: tree.projects, depth: 0, isArea: false, hasDisclosure: true)
    var rowFrames = frames(entries)
    let row = { (index: Int) in CGFloat(index) * rowHeight }
    /// A 16 × 8.5 pt grip, as `ListRow` draws it, at x on a row's middle.
    func grip(x: CGFloat, row index: Int) -> CGRect {
        CGRect(x: x, y: row(index) + rowHeight / 2 - 4.25, width: 16, height: 8.5)
    }
    var gripFrames: [ViewID: CGRect] = [
        tree.today: grip(x: 320, row: 1),
        tree.projects: grip(x: 300, row: 3),
        tree.work: grip(x: 320, row: 2),
    ]
    func inGrip(_ x: CGFloat, _ y: CGFloat, _ layoutDirection: LayoutDirection = .leftToRight) -> Bool {
        ListsBrowsingDrag.isInGripTarget(
            CGPoint(x: x, y: y), among: entries, frames: rowFrames, gripFrames: gripFrames,
            layoutDirection: layoutDirection, minimumTarget: 44
        )
    }

    // A leaf's grip at 320...336: the target spans 306...350 across the row's height.
    #expect(inGrip(328, row(1) + 22))
    #expect(inGrip(307, row(1) + 1))
    #expect(inGrip(349, row(1) + 43))
    #expect(!inGrip(100, row(1) + 22), "the row's tile and title start no immediate drag")
    #expect(!inGrip(290, row(1) + 22))
    #expect(!inGrip(360, row(1) + 22))

    // A branch's grip at 300...316 left to right: the target widens away from the chevron to its right, 272...316.
    #expect(inGrip(308, row(3) + 22))
    #expect(inGrip(275, row(3) + 22))
    #expect(!inGrip(320, row(3) + 22), "a press toward the chevron starts the drag")
    #expect(!inGrip(360, row(3) + 22))

    // Right to left the branch's grip stands at 56...72 with its chevron to its left: the target is 56...100.
    gripFrames[tree.projects] = grip(x: 56, row: 3)
    #expect(inGrip(64, row(3) + 22, .rightToLeft))
    #expect(inGrip(98, row(3) + 22, .rightToLeft))
    #expect(!inGrip(52, row(3) + 22, .rightToLeft), "a press toward the mirrored chevron starts the drag")
    #expect(!inGrip(360, row(3) + 22, .rightToLeft), "the mirrored row's tile and title start the drag")

    // An area's row, which has no chevron, drags by its grip too; a row with no grip drawn and a gap do not.
    #expect(inGrip(328, row(2) + 22))
    #expect(!inGrip(328, row(0) + 22), "Inbox, whose grip reported no frame, starts the drag")
    #expect(!inGrip(328, -10))

    // At the accessibility sizes Today's row is 80 pt high, its grip stacked under its title at 56...72: the target
    // is 42...86 about the grip, inside the row, and neither the title above it nor the row's empty end beside it.
    rowFrames[tree.today] = CGRect(x: 0, y: row(1), width: 392, height: 80)
    gripFrames[tree.today] = CGRect(x: 56, y: row(1) + 60, width: 16, height: 8.5)
    #expect(inGrip(64, row(1) + 64))
    #expect(inGrip(43, row(1) + 79))
    #expect(!inGrip(362, row(1) + 64), "the empty end of the stacked row starts the drag")
    #expect(!inGrip(64, row(1) + 10), "the title above the stacked grip starts the drag")

    // In a tree 800 pt wide scrolled 100 pt sideways, Today's grip is pinned in sight at 452...468; Work's row pins
    // nothing and keeps its grip at its far end, 760...776, off the screen's 392 pt from 100.
    rowFrames[tree.today] = CGRect(x: 0, y: row(1), width: 800, height: rowHeight)
    gripFrames[tree.today] = grip(x: 452, row: 1)
    rowFrames[tree.work] = CGRect(x: 0, y: row(2), width: 800, height: rowHeight)
    gripFrames[tree.work] = grip(x: 760, row: 2)
    #expect(inGrip(460, row(1) + 22))
    #expect(!inGrip(412, row(1) + 22), "the title left of the pinned grip starts the drag")
    #expect(!inGrip(780, row(1) + 22), "the wide row's far end, past the pinned grip, starts the drag")
    #expect(inGrip(768, row(2) + 22))
    #expect(!inGrip(462, row(2) + 22), "the bare line of the area's rule at the screen's end starts the drag")
}

/// On macOS (`hasEditMode == false`), rows drag without edit mode: `dragsRows` is true while browsing, and
/// `ListsBrowsingDrag.entries(of:)` includes lists at their depths plus both named and unnamed `.area(AreaRule)`
/// dividers at depth 0 (#301).
@Test func macSidebarDragReadsListsAndNamedAndUnnamedAreasWithoutEditMode() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work))
    let design = try store.createView(NewTaskView(title: "Design", parent: projects))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let home = try store.createView(NewTaskView(title: "Home", parent: unnamed))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide,
        day: DeviceDay(day: try Day("2026-12-12"), began: 0),
        capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    )
    #expect(!module.model.isEditing)
    #expect(module.model.browsing.dragsRows)

    let entries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    #expect(
        entries.suffix(5) == [
            entry(work, 0, area: true),
            entry(projects, 0, hasDisclosure: true),
            entry(design, 1),
            entry(unnamed, 0, area: true),
            entry(home, 0),
        ]
    )
}

/// On macOS without edit mode (`hasEditMode == false`), pointer dragging at compact 28 pt sidebar row height moves
/// lists (changing parent/depth), named and unnamed `.area(AreaRule)` divider lines between top-level blocks without
/// splitting nested sublists, and folded branches along with their hidden children; cancelling drops nothing (#301).
@Test func macSidebarPointerDragMovesListsNamedAndUnnamedAreasAndFoldedBranches() throws {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work))
    let design = try store.createView(NewTaskView(title: "Design", parent: projects))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let home = try store.createView(NewTaskView(title: "Home", parent: unnamed))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide,
        day: DeviceDay(day: try Day("2026-12-12"), began: 0),
        capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    )
    let compactHeight: CGFloat = 28
    let macIndent: CGFloat = 20

    func compactFrames(_ entries: [ListsBrowsingDrag.Entry]) -> [ViewID: CGRect] {
        var result: [ViewID: CGRect] = [:]
        for (index, entry) in entries.enumerated() {
            result[entry.id] = CGRect(x: 0, y: CGFloat(index) * compactHeight, width: 260, height: compactHeight)
        }
        return result
    }

    func runDrag(
        from start: CGPoint,
        to end: CGPoint,
        cancel: Bool = false
    ) -> [TaskViewList.UserAction] {
        let entries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
        let rowFrames = compactFrames(entries)
        var drag: ListsBrowsingDrag?
        var drops: [TaskViewList.UserAction] = []
        let phases: [ListsBrowsingDrag.Phase] = cancel
            ? [.began(start), .changed(end), .cancelled, .ended]
            : [.began(start), .changed(end), .ended]
        for phase in phases {
            let next = ListsBrowsingDrag.after(
                phase, from: drag, among: entries, frames: rowFrames, slotFrame: nil, indent: macIndent
            )
            drag = next.drag
            if let drop = next.drop { drops.append(drop) }
        }
        return drops
    }

    // 1. Cancel drops nothing.
    let initialEntries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    let homeIndex = try #require(initialEntries.firstIndex { $0.id == home })
    let projectsIndex = try #require(initialEntries.firstIndex { $0.id == projects })
    let cancelledDrops = runDrag(
        from: CGPoint(x: 80, y: CGFloat(homeIndex) * compactHeight + 14),
        to: CGPoint(x: 80 + macIndent, y: CGFloat(projectsIndex) * compactHeight + 21),
        cancel: true
    )
    #expect(cancelledDrops.isEmpty)

    // 2. Drag Home under Projects at depth 1 (nested sibling before Design).
    let listDrops = runDrag(
        from: CGPoint(x: 80, y: CGFloat(homeIndex) * compactHeight + 14),
        to: CGPoint(x: 80 + macIndent, y: CGFloat(projectsIndex) * compactHeight + 21)
    )
    #expect(listDrops == [.rowDropped(home, after: projects, depth: 1)])
    _ = module.send(.action(listDrops[0]))
    let afterListMove = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    #expect(afterListMove.first { $0.id == home }?.depth == 1)

    // 3. Drag the unnamed area divider above the named Work area divider.
    let unnamedIndex = try #require(afterListMove.firstIndex { $0.id == unnamed })
    let workIndex = try #require(afterListMove.firstIndex { $0.id == work })
    let unnamedDrops = runDrag(
        from: CGPoint(x: 80, y: CGFloat(unnamedIndex) * compactHeight + 14),
        to: CGPoint(x: 80 + macIndent * 2, y: CGFloat(workIndex) * compactHeight + 4)
    )
    #expect(unnamedDrops.count == 1)
    if case .rowDropped(let movedID, _, let depth) = unnamedDrops[0] {
        #expect(movedID == unnamed)
        #expect(depth == 0, "unnamed area divider always stays at depth 0")
    } else {
        Issue.record("expected rowDropped for unnamed area divider")
    }
    _ = module.send(.action(unnamedDrops[0]))
    let afterUnnamedMove = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    let unnamedPos = try #require(afterUnnamedMove.firstIndex { $0.id == unnamed })
    let workPos = try #require(afterUnnamedMove.firstIndex { $0.id == work })
    #expect(unnamedPos < workPos, "unnamed area divider moved above Work")

    // 4. Drag the named Work area divider to the very end, below every list.
    let namedDrops = runDrag(
        from: CGPoint(x: 80, y: CGFloat(workPos) * compactHeight + 14),
        to: CGPoint(x: 80, y: CGFloat(afterUnnamedMove.count) * compactHeight + 20)
    )
    #expect(namedDrops == [.rowDropped(work, after: design, depth: 0)])
    _ = module.send(.action(namedDrops[0]))
    #expect(ListsBrowsingDrag.entries(of: module.model.browsing.items).last?.id == work)

    // 5. Collapse Projects (which holds Home and Design) and drag it to the top: children move with it.
    _ = module.send(.action(.disclosureTapped(projects)))
    let foldedEntries = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    #expect(!foldedEntries.contains { $0.id == home || $0.id == design }, "collapsed children are hidden")
    let foldedProjectsIndex = try #require(foldedEntries.firstIndex { $0.id == projects })
    let foldedDrops = runDrag(
        from: CGPoint(x: 80, y: CGFloat(foldedProjectsIndex) * compactHeight + 14),
        to: CGPoint(x: 80, y: 4)
    )
    #expect(foldedDrops == [.rowDropped(projects, after: nil, depth: 0)])
    _ = module.send(.action(foldedDrops[0]))
    _ = module.send(.action(.disclosureTapped(projects)))
    let reopened = ListsBrowsingDrag.entries(of: module.model.browsing.items)
    #expect(reopened.prefix(3).map(\.id) == [projects, home, design])
}
