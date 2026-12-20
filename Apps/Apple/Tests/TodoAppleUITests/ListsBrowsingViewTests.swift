// Apps/Apple/Tests/TodoAppleUITests/ListsBrowsingViewTests.swift
import AppKit
import FeatureModule
import Observation
import SwiftUI
import TaskViewListFeature
import Testing
import TodoCore
import WestronUI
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
            send: { _ in }
        )
        .frame(width: 392, height: 844)
        .environment(\.colorScheme, scheme)

        let renderer = ImageRenderer(content: view)
        let image = try #require(renderer.cgImage, "ListsBrowsingView produced no image in \(scheme)")
        #expect(image.width > 0 && image.height > 0)
    }
}

/// `ListsScreen` mounts cleanly across browsing, editing, renaming a list and an area, a refused name and empty states,
/// in light and dark.
@MainActor
@Test func listsScreenRendersAcrossBrowsingEditingAndRenamingStates() throws {
    let store = try makeBrowsingStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    _ = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )

    func render(_ model: TaskViewList.Model) throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = ListsScreen(model: model, send: { _ in })
                .frame(width: 392, height: 844)
                .environment(\.colorScheme, scheme)
            let image = try #require(ImageRenderer(content: view).cgImage)
            #expect(image.width > 0 && image.height > 0)
        }
    }

    // 1. Non-empty browsing
    #expect(!module.model.browsing.items.isEmpty && !module.model.isEditing && module.model.renaming == nil)
    try render(module.model)

    // 2. Edit mode: grips, area rows, Done and "+"
    _ = module.send(.action(.editMenuItemChosen))
    #expect(module.model.isEditing)
    try render(module.model)

    // 3. A list's field in edit mode, and its refusal under it
    _ = module.send(.action(.rowSelected(BuiltInTaskViews.inbox)))
    #expect(module.model.renaming == BuiltInTaskViews.inbox)
    try render(module.model)
    _ = module.send(.action(.titleFieldChanged("")))
    _ = module.send(.action(.titleFieldSubmitted))
    #expect(module.model.problem != nil && module.model.browsing.problem == nil)
    try render(module.model)

    // 4. An area's field, named and empty
    _ = module.send(.action(.titleFieldCancelled))
    _ = module.send(.action(.rowSelected(work)))
    #expect(module.model.renaming == work)
    try render(module.model)
    _ = module.send(.action(.titleFieldChanged("")))
    try render(module.model)

    // 5. Inline rename while browsing
    _ = module.send(.action(.titleFieldSubmitted))
    _ = module.send(.action(.doneButtonTapped))
    _ = module.send(.action(.renameMenuItemChosen(BuiltInTaskViews.inbox)))
    #expect(!module.model.isEditing && module.model.renaming == BuiltInTaskViews.inbox)
    try render(module.model)
}

/// Once every view is deleted, the built-ins too, `ListsScreen` draws `ListsBrowsingView`'s westron empty state in
/// light and dark (westron's `patterns/empty-state.md`): the tile, the words and the button stand in the middle of the
/// screen, on the canvas, where no tree row is. Its button sends the model's action, which makes a list and opens its
/// name field, and the screen moves to the tree with the field in its scroll view.
extension TypingInAWindow {
@Test func listsScreenDrawsTheEmptyStateAndItsNewListButtonMakesAList() throws {
    let store = try makeBrowsingStore()
    for id in [
        BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, BuiltInTaskViews.logbook,
        BuiltInTaskViews.trash,
    ] {
        try store.delete(view: id)
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let empty = try #require(module.model.browsing.empty, "no view is left")

    for scheme in [ColorScheme.light, ColorScheme.dark] {
        let view = ListsScreen(model: module.model, send: { _ in })
            .frame(width: 392, height: 844)
            .environment(\.colorScheme, scheme)
        let image = try #require(ImageRenderer(content: view).cgImage, "the empty state produced no image in \(scheme)")
        let middle = inkedPixels(in: image, rows: 300..<550)
        let top = inkedPixels(in: image, rows: 0..<150)
        #expect(middle > 500, "the empty state stands in the middle of the screen in \(scheme): \(middle) pixels")
        #expect(top == 0, "no tree row stands at the top in \(scheme): \(top) pixels")
    }

    let harness = ListsScreenScrollHarness(module: module, height: 844)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }
    harness.send(empty.action)
    #expect(harness.model.browsing.empty == nil)
    #expect(harness.model.browsing.items.count == 1)
    #expect(harness.model.renaming == harness.model.browsing.items.first?.id, "the new list's name field opens")
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(harness.enclosingScrollView() != nil, "the tree mounted its scroll view")
}
}

/// The empty state stands without a scroll view where the screen has room for it, and scrolls where it is taller than
/// the room, as at the accessibility text sizes on iOS (exercised on macOS by a short window, since macOS does not scale
/// fonts with `dynamicTypeSize`), so that no word is clipped.
@MainActor
@Test func listsEmptyStateScrollsOnlyWhereItIsTallerThanTheScreen() throws {
    let store = try makeBrowsingStore()
    for id in [
        BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, BuiltInTaskViews.logbook,
        BuiltInTaskViews.trash,
    ] {
        try store.delete(view: id)
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    #expect(module.model.browsing.empty != nil, "no view is left")

    func scrollView(height: CGFloat) -> NSScrollView? {
        let harness = ListsScreenScrollHarness(module: module, height: height)
        defer { harness.close() }
        for _ in 0..<10 {
            harness.pump()
        }
        return harness.enclosingScrollView()
    }

    #expect(scrollView(height: 844) == nil, "the empty state fits the screen and does not scroll")
    let short = try #require(scrollView(height: 120), "the empty state taller than the screen scrolls")
    let document = try #require(short.documentView, "NSScrollView has a documentView")
    #expect(document.frame.height > 120, "the scroll document holds the whole empty state: \(document.frame.height)")
}

/// How many pixels of the rows (and optional columns) of an image differ from its top-left pixel, the screen's ground,
/// by more than `threshold` in any RGB channel: what is drawn on the ground there.
private func inkedPixels(
    in image: CGImage, rows: Range<Int>, columns: Range<Int>? = nil, threshold: Int = 42
) -> Int {
    let width = image.width
    let height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    let ground = Array(bytes[0..<3])
    let xRange = (columns ?? 0..<width).clamped(to: 0..<width)
    var inked = 0
    for y in rows.clamped(to: 0..<height) {
        for x in xRange {
            let pixel = (y * width + x) * 4
            if (0..<3).contains(where: { abs(Int(bytes[pixel + $0]) - Int(ground[$0])) > threshold }) { inked += 1 }
        }
    }
    return inked
}

/// Total RGB channel deviation from the image's top-left ground pixel across `rows` and optional `columns`, used to
/// measure continuous opacity/clip interpolation of pure SwiftUI strokes across live animation frames (#299).
private func inkEnergy(in image: CGImage, rows: Range<Int>, columns: Range<Int>? = nil) -> Int {
    let width = image.width
    let height = image.height
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    bytes.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    let ground = Array(bytes[0..<3])
    let xRange = (columns ?? 0..<width).clamped(to: 0..<width)
    var energy = 0
    for y in rows.clamped(to: 0..<height) {
        for x in xRange {
            let pixel = (y * width + x) * 4
            energy += abs(Int(bytes[pixel]) - Int(ground[0]))
                + abs(Int(bytes[pixel + 1]) - Int(ground[1]))
                + abs(Int(bytes[pixel + 2]) - Int(ground[2]))
        }
    }
    return energy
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
        rootView: ListsBrowsingView(browsing: module.model.browsing, send: { _ in })
    )
    hosting.frame = NSRect(x: 0, y: 0, width: 392, height: 844)
    hosting.layoutSubtreeIfNeeded()
    #expect(hosting.bounds.width == 392 && hosting.bounds.height == 844)

    // In edit mode, every row with its grip and the drag's frames, the tree still recurses over no depth.
    _ = module.send(.action(.editMenuItemChosen))
    hosting.rootView = ListsBrowsingView(browsing: module.model.browsing, send: { _ in })
    hosting.layoutSubtreeIfNeeded()
    #expect(module.model.browsing.dragsRows)
}

/// Under `.listRowPinsTrailing()`, a shallow tree keeps the horizontal scroll document at the 392 pt viewport width,
/// while a deep unfolded chain with a long title widens the horizontal scroll document beyond 392 pt.
@MainActor
@Test func listsBrowsingViewWidensHorizontalScrollDocumentOnlyForDeepChains() throws {
    func documentWidth(for module: TaskViewList) throws -> CGFloat {
        let harness = ListsScreenScrollHarness(module: module, height: 844)
        defer { harness.close() }
        for _ in 0..<10 {
            harness.pump()
        }
        let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
        let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
        return document.frame.width
    }

    // Shallow tree (default built-ins): stays at viewport width (392 pt).
    let shallowStore = try makeBrowsingStore()
    let shallowModule = try TaskViewList(
        store: shallowStore, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let shallowWidth = try documentWidth(for: shallowModule)
    #expect(abs(shallowWidth - 392) <= 1, "shallow tree widened scroll document to \(shallowWidth) pt")

    // Deep unfolded chain (depth 12 with a long title): widens scroll document well beyond 392 pt, stays wide when
    // selection changes, and shrinks back to 392 pt when collapsed.
    let deepStore = try makeBrowsingStore()
    var rootBranch: ViewID?
    var parent: ViewID?
    for depth in 0..<12 {
        let title = depth == 11 ? "Deeply nested project list with a very long title" : "Branch \(depth)"
        let id = try deepStore.createView(NewTaskView(title: title, parent: parent))
        if depth == 0 { rootBranch = id }
        parent = id
    }
    let deepModule = try TaskViewList(
        store: deepStore, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let deepHarness = ListsScreenScrollHarness(module: deepModule, height: 844)
    defer { deepHarness.close() }
    func currentDocumentWidth() throws -> CGFloat {
        for _ in 0..<10 {
            deepHarness.pump()
        }
        let scrollView = try #require(deepHarness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
        let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
        return document.frame.width
    }

    let deepWidth = try currentDocumentWidth()
    #expect(deepWidth > 392 + 100, "deep unfolded chain did not widen scroll document beyond 392 pt: \(deepWidth)")

    // Selecting another row keeps the wide chain widened.
    deepHarness.send(.rowSelected(BuiltInTaskViews.today))
    let widthAfterSelect = try currentDocumentWidth()
    #expect(widthAfterSelect > 392 + 100, "deep chain lost horizontal width after selection: \(widthAfterSelect)")

    // Collapsing the root branch shrinks the document width back to 392 pt.
    let branchID = try #require(rootBranch)
    deepHarness.send(.disclosureTapped(branchID))
    let widthAfterCollapse = try currentDocumentWidth()
    #expect(abs(widthAfterCollapse - 392) <= 1, "collapsed tree stayed wide at \(widthAfterCollapse) pt")
}

/// Selecting a row or otherwise mutating `browsing.items` on a wide unfolded tree preserves the horizontal scroll
/// offset rather than snapping back to `x = 0`.
@MainActor
@Test func listsBrowsingViewPreservesHorizontalScrollOffsetAcrossBrowsingItemsMutation() throws {
    let store = try makeBrowsingStore()
    var parent: ViewID?
    for depth in 0..<12 {
        let title = depth == 11 ? "Deeply nested project list with a very long title" : "Branch \(depth)"
        parent = try store.createView(NewTaskView(title: title, parent: parent))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 844)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(document.frame.width > 392 + 100, "deep unfolded chain widened scroll document: \(document.frame.width)")

    scrollView.contentView.scroll(to: NSPoint(x: 120, y: scrollView.documentVisibleRect.minY))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    #expect(
        abs(scrollView.documentVisibleRect.minX - 120) <= 1,
        "scroll view did not hold initial horizontal offset: \(scrollView.documentVisibleRect.minX)"
    )

    let itemsBefore = harness.model.browsing.items
    harness.send(.rowSelected(BuiltInTaskViews.today))
    #expect(harness.model.browsing.items != itemsBefore, "selection mutated browsing.items")

    for _ in 0..<10 {
        harness.pump()
    }

    #expect(
        abs(scrollView.documentVisibleRect.minX - 120) <= 1,
        "horizontal scroll offset snapped to \(scrollView.documentVisibleRect.minX) pt after browsing.items mutated"
    )
}

/// Narrowing the viewport from landscape (`730 pt`) to portrait (`392 pt`) on a shallow tree shrinks the horizontal
/// scroll document back to `392 pt` instead of leaving blank overhang.
@MainActor
@Test func listsBrowsingViewShrinksShallowTreeWhenViewportNarrows() throws {
    let store = try makeBrowsingStore()
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 730, height: 844)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(abs(document.frame.width - 730) <= 1, "shallow tree at 730 pt had document width \(document.frame.width)")

    harness.resize(width: 392)
    for _ in 0..<10 {
        harness.pump()
    }

    #expect(
        abs(document.frame.width - 392) <= 1,
        "shallow tree stayed wide at \(document.frame.width) pt after viewport narrowed to 392 pt"
    )
}

/// Shrinking a row's rendered natural width without changing `browsing.items` (on iOS, lowering Dynamic Type from
/// `.xxxLarge` to `.large`; exercised on macOS via `.fontWidth(.expanded)` → `.standard`, since macOS does not scale
/// fonts with `dynamicTypeSize`) shrinks a tree that fits at the smaller width back to the `392 pt` viewport width.
@MainActor
@Test func listsBrowsingViewShrinksTreeWhenRowNaturalWidthDecreases() throws {
    let store = try makeBrowsingStore()
    var parent: ViewID?
    for depth in 0..<5 {
        let title = depth == 4 ? "Quarterly roadmap planning" : "Branch \(depth)"
        parent = try store.createView(NewTaskView(title: title, parent: parent))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 844, fontWidth: .expanded)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(
        document.frame.width > 392 + 10,
        "medium tree did not exceed 392 pt at .expanded font width: \(document.frame.width)"
    )

    let itemsBefore = harness.model.browsing.items
    harness.setFontWidth(.standard)
    #expect(harness.model.browsing.items == itemsBefore)
    for _ in 0..<10 {
        harness.pump()
    }

    #expect(
        abs(document.frame.width - 392) <= 1,
        "tree stayed wide at \(document.frame.width) pt after row natural width shrank"
    )
}

/// Switching Dynamic Type into an accessibility size disables horizontal widening so titles wrap to the viewport width,
/// and returning to `.large` re-widens the deep chain cleanly.
@MainActor
@Test func listsBrowsingViewDisablesAndRestoresWideningAcrossAccessibilityDynamicType() throws {
    let store = try makeBrowsingStore()
    var parent: ViewID?
    for depth in 0..<12 {
        let title = depth == 11 ? "Deeply nested project list with a very long title" : "Branch \(depth)"
        parent = try store.createView(NewTaskView(title: title, parent: parent))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 844, dynamicTypeSize: .large)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(document.frame.width > 392 + 100, "deep chain widened at .large: \(document.frame.width)")

    harness.setDynamicTypeSize(.accessibility1)
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        abs(document.frame.width - 392) <= 1,
        "accessibility size did not disable widening: \(document.frame.width)"
    )

    harness.setDynamicTypeSize(.large)
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        document.frame.width > 392 + 100,
        "deep chain did not re-widen after returning to .large: \(document.frame.width)"
    )
}

