// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingPerformanceTests.swift
import AppKit
import FeatureModule
import Observation
import SwiftUI
import TaskViewListFeature
import Testing
import TodoCore
@testable import TodoAppleUI
import WestronUI

private let perfDay = DeviceDay(day: try! Day("2026-12-12"), began: 0)
private let perfPhone = WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)

/// Seeds an in-memory `Store` mirroring a 13-level expanded list hierarchy (`depths 0...12` with siblings at levels 5
/// and 10, a wide deepest title so the horizontal scroll document exceeds 700 pt inside a 392 × 844 viewport, and
/// trailing area + lists so vertical document height also exceeds `844 + 360` pt on macOS at 28 pt/row while staying
/// well under `eagerStackLimit == 100`).
@MainActor private func makeDeepScrollStore() throws -> (store: Store, deepestID: ViewID, level5SiblingID: ViewID, areaID: ViewID) {
    let store = try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
    var parent: ViewID?
    var level4ID: ViewID?
    var level9ID: ViewID?
    var deepestID = BuiltInTaskViews.inbox
    var level5SiblingID = BuiltInTaskViews.inbox

    for depth in 0...12 {
        let title = depth == 12
            ? "Deeply nested project list at level twelve with a wide scrolling title"
            : "Level \(depth) branch"
        let id = try store.createView(NewTaskView(title: title, parent: parent, color: .indigo, icon: "folder"))
        if depth == 4 { level4ID = id }
        if depth == 9 { level9ID = id }
        if depth == 12 { deepestID = id }
        parent = id
    }
    if let level4ID {
        level5SiblingID = try store.createView(
            NewTaskView(title: "Level 5 sibling", parent: level4ID, color: .blue, icon: "list")
        )
    }
    if let level9ID {
        _ = try store.createView(
            NewTaskView(title: "Level 10 sibling", parent: level9ID, color: .violet, icon: "list")
        )
    }
    let areaID = try store.createView(NewTaskView(title: "Trailing area", kind: .area))
    for index in 1...28 {
        _ = try store.createView(
            NewTaskView(title: "Area list \(index)", parent: areaID, color: .green, icon: "list")
        )
    }
    return (store, deepestID, level5SiblingID, areaID)
}

@MainActor @Observable private final class ListsPerfScrollHarness {
    private let module: TaskViewList
    let width: CGFloat
    let height: CGFloat
    private(set) var model: TaskViewList.Model
    @ObservationIgnored let geometry = ListsBrowsingDrag.Geometry()
    @ObservationIgnored let probe = ListsScrollProbe()
    @ObservationIgnored private let window: NSWindow

    init(module: TaskViewList, width: CGFloat = 392, height: CGFloat = 844) {
        self.module = module
        self.width = width
        self.height = height
        self.model = module.model
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HarnessView(harness: self))
        window.orderFront(nil)
        pump()
    }

    func send(_ action: TaskViewList.UserAction) {
        _ = module.send(.action(action))
        model = module.model
    }

    func pump(_ duration: TimeInterval = 0.02) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(duration))
    }

    func stabilize() {
        for _ in 0..<25 {
            let beforeBrowsing = probe.browsingBodyEvaluations
            let beforeRows = probe.rowBodyEvaluations
            let beforeMinWidth = probe.naturalMinWidthMeasurements
            let beforeGrips = probe.gripFrameWrites
            let beforeWidth = enclosingScrollView()?.documentView?.frame.width ?? 0
            pump(0.03)
            let afterWidth = enclosingScrollView()?.documentView?.frame.width ?? 0
            if afterWidth > 700,
               probe.browsingBodyEvaluations == beforeBrowsing,
               probe.rowBodyEvaluations == beforeRows,
               probe.naturalMinWidthMeasurements == beforeMinWidth,
               probe.gripFrameWrites == beforeGrips,
               abs(afterWidth - beforeWidth) <= 0.5
            {
                break
            }
        }
        // Extra quiet settle pumps so deferred geometry updates finish before reset.
        for _ in 0..<5 {
            pump(0.02)
        }
    }

    func scroll(to point: NSPoint, in scrollView: NSScrollView) {
        let clip = scrollView.contentView
        clip.scroll(to: point)
        scrollView.reflectScrolledClipView(clip)
        pump(0.015)
    }

    func close() {
        window.makeFirstResponder(nil)
        window.close()
    }

    func enclosingScrollView() -> NSScrollView? {
        guard let root = window.contentView else { return nil }
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if let scroll = view as? NSScrollView { return scroll }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }

    private struct HarnessView: View {
        let harness: ListsPerfScrollHarness

        var body: some View {
            ListsBrowsingView(browsing: harness.model.browsing, send: harness.send, geometry: harness.geometry)
                .frame(width: harness.width, height: harness.height)
                .environment(\.listsScrollProbe, harness.probe)
                .transaction { $0.animation = nil }
        }
    }
}

