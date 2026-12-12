// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingViewTests.swift
import AppKit
import FeatureModule
import Observation
import SwiftUI
import TaskViewListFeature
import Testing
import TodoCore
@testable import TodoAppleUI

private func makeBrowsingStore() throws -> Store {
    try Store.openInMemory(device: Store.newDeviceID(), now: { 0 })
}

private let browsingDay = DeviceDay(day: try! Day("2026-12-12"), began: 0)
private let browsingPhone = WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)

/// `ListsBrowsingView` renders populated trees (built-ins, named and unnamed areas, nested folders, collapsed
/// branches, selection, and a problem status line) in both light and dark color schemes without crashing or empty output.
@MainActor
@Test func listsBrowsingViewRendersInLightAndDarkThemes() throws {
    let store = try makeBrowsingStore()
    try store.createTask(NewTask(title: "Inbox item"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    _ = try store.createView(NewTaskView(title: "Design system", parent: projects, color: .violet, icon: "wrench"))
    let archive = try store.createView(NewTaskView(title: "Archive", parent: work, color: .green, icon: "hourglass"))
    _ = try store.createView(NewTaskView(title: "2025 Q4", parent: archive, color: .green, icon: "list"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    _ = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    _ = module.send(.action(.disclosureTapped(archive)))

    for scheme in [ColorScheme.light, ColorScheme.dark] {
        let view = ListsBrowsingView(
            browsing: module.model.browsing,
            problem: "The change could not be saved, so nothing was written.",
            send: { _ in }
        )
        .frame(width: 392, height: 844)
        .environment(\.colorScheme, scheme)

        let renderer = ImageRenderer(content: view)
        let image = try #require(renderer.cgImage, "ListsBrowsingView produced no image in \(scheme)")
        #expect(image.width > 0 && image.height > 0)
    }
}

/// `ListsScreen` mounts cleanly across browsing, editing, renaming, and empty states.
@MainActor
@Test func listsScreenRendersAcrossBrowsingAndFallbackStates() throws {
    let store = try makeBrowsingStore()
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )

    func render(_ model: TaskViewList.Model) throws {
        let renderer = ImageRenderer(content: ListsScreen(model: model, send: { _ in }).frame(width: 392, height: 844))
        let image = try #require(renderer.cgImage)
        #expect(image.width > 0 && image.height > 0)
    }

    // 1. Non-empty browsing (WestronUI path)
    #expect(!module.model.rows.isEmpty && !module.model.isEditing && module.model.renaming == nil)
    try render(module.model)

    // 2. Edit mode (legacy fallback)
    _ = module.send(.action(.editMenuItemChosen))
    #expect(module.model.isEditing)
    try render(module.model)

    // 3. Inline rename (legacy fallback)
    _ = module.send(.action(.doneButtonTapped))
    _ = module.send(.action(.renameMenuItemChosen(BuiltInTaskViews.inbox)))
    #expect(module.model.renaming == BuiltInTaskViews.inbox)
    try render(module.model)
}

/// Mounting `ListsBrowsingView` over a 1,000-level deep unfolded chain lays out without stack recursion or crash
/// (`docs/style.md`, "No recursion over data-shaped depth").
@MainActor
@Test func listsBrowsingViewLaysOutAThousandDeepChainWithoutRecursion() throws {
    let store = try makeBrowsingStore()
    var parent: ViewID?
    for depth in 0..<1_000 {
        parent = try store.createView(NewTaskView(title: "d\(depth)", parent: parent))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let hosting = NSHostingView(
        rootView: ListsBrowsingView(browsing: module.model.browsing, problem: nil, send: { _ in })
    )
    hosting.frame = NSRect(x: 0, y: 0, width: 392, height: 844)
    hosting.layoutSubtreeIfNeeded()
    #expect(hosting.bounds.width == 392 && hosting.bounds.height == 844)
}

/// Choosing `New list` while browsing a tree taller than the viewport mounts `ListsTree` and scrolls the newly opened
/// `TitleField` into view rather than leaving the scroll view at `y = 0`.
@MainActor
@Test func listsScreenScrollsToNewListFieldWhenTransitioningFromBrowsing() throws {
    let store = try makeBrowsingStore()
    for index in 1...25 {
        _ = try store.createView(NewTaskView(title: "List \(index)"))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module)
    defer { harness.close() }

    #expect(!harness.model.isEditing && harness.model.renaming == nil, "starts in browsing mode")
    harness.send(.newListMenuItemChosen(in: nil))
    #expect(harness.model.renaming != nil, "new list opens inline rename")

    // Pump layout and runloop so ListsTree mounts, reads viewport geometry, and executes ScrollViewProxy.scrollTo.
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "ListsTree mounted an NSScrollView")
    #expect(
        scrollView.documentVisibleRect.minY > 0,
        "ListsTree stayed at y = \(scrollView.documentVisibleRect.minY) instead of scrolling to the new list's field"
    )
}

@MainActor @Observable private final class ListsScreenScrollHarness {
    private let module: TaskViewList
    private(set) var model: TaskViewList.Model
    @ObservationIgnored private let window: NSWindow

    init(module: TaskViewList) {
        self.module = module
        self.model = module.model
        window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: 392, height: 400),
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

    func pump() {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    func close() {
        window.close()
    }

    func enclosingScrollView() -> NSScrollView? {
        guard let root = window.contentView else { return nil }
        return findScrollView(in: root)
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) { return found }
        }
        return nil
    }

    private struct HarnessView: View {
        let harness: ListsScreenScrollHarness

        var body: some View {
            ListsScreen(model: harness.model, send: harness.send)
                .frame(width: 392, height: 400)
        }
    }
}