/// Choosing `New list` while browsing a tree taller than the viewport opens the new list's westron name field at the end
/// of the tree and scrolls it into view rather than leaving the scroll view at `y = 0`; `New area` from edit mode's "+"
/// does the same with the new area's field.
extension TypingInAWindow {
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

    // Pump layout and runloop so the field mounts, reads viewport geometry, and executes ScrollViewProxy.scrollTo.
    for _ in 0..<10 {
        harness.pump()
    }

    let scrollView = try #require(harness.enclosingScrollView(), "the tree mounted an NSScrollView")
    #expect(
        scrollView.documentVisibleRect.minY > 0,
        "the tree stayed at y = \(scrollView.documentVisibleRect.minY) instead of scrolling to the new list's field"
    )
    #expect(harness.textField(placeholder: "List name") != nil, "the new list's westron field is drawn")

    harness.send(.titleFieldSubmitted)
    harness.send(.editMenuItemChosen)
    for _ in 0..<10 {
        harness.pump()
    }
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    #expect(scrollView.documentVisibleRect.minY <= 1, "the tree is back at its top; this is the setup")
    harness.send(.newAreaMenuItemChosen)
    for _ in 0..<10 {
        harness.pump()
    }
    let afterArea = try #require(harness.enclosingScrollView(), "the tree keeps an NSScrollView")
    #expect(
        afterArea.documentVisibleRect.minY > 0,
        "the tree stayed at y = \(afterArea.documentVisibleRect.minY) instead of scrolling to the new area's field"
    )
    #expect(harness.textField(placeholder: "AREA") != nil, "the new area's westron field is drawn")
}

/// In a tree a deep branch widens past the screen, a shallow list's name field stays inside the screen instead of
/// stretching to the tree's width, and a deep list's field, which its indent pushes past the screen's edge, is scrolled
/// sideways into sight as it opens.
@MainActor
@Test func listsNameFieldsStayInSightInATreeWiderThanTheScreen() throws {
    let store = try makeBrowsingStore()
    var parent: ViewID?
    for depth in 0..<16 {
        let title = depth == 15 ? "Deeply nested project list with a very long title" : "Branch \(depth)"
        parent = try store.createView(NewTaskView(title: title, parent: parent))
    }
    let deepest = try #require(parent)
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 400)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    harness.send(.renameMenuItemChosen(deepest))
    for _ in 0..<10 {
        harness.pump()
    }
    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(document.frame.width > 392 + 100, "the deepest list's field widened the tree to \(document.frame.width)")
    let deep = try #require(harness.textField(placeholder: "List name"), "the deepest list's field is drawn")
    let deepFrame = deep.convert(deep.bounds, to: nil)
    #expect(
        deepFrame.minX >= -1 && deepFrame.maxX <= 392 + 1,
        "the deepest list's field stands at \(deepFrame.minX)...\(deepFrame.maxX) pt, out of the 392 pt screen"
    )

    harness.send(.titleFieldCancelled)
    harness.send(.renameMenuItemChosen(BuiltInTaskViews.inbox))
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(document.frame.width > 392 + 100, "the tree is still wider than the screen; this is the setup")
    let shallow = try #require(harness.textField(placeholder: "List name"), "Inbox's field is drawn")
    let shallowFrame = shallow.convert(shallow.bounds, to: nil)
    #expect(
        shallowFrame.minX >= -1 && shallowFrame.maxX <= 392 + 1,
        "Inbox's field stands at \(shallowFrame.minX)...\(shallowFrame.maxX) pt, out of the 392 pt screen"
    )
}

/// Shrinking the viewport height while renaming (as when the iOS software keyboard slides up) does NOT re-scroll an
/// upper row that remains uncovered in the shrunk viewport, DOES scroll a lower-half row that becomes covered by the
/// shrunk viewport, does not re-scroll when the viewport grows back, and still scrolls a newly added list at the end
/// of a long tree into sight (#287).
@MainActor
@Test func listsBrowsingViewHandlesKeyboardViewportShrinkForUpperAndLowerRows() throws {
    let store = try makeBrowsingStore()
    var listIDs: [ViewID] = []
    for index in 1...40 {
        listIDs.append(try store.createView(NewTaskView(title: "List \(index)")))
    }
    let upperRow = listIDs[1] // List 2: near top of screen, stays uncovered at height 350
    let lowerRow = listIDs[11] // List 12: visible in 700 pt viewport, covered when height shrinks to 350 pt
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }
    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")

    // 1. Upper visible row: shrinking viewport height keeps it uncovered and must NOT scroll.
    harness.send(.renameMenuItemChosen(upperRow))
    for _ in 0..<10 {
        harness.pump()
    }
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 40))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    #expect(abs(scrollView.documentVisibleRect.minY - 40) <= 1, "scroll view held upper-row setup offset")

    harness.resize(height: 350)
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        abs(scrollView.documentVisibleRect.minY - 40) <= 1,
        "viewport height shrink re-scrolled uncovered upper row from 40 to \(scrollView.documentVisibleRect.minY)"
    )
    #expect(harness.textField(placeholder: "List name") != nil, "upper row field stayed open across height shrink")

    // 2. Lower-half row: visible at 700 pt, covered when height shrinks to 350 pt → MUST scroll into sight.
    harness.send(.titleFieldCancelled)
    harness.resize(height: 700)
    for _ in 0..<10 {
        harness.pump()
    }
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    #expect(scrollView.documentVisibleRect.minY <= 1, "back at top before lower-row rename")

    harness.send(.renameMenuItemChosen(lowerRow))
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        scrollView.documentVisibleRect.minY <= 1,
        "lower row was already visible at full 700 pt height: y = \(scrollView.documentVisibleRect.minY)"
    )

    harness.resize(height: 350)
    for _ in 0..<10 {
        harness.pump()
    }
    let scrolledAfterKeyboard = scrollView.documentVisibleRect.minY
    #expect(
        scrolledAfterKeyboard > 0,
        "viewport height shrink left lower-half renaming row covered at y = \(scrolledAfterKeyboard)"
    )

    // Growing viewport height back (keyboard closing) must not jump the scroll offset.
    harness.resize(height: 700)
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        abs(scrollView.documentVisibleRect.minY - scrolledAfterKeyboard) <= 1,
        "viewport height growth re-scrolled from \(scrolledAfterKeyboard) to \(scrollView.documentVisibleRect.minY)"
    )

    // 3. Cancel and add a new list at the end of the long tree: reveal resets and scrolls to the bottom row.
    harness.send(.titleFieldCancelled)
    scrollView.contentView.scroll(to: .zero)
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    harness.send(.newListMenuItemChosen(in: nil))
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(
        scrollView.documentVisibleRect.minY > 0,
        "new list at the end of a long tree did not scroll into sight: y = \(scrollView.documentVisibleRect.minY)"
    )
    #expect(harness.textField(placeholder: "List name") != nil)
}

/// In a tall 50-row tree strictly taller than the viewport, scrolled partway down, renaming a row in the lower half
/// of the visible window and shrinking the viewport height (as when the software keyboard rises over a tall tree whose
/// content size does not shrink with the viewport) still scrolls further down to keep the open field in sight (#287).
@MainActor
@Test func listsBrowsingViewRevealsLowerRowInTallTreeScrolledMidwayOnKeyboardShrink() throws {
    let store = try makeBrowsingStore()
    var listIDs: [ViewID] = []
    for index in 1...50 {
        listIDs.append(try store.createView(NewTaskView(title: "Tall list \(index)")))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }
    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(document.frame.height > 1_200, "50-row tree must exceed 700 pt viewport height: \(document.frame.height)")

    // Scroll midway down the tall tree, then rename a row visible in the lower half of the 700 pt window.
    scrollView.contentView.scroll(to: NSPoint(x: 0, y: 300))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    harness.pump()
    let initialScrollY = scrollView.documentVisibleRect.minY
    #expect(abs(initialScrollY - 300) <= 2, "scroll view held midway offset: \(initialScrollY)")

    // Row index 25 (around y ≈ 820 in document coordinates) sits near y ≈ 520 in the 700 pt viewport — uncovered at
    // 700 pt, covered once the viewport shrinks to 350 pt.
    let lowerMidwayRow = listIDs[25]
    harness.send(.renameMenuItemChosen(lowerMidwayRow))
    for _ in 0..<10 {
        harness.pump()
    }
    #expect(harness.textField(placeholder: "List name") != nil, "lower midway row opened its field")

    harness.resize(height: 350)
    for _ in 0..<10 {
        harness.pump()
    }
    let revealedScrollY = scrollView.documentVisibleRect.minY
    #expect(
        revealedScrollY > initialScrollY + 40,
        "tall-tree keyboard shrink did not reveal covered lower row: y stayed \(initialScrollY) → \(revealedScrollY)"
    )
    let field = try #require(harness.textField(placeholder: "List name"), "field stayed mounted after reveal")
    let fieldFrame = field.convert(field.bounds, to: nil)
    #expect(
        fieldFrame.minY >= -1 && fieldFrame.maxY <= 350 + 1,
        "revealed tall-tree field \(fieldFrame) is outside the 350 pt shrunk viewport"
    )
}
}

/// `ListsRenamingReveal` defers keyboard-shrink reveals while `UIScrollView`'s inset-adjusted visible height still
/// holds its pre-keyboard value (preventing SwiftUI `HostingScrollView.updateAnimationTarget` from snapping
/// `contentOffset` in a single un-animated frame), reveals once insets catch up without double-firing on reverse
/// ordering, stays quiet when the keyboard dismisses or rename cancels, and still reveals immediately when insets
/// already match (`#287`).
@Test func listsRenamingRevealWaitsForScrollInsetsBeforeRevealingOnKeyboardShrink() {
    let row = ViewID()
    let full = CGSize(width: 402, height: 726)
    let keyboard = CGSize(width: 402, height: 477)
    let emojiKeyboard = CGSize(width: 402, height: 442)
    var reveal = ListsRenamingReveal()

    // 1. Case A: SwiftUI viewport shrinks before UIScrollView updates adjustedContentInset.
    #expect(reveal.renamingChanged(to: row, viewport: full, scrollVisibleHeight: 726) == .reveal(row, height: 726))
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: row, isWide: false, scrollVisibleHeight: 726)
            == .none,
        "must not call scrollTo while UIScrollView still holds pre-keyboard inset height 726"
    )
    #expect(reveal.pendingInsetRevealID == row)
    #expect(
        reveal.scrollHeightChanged(to: 477, viewport: keyboard, renaming: row) == .reveal(row, height: 477),
        "must reveal once UIScrollView insets reflect the keyboard"
    )
    #expect(reveal.pendingInsetRevealID == nil)
    // Duplicate notification at the same height is a no-op.
    #expect(reveal.scrollHeightChanged(to: 477, viewport: keyboard, renaming: row) == .none)

    // 2. Subsequent keyboard height shrink (e.g., switching to a taller Emoji keyboard).
    #expect(
        reveal.viewportChanged(from: keyboard, to: emojiKeyboard, renaming: row, isWide: false, scrollVisibleHeight: 477)
            == .none
    )
    #expect(reveal.scrollHeightChanged(to: 442, viewport: emojiKeyboard, renaming: row) == .reveal(row, height: 442))

    // 3. Keyboard dismiss (height grows back) must not trigger any reveal.
    #expect(reveal.scrollHeightChanged(to: 726, viewport: emojiKeyboard, renaming: row) == .none)
    #expect(
        reveal.viewportChanged(from: emojiKeyboard, to: full, renaming: row, isWide: false, scrollVisibleHeight: 726)
            == .none
    )

    // 4. Case B: UIScrollView insets shrink before SwiftUI viewport catches up -> reveals once, no double-fire.
    #expect(reveal.scrollHeightChanged(to: 477, viewport: full, renaming: row) == .reveal(row, height: 477))
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: row, isWide: false, scrollVisibleHeight: 477)
            == .none,
        "viewport catch-up must not double-fire scrollTo after inset reveal"
    )

    // 5. Synchronous shrink (e.g., Split View or macOS where scrollVisibleHeight matches or is nil) reveals at once.
    #expect(reveal.renamingChanged(to: nil, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.renamingChanged(to: row, viewport: full, scrollVisibleHeight: nil) == .reveal(row, height: 726))
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: row, isWide: false, scrollVisibleHeight: nil)
            == .reveal(row, height: 477)
    )

    // 6. Cancelling rename while waiting for insets clears pending state so late inset updates do nothing.
    #expect(reveal.renamingChanged(to: nil, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.renamingChanged(to: row, viewport: full, scrollVisibleHeight: 726) == .reveal(row, height: 726))
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: row, isWide: false, scrollVisibleHeight: 726)
            == .none
    )
    #expect(reveal.renamingChanged(to: nil, viewport: keyboard, scrollVisibleHeight: 726) == .none)
    #expect(reveal.scrollHeightChanged(to: 477, viewport: keyboard, renaming: nil) == .none)
}

/// On iOS (`defersInitialRevealForKeyboard: true`), opening a field from resting state (`nil -> newID`) defers
/// `ScrollViewProxy.scrollTo` until `UIScrollView`'s insets shrink for the rising software keyboard — never snapping
/// a newly created row onto the pre-keyboard bottom first and scrolling a second time afterwards — while still
/// revealing immediately when switching between already-open fields with the keyboard up, and providing a one-shot
/// hardware-keyboard fallback when no software keyboard rises (#299).
@Test func listsRenamingRevealDefersInitialRevealForKeyboardWithFieldSwitchAndHardwareFallback() {
    let first = ViewID()
    let second = ViewID()
    let full = CGSize(width: 402, height: 726)
    let keyboard = CGSize(width: 402, height: 477)
    var reveal = ListsRenamingReveal(defersInitialRevealForKeyboard: true)

    // 1. nil -> first at resting height defers reveal until keyboard insets shrink.
    #expect(reveal.renamingChanged(to: first, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.pendingInsetRevealID == first)
    #expect(reveal.awaitsInitialKeyboardShrinkID == first)

    // Pre-keyboard scrollHeightChanged at unchanged 726 must not prematurely snap.
    #expect(reveal.scrollHeightChanged(to: 726, viewport: full, renaming: first) == .none)
    #expect(reveal.awaitsInitialKeyboardShrinkID == first)

    // SwiftUI viewport shrinking before UIScrollView insets catch up transitions to awaitingInsetCatchUp (no snap).
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: first, isWide: false, scrollVisibleHeight: 726)
            == .none
    )
    #expect(reveal.pendingInsetRevealID == first)
    #expect(reveal.awaitsInitialKeyboardShrinkID == nil)
    // Fallback does not fire once a software keyboard shrink is already underway.
    #expect(reveal.fallbackReveal(for: first, viewport: keyboard, scrollVisibleHeight: 726) == .none)

    // Once UIScrollView insets shrink to 477, reveals ONCE cleanly.
    #expect(reveal.scrollHeightChanged(to: 477, viewport: keyboard, renaming: first) == .reveal(first, height: 477))
    #expect(reveal.pendingInsetRevealID == nil)
    #expect(reveal.scrollHeightChanged(to: 477, viewport: keyboard, renaming: first) == .none)
    #expect(reveal.fallbackReveal(for: first, viewport: keyboard, scrollVisibleHeight: 477) == .none)

    // 2. Switching directly from an already-revealed field (first -> second) with keyboard already up reveals at once.
    #expect(reveal.renamingChanged(to: second, viewport: keyboard, scrollVisibleHeight: 477) == .reveal(second, height: 477))
    #expect(reveal.pendingInsetRevealID == nil)

    // 3. Closing and opening a new field when UIScrollView insets shrink BEFORE SwiftUI viewport updates: reveals once.
    #expect(reveal.renamingChanged(to: nil, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.renamingChanged(to: first, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.scrollHeightChanged(to: 477, viewport: full, renaming: first) == .reveal(first, height: 477))
    #expect(
        reveal.viewportChanged(from: full, to: keyboard, renaming: first, isWide: false, scrollVisibleHeight: 477)
            == .none,
        "viewport catch-up must not double-fire reveal after inset shrink"
    )

    // 4. Hardware keyboard fallback: when no software keyboard shrinks the viewport, fallbackReveal reveals once.
    #expect(reveal.renamingChanged(to: nil, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.renamingChanged(to: second, viewport: full, scrollVisibleHeight: 726) == .none)
    #expect(reveal.awaitsInitialKeyboardShrinkID == second)
    #expect(reveal.fallbackReveal(for: second, viewport: full, scrollVisibleHeight: 726) == .reveal(second, height: 726))
    #expect(reveal.pendingInsetRevealID == nil)
    #expect(reveal.fallbackReveal(for: second, viewport: full, scrollVisibleHeight: 726) == .none)
}

