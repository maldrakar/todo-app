// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingViewTests.swift
import AppKit
import FeatureModule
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