/// Deterministic scroll-invalidation and layout-count regression suite on a 13-level expanded list hierarchy (#290):
/// steady-state vertical, horizontal, 2D diagonal, and edit-mode horizontal scrolling must trigger zero
/// `ListsBrowsingView.body` evaluations, zero row body evaluations, zero `gripFrameWrites`, and zero
/// `NaturalMinWidth` measurements, while keeping pinned edit-mode grip hit-testing accurate after scrolling sideways.
extension TypingInAWindow {
    @Test func listsBrowsingViewSteadyStateScrollingCausesZeroBodyRowAndGripChurn() throws {
    let (store, deepestID, _, areaID) = try makeDeepScrollStore()
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: perfDay, capabilities: perfPhone
    )
    let harness = ListsPerfScrollHarness(module: module, width: 392, height: 844)
    defer { harness.close() }
    harness.stabilize()

    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(document.frame.width > 700, "13-level expanded tree must exceed 700 pt wide: \(document.frame.width)")
    #expect(
        document.frame.height > 844 + 360,
        "13-level expanded tree must overflow vertically past 360 pt scroll travel: \(document.frame.height)"
    )

    func logSnapshot(_ label: String) {
        let p = harness.probe
        print(
            "[ListsScrollPerf] \(label): browsingBody=\(p.browsingBodyEvaluations), "
                + "rowBody=\(p.rowBodyEvaluations), "
                + "naturalMinWidth=\(p.naturalMinWidthMeasurements), "
                + "gripFrameWrites=\(p.gripFrameWrites)"
        )
    }

    // 1. 20 vertical-only scroll steps (y: 0 -> 360, x: 0).
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.stabilize()
    harness.probe.reset()
    for step in 1...20 {
        harness.scroll(to: NSPoint(x: 0, y: CGFloat(step) * 18), in: scrollView)
    }
    logSnapshot("1. Vertical 20 steps (y: 0->360)")
    #expect(scrollView.documentVisibleRect.minY >= 300, "vertical scroll moved: \(scrollView.documentVisibleRect.minY)")
    #expect(harness.probe.browsingBodyEvaluations == 0, "vertical scroll evaluated ListsBrowsingView.body")
    #expect(harness.probe.rowBodyEvaluations == 0, "vertical scroll evaluated row bodies")
    #expect(harness.probe.naturalMinWidthMeasurements == 0, "vertical scroll re-measured NaturalMinWidth")
    #expect(harness.probe.gripFrameWrites == 0, "vertical scroll wrote grip frames")

    // 2. 20 horizontal-only scroll steps (x: 0 -> 280, y: 0).
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.stabilize()
    harness.probe.reset()
    for step in 1...20 {
        harness.scroll(to: NSPoint(x: CGFloat(step) * 14, y: 0), in: scrollView)
    }
    logSnapshot("2. Horizontal 20 steps (x: 0->280)")
    #expect(scrollView.documentVisibleRect.minX >= 240, "horizontal scroll moved: \(scrollView.documentVisibleRect.minX)")
    #expect(harness.probe.browsingBodyEvaluations == 0, "horizontal scroll evaluated ListsBrowsingView.body")
    #expect(harness.probe.rowBodyEvaluations == 0, "horizontal scroll evaluated row bodies")
    #expect(harness.probe.gripFrameWrites == 0, "horizontal scroll wrote grip frames")
    #expect(harness.probe.naturalMinWidthMeasurements == 0, "horizontal scroll re-measured NaturalMinWidth")

    // 3. 20 diagonal 2D scroll steps (x: 0 -> 280, y: 0 -> 360).
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.stabilize()
    harness.probe.reset()
    for step in 1...20 {
        harness.scroll(to: NSPoint(x: CGFloat(step) * 14, y: CGFloat(step) * 18), in: scrollView)
    }
    logSnapshot("3. Diagonal 2D 20 steps (x: 0->280, y: 0->360)")
    #expect(scrollView.documentVisibleRect.minX >= 240 && scrollView.documentVisibleRect.minY >= 300)
    #expect(harness.probe.browsingBodyEvaluations == 0, "diagonal scroll evaluated ListsBrowsingView.body")
    #expect(harness.probe.rowBodyEvaluations == 0, "diagonal scroll evaluated row bodies")
    #expect(harness.probe.gripFrameWrites == 0, "diagonal scroll wrote grip frames")
    #expect(harness.probe.naturalMinWidthMeasurements == 0, "diagonal scroll re-measured NaturalMinWidth")

    // 4. 20 horizontal scroll steps in Edit mode (grips shown) + pinned grip hit-test check at x = 200.
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.send(.editMenuItemChosen)
    #expect(harness.model.isEditing, "edit mode active")
    harness.pump(0.30)
    harness.stabilize()
    let inboxGripAtZero = try #require(
        harness.geometry.gripFrames(in: .leftToRight)[BuiltInTaskViews.inbox],
        "Inbox reported a grip frame at x = 0 in edit mode"
    )
    let areaGripAtZero = try #require(
        harness.geometry.gripFrames(in: .leftToRight)[areaID],
        "Area row reported a grip frame at x = 0 in edit mode"
    )
    #expect(inboxGripAtZero.maxX <= 392, "Inbox grip pinned within viewport at x = 0: \(inboxGripAtZero)")
    #expect(areaGripAtZero.maxX <= 392, "Area grip pinned within viewport at x = 0: \(areaGripAtZero)")
    #expect(
        abs(areaGripAtZero.midX - inboxGripAtZero.midX) <= 1,
        "Area grip \(areaGripAtZero) should align with pinned Inbox grip \(inboxGripAtZero)"
    )

    harness.probe.reset()
    for step in 1...20 {
        harness.scroll(to: NSPoint(x: CGFloat(step) * 14, y: 0), in: scrollView)
    }
    logSnapshot("4. Edit-mode horizontal 20 steps (x: 0->280)")
    #expect(scrollView.documentVisibleRect.minX >= 240)
    #expect(harness.probe.browsingBodyEvaluations == 0, "edit-mode horizontal scroll evaluated ListsBrowsingView.body")
    #expect(harness.probe.rowBodyEvaluations == 0, "edit-mode horizontal scroll evaluated row bodies")
    #expect(harness.probe.gripFrameWrites == 0, "edit-mode horizontal scroll wrote grip frames")
    #expect(harness.probe.naturalMinWidthMeasurements == 0, "edit-mode horizontal scroll re-measured NaturalMinWidth")

    // Verify immediate grip drag hit-testing at the pinned grip's visual position after scrolling sideways to x = 200.
    harness.scroll(to: NSPoint(x: 200, y: 0), in: scrollView)
    harness.pump(0.03)
    #expect(
        abs(harness.geometry.sidewaysOffset - 200) <= 2,
        "geometry.sidewaysOffset tracked horizontal scroll to 200: \(harness.geometry.sidewaysOffset)"
    )
    let entries = ListsBrowsingDrag.entries(of: harness.model.browsing.items)
    let gripsAt200 = harness.geometry.gripFrames(in: .leftToRight)
    let inboxGripAt200 = try #require(gripsAt200[BuiltInTaskViews.inbox], "Inbox grip available at x = 200")
    #expect(
        abs(inboxGripAt200.midX - (inboxGripAtZero.midX + harness.geometry.sidewaysOffset)) <= 1,
        "pinned Inbox grip \(inboxGripAt200) did not follow sidewaysOffset \(harness.geometry.sidewaysOffset) from \(inboxGripAtZero)"
    )
    let canDragPinnedGrip = ListsBrowsingDrag.isInGripTarget(
        CGPoint(x: inboxGripAt200.midX, y: inboxGripAt200.midY),
        among: entries,
        frames: harness.geometry.frames,
        gripFrames: gripsAt200,
        layoutDirection: .leftToRight,
        minimumTarget: .size.target.minimum
    )
    #expect(canDragPinnedGrip, "immediate grip drag failed at pinned grip \(inboxGripAt200) after scrolling to x = 200")

    let canDragRowBody = ListsBrowsingDrag.isInGripTarget(
        CGPoint(x: inboxGripAt200.minX - 60, y: inboxGripAt200.midY),
        among: entries,
        frames: harness.geometry.frames,
        gripFrames: gripsAt200,
        layoutDirection: .leftToRight,
        minimumTarget: .size.target.minimum
    )
    #expect(!canDragRowBody, "row body left of pinned grip falsely started immediate drag at x = 200")

    let areaGripAt200 = try #require(gripsAt200[areaID], "Area grip available at x = 200")
    #expect(
        abs(areaGripAt200.midX - (areaGripAtZero.midX + harness.geometry.sidewaysOffset)) <= 1,
        "pinned Area grip \(areaGripAt200) did not follow sidewaysOffset \(harness.geometry.sidewaysOffset) from \(areaGripAtZero)"
    )
    let canDragPinnedAreaGrip = ListsBrowsingDrag.isInGripTarget(
        CGPoint(x: areaGripAt200.midX, y: areaGripAt200.midY),
        among: entries,
        frames: harness.geometry.frames,
        gripFrames: gripsAt200,
        layoutDirection: .leftToRight,
        minimumTarget: .size.target.minimum
    )
    #expect(canDragPinnedAreaGrip, "immediate grip drag failed at pinned area grip \(areaGripAt200) after scrolling to x = 200")

    // Deepest level-12 row also reports a valid pinned grip at x = 200.
    let deepestGripAt200 = try #require(gripsAt200[deepestID], "deepest level-12 row has a grip at x = 200")
    let canDragDeepestGrip = ListsBrowsingDrag.isInGripTarget(
        CGPoint(x: deepestGripAt200.midX, y: deepestGripAt200.midY),
        among: entries,
        frames: harness.geometry.frames,
        gripFrames: gripsAt200,
        layoutDirection: .leftToRight,
        minimumTarget: .size.target.minimum
    )
    #expect(canDragDeepestGrip, "immediate grip drag failed on deepest level-12 row at x = 200: \(deepestGripAt200)")

    // 5. After inserting and committing a new list, steady-state scrolling returns to zero body/row/width/grip churn.
    harness.send(.doneButtonTapped)
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.send(.newListMenuItemChosen(in: nil))
    harness.send(.titleFieldChanged("Inserted"))
    harness.send(.titleFieldSubmitted)
    // Wait past the insertion reveal settle window so completion clears active insertion state.
    for _ in 0..<20 {
        harness.pump(0.05)
    }
    harness.scroll(to: NSPoint(x: 0, y: 0), in: scrollView)
    harness.stabilize()
    harness.probe.reset()
    for step in 1...20 {
        harness.scroll(to: NSPoint(x: CGFloat(step) * 14, y: CGFloat(step) * 18), in: scrollView)
    }
    logSnapshot("5. Post-insertion steady-state diagonal 20 steps")
    #expect(scrollView.documentVisibleRect.minX >= 240 && scrollView.documentVisibleRect.minY >= 300)
    #expect(harness.probe.browsingBodyEvaluations == 0, "post-insertion scroll evaluated ListsBrowsingView.body")
    #expect(harness.probe.rowBodyEvaluations == 0, "post-insertion scroll evaluated row bodies")
    #expect(harness.probe.gripFrameWrites == 0, "post-insertion scroll wrote grip frames")
    #expect(harness.probe.naturalMinWidthMeasurements == 0, "post-insertion scroll re-measured NaturalMinWidth")
    }
}