/// `ListsDisclosureCurtain` iteratively detects single-branch collapse and expand transitions, captures the outgoing
/// descendant slice on collapse, preserves parent curtain identity on mid-flight reversal, settles cleanly when a
/// different branch toggles or a drag starts, respects `maxItems` for pathological deep chains, and computes exact
/// curtain geometry for both normal motion and Reduce Motion (#289).
@MainActor
@Test func listsDisclosureCurtainDetectsCollapseExpandMidFlightReversalAndReduceMotion() throws {
    let store = try makeBrowsingStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let core = try store.createView(NewTaskView(title: "Core", parent: projects, color: .blue, icon: "list"))
    let design = try store.createView(NewTaskView(title: "Design", parent: projects, color: .violet, icon: "wrench"))
    let icons = try store.createView(NewTaskView(title: "Icons", parent: design, color: .violet, icon: "star"))
    let archive = try store.createView(NewTaskView(title: "Archive", parent: work, color: .green, icon: "hourglass"))
    let q4 = try store.createView(NewTaskView(title: "2025 Q4", parent: archive, color: .green, icon: "list"))
    let spare = try store.createView(NewTaskView(title: "Spare"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    var generation: UInt64 = 0
    func nextGen() -> UInt64 {
        generation += 1
        return generation
    }

    let initialItems = module.model.browsing.items

    // 1. Collapse Projects: captures contiguous descendant slice [Core, Design, Icons] (stopping before Archive).
    _ = module.send(.action(.disclosureTapped(projects)))
    let collapsedItems = module.model.browsing.items
    let collapsing = try #require(
        ListsDisclosureCurtain.reconcile(
            from: initialItems, to: collapsedItems, currentCurtain: nil, isDragging: false, maxItems: 100,
            nextGeneration: nextGen
        ),
        "collapsing Projects produced no curtain"
    )
    #expect(collapsing.parentID == projects)
    #expect(!collapsing.isExpanding)
    guard case .collapsing(let outgoing) = collapsing.direction else {
        Issue.record("expected .collapsing direction, got \(collapsing.direction)")
        return
    }
    #expect(outgoing.map(\.id) == [core, design, icons])

    // Display entries place the collapsing curtain directly beneath Projects and before Archive, with no duplicates.
    let collapsedEntries = collapsing.drawn(in: collapsedItems)
    let projectsIndex = try #require(collapsedEntries.firstIndex { $0.id == .row(projects) })
    let curtainIndex = try #require(collapsedEntries.firstIndex { $0.id == .curtain(projects) })
    let archiveIndex = try #require(collapsedEntries.firstIndex { $0.id == .row(archive) })
    #expect(curtainIndex == projectsIndex + 1)
    #expect(archiveIndex == curtainIndex + 1)
    if case .curtain(let parentID, let items, let isExpanding) = collapsedEntries[curtainIndex] {
        #expect(parentID == projects)
        #expect(items.map(\.id) == [core, design, icons])
        #expect(!isExpanding)
    } else {
        Issue.record("expected .curtain entry after Projects")
    }

    // 2. Non-toggle update (selecting Spare) while Projects is still mid-collapse keeps the closing curtain alive.
    _ = module.send(.action(.rowSelected(spare)))
    let selectedWhileCollapsing = module.model.browsing.items
    let keptCollapsing = try #require(
        ListsDisclosureCurtain.reconcile(
            from: collapsedItems, to: selectedWhileCollapsing, currentCurtain: collapsing, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        ),
        "selecting an unrelated row cleared the in-flight collapsing curtain"
    )
    #expect(keptCollapsing == collapsing)

    // 3. Mid-flight reversal: re-expanding Projects flips the same parentID curtain to .expanding with live slice.
    _ = module.send(.action(.disclosureTapped(projects)))
    let reExpandedItems = module.model.browsing.items
    let expanding = try #require(
        ListsDisclosureCurtain.reconcile(
            from: selectedWhileCollapsing, to: reExpandedItems, currentCurtain: keptCollapsing, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        ),
        "mid-flight re-expand produced no curtain"
    )
    #expect(expanding.parentID == projects)
    #expect(expanding.isExpanding)
    #expect(expanding.generation > keptCollapsing.generation)
    let expandedEntries = expanding.drawn(in: reExpandedItems)
    let expandedCurtainIndex = try #require(expandedEntries.firstIndex { $0.id == .curtain(projects) })
    if case .curtain(let parentID, let items, let isExpanding) = expandedEntries[expandedCurtainIndex] {
        #expect(parentID == projects)
        #expect(items.map(\.id) == [core, design, icons])
        #expect(isExpanding)
    } else {
        Issue.record("expected .curtain entry for expanding Projects")
    }
    // Live descendants must NOT also appear as duplicate flat rows outside the curtain.
    #expect(!expandedEntries.contains { $0.id == .row(core) || $0.id == .row(design) || $0.id == .row(icons) })

    // 4. Mid-flight re-collapse: collapsing Projects while mid-expand hands live slice back to .collapsing.
    _ = module.send(.action(.disclosureTapped(projects)))
    let reCollapsedItems = module.model.browsing.items
    let reCollapsing = try #require(
        ListsDisclosureCurtain.reconcile(
            from: reExpandedItems, to: reCollapsedItems, currentCurtain: expanding, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        )
    )
    #expect(reCollapsing.parentID == projects)
    #expect(!reCollapsing.isExpanding)
    #expect(reCollapsing.generation > expanding.generation)

    // 5. Different branch toggles (Archive collapses while Projects curtain is active): settles Projects, animates Archive.
    _ = module.send(.action(.disclosureTapped(archive)))
    let archiveCollapsedItems = module.model.browsing.items
    let archiveCurtain = try #require(
        ListsDisclosureCurtain.reconcile(
            from: reCollapsedItems, to: archiveCollapsedItems, currentCurtain: reCollapsing, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        )
    )
    #expect(archiveCurtain.parentID == archive)
    guard case .collapsing(let archiveOutgoing) = archiveCurtain.direction else {
        Issue.record("expected Archive .collapsing")
        return
    }
    #expect(archiveOutgoing.map(\.id) == [q4])

    // 6. Dragging immediately clears any active curtain; maxItems cap skips oversized chains.
    #expect(
        ListsDisclosureCurtain.reconcile(
            from: initialItems, to: collapsedItems, currentCurtain: archiveCurtain, isDragging: true,
            maxItems: 100, nextGeneration: nextGen
        ) == nil
    )
    #expect(
        ListsDisclosureCurtain.reconcile(
            from: initialItems, to: collapsedItems, currentCurtain: nil, isDragging: false,
            maxItems: 2, nextGeneration: nextGen
        ) == nil,
        "slice larger than maxItems must stay flat instead of mounting an eager curtain"
    )

    // 7. Curtain layout metrics and opacity: half-first-row top-down drawer glide (0...1), solid opacity whenever
    //    `progress > 0` under normal motion (linear under Reduce Motion), elastic accordion overshoot (> 1, span
    //    clamped to 3...4 rows), collapse undershoot (< 0), empty slice, and Reduce Motion fallback.
    #expect(ListsDisclosureCurtain.opacity(progress: -0.05, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.opacity(progress: 0, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.opacity(progress: 0.001, reduceMotion: false) == 1)
    #expect(ListsDisclosureCurtain.opacity(progress: 0.25, reduceMotion: false) == 1)
    #expect(ListsDisclosureCurtain.opacity(progress: 0.5, reduceMotion: false) == 1)
    #expect(ListsDisclosureCurtain.opacity(progress: 1.05, reduceMotion: false) == 1)
    #expect(ListsDisclosureCurtain.opacity(progress: 0, reduceMotion: true) == 0)
    #expect(ListsDisclosureCurtain.opacity(progress: 0.25, reduceMotion: true) == 0.25)
    #expect(ListsDisclosureCurtain.opacity(progress: 0.5, reduceMotion: true) == 0.5)
    #expect(ListsDisclosureCurtain.opacity(progress: 1.05, reduceMotion: true) == 1)

    let emptyNormal = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: [], progress: 0.25, isExpanded: true, reduceMotion: false
    )
    #expect(emptyNormal == .init(height: 0, rowOffsetsY: []))
    let emptyReduced = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: [], progress: 0.25, isExpanded: true, reduceMotion: true
    )
    #expect(emptyReduced == .init(height: 0, rowOffsetsY: []))

    let threeRows: [CGFloat] = [48, 48, 48]
    let closed = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 0, isExpanded: false, reduceMotion: false
    )
    #expect(closed == .init(height: 0, rowOffsetsY: [-24, 24, 72]))

    let quarter = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 0.25, isExpanded: true, reduceMotion: false
    )
    #expect(quarter == .init(height: 36, rowOffsetsY: [-18, 30, 78]))
    #expect(quarter.rowOffsetsY[0] <= 0 && quarter.rowOffsetsY[0] >= -threeRows[0] / 2)
    #expect(quarter.rowOffsetsY[2] + threeRows[2] >= quarter.height)

    let mid = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 0.5, isExpanded: true, reduceMotion: false
    )
    #expect(mid == .init(height: 72, rowOffsetsY: [-12, 36, 84]))
    #expect(mid.rowOffsetsY[1] >= threeRows[0] / 2, "deeper rows never clip above y = 0")
    #expect(abs((mid.rowOffsetsY[1] - mid.rowOffsetsY[0]) - threeRows[0]) < 0.01, "adjacent rows never overlap")
    #expect(abs((mid.rowOffsetsY[2] - mid.rowOffsetsY[1]) - threeRows[1]) < 0.01, "adjacent rows never overlap")
    #expect(mid.rowOffsetsY[2] + threeRows[2] >= mid.height, "rows cover the full curtain height with zero gap")

    let undershoot = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: -0.05, isExpanded: false, reduceMotion: false
    )
    #expect(undershoot == .init(height: 0, rowOffsetsY: [-24, 24, 72]))

    let sixRows: [CGFloat] = [48, 48, 48, 48, 48, 48]
    let sixMid = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: sixRows, progress: 0.5, isExpanded: true, reduceMotion: false
    )
    #expect(abs(sixMid.height - 144) < 0.01)
    #expect(
        sixMid.rowOffsetsY == [-12, 36, 84, 132, 180, 228],
        "6-row folder glides top-down by firstHeight / 2 so row 0 emerges first and rows 1...5 never clip at y = 0"
    )
    #expect(sixMid.rowOffsetsY[5] + sixRows[5] >= sixMid.height)

    let tenRows = Array(repeating: CGFloat(48), count: 10)
    let tenMid = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: tenRows, progress: 0.5, isExpanded: true, reduceMotion: false
    )
    #expect(abs(tenMid.height - 240) < 0.01)
    #expect(
        tenMid.rowOffsetsY == [-12, 36, 84, 132, 180, 228, 276, 324, 372, 420],
        "pullTravel stays capped at firstHeight / 2 for tall folders without row overlap or top-seam clipping"
    )

    // 7b. Contiguous elastic row vertical padding at overshoot (`progress > 1`): zero at `progress <= 1`, under Reduce
    //     Motion, or for empty/non-positive inputs; exact `overshoot / (2 * K)` for 1-row, 3-row, and 6-row slices so
    //     `sum(stretchedRowHeights) == restFullHeight + overshoot` while `layoutMetrics` keeps 0.000 pt gaps.
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: -0.05, rowCount: 3, rowUnit: 50, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 0, rowCount: 3, rowUnit: 50, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 0.5, rowCount: 3, rowUnit: 50, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 1, rowCount: 3, rowUnit: 50, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 1.05, rowCount: 3, rowUnit: 50, reduceMotion: true) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 1.05, rowCount: 0, rowUnit: 50, reduceMotion: false) == 0)
    #expect(ListsDisclosureCurtain.extraRowVerticalPadding(progress: 1.05, rowCount: 3, rowUnit: 0, reduceMotion: false) == 0)

    let overshootProgress: CGFloat = 1.05
    let rowUnit: CGFloat = 50
    let restRowHeight: CGFloat = 48
    let overshootCases: [(rowCount: Int, expectedOvershoot: CGFloat)] = [
        (1, 0.05 * 3 * rowUnit),
        (3, 0.05 * 3 * rowUnit),
        (6, 0.05 * 4 * rowUnit),
    ]
    for (rowCount, expectedOvershoot) in overshootCases {
        let extra = ListsDisclosureCurtain.extraRowVerticalPadding(
            progress: overshootProgress, rowCount: rowCount, rowUnit: rowUnit, reduceMotion: false
        )
        let expectedExtra = expectedOvershoot / CGFloat(rowCount * 2)
        #expect(abs(extra - expectedExtra) < 0.0001)
        let stretchedHeights = Array(repeating: restRowHeight + extra * 2, count: rowCount)
        let restFullHeight = restRowHeight * CGFloat(rowCount)
        #expect(abs(stretchedHeights.reduce(0, +) - (restFullHeight + expectedOvershoot)) < 0.001)

        let metrics = ListsDisclosureCurtain.layoutMetrics(
            rowHeights: stretchedHeights, progress: overshootProgress, isExpanded: true, reduceMotion: false
        )
        #expect(metrics.rowOffsetsY.count == rowCount)
        #expect(metrics.rowOffsetsY[0] == 0, "first child stays flush with parent bottom edge (0 pt guide gap)")
        for index in 0..<(rowCount - 1) {
            let delta = metrics.rowOffsetsY[index + 1] - metrics.rowOffsetsY[index]
            #expect(abs(delta - stretchedHeights[index]) < 0.0001, "adjacent children stay contiguous (0 pt guide gap)")
        }
        #expect(abs(metrics.height - stretchedHeights.reduce(0, +)) < 0.0001)
        #expect(abs((metrics.rowOffsetsY[rowCount - 1] + stretchedHeights[rowCount - 1]) - metrics.height) < 0.0001)
    }

    let reducedExpandStart = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 0, isExpanded: true, reduceMotion: true
    )
    #expect(reducedExpandStart == .init(height: 144, rowOffsetsY: [0, 48, 96]))

    let reducedCollapseMid = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 0.5, isExpanded: false, reduceMotion: true
    )
    #expect(reducedCollapseMid == .init(height: 0, rowOffsetsY: [0, 48, 96]))

    let reducedOvershoot = ListsDisclosureCurtain.layoutMetrics(
        rowHeights: threeRows, progress: 1.05, isExpanded: true, reduceMotion: true
    )
    #expect(reducedOvershoot == .init(height: 144, rowOffsetsY: [0, 48, 96]))

    // 8. Animation and fallback settle selection: bouncy `.unfold` (`motion.unfold`) on expand, non-spring 200 ms
    //    `.fold` (`motion.fold`) on collapse, instant chevron + `.fade` under Reduce Motion, and fallback delay long
    //    enough not to preempt `.removed` overshoot settle.
    #expect(Animation.unfold != Animation.fold)
    #expect(ListsDisclosureCurtain.chevronAnimation(isExpanding: true, reduceMotion: true) == nil)
    #expect(ListsDisclosureCurtain.chevronAnimation(isExpanding: false, reduceMotion: true) == nil)
    #expect(ListsDisclosureCurtain.chevronAnimation(isExpanding: true, reduceMotion: false) == .unfold)
    #expect(ListsDisclosureCurtain.chevronAnimation(isExpanding: false, reduceMotion: false) == .fold)
    #expect(ListsDisclosureCurtain.curtainAnimation(isExpanding: true, reduceMotion: true) == .fade)
    #expect(ListsDisclosureCurtain.curtainAnimation(isExpanding: false, reduceMotion: true) == .fade)
    #expect(ListsDisclosureCurtain.curtainAnimation(isExpanding: true, reduceMotion: false) == .unfold)
    #expect(ListsDisclosureCurtain.curtainAnimation(isExpanding: false, reduceMotion: false) == .fold)
    #expect(abs(ListsDisclosureCurtain.fallbackSettleDuration(reduceMotion: false) - 0.85) < 0.001)
    #expect(abs(ListsDisclosureCurtain.fallbackSettleDuration(reduceMotion: true) - 0.2) < 0.001)
}

/// Collapsing a branch in `ListsBrowsingView` removes its departed descendants from `geometry.frames` without letting
/// outgoing collapsing snapshot rows pollute live geometry or horizontal `naturalRowWidths`, moves lower siblings right
/// beneath the collapsed parent, and re-expanding restores live child frames in order (#289).
@MainActor
@Test func listsBrowsingViewCollapseCurtainDoesNotPolluteGeometryOrNaturalWidths() throws {
    let store = try makeBrowsingStore()
    let project = try store.createView(NewTaskView(title: "Project", color: .indigo, icon: "folder"))
    let core = try store.createView(NewTaskView(title: "Core", parent: project, color: .blue, icon: "list"))
    let design = try store.createView(
        NewTaskView(
            title: "Design system with a long enough title to widen the horizontal tree",
            parent: project, color: .violet, icon: "wrench"
        )
    )
    let spare = try store.createView(NewTaskView(title: "Spare", color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let projectExpanded = try #require(geometry.frames[project], "Project reported its frame")
    let coreExpanded = try #require(geometry.frames[core], "Core reported its frame")
    let designExpanded = try #require(geometry.frames[design], "Design reported its frame")
    let spareExpanded = try #require(geometry.frames[spare], "Spare reported its frame")
    #expect(coreExpanded.minY >= projectExpanded.maxY - 1)
    #expect(designExpanded.minY >= coreExpanded.maxY - 1)
    #expect(spareExpanded.minY >= designExpanded.maxY - 1)

    // Collapse Project: outgoing curtain rows must not keep stale entries in geometry.frames or widen the scroll view.
    harness.send(.disclosureTapped(project))
    harness.pump()
    #expect(geometry.frames[core] == nil, "collapsing Core leaked a frame into geometry while curtain was active")
    #expect(geometry.frames[design] == nil, "collapsing Design leaked a frame into geometry while curtain was active")
    for _ in 0..<20 {
        harness.pump()
    }
    #expect(geometry.frames[core] == nil, "collapsing Core leaked a frame into geometry after curtain settled")
    #expect(geometry.frames[design] == nil, "collapsing Design leaked a frame into geometry after curtain settled")
    let projectCollapsed = try #require(geometry.frames[project])
    let spareCollapsed = try #require(geometry.frames[spare])
    #expect(
        abs(spareCollapsed.minY - projectCollapsed.maxY) <= 2,
        "Spare (\(spareCollapsed.minY)) did not settle directly below Project (\(projectCollapsed.maxY))"
    )
    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    let document = try #require(scrollView.documentView, "NSScrollView has a documentView")
    #expect(abs(document.frame.width - 392) <= 1, "collapsed wide branch kept scroll document wide at \(document.frame.width)")

    // Re-expand Project: live children return with accurate frames in order above Spare.
    harness.send(.disclosureTapped(project))
    for _ in 0..<20 {
        harness.pump()
    }
    let coreBack = try #require(geometry.frames[core], "re-expanded Core reported no frame")
    let designBack = try #require(geometry.frames[design], "re-expanded Design reported no frame")
    let spareBack = try #require(geometry.frames[spare], "Spare reported no frame after re-expand")
    #expect(coreBack.minY >= projectCollapsed.maxY - 1)
    #expect(designBack.minY >= coreBack.maxY - 1)
    #expect(spareBack.minY >= designBack.maxY - 1)
}

/// Deep 4-level hierarchy (`Today` [level 0] → `Trash` [level 1] → `Logbook` [level 2] → `Upcoming` [level 3] + area
/// `JEJSJSBS` below) in `NSHostingView`: interactively clicking `Logbook`'s real `DisclosureGroup` chevron exercises
/// `toggleDisclosure`, verifies Frame 0 of collapse (no outgoing geometry leak) and Frame 0 of expand from collapsed
/// idle (`SubtreeCurtain` commits at `progress == 0` before animating via `.onAppear`), and verifies mid-flight
/// reversals on the same `parentID` via `.onChange(of: generation)` all settle cleanly (#289).
@MainActor
@Test func listsBrowsingViewDeepHierarchyExpandFromIdleAndMidFlightReversal() throws {
    let store = try makeBrowsingStore()
    let today = try store.createView(NewTaskView(title: "Today", color: .blue, icon: "star"))
    let trash = try store.createView(NewTaskView(title: "Trash", parent: today, color: .indigo, icon: "trash"))
    let logbook = try store.createView(NewTaskView(title: "Logbook", parent: trash, color: .green, icon: "book"))
    let upcoming = try store.createView(NewTaskView(title: "Upcoming", parent: logbook, color: .orange, icon: "calendar"))
    let area = try store.createView(NewTaskView(title: "JEJSJSBS", kind: .area))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let todayExpanded = try #require(geometry.frames[today])
    let trashExpanded = try #require(geometry.frames[trash])
    let logbookExpanded = try #require(geometry.frames[logbook])
    let upcomingExpanded = try #require(geometry.frames[upcoming])
    let areaExpanded = try #require(geometry.frames[area])
    #expect(abs(trashExpanded.minY - todayExpanded.maxY) <= 1)
    #expect(abs(logbookExpanded.minY - trashExpanded.maxY) <= 1)
    #expect(abs(upcomingExpanded.minY - logbookExpanded.maxY) <= 1)
    #expect(areaExpanded.minY > upcomingExpanded.maxY)
    #expect(harness.isExpanded(of: logbook) == true)

    // 1. Interactively click Logbook's disclosure chevron to collapse: Frame 0 clears outgoing geometry immediately,
    //    then settling brings JEJSJSBS cleanly beneath Logbook.
    harness.clickDisclosure(of: logbookExpanded)
    #expect(harness.isExpanded(of: logbook) == false, "clicking Logbook chevron did not collapse via toggleDisclosure")
    harness.layoutImmediate()
    #expect(geometry.frames[upcoming] == nil, "collapsing Upcoming leaked a frame on Frame 0")
    for _ in 0..<20 {
        harness.pump()
    }
    #expect(geometry.frames[upcoming] == nil, "collapsed Upcoming leaked a frame after settle")
    let logbookCollapsed = try #require(geometry.frames[logbook])
    let areaCollapsed = try #require(geometry.frames[area])
    #expect(
        abs((areaExpanded.minY - areaCollapsed.minY) - upcomingExpanded.height) <= 2,
        "area did not rise by Upcoming's height after Logbook collapsed"
    )

    // 2. Interactively click Logbook's disclosure chevron to expand from collapsed idle: Frame 0 must mount
    //    SubtreeCurtain at progress == 0 (curtain height 0, area still at collapsed Y before animating), then settle
    //    with Upcoming and JEJSJSBS at their resting frames.
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == true, "clicking Logbook chevron did not expand via toggleDisclosure")
    harness.layoutImmediate()
    let areaExpandFrame0 = try #require(geometry.frames[area])
    #expect(
        abs(areaExpandFrame0.minY - areaCollapsed.minY) <= 2,
        "expand from idle skipped Frame 0 at progress == 0: area jumped from \(areaCollapsed.minY) to \(areaExpandFrame0.minY)"
    )
    for _ in 0..<20 {
        harness.pump()
    }
    let upcomingAfterExpand = try #require(geometry.frames[upcoming], "expanded Upcoming reported no frame")
    let areaAfterExpand = try #require(geometry.frames[area])
    #expect(abs(upcomingAfterExpand.minY - logbookCollapsed.maxY) <= 1)
    #expect(abs(upcomingAfterExpand.height - upcomingExpanded.height) <= 1)
    #expect(abs(areaAfterExpand.minY - areaExpanded.minY) <= 2)

    // 3. Interactive mid-flight reversal from expanded: collapse -> reverse back to expand -> settle.
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == false)
    harness.pump()
    harness.pump()
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == true)
    for _ in 0..<20 {
        harness.pump()
    }
    let upcomingAfterReExpand = try #require(geometry.frames[upcoming], "Upcoming missing after mid-flight re-expand")
    let areaAfterReExpand = try #require(geometry.frames[area])
    #expect(abs(upcomingAfterReExpand.minY - logbookCollapsed.maxY) <= 1)
    #expect(abs(upcomingAfterReExpand.height - upcomingExpanded.height) <= 1)
    #expect(abs(areaAfterReExpand.minY - areaExpanded.minY) <= 2)

    // 4. Interactive mid-flight reversal from collapsed idle: collapse -> settle -> expand -> reverse -> settle.
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == false)
    for _ in 0..<20 {
        harness.pump()
    }
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == true)
    harness.pump()
    harness.pump()
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == false)
    for _ in 0..<20 {
        harness.pump()
    }
    #expect(geometry.frames[upcoming] == nil, "Upcoming leaked a frame after mid-flight re-collapse")
    let areaAfterReCollapse = try #require(geometry.frames[area])
    #expect(abs(areaAfterReCollapse.minY - areaCollapsed.minY) <= 2)

    // 5. Reduce Motion: expanding from collapsed idle jumps Frame 0 directly to fullHeight.
    harness.setReduceMotion(true)
    harness.pump()
    harness.clickDisclosure(of: logbookCollapsed)
    #expect(harness.isExpanded(of: logbook) == true)
    harness.layoutImmediate()
    let areaReducedExpandFrame0 = try #require(geometry.frames[area])
    #expect(
        abs(areaReducedExpandFrame0.minY - areaExpanded.minY) <= 2,
        "reduceMotion == true did not jump Frame 0 expand directly to fullHeight: area at \(areaReducedExpandFrame0.minY) vs \(areaExpanded.minY)"
    )
}