private final class FrameRecorder: @unchecked Sendable {
    private var frames: [String: CGRect] = [:]

    subscript(name: String) -> CGRect? { frames[name] }

    func record(_ name: String, _ frame: CGRect) {
        frames[name] = frame
    }
}

private extension View {
    func recordingGlobalFrame(_ name: String, in recorder: FrameRecorder) -> some View {
        onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            recorder.record(name, $0)
        }
    }
}

@MainActor
private func hostForLayout<Content: View>(_ view: Content) {
    #if canImport(AppKit)
    let window = NSWindow(
        contentRect: NSRect(x: -20_000, y: -20_000, width: 320, height: 320),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.orderFront(nil)
    defer {
        window.makeFirstResponder(nil)
        window.close()
    }
    for _ in 0..<3 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    #elseif canImport(UIKit)
    let controller = UIHostingController(rootView: view)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 320))
    window.rootViewController = controller
    window.makeKeyAndVisible()
    defer { window.isHidden = true }
    for _ in 0..<3 {
        controller.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    #endif
}

@MainActor
@Test func listRowPinsTrailingRTLAndOutsideScrollView() throws {
    let rtl = FrameRecorder()
    hostForLayout(
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: 0) {
                WestronUI.ListRow(level: 0, action: {}) {
                    Text("Work")
                } leading: {
                    Icon(.briefcase)
                } trailing: {
                    Text("9").recordingGlobalFrame("trailing", in: rtl)
                }
                WestronUI.ListRow(level: 5, action: {}) {
                    Text("A deeply nested project list with a very long title that overflows the viewport")
                } leading: {
                    Icon(.folder)
                }
            }
            .listRowPinsTrailing()
        }
        .recordingGlobalFrame("viewport", in: rtl)
        .frame(width: 280, height: 200)
        .environment(\.layoutDirection, .rightToLeft)
    )

    let viewport = try #require(rtl["viewport"])
    let trailing = try #require(rtl["trailing"])
    let pad = CGFloat(Westron.Dimension.space150)
    #expect(
        abs(trailing.minX - (viewport.minX + pad)) < 1.5,
        "RTL trailing \(trailing) viewport \(viewport)"
    )

    let outside = FrameRecorder()
    hostForLayout(
        WestronUI.ListRow(action: {}) {
            Text("Work")
        } trailing: {
            Text("9").recordingGlobalFrame("trailing", in: outside)
        }
        .listRowPinsTrailing()
        .frame(width: 320)
    )

    let outsideTrailing = try #require(outside["trailing"])
    #expect(abs(outsideTrailing.maxX - (320 - pad)) < 1.5, "\(outsideTrailing)")
}