/// Deep 6-level hierarchy reproducing the owner's nested-branch & lower-sibling disclosure recording (#289):
/// `Today` (L0) → `Trash` (L1) → `Logbook` (L2) → `Upcoming` (L3) →
///   - `Inbox` (L4), containing `[New list 1 (L5), New list 2 (L5), Hhb (L5, expanded) → [Ghvv (L6), New list 3 (L6)]]`
///   - `Рори` (L4, expanded lower sibling), containing `[Habana (L5), Wow (L5)]`
///   - Area `JEJSJSBS`
/// Verifies (a) strict top-down hierarchical reveal/tuck with zero orphan L6 guide lines above `Hhb`, contiguous
/// `[0, height]` tiling, and solid `opacity == 1.0` across all `progress > 0`, and (b) switching curtains directly from
/// active `Рори` collapse/expand into `Inbox` expand/collapse/expand via real chevron clicks inside an outer
/// `withAnimation(.move)` mounts `Inbox`'s curtain cleanly at Frame 0 (`progress == 0`, `height == 0`) and settles all
/// descendant and lower-sibling frames in order without drifting followers.
@MainActor
@Test func listsDisclosureCurtainNestedSubBranchAboveExpandedLowerSiblingPreservesHierarchyAndCurtainSwitch() throws {
    let store = try makeBrowsingStore()
    let today = try store.createView(NewTaskView(title: "Today", color: .blue, icon: "star"))
    let trash = try store.createView(NewTaskView(title: "Trash", parent: today, color: .indigo, icon: "trash"))
    let logbook = try store.createView(NewTaskView(title: "Logbook", parent: trash, color: .green, icon: "book"))
    let upcoming = try store.createView(NewTaskView(title: "Upcoming", parent: logbook, color: .orange, icon: "calendar"))
    let inbox = try store.createView(NewTaskView(title: "Inbox", parent: upcoming, color: .blue, icon: "tray"))
    let newList1 = try store.createView(NewTaskView(title: "New list 1", parent: inbox, color: .blue, icon: "list"))
    let newList2 = try store.createView(NewTaskView(title: "New list 2", parent: inbox, color: .blue, icon: "list"))
    let hhb = try store.createView(NewTaskView(title: "Hhb", parent: inbox, color: .blue, icon: "folder"))
    let ghvv = try store.createView(NewTaskView(title: "Ghvv", parent: hhb, color: .blue, icon: "list"))
    let newList3 = try store.createView(NewTaskView(title: "New list 3", parent: hhb, color: .blue, icon: "list"))
    let rori = try store.createView(NewTaskView(title: "Рори", parent: upcoming, color: .violet, icon: "folder"))
    let habana = try store.createView(NewTaskView(title: "Habana", parent: rori, color: .violet, icon: "list"))
    let wow = try store.createView(NewTaskView(title: "Wow", parent: rori, color: .violet, icon: "list"))
    let area = try store.createView(NewTaskView(title: "JEJSJSBS", kind: .area))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let allExpandedItems = module.model.browsing.items
    // Collapse Inbox while leaving its nested sub-branch Hhb expanded and lower sibling Рори expanded.
    _ = module.send(.action(.disclosureTapped(inbox)))
    let inboxCollapsedItems = module.model.browsing.items
    var generation: UInt64 = 0
    func nextGen() -> UInt64 {
        generation += 1
        return generation
    }

    // (a) Verify curtain slice structure and geometry/opacity invariants across all progress samples in (0, 1].
    let expandCurtain = try #require(
        ListsDisclosureCurtain.reconcile(
            from: inboxCollapsedItems, to: allExpandedItems, currentCurtain: nil, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        )
    )
    let drawn = expandCurtain.drawn(in: allExpandedItems)
    let curtainEntry = try #require(drawn.first { $0.id == .curtain(inbox) })
    guard case .curtain(_, let curtainItems, let isExpanding) = curtainEntry else {
        Issue.record("expected .curtain entry for Inbox")
        return
    }
    #expect(isExpanding)
    #expect(curtainItems.map(\.id) == [newList1, newList2, hhb, ghvv, newList3])
    let curtainLevels: [Int] = curtainItems.compactMap { item in
        if case .list(let list) = item.kind { return list.level }
        return nil
    }
    #expect(curtainLevels == [5, 5, 5, 6, 6])

    let rowHeight: CGFloat = 48
    let rowHeights = Array(repeating: rowHeight, count: curtainItems.count)
    let progressSamples: [CGFloat] = [0.05, 0.20, 0.40, 0.55, 0.80, 1.0]
    for progress in progressSamples {
        #expect(
            ListsDisclosureCurtain.opacity(progress: progress, reduceMotion: false) == 1.0,
            "curtain must stay at full opacity 1.0 at progress=\(progress) so ancestor guide lines never dim"
        )
        let metrics = ListsDisclosureCurtain.layoutMetrics(
            rowHeights: rowHeights, progress: progress, isExpanded: true, reduceMotion: false
        )
        #expect(metrics.rowOffsetsY.count == rowHeights.count)
        // Contiguous tiling of [0, height] with zero gaps and zero overlaps.
        #expect(metrics.rowOffsetsY[0] <= 0 && metrics.rowOffsetsY[0] >= -rowHeight / 2 - 0.0001)
        for index in 0..<(rowHeights.count - 1) {
            let delta = metrics.rowOffsetsY[index + 1] - metrics.rowOffsetsY[index]
            #expect(abs(delta - rowHeights[index]) < 0.0001, "adjacent rows must stay contiguous at progress=\(progress)")
        }
        let lastMaxY = metrics.rowOffsetsY[rowHeights.count - 1] + rowHeights[rowHeights.count - 1]
        #expect(lastMaxY >= metrics.height - 0.0001, "curtain rows must tile [0, height] at progress=\(progress)")
        for index in 1..<rowHeights.count {
            #expect(
                metrics.rowOffsetsY[index] >= rowHeight / 2 - 0.0001,
                "row \(index) clipped above y = 0 at progress=\(progress): minY=\(metrics.rowOffsetsY[index])"
            )
        }
        if progress == 0.20 {
            // Only Inbox's direct L5 children (indices 0, 1) intersect [0, height]; Hhb (2) and L6 children (3, 4)
            // stay strictly below the bottom seam.
            #expect(metrics.rowOffsetsY[0] < metrics.height && metrics.rowOffsetsY[0] + rowHeight > 0)
            #expect(metrics.rowOffsetsY[1] < metrics.height && metrics.rowOffsetsY[1] + rowHeight > 0)
            for deeperIndex in [2, 3, 4] {
                #expect(
                    metrics.rowOffsetsY[deeperIndex] >= metrics.height - 0.0001,
                    "row \(deeperIndex) appeared out of order at progress=0.20: minY=\(metrics.rowOffsetsY[deeperIndex]), height=\(metrics.height)"
                )
            }
        }
        // Whenever an L6 grandchild (Ghvv at 3 or New list 3 at 4) is visible inside [0, height], its L5 parent Hhb
        // (index 2) above it must never be clipped above y = 0 (strictly > -firstHeight / 2, in fact >= firstHeight / 2).
        for l6Index in [3, 4] where metrics.rowOffsetsY[l6Index] < metrics.height - 0.0001 {
            #expect(
                metrics.rowOffsetsY[2] > -rowHeight / 2,
                "Hhb was clipped above y = 0 while L6 row \(l6Index) was visible at progress=\(progress)"
            )
            #expect(metrics.rowOffsetsY[2] >= rowHeight / 2 - 0.0001)
        }
    }

    // Sub-case: Row 0 itself is an expanded sub-branch (`[Hhb (L5), Ghvv (L6)]`): Row 1 only enters `[0, height]`
    // once Row 0's bottom edge is at `>= 2/3 * firstHeight` (`>= 32 pt`), keeping Row 0's IconTile visible above it.
    let nestedFirstRows: [CGFloat] = [rowHeight, rowHeight]
    for step in 1...100 {
        let progress = CGFloat(step) / 100
        let metrics = ListsDisclosureCurtain.layoutMetrics(
            rowHeights: nestedFirstRows, progress: progress, isExpanded: true, reduceMotion: false
        )
        if metrics.rowOffsetsY[1] < metrics.height - 0.0001 {
            let row0Bottom = metrics.rowOffsetsY[0] + rowHeight
            #expect(
                row0Bottom >= (rowHeight * 2 / 3) - 0.0001,
                "Row 1 entered while Row 0 bottom was only \(row0Bottom) pt at progress=\(progress)"
            )
        }
    }

    // (b) Live host window: Рори collapse -> Рори expand -> immediately Inbox expand (while Рори's curtain is still
    //     active) -> Inbox collapse -> Inbox expand via real chevron clicks inside an outer `withAnimation(.move)`.
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 900, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let inboxCollapsedFrame = try #require(geometry.frames[inbox], "Inbox reported no frame")
    let roriInitialFrame = try #require(geometry.frames[rori], "Рори reported no frame")
    let habanaInitialFrame = try #require(geometry.frames[habana], "Habana reported no frame")
    let wowInitialFrame = try #require(geometry.frames[wow], "Wow reported no frame")
    let areaInitialFrame = try #require(geometry.frames[area], "JEJSJSBS reported no frame")
    #expect(harness.isExpanded(of: inbox) == false)
    #expect(harness.isExpanded(of: rori) == true)
    #expect(abs(roriInitialFrame.minY - inboxCollapsedFrame.maxY) <= 2)
    #expect(habanaInitialFrame.minY >= roriInitialFrame.maxY - 1)
    #expect(wowInitialFrame.minY >= habanaInitialFrame.maxY - 1)
    #expect(areaInitialFrame.minY > wowInitialFrame.maxY)

    // 1. Click Рори collapse -> Frame 0 clears Habana & Wow immediately, pump briefly mid-flight.
    withAnimation(.move) {
        harness.clickDisclosure(of: roriInitialFrame)
    }
    #expect(harness.isExpanded(of: rori) == false, "clicking Рори chevron did not collapse")
    harness.layoutImmediate()
    #expect(geometry.frames[habana] == nil, "collapsing Habana leaked a frame on Frame 0")
    #expect(geometry.frames[wow] == nil, "collapsing Wow leaked a frame on Frame 0")
    harness.pump()
    harness.pump()

    // 2. Click Рори expand while still mid-collapse, pump once so Рори's expand curtain is actively running.
    let roriMidFrame = try #require(geometry.frames[rori])
    withAnimation(.move) {
        harness.clickDisclosure(of: roriMidFrame)
    }
    #expect(harness.isExpanded(of: rori) == true, "clicking Рори chevron did not re-expand")
    harness.pump()

    // 3. Immediately click Inbox expand while Рори's curtain is still active inside an outer `withAnimation(.move)`:
    //    Inbox's curtain must mount cleanly at Frame 0 (progress == 0, height == 0 -> Рори stays right under Inbox),
    //    then settle with all 5 Inbox descendants + Рори/Habana/Wow/JEJSJSBS in order.
    let inboxBeforeSwitch = try #require(geometry.frames[inbox])
    withAnimation(.move) {
        harness.clickDisclosure(of: inboxBeforeSwitch)
    }
    #expect(harness.isExpanded(of: inbox) == true, "clicking Inbox chevron while Рори curtain active did not expand")
    harness.layoutImmediate()
    let roriExpandFrame0 = try #require(geometry.frames[rori], "Рори frame missing on Inbox expand Frame 0")
    #expect(
        abs(roriExpandFrame0.minY - inboxBeforeSwitch.maxY) <= 2,
        "Inbox expand skipped Frame 0 (height == 0) when switching from active Рори curtain: Рори jumped to \(roriExpandFrame0.minY) vs Inbox maxY \(inboxBeforeSwitch.maxY)"
    )
    for _ in 0..<20 {
        harness.pump()
    }
    let inboxSettledExpanded = try #require(geometry.frames[inbox])
    let orderedAfterExpand = [newList1, newList2, hhb, ghvv, newList3, rori, habana, wow, area]
    var previousMaxY = inboxSettledExpanded.maxY
    for rowID in orderedAfterExpand {
        let frame = try #require(geometry.frames[rowID], "missing frame for row \(rowID) after Inbox expand settled")
        #expect(frame.minY >= previousMaxY - 1, "row \(rowID) out of vertical order: \(frame.minY) < \(previousMaxY)")
        previousMaxY = frame.maxY
    }
    let roriExpandedFrame = try #require(geometry.frames[rori])
    let areaExpandedFrame = try #require(geometry.frames[area])
    #expect(roriExpandedFrame.minY > roriInitialFrame.minY + 100, "Рори did not shift down below Inbox's 5 descendants")

    // 4. Click Inbox collapse inside an outer `withAnimation(.move)` -> Frame 0 clears all 5 outgoing descendants,
    //    and settling restores Рори directly beneath Inbox with Habana, Wow, JEJSJSBS intact.
    withAnimation(.move) {
        harness.clickDisclosure(of: inboxSettledExpanded)
    }
    #expect(harness.isExpanded(of: inbox) == false, "clicking Inbox chevron did not collapse")
    harness.layoutImmediate()
    for outgoingID in [newList1, newList2, hhb, ghvv, newList3] {
        #expect(geometry.frames[outgoingID] == nil, "outgoing descendant \(outgoingID) leaked a frame on Frame 0")
    }
    for _ in 0..<20 {
        harness.pump()
    }
    let roriAfterCollapse = try #require(geometry.frames[rori])
    let habanaAfterCollapse = try #require(geometry.frames[habana])
    let wowAfterCollapse = try #require(geometry.frames[wow])
    let areaAfterCollapse = try #require(geometry.frames[area])
    #expect(abs(roriAfterCollapse.minY - inboxCollapsedFrame.maxY) <= 2)
    #expect(abs(habanaAfterCollapse.minY - roriAfterCollapse.maxY) <= 1)
    #expect(abs(wowAfterCollapse.minY - habanaAfterCollapse.maxY) <= 1)
    #expect(abs(areaAfterCollapse.minY - areaInitialFrame.minY) <= 2)

    // 5. Click Inbox expand again inside an outer `withAnimation(.move)` -> Frame 0 holds Рори at collapsed Y, then
    //    settles back to the exact expanded frames.
    let inboxBeforeReExpand = try #require(geometry.frames[inbox])
    withAnimation(.move) {
        harness.clickDisclosure(of: inboxBeforeReExpand)
    }
    #expect(harness.isExpanded(of: inbox) == true)
    harness.layoutImmediate()
    let roriReExpandFrame0 = try #require(geometry.frames[rori])
    #expect(
        abs(roriReExpandFrame0.minY - inboxBeforeReExpand.maxY) <= 2,
        "Inbox re-expand skipped Frame 0: Рори jumped from \(inboxBeforeReExpand.maxY) to \(roriReExpandFrame0.minY)"
    )
    for _ in 0..<20 {
        harness.pump()
    }
    let roriAfterReExpand = try #require(geometry.frames[rori])
    let areaAfterReExpand = try #require(geometry.frames[area])
    #expect(abs(roriAfterReExpand.minY - roriExpandedFrame.minY) <= 2)
    #expect(abs(areaAfterReExpand.minY - areaExpandedFrame.minY) <= 2)
}

/// Unfolding a collapsed parent via `New list` (which expands the parent and opens the new child's `.listField` in the
/// same `browsing.items` update) or starting inline rename on a descendant while an expand curtain is in flight must
/// NOT trap the live rename field inside `SubtreeCurtain`, so `ScrollViewProxy.scrollTo(.row(id))` targets it from
/// frame 1 and the focused `TextField` is never torn down when a curtain settles (#289).
extension TypingInAWindow {
@Test func listsDisclosureCurtainNeverWrapsActiveRenameFieldOnCollapsedNewListOrMidFlightRename() throws {
    let store = try makeBrowsingStore()
    for index in 1...15 {
        _ = try store.createView(NewTaskView(title: "Spacer \(index)"))
    }
    let project = try store.createView(NewTaskView(title: "Project", color: .indigo, icon: "folder"))
    let core = try store.createView(NewTaskView(title: "Core", parent: project, color: .blue, icon: "list"))
    _ = try store.createView(NewTaskView(title: "Design", parent: project, color: .violet, icon: "wrench"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    var generation: UInt64 = 0
    func nextGen() -> UInt64 {
        generation += 1
        return generation
    }

    // 1. Unit check: collapsing Project, then choosing New List inside collapsed Project unfolds Project + opens
    //    the new child's .listField in one update — reconcile and hasValidExpandedSlice must both decline a curtain.
    let expandedBefore = module.model.browsing.items
    _ = module.send(.action(.disclosureTapped(project)))
    let collapsedItems = module.model.browsing.items
    _ = module.send(.action(.newListMenuItemChosen(in: project)))
    let unfoldedWithNewField = module.model.browsing.items
    let newChildID = try #require(module.model.browsing.renaming, "New list inside collapsed Project opened a field")

    #expect(
        ListsDisclosureCurtain.reconcile(
            from: collapsedItems, to: unfoldedWithNewField, currentCurtain: nil, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        ) == nil,
        "unfolding a collapsed parent with an open .listField must not mount a curtain around the field"
    )
    #expect(
        !ListsDisclosureCurtain.hasValidExpandedSlice(for: project, in: unfoldedWithNewField, maxItems: 100),
        "hasValidExpandedSlice must reject slices containing an active .listField"
    )

    // 2. Unit check: starting inline rename on a descendant while an expand curtain is in flight settles the curtain.
    _ = module.send(.action(.titleFieldCancelled))
    let expandedClean = module.model.browsing.items
    let inFlightExpand = try #require(
        ListsDisclosureCurtain.reconcile(
            from: collapsedItems, to: expandedClean, currentCurtain: nil, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        )
    )
    _ = module.send(.action(.renameMenuItemChosen(core)))
    let renamingDescendant = module.model.browsing.items
    #expect(
        ListsDisclosureCurtain.reconcile(
            from: expandedClean, to: renamingDescendant, currentCurtain: inFlightExpand, isDragging: false,
            maxItems: 100, nextGeneration: nextGen
        ) == nil,
        "opening inline rename on a row inside an expanding curtain must settle the curtain immediately"
    )

    // 3. Unit check: collapsing a branch that currently holds an active field must not mount an outgoing field copy.
    #expect(
        ListsDisclosureCurtain.beginInteractiveToggle(
            of: project, expanding: false, in: renamingDescendant, maxItems: 100, nextGeneration: nextGen
        ) == nil,
        "collapsing a branch containing an active field must not retain a focused field copy in a curtain"
    )
    #expect(expandedClean.count == expandedBefore.count + 1)

    // 4. Host window check: New list inside collapsed Project scrolls the field into view and keeps the exact same
    //    NSTextField mounted across the full curtain settle duration (0.7 s) without teardown or lost focus.
    _ = module.send(.action(.titleFieldCancelled))
    _ = module.send(.action(.disclosureTapped(project)))
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 400, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<8 {
        harness.pump()
    }

    harness.send(.newListMenuItemChosen(in: project))
    let createdID = try #require(harness.model.browsing.renaming, "New list opened a rename field in host window")
    #expect(createdID != newChildID)
    for _ in 0..<4 {
        harness.pump()
    }
    let fieldBeforeSettle = try #require(harness.textField(placeholder: "List name"), "new child field mounted")
    let initialFieldID = ObjectIdentifier(fieldBeforeSettle)
    let scrollView = try #require(harness.enclosingScrollView(), "ListsBrowsingView mounted an NSScrollView")
    #expect(
        scrollView.documentVisibleRect.minY > 0,
        "new child field inside collapsed parent did not scroll into view: y = \(scrollView.documentVisibleRect.minY)"
    )

    // Pump past the full 0.35s + 0.5s curtain settle window and verify the TextField was never torn down.
    for _ in 0..<20 {
        harness.pump()
    }
    #expect(harness.model.browsing.renaming == createdID, "new child rename closed prematurely after curtain window")
    let fieldAfterSettle = try #require(harness.textField(placeholder: "List name"), "new child field disappeared")
    #expect(
        ObjectIdentifier(fieldAfterSettle) == initialFieldID,
        "new child NSTextField was torn down and recreated mid-typing"
    )
    #expect(geometry.frames[createdID] != nil, "new child field reported its frame at top-level identity")
}
}

/// `.listRowNavigation()` is scoped to list rows (resolving resting list titles to `body.medium` and selected list
/// titles to `body.strong`, heavier than a plain non-navigation `ListRow`) and is NOT set on the whole tree, so
/// Edit-mode area rows keep compact `ListRow` sizing matching `ListsDragCard`'s `.areaRow` and `ListsAreaNameLine`
/// across Dynamic Type sizes (#289).
@MainActor
@Test func listsBrowsingViewScopesListRowNavigationToListRowsOnly() throws {
    func renderInk(_ view: some View, width: CGFloat = 320, height: CGFloat = 60) throws -> Int {
        let renderer = ImageRenderer(
            content: view
                .frame(width: width, height: height, alignment: .leading)
                .background(.background.canvas)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        return inkedPixels(in: image, rows: 0..<image.height)
    }

    let title = "Inbox Projects Roadmap"
    let plainRow = WestronUI.ListRow(level: 0) { Text(title) }
    let restingNavRow = WestronUI.ListRow(level: 0) { Text(title) }
        .listRowNavigation()
    let selectedNavRow = WestronUI.ListRow(level: 0) { Text(title) }
        .listRowNavigation()
        .selected(true)

    let plainInk = try renderInk(plainRow)
    let restingNavInk = try renderInk(restingNavRow)
    let selectedNavInk = try renderInk(selectedNavRow)
    #expect(
        restingNavInk > plainInk,
        "navigation resting ListRow (\(restingNavInk)) did not render heavier than plain body.regular (\(plainInk))"
    )
    #expect(
        selectedNavInk > restingNavInk,
        "selected navigation ListRow (\(selectedNavInk)) did not render heavier than resting body.medium (\(restingNavInk))"
    )

    // Verify ListsBrowsingView itself draws its resting list row with `.listRowNavigation()` weight (heavier than a
    // plain non-navigation ListRow with identical tile + title) and that Edit-mode area rows match ListsDragCard's
    // `.areaRow` height without inheriting extra navigation padding across Dynamic Type sizes.
    let store = try makeBrowsingStore()
    for id in [
        BuiltInTaskViews.today, BuiltInTaskViews.upcoming, BuiltInTaskViews.logbook, BuiltInTaskViews.trash,
    ] {
        try store.delete(view: id)
    }
    try store.update(view: BuiltInTaskViews.inbox, [.title(title)])
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )

    // Compare actual ListsBrowsingView resting list row ink against an identical non-navigation ListRow.
    let listItem = try #require(module.model.browsing.items.first { $0.id == BuiltInTaskViews.inbox })
    guard case .list(let inboxModel) = listItem.kind else {
        Issue.record("expected Inbox to be a .list item")
        return
    }
    let dragCardNavInk = try renderInk(ListsDragCard(kind: .list(inboxModel), isHighlighted: false))
    let plainDragEquivalentInk = try renderInk(
        WestronUI.ListRow(level: 0, guides: false) {
            Text(inboxModel.title).lineLimit(1)
        } leading: {
            IconTile(inboxModel.icon).category(inboxModel.category)
        } trailing: {
            WestronUI.Icon(.grip).foregroundStyle(.icon.tertiary)
        }
        .listRowPinsTrailing(false)
    )
    #expect(
        dragCardNavInk > plainDragEquivalentInk,
        "ListsDragCard .list (\(dragCardNavInk)) did not apply .listRowNavigation() over plain ListRow (\(plainDragEquivalentInk))"
    )

    // Edit-mode area row in ListsBrowsingView matches ListsDragCard(.areaRow) height at .large and .xxxLarge.
    _ = module.send(.action(.editMenuItemChosen))
    for size in [DynamicTypeSize.large, .xxxLarge, .accessibility3] {
        let geometry = ListsBrowsingDrag.Geometry()
        let harness = ListsScreenScrollHarness(
            module: module, width: 392, height: 400, dynamicTypeSize: size, geometry: geometry
        )
        defer { harness.close() }
        for _ in 0..<8 { harness.pump() }
        let areaRowFrame = try #require(geometry.frames[work], "area row frame missing at \(size)")

        let areaItem = try #require(harness.model.browsing.items.first { $0.id == work })
        let cardHost = NSHostingView(
            rootView: ListsDragCard(kind: areaItem.kind, isHighlighted: false)
                .disclosureAlignsLeaves()
                .frame(width: areaRowFrame.width)
                .environment(\.dynamicTypeSize, size)
        )
        cardHost.layoutSubtreeIfNeeded()
        let cardHeight = cardHost.fittingSize.height
        #expect(
            abs(areaRowFrame.height - cardHeight) <= 1,
            "Edit-mode areaRow height (\(areaRowFrame.height)) diverged from ListsDragCard .areaRow (\(cardHeight)) at \(size)"
        )
    }
}

/// Framed `WestronUI` `TextField` sets `typography.body.regular`'s font internally (overriding an outer
/// `.textRole(.body.medium)`), while `.fontWeight(.medium)` on `ListsListNameRow` composes into the resolved font so
/// the renaming field draws Medium glyphs matching resting `.listRowNavigation()` list titles (#289).
extension TypingInAWindow {
@Test func listsListNameRowAppliesMediumWeightOverFramedTextField() throws {
    func measureField(in view: some View) throws -> (ink: Int, fontWeight: Int) {
        let width: CGFloat = 340
        let height: CGFloat = 60
        let window = NSWindow(
            contentRect: NSRect(x: -20_000, y: -20_000, width: width, height: height),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let hosting = NSHostingView(
            rootView: view
                .frame(width: width, height: height, alignment: .leading)
                .background(.background.canvas)
                .environment(\.colorScheme, .light)
        )
        window.contentView = hosting
        window.orderFront(nil)
        defer {
            window.makeFirstResponder(nil)
            window.close()
        }
        for _ in 0..<10 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        var foundField: NSTextField?
        var stack: [NSView] = [hosting]
        while let current = stack.popLast() {
            if let textField = current as? NSTextField, textField.isEditable {
                foundField = textField
                break
            }
            stack.append(contentsOf: current.subviews)
        }
        let field = try #require(foundField, "editable NSTextField not mounted")
        // Unfocus so caret / selection highlight does not skew glyph ink comparison.
        window.makeFirstResponder(nil)
        for _ in 0..<4 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let rep = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let image = try #require(rep.cgImage)
        let font = try #require(field.font, "editable NSTextField reported nil font")
        return (inkedPixels(in: image, rows: 0..<image.height), NSFontManager.shared.weight(of: font))
    }

    let sampleText = "Inbox Projects"
    let regular = try measureField(
        in: TextField("List name", text: .constant(sampleText))
            .textFieldStyle(.framed)
    )
    let medium = try measureField(
        in: TextField("List name", text: .constant(sampleText))
            .textFieldStyle(.framed)
            .fontWeight(.medium)
    )
    #expect(
        medium.ink > regular.ink,
        "framed TextField with .fontWeight(.medium) ink (\(medium.ink)) did not exceed regular (\(regular.ink))"
    )
    #expect(
        medium.fontWeight > regular.fontWeight,
        "framed TextField with .fontWeight(.medium) weight (\(medium.fontWeight)) did not exceed regular (\(regular.fontWeight))"
    )

    let store = try makeBrowsingStore()
    let listID = try store.createView(NewTaskView(title: sampleText))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    _ = module.send(.action(.renameMenuItemChosen(listID)))
    let fieldItem = try #require(module.model.browsing.items.first { $0.id == listID })
    guard case .listField(let listFieldModel) = fieldItem.kind else {
        Issue.record("expected .listField item")
        return
    }
    let nameRow = try measureField(
        in: ListsListNameRow(listFieldModel, animateFromRow: false, send: { _ in })
    )
    #expect(
        nameRow.fontWeight == medium.fontWeight,
        "ListsListNameRow font weight (\(nameRow.fontWeight)) did not match Medium (\(medium.fontWeight))"
    )
}
}

/// `ListsInsertedRow` detects newly created `.listField` and `.areaField` rows absent from prior mounted items,
/// ignores initial mount, existing-row renames, non-field insertions, and drags, conserves total scroll height across
/// `[0, 1]` via `revealedHeight + scrollCompensationHeight`, clamps opacity on spring overshoot, and drops vertical
/// travel under Reduce Motion.
@MainActor
@Test func listsInsertedRowDetectsNewFieldsSkipsExistingAndInitialAndComputesMotionMetrics() throws {
    let store = try makeBrowsingStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    var generation: UInt64 = 0
    func nextGen() -> UInt64 {
        generation += 1
        return generation
    }

    let initialItems = module.model.browsing.items
    let initialIDs = Set(initialItems.map(\.id))

    // 1. Existing row rename (list & area) must NOT trigger row-insertion reveal.
    _ = module.send(.action(.renameMenuItemChosen(projects)))
    let renamingListItems = module.model.browsing.items
    #expect(
        ListsInsertedRow.detect(
            in: renamingListItems, previouslyMountedIDs: initialIDs, isDragging: false, nextGeneration: nextGen
        ) == nil,
        "renaming an existing list must not trigger row-insertion reveal"
    )
    // Initial mount with an already-open field must also NOT trigger row-insertion reveal.
    #expect(
        ListsInsertedRow.detect(
            in: renamingListItems,
            previouslyMountedIDs: Set(renamingListItems.map(\.id)),
            isDragging: false,
            nextGeneration: nextGen
        ) == nil,
        "initial mount with an open field must not trigger row-insertion reveal"
    )
    _ = module.send(.action(.titleFieldCancelled))

    _ = module.send(.action(.renameMenuItemChosen(work)))
    #expect(
        ListsInsertedRow.detect(
            in: module.model.browsing.items,
            previouslyMountedIDs: initialIDs,
            isDragging: false,
            nextGeneration: nextGen
        ) == nil,
        "renaming an existing area must not trigger row-insertion reveal"
    )
    _ = module.send(.action(.titleFieldCancelled))

    // 2. Creating a new list triggers ListsInsertedRow (isArea == false), suppressed while dragging.
    let beforeNewListIDs = Set(module.model.browsing.items.map(\.id))
    _ = module.send(.action(.newListMenuItemChosen(in: projects)))
    let afterNewListItems = module.model.browsing.items
    let newListID = try #require(module.model.browsing.renaming)
    let insertedList = try #require(
        ListsInsertedRow.detect(
            in: afterNewListItems,
            previouslyMountedIDs: beforeNewListIDs,
            isDragging: false,
            nextGeneration: nextGen
        ),
        "newly created .listField did not trigger ListsInsertedRow"
    )
    #expect(insertedList.id == newListID)
    #expect(!insertedList.isArea)
    #expect(
        ListsInsertedRow.detect(
            in: afterNewListItems,
            previouslyMountedIDs: beforeNewListIDs,
            isDragging: true,
            nextGeneration: nextGen
        ) == nil,
        "active drag must suppress insertion reveal"
    )
    _ = module.send(.action(.titleFieldSubmitted))

    // 3. Creating a new area triggers ListsInsertedRow (isArea == true).
    let beforeNewAreaIDs = Set(module.model.browsing.items.map(\.id))
    _ = module.send(.action(.newAreaMenuItemChosen))
    let afterNewAreaItems = module.model.browsing.items
    let newAreaID = try #require(module.model.browsing.renaming)
    let insertedArea = try #require(
        ListsInsertedRow.detect(
            in: afterNewAreaItems,
            previouslyMountedIDs: beforeNewAreaIDs,
            isDragging: false,
            nextGeneration: nextGen
        ),
        "newly created .areaField did not trigger ListsInsertedRow"
    )
    #expect(insertedArea.id == newAreaID)
    #expect(insertedArea.isArea)
    #expect(insertedArea.generation > insertedList.generation)
    _ = module.send(.action(.titleFieldSubmitted))

    // 4. Non-field newly appearing items (e.g. from external sync or reveal) do not trigger insertion reveal.
    let syncedID = try store.createView(NewTaskView(title: "Synced list"))
    let refreshedModule = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let itemsWithSynced = refreshedModule.model.browsing.items
    #expect(itemsWithSynced.contains { $0.id == syncedID })
    #expect(
        ListsInsertedRow.detect(
            in: itemsWithSynced,
            previouslyMountedIDs: Set(afterNewAreaItems.map(\.id)),
            isDragging: false,
            nextGeneration: nextGen
        ) == nil,
        "non-field inserted .list row must not trigger active-field insertion reveal"
    )

    // 5. Scroll height compensation, animation tokens, and Reduce Motion.
    let natural: CGFloat = 48
    #expect(ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: 0, reduceMotion: false) == natural)
    #expect(ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: 0.5, reduceMotion: false) == 24)
    #expect(ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: 1, reduceMotion: false) == 0)
    #expect(ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: 1.02, reduceMotion: false) == 0)
    #expect(
        ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: -0.05, reduceMotion: false)
            == natural
    )

    // Reduce Motion keeps zero compensation spacer.
    for sample in [CGFloat(0), 0.5, 1, 1.05] {
        #expect(
            ListsInsertedRow.scrollCompensationHeight(naturalHeight: natural, progress: sample, reduceMotion: true) == 0
        )
    }

    #expect(ListsInsertedRow.revealAnimation(reduceMotion: false) == .enter)
    #expect(ListsInsertedRow.revealAnimation(reduceMotion: true) == .fade)
    #expect(abs(ListsInsertedRow.fallbackSettleDuration(reduceMotion: false) - 0.85) < 0.001)
    #expect(abs(ListsInsertedRow.fallbackSettleDuration(reduceMotion: true) - 0.2) < 0.001)
}

/// Inserting a new list or area in `ListsBrowsingView` starts Frame 0 at height 0 under normal motion (holding lower
/// siblings in place while immediately reporting the full natural target frame and mounting the editable field with
/// unbroken identity across animation settle), jumps Frame 0 directly to full height under Reduce Motion, leaves
/// existing-row renames unaffected, and reveals a newly inserted lower row cleanly when the viewport shrinks for a
/// keyboard without under-scrolling.
extension TypingInAWindow {
@Test func listsBrowsingViewAnimatesNewListAndAreaInsertionWithReduceMotionAndFullHeightKeyboardReveal() throws {
    // Part A: Frame 0 unfold, unbroken field identity across settle, Reduce Motion, existing rename, and New area.
    let store = try makeBrowsingStore()
    let project = try store.createView(NewTaskView(title: "Project", color: .indigo, icon: "folder"))
    let core = try store.createView(NewTaskView(title: "Core", parent: project, color: .blue, icon: "list"))
    let spare = try store.createView(NewTaskView(title: "Spare", color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }
    let spareBeforeInsert = try #require(geometry.frames[spare], "Spare reported initial frame")

    // 1. Insert new list inside expanded Project: Frame 0 holds Spare in place while field mounts & reports full height.
    harness.send(.newListMenuItemChosen(in: project))
    let firstNewID = try #require(harness.model.browsing.renaming, "New list opened rename field")
    harness.layoutImmediate()

    let frame0NewRow = try #require(geometry.frames[firstNewID], "newly inserted row reported no frame on Frame 0")
    #expect(
        frame0NewRow.height >= .size.target.minimum - 1,
        "newly inserted row under-reported its natural frame height on Frame 0: \(frame0NewRow.height)"
    )
    let spareOnFrame0 = try #require(geometry.frames[spare], "Spare missing on Frame 0")
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        // `WestronUI`'s `.listRowAnimatesInsertion` reads SwiftUI's read-only `accessibilityReduceMotion`, so on hosts
        // with OS Reduce Motion enabled (such as headless CI VMs) Frame 0 opens directly at full height.
        #expect(
            spareOnFrame0.minY >= spareBeforeInsert.minY + frame0NewRow.height - 2,
            "OS Reduce Motion did not jump Frame 0 directly to full height: Spare at \(spareOnFrame0.minY) vs \(spareBeforeInsert.minY)"
        )
    } else {
        #expect(
            abs(spareOnFrame0.minY - spareBeforeInsert.minY) <= 2,
            "interior New list skipped Frame 0 unfold: Spare jumped from \(spareBeforeInsert.minY) to \(spareOnFrame0.minY)"
        )
    }
    let fieldOnFrame0 = try #require(harness.textField(placeholder: "List name"), "field did not mount on Frame 0")
    let initialFieldIdentity = ObjectIdentifier(fieldOnFrame0)

    // Pump past the full 0.35s + 0.5s settle window: Spare moves down by the new row's height and the same field stays mounted.
    for _ in 0..<20 {
        harness.pump()
    }
    let spareAfterSettle = try #require(geometry.frames[spare])
    #expect(
        spareAfterSettle.minY >= spareBeforeInsert.minY + frame0NewRow.height - 2,
        "Spare did not settle below newly inserted row: \(spareBeforeInsert.minY) -> \(spareAfterSettle.minY)"
    )
    let fieldAfterSettle = try #require(harness.textField(placeholder: "List name"), "field vanished after settle")
    #expect(
        ObjectIdentifier(fieldAfterSettle) == initialFieldIdentity,
        "inserted row's NSTextField was torn down and recreated when reveal animation settled"
    )
    harness.send(.titleFieldSubmitted)
    for _ in 0..<6 {
        harness.pump()
    }

    // 2. Existing row rename must NOT collapse/re-unfold lower siblings on Frame 0.
    let spareBeforeRename = try #require(geometry.frames[spare])
    harness.send(.renameMenuItemChosen(core))
    harness.layoutImmediate()
    let spareOnRenameFrame0 = try #require(geometry.frames[spare])
    #expect(
        spareOnRenameFrame0.minY >= spareBeforeRename.minY - 2,
        "existing row rename collapsed lower sibling on Frame 0: \(spareBeforeRename.minY) -> \(spareOnRenameFrame0.minY)"
    )
    harness.send(.titleFieldCancelled)
    for _ in 0..<6 {
        harness.pump()
    }

    // 3. Reduce Motion: inserting a new list jumps Frame 0 immediately to full height (zero vertical travel).
    let spareBeforeReduced = try #require(geometry.frames[spare])
    harness.setReduceMotion(true)
    harness.pump()
    harness.send(.newListMenuItemChosen(in: project))
    let reducedNewID = try #require(harness.model.browsing.renaming)
    harness.layoutImmediate()
    let reducedNewFrame = try #require(geometry.frames[reducedNewID])
    let spareReducedFrame0 = try #require(geometry.frames[spare])
    #expect(
        spareReducedFrame0.minY >= spareBeforeReduced.minY + reducedNewFrame.height - 2,
        "Reduce Motion did not jump Frame 0 directly to full height: Spare at \(spareReducedFrame0.minY) vs \(spareBeforeReduced.minY)"
    )
    harness.send(.titleFieldSubmitted)
    for _ in 0..<10 {
        harness.pump()
    }

    // 4. New area under normal motion: unfolds cleanly and reports its frame.
    harness.setReduceMotion(false)
    harness.pump()
    harness.send(.newAreaMenuItemChosen)
    let newAreaID = try #require(harness.model.browsing.renaming)
    for _ in 0..<20 {
        harness.pump()
    }
    #expect(harness.textField(placeholder: "AREA") != nil, "new area field stayed mounted after settle")
    #expect(geometry.frames[newAreaID] != nil, "new area reported its frame")
    harness.send(.titleFieldSubmitted)

    // Part B: Lower-row insertion + keyboard viewport shrink reveals the full natural row height without under-scrolling.
    let lowerStore = try makeBrowsingStore()
    for index in 1...14 {
        _ = try lowerStore.createView(NewTaskView(title: "Row \(index)"))
    }
    let lowerModule = try TaskViewList(
        store: lowerStore, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let lowerGeometry = ListsBrowsingDrag.Geometry()
    let lowerHarness = ListsScreenScrollHarness(module: lowerModule, width: 392, height: 700, geometry: lowerGeometry)
    defer { lowerHarness.close() }
    for _ in 0..<10 {
        lowerHarness.pump()
    }
    let lowerScroll = try #require(lowerHarness.enclosingScrollView(), "lower tree mounted an NSScrollView")
    #expect(lowerScroll.documentVisibleRect.minY <= 1, "lower tree starts at top")

    // Add a new list at the bottom (y ≈ 560, visible in 700 pt, covered once viewport shrinks to 350 pt) and shrink
    // mid-unfold (as when the software keyboard rises over a newly added lower row).
    lowerHarness.send(.newListMenuItemChosen(in: nil))
    let insertedBottomID = try #require(lowerHarness.model.browsing.renaming)
    lowerHarness.pump()
    lowerHarness.resize(height: 350)
    for _ in 0..<20 {
        lowerHarness.pump()
    }
    #expect(
        lowerScroll.documentVisibleRect.minY > 0,
        "lower-row insertion + keyboard shrink did not scroll down: y = \(lowerScroll.documentVisibleRect.minY), frame = \(String(describing: lowerGeometry.frames[insertedBottomID])), doc = \(String(describing: lowerScroll.documentView?.frame))"
    )
    let lowerField = try #require(lowerHarness.textField(placeholder: "List name"), "bottom inserted field missing")
    let lowerFieldFrame = lowerField.convert(lowerField.bounds, to: nil)
    #expect(
        lowerFieldFrame.minY >= -1 && lowerFieldFrame.maxY <= 350 + 1,
        "lower-row inserted field \(lowerFieldFrame) was under-scrolled outside the 350 pt shrunk viewport"
    )
    let lowerRowFrame = try #require(lowerGeometry.frames[insertedBottomID], "bottom inserted row reported no frame")
    #expect(
        lowerRowFrame.minY - lowerScroll.documentVisibleRect.minY >= -1
            && lowerRowFrame.maxY - lowerScroll.documentVisibleRect.minY <= 350 + 1,
        "lower-row natural frame \(lowerRowFrame) was under-scrolled at y = \(lowerScroll.documentVisibleRect.minY) in the 350 pt shrunk viewport"
    )
}

/// Live multi-frame check (#299): inserting a new `.listField` or `.areaField` above a sibling under normal motion
/// must interpolate intermediate row heights `0 < delta < fullHeight` across frames rather than snapping `0 -> full`
/// in one frame because an outer `.transaction` or `treeAnimation` killed `.listRowAnimatesInsertion`.
@Test func listsBrowsingViewInterpolatesInsertedListAndAreaHeightsAcrossLiveFrames() throws {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }

    let store = try makeBrowsingStore()
    let project = try store.createView(NewTaskView(title: "Project", color: .indigo, icon: "folder"))
    _ = try store.createView(NewTaskView(title: "Core", parent: project, color: .blue, icon: "list"))
    let spare = try store.createView(NewTaskView(title: "Spare", color: .orange, icon: "house"))

    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 700, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let spareBeforeList = try #require(geometry.frames[spare], "Spare missing before list insert")
    harness.send(.newListMenuItemChosen(in: project))
    let newListID = try #require(harness.model.browsing.renaming, "New list did not open field")
    harness.layoutImmediate()
    let newListFrame = try #require(geometry.frames[newListID], "new list frame missing on Frame 0")

    var listDeltas: [CGFloat] = []
    for _ in 0..<45 {
        harness.pump(0.016)
        if let spareFrame = geometry.frames[spare] {
            listDeltas.append(spareFrame.minY - spareBeforeList.minY)
        }
    }
    let finalListDelta = listDeltas.last ?? 0
    #expect(
        finalListDelta >= newListFrame.height - 2,
        "Spare did not reach full list height \(newListFrame.height): deltas=\(listDeltas)"
    )
    let listIntermediates = listDeltas.filter { $0 > 2 && $0 < finalListDelta - 2 }
    #expect(
        !listIntermediates.isEmpty,
        "new list insertion snapped without intermediate heights (0 intermediate frames strictly between 2 and \(finalListDelta - 2)): \(listDeltas)"
    )

    harness.send(.titleFieldSubmitted)
    for _ in 0..<6 {
        harness.pump()
    }

    // Verify `.areaField` insertion also unfolds smoothly across live frames (measuring `WestronUI.Rule()` contrast
    // clear of the leading `"AREA"` `NSTextField` so caret blink never adds noise).
    harness.send(.newAreaMenuItemChosen)
    let newAreaID = try #require(harness.model.browsing.renaming, "New area did not open field")
    harness.layoutImmediate()
    let newAreaFrame = try #require(geometry.frames[newAreaID], "new area frame missing on Frame 0")
    #expect(
        newAreaFrame.height >= .size.target.minimum - 1,
        "new area under-reported its natural height on Frame 0: \(newAreaFrame.height)"
    )
    func sampleAreaRuleEnergy() throws -> Int {
        let image = try #require(harness.snapshotImage(), "could not snapshot new area frame")
        let scale = CGFloat(image.width) / 392
        let rowMinY = Int(floor(newAreaFrame.minY * scale))
        let rowMaxY = Int(ceil(newAreaFrame.maxY * scale))
        let ruleMinX = Int(floor(140 * scale))
        let ruleMaxX = Int(ceil(340 * scale))
        return inkEnergy(in: image, rows: rowMinY..<rowMaxY, columns: ruleMinX..<ruleMaxX)
    }

    let areaFrame0Energy = try sampleAreaRuleEnergy()
    var areaEnergies: [Int] = [areaFrame0Energy]
    for _ in 0..<45 {
        harness.pump(0.016)
        areaEnergies.append(try sampleAreaRuleEnergy())
    }
    let finalAreaEnergy = areaEnergies.last ?? 0
    #expect(finalAreaEnergy > 500, "new area Rule did not settle visibly: energies=\(areaEnergies)")
    #expect(
        areaFrame0Energy <= finalAreaEnergy / 10,
        "new area skipped Frame 0 unfold: frame0=\(areaFrame0Energy) vs final=\(finalAreaEnergy)"
    )
    let areaIntermediates = areaEnergies.filter { $0 > finalAreaEnergy / 10 && $0 < finalAreaEnergy * 95 / 100 }
    #expect(
        !areaIntermediates.isEmpty,
        "new area insertion snapped without intermediate reveal frames (0 samples strictly between 10% and 95% of \(finalAreaEnergy)): \(areaEnergies)"
    )

    harness.send(.titleFieldSubmitted)
    for _ in 0..<6 {
        harness.pump()
    }

    // Verify Reduce Motion skips intermediate heights and jumps immediately to full natural height.
    let spareBeforeReduced = try #require(geometry.frames[spare], "Spare missing before Reduce Motion insert")
    harness.setReduceMotion(true)
    harness.pump()
    harness.send(.newListMenuItemChosen(in: project))
    let reducedID = try #require(harness.model.browsing.renaming)
    harness.layoutImmediate()
    let reducedFrame = try #require(geometry.frames[reducedID])
    let spareReduced = try #require(geometry.frames[spare])
    #expect(
        spareReduced.minY >= spareBeforeReduced.minY + reducedFrame.height - 2,
        "Reduce Motion did not start at full height immediately: \(spareBeforeReduced.minY) -> \(spareReduced.minY)"
    )
}
}

/// In edit mode on a wide tree (`contentWidth > viewport.width`), an area row pins its trailing grip inside the visible
/// viewport so `isInGripTarget` succeeds at the visible trailing edge, while `WestronUI.Rule(row.label)` still draws
/// its horizontal divider line across the visible row width instead of collapsing into a short stub (#295).
@MainActor
@Test func editModeAreaRowKeepsGripReachableAndFullWidthRuleInWideTree() throws {
    let store = try makeBrowsingStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    var parent: ViewID? = work
    for depth in 0..<10 {
        let title = depth == 9 ? "Deeply nested project list with a very long title" : "Branch \(depth)"
        parent = try store.createView(NewTaskView(title: title, parent: parent))
    }
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: browsingDay, capabilities: browsingPhone
    )
    _ = module.send(.action(.editMenuItemChosen))

    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsScreenScrollHarness(module: module, width: 392, height: 600, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    #expect(geometry.contentWidth > 392 + 100, "deep chain widened tree beyond 392 pt: \(geometry.contentWidth)")
    let areaFrame = try #require(geometry.frames[work], "Work area row reported its frame")
    let grips = geometry.gripFrames(in: .leftToRight)
    let areaGrip = try #require(grips[work], "Work area row reported its pinned grip")
    #expect(areaGrip.maxX <= 392, "Work area grip \(areaGrip) must stay inside visible 392 pt viewport")

    let entries = ListsBrowsingDrag.entries(of: harness.model.browsing.items)
    #expect(
        ListsBrowsingDrag.isInGripTarget(
            CGPoint(x: areaGrip.midX, y: areaGrip.midY),
            among: entries,
            frames: geometry.frames,
            gripFrames: grips,
            layoutDirection: .leftToRight,
            minimumTarget: .size.target.minimum
        ),
        "area grip \(areaGrip) must be hit-testable inside visible viewport"
    )

    // Render the visible viewport bitmap and verify the horizontal rule line of `WestronUI.Rule("Work")` actually draws
    // ink across the middle of the row (well past the ~50 pt "Work" label and before the pinned grip), proving it did
    // not collapse into a short stub under `.listRowPinsTrailing()`.
    let image = try #require(harness.snapshotImage(), "could not snapshot edit-mode wide tree")
    let scale = CGFloat(image.width) / 392
    let rowMinY = Int(floor(areaFrame.minY * scale))
    let rowMaxY = Int(ceil(areaFrame.maxY * scale))
    let midSpanMinX = Int(floor(160 * scale))
    let midSpanMaxX = Int(ceil(260 * scale))
    let ruleInk = inkedPixels(in: image, rows: rowMinY..<rowMaxY, columns: midSpanMinX..<midSpanMaxX, threshold: 8)
    #expect(
        ruleInk >= 80,
        "Work's Rule line collapsed into a stub: only \(ruleInk) inked pixels across x=160...260 in row \(areaFrame)"
    )
}

/// On macOS (`hasEditMode == false`, `width == .wide`), `ListsSidebar` renders cleanly across browsing, renaming list
/// and area, refused name, and empty state in light and dark, draws native compact 28 pt sidebar rows (omitting
/// `.listRowNavigation()`), keeps unnamed `.area(AreaRule)` dividers comfortably hit-testable (~28 pt), and keeps the
/// framed `"Search"` field in its bottom bar inert so clicking it never focuses an `NSTextField` (#301).
extension TypingInAWindow {
@Test func macListsSidebarRendersCompactRowsAndInertBottomBarSearchField() throws {
    let store = try makeBrowsingStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    _ = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))

    let macCaps = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide, day: browsingDay, capabilities: macCaps
    )

    func render(_ model: TaskViewList.Model) throws {
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = ListsSidebar(model: model, send: { _ in })
                .frame(width: 260, height: 640)
                .environment(\.colorScheme, scheme)
            let image = try #require(ImageRenderer(content: view).cgImage, "ListsSidebar produced no image in \(scheme)")
            #expect(image.width > 0 && image.height > 0)
        }
    }

    try render(module.model)

    // Renaming a list, refusing an empty title, and renaming an area all render cleanly in light & dark.
    _ = module.send(.action(.renameMenuItemChosen(projects)))
    try render(module.model)
    _ = module.send(.action(.titleFieldChanged("")))
    _ = module.send(.action(.titleFieldSubmitted))
    #expect(module.model.problem != nil)
    try render(module.model)
    _ = module.send(.action(.titleFieldCancelled))
    _ = module.send(.action(.renameMenuItemChosen(work)))
    try render(module.model)
    _ = module.send(.action(.titleFieldCancelled))

    // Mount in a real NSWindow to verify native compact 28 pt Mac sidebar rows, unnamed area divider hit height, and
    // inert Search field in the bottom bar.
    let geometry = ListsBrowsingDrag.Geometry()
    let harness = ListsSidebarHarness(module: module, width: 260, height: 640, geometry: geometry)
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    let projectFrame = try #require(geometry.frames[projects], "Projects row reported no frame")
    #expect(
        projectFrame.height >= 26 && projectFrame.height <= 32,
        "Mac sidebar row should use native compact ~28 pt height, got \(projectFrame.height)"
    )
    let unnamedFrame = try #require(geometry.frames[unnamed], "Unnamed area divider reported no frame")
    #expect(
        unnamedFrame.height >= .size.target.minimum - 1,
        "Unnamed area divider hit height \(unnamedFrame.height) is below minimum target \(CGFloat.size.target.minimum)"
    )

    // Clicking in the bottom bar's inert Search field (left side, near the bottom of the 640 pt sidebar) must NOT
    // focus any NSTextField / field editor.
    harness.click(atHostPoint: NSPoint(x: 90, y: 616))
    for _ in 0..<6 {
        harness.pump()
    }
    #expect(!(harness.window.firstResponder is NSText), "clicking inert Search field focused an NSText field editor")
    #expect(!(harness.window.firstResponder is NSTextField), "clicking inert Search field focused an NSTextField")
}

/// `ListsDragCard` renders non-editing Mac list rows (count, no grip) as well as both named and unnamed
/// `.area(AreaRule)` divider lines cleanly, with visible rule ink crossing the unnamed card (#301).
@Test func listsDragCardRendersMacListAndNamedAndUnnamedAreaRules() throws {
    let store = try makeBrowsingStore()
    try store.createTask(NewTask(title: "Inbox task"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide, day: browsingDay,
        capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    )

    let inboxItem = try #require(module.model.browsing.items.first { $0.id == BuiltInTaskViews.inbox })
    let workItem = try #require(module.model.browsing.items.first { $0.id == work })
    let unnamedItem = try #require(module.model.browsing.items.first { $0.id == unnamed })

    for item in [inboxItem, workItem, unnamedItem] {
        let card = ListsDragCard(kind: item.kind, isHighlighted: true, usesNavigationRowStyle: false)
            .frame(width: 244)
            .padding(.space100)
            .background(.background.canvas)
            .environment(\.colorScheme, .light)
        let image = try #require(ImageRenderer(content: card).cgImage, "ListsDragCard produced no image for \(item.id)")
        #expect(image.width > 0 && image.height > 0)
        if item.id == unnamed {
            let ink = inkedPixels(in: image, rows: 0..<image.height, columns: 40..<(image.width - 40), threshold: 8)
            #expect(ink > 100, "unnamed area drag card rendered no visible rule/card ink: \(ink) pixels")
        }
    }
}

/// Live Mac sidebar drag without edit mode (`hasEditMode == false`) through `ListsSidebar(..., geometry:, driver:)`:
/// lifting a list or an unnamed `.area(AreaRule)` opens the live slot and mounts the floating card, moving updates the
/// slot, and releasing sends `.rowDropped`, mutates the tree, and settles cleanly (#301).
@Test func macListsSidebarLiveDragMovesListAndUnnamedAreaAndSettles() throws {
    let store = try makeBrowsingStore()
    let alpha = try store.createView(NewTaskView(title: "Alpha", color: .blue, icon: "list"))
    let beta = try store.createView(NewTaskView(title: "Beta", color: .green, icon: "list"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let gamma = try store.createView(NewTaskView(title: "Gamma", parent: unnamed, color: .orange, icon: "house"))

    let macCaps = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    let module = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide, day: browsingDay, capabilities: macCaps
    )
    let geometry = ListsBrowsingDrag.Geometry()
    let driver = ListsBrowsingDrag.PhaseDriver()
    let harness = ListsSidebarHarness(
        module: module, width: 260, height: 640, geometry: geometry, driver: driver, reduceMotion: true
    )
    defer { harness.close() }
    for _ in 0..<10 {
        harness.pump()
    }

    // 1. Live drag of Beta above Alpha without edit mode.
    let alphaFrame = try #require(geometry.frames[alpha])
    let betaFrame = try #require(geometry.frames[beta])
    driver.send(.began(CGPoint(x: betaFrame.midX, y: betaFrame.midY)))
    for _ in 0..<4 { harness.pump(0.02) }
    #expect(geometry.slotFrame != nil, "live Mac list drag opened no slot")
    #expect(geometry.cardFrame != nil, "live Mac list drag mounted no floating card")

    driver.send(.changed(CGPoint(x: alphaFrame.midX, y: alphaFrame.minY + 2)))
    for _ in 0..<4 { harness.pump(0.02) }
    driver.send(.ended)
    for _ in 0..<15 { harness.pump(0.03) }

    let idsAfterListDrag = harness.model.browsing.items.map(\.id)
    let betaPos = try #require(idsAfterListDrag.firstIndex(of: beta))
    let alphaPos = try #require(idsAfterListDrag.firstIndex(of: alpha))
    #expect(betaPos < alphaPos, "Beta did not move above Alpha: \(idsAfterListDrag)")
    #expect(geometry.slotFrame == nil, "open slot did not clear after drop")

    // 2. Live drag of unnamed area divider above Beta (and Gamma stays where it was).
    let unnamedFrame = try #require(geometry.frames[unnamed])
    let movedBetaFrame = try #require(geometry.frames[beta])
    driver.send(.began(CGPoint(x: unnamedFrame.midX, y: unnamedFrame.midY)))
    for _ in 0..<4 { harness.pump(0.02) }
    #expect(geometry.slotFrame != nil, "live Mac unnamed-area drag opened no slot")
    #expect(geometry.cardFrame != nil, "live Mac unnamed-area drag mounted no floating card")

    driver.send(.changed(CGPoint(x: movedBetaFrame.midX, y: movedBetaFrame.minY + 2)))
    for _ in 0..<4 { harness.pump(0.02) }
    driver.send(.ended)
    for _ in 0..<15 { harness.pump(0.03) }

    let idsAfterAreaDrag = harness.model.browsing.items.map(\.id)
    let unnamedPos = try #require(idsAfterAreaDrag.firstIndex(of: unnamed))
    let betaPosAfter = try #require(idsAfterAreaDrag.firstIndex(of: beta))
    let gammaPosAfter = try #require(idsAfterAreaDrag.firstIndex(of: gamma))
    #expect(unnamedPos < betaPosAfter, "unnamed area divider did not move above Beta")
    #expect(gammaPosAfter > betaPosAfter, "Gamma stayed stationary when unnamed area divider moved")
    #expect(geometry.slotFrame == nil, "open slot did not clear after unnamed area drop")
}
}

@MainActor @Observable private final class ListsSidebarHarness {
    private let module: TaskViewList
    private let width: CGFloat
    private let height: CGFloat
    private let reduceMotion: Bool
    private(set) var model: TaskViewList.Model
    @ObservationIgnored private let geometry: ListsBrowsingDrag.Geometry
    @ObservationIgnored private let driver: ListsBrowsingDrag.PhaseDriver?
    @ObservationIgnored let window: NSWindow

    init(
        module: TaskViewList,
        width: CGFloat = 260,
        height: CGFloat = 640,
        geometry: ListsBrowsingDrag.Geometry = ListsBrowsingDrag.Geometry(),
        driver: ListsBrowsingDrag.PhaseDriver? = nil,
        reduceMotion: Bool = false
    ) {
        self.module = module
        self.width = width
        self.height = height
        self.geometry = geometry
        self.driver = driver
        self.reduceMotion = reduceMotion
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

    func pump(_ duration: TimeInterval = 0.05) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(duration))
    }

    func click(atHostPoint hostPoint: NSPoint) {
        guard let host = window.contentView else { return }
        let point = host.convert(hostPoint, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) else { return }
            window.sendEvent(event)
        }
    }

    func close() {
        window.makeFirstResponder(nil)
        window.close()
    }

    private struct HarnessView: View {
        let harness: ListsSidebarHarness

        var body: some View {
            ListsSidebar(
                model: harness.model,
                send: harness.send,
                geometry: harness.geometry,
                driver: harness.driver
            )
            .frame(width: harness.width, height: harness.height)
            .environment(\.listsReduceMotionOverride, harness.reduceMotion)
        }
    }
}

@MainActor @Observable private final class ListsScreenScrollHarness {
    private let module: TaskViewList
    private(set) var height: CGFloat
    private(set) var width: CGFloat
    private(set) var dynamicTypeSize: DynamicTypeSize
    private(set) var fontWidth: Font.Width
    private(set) var reduceMotion: Bool
    private(set) var model: TaskViewList.Model
    @ObservationIgnored private let geometry: ListsBrowsingDrag.Geometry?
    @ObservationIgnored private let window: NSWindow

    init(
        module: TaskViewList,
        width: CGFloat = 392,
        height: CGFloat = 400,
        dynamicTypeSize: DynamicTypeSize = .large,
        fontWidth: Font.Width = .standard,
        reduceMotion: Bool = false,
        geometry: ListsBrowsingDrag.Geometry? = nil
    ) {
        self.module = module
        self.width = width
        self.height = height
        self.dynamicTypeSize = dynamicTypeSize
        self.fontWidth = fontWidth
        self.reduceMotion = reduceMotion
        self.model = module.model
        self.geometry = geometry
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

    func resize(width: CGFloat) {
        self.width = width
        window.setContentSize(NSSize(width: width, height: height))
    }

    func resize(height: CGFloat) {
        self.height = height
        window.setContentSize(NSSize(width: width, height: height))
    }

    func setDynamicTypeSize(_ size: DynamicTypeSize) {
        dynamicTypeSize = size
    }

    func setFontWidth(_ width: Font.Width) {
        fontWidth = width
    }

    func setReduceMotion(_ reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
    }

    func layoutImmediate() {
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func pump(_ duration: TimeInterval = 0.05) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(duration))
    }

    func isExpanded(of id: ViewID) -> Bool? {
        for item in model.browsing.items where item.id == id {
            if case .list(let list) = item.kind {
                return list.isExpanded
            }
        }
        return nil
    }

    /// Sends a real AppKit mouse click to the trailing disclosure chevron cell of an unscrolled row frame in
    /// `ListsBrowsingView`'s tree coordinate space (`ListRow` trailing padding 12 pt + half of macOS 28 pt target).
    func clickDisclosure(of rowFrame: CGRect) {
        guard let host = window.contentView else { return }
        let chevronInHost = NSPoint(x: rowFrame.maxX - 26, y: rowFrame.midY)
        let point = host.convert(chevronInHost, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ) else { return }
            window.sendEvent(event)
        }
    }

    func snapshotImage() -> CGImage? {
        guard let host = window.contentView,
              let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
        else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    func close() {
        window.makeFirstResponder(nil)
        window.close()
    }

    func enclosingScrollView() -> NSScrollView? {
        guard let root = window.contentView else { return nil }
        return findScrollView(in: root)
    }

    /// The text field drawn with the placeholder, and nil when none is.
    func textField(placeholder: String) -> NSTextField? {
        guard let root = window.contentView else { return nil }
        var stack: [NSView] = [root]
        while let view = stack.popLast() {
            if let field = view as? NSTextField, field.isEditable, field.placeholderString == placeholder {
                return field
            }
            stack.append(contentsOf: view.subviews)
        }
        return nil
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
            Group {
                if let geometry = harness.geometry {
                    ListsBrowsingView(browsing: harness.model.browsing, send: harness.send, geometry: geometry)
                } else {
                    ListsScreen(model: harness.model, send: harness.send)
                }
            }
            .frame(width: harness.width, height: harness.height)
            .environment(\.dynamicTypeSize, harness.dynamicTypeSize)
            .environment(\.listsReduceMotionOverride, harness.reduceMotion)
            .fontWidth(harness.fontWidth)
        }
    }
}
