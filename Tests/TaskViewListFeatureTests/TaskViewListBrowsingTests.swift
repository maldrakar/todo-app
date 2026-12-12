// Tests/TaskViewListFeatureTests/TaskViewListBrowsingTests.swift
import FeatureModule
import SQLiteKit
import Testing
import TestSupport
import TodoCore
import WestronContract
import WestronTokens
@testable import TaskViewListFeature

private typealias Action = TaskViewList.UserAction
private typealias Browsing = TaskViewList.Model.Browsing

private let iPad = WindowCapabilities(opensWindowsBeside: true, hasEditMode: true)
private let mac = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)

private func makeList(
    _ store: Store, width: WindowWidth = .narrow, capabilities: WindowCapabilities = iPhone
) throws -> TaskViewList {
    try TaskViewList(store: store, route: .init(list: nil), width: width, day: testDay, capabilities: capabilities)
}

// MARK: - Color and icon mapping

@Test func browsingMapsStoredColorNamesToWestronCategories() {
    // Settled owner decisions for the two pilot colors absent from Westron.Category:
    #expect(TaskViewList.westronCategory(for: "rose") == .pink)
    #expect(TaskViewList.westronCategory(for: "stone") == nil)

    // Every other TaskViewColor maps by raw value:
    #expect(TaskViewList.westronCategory(for: "blue") == .blue)
    #expect(TaskViewList.westronCategory(for: "amber") == .amber)
    #expect(TaskViewList.westronCategory(for: "green") == .green)
    #expect(TaskViewList.westronCategory(for: "indigo") == .indigo)
    #expect(TaskViewList.westronCategory(for: "teal") == .teal)
    #expect(TaskViewList.westronCategory(for: "pink") == .pink)
    #expect(TaskViewList.westronCategory(for: "orange") == .orange)
    #expect(TaskViewList.westronCategory(for: "violet") == .violet)
    #expect(TaskViewList.westronCategory(for: "sky") == .sky)

    // Westron categories not in TaskViewColor still resolve if synced by name:
    for category in Westron.Category.allCases {
        #expect(TaskViewList.westronCategory(for: category.rawValue) == category)
    }

    // Absent, empty, or unknown names produce the neutral tile (nil):
    #expect(TaskViewList.westronCategory(for: nil) == nil)
    #expect(TaskViewList.westronCategory(for: "") == nil)
    #expect(TaskViewList.westronCategory(for: "chartreuse") == nil)
}

@Test func browsingMapsStoredIconNamesToWestronIconsWithFallback() {
    for icon in Westron.Icon.allCases {
        #expect(TaskViewList.westronIcon(for: icon.rawValue) == icon)
    }
    #expect(TaskViewList.westronIcon(for: nil) == .fallback)
    #expect(TaskViewList.westronIcon(for: "") == .fallback)
    #expect(TaskViewList.westronIcon(for: "nonexistent-glyph") == .fallback)
    #expect(Westron.Icon.fallback == .bullets)
}

// MARK: - Built-ins, areas, nesting, counts, and folds

@Test func browsingBuiltInsHavePrototypeIconsCategoriesAndCounts() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Inbox task"))
    try store.createTask(NewTask(title: "Today task", when: testDay.day))
    try store.createTask(NewTask(title: "Upcoming task", when: testDay.day.advanced(by: 1)))
    let list = try makeList(store)
    let browsing = list.model.browsing

    #expect(browsing.groups.count == 1)
    #expect(browsing.groups[0].header == nil)
    let rootNodes = browsing.groups[0].rootNodeIndices.map { browsing.nodes[$0] }
    #expect(rootNodes.map(\.title) == ["Inbox", "Today", "Upcoming", "Logbook", "Trash"])
    #expect(rootNodes.map(\.icon) == [.tray, .sun, .calendar, .logbook, .trash])
    #expect(rootNodes.map(\.category) == [.blue, .amber, .pink, .green, nil])
    #expect(rootNodes.map(\.level) == [0, 0, 0, 0, 0])
    #expect(rootNodes.map(\.count) == ["1", "1", "1", nil, nil])
    #expect(rootNodes.map(\.isSelected) == [true, false, false, false, false])
    #expect(rootNodes.allSatisfy { $0.childIndices.isEmpty && $0.toggleAction == nil })
}

@Test func browsingBuildsNamedAndUnnamedAreasAndNestedFolders() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects, color: .violet, icon: "wrench"))
    let tokens = try store.createView(NewTaskView(title: "Tokens", parent: design, color: .violet, icon: "bullets"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let home = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))

    let list = try makeList(store)
    let browsing = list.model.browsing

    #expect(browsing.groups.count == 3)
    #expect(browsing.groups[0].header == nil)
    #expect(browsing.groups[1].header?.id == work)
    #expect(browsing.groups[1].header?.label == "WORK")
    #expect(browsing.groups[2].header?.id == unnamed)
    #expect(browsing.groups[2].header?.label == nil)

    let workRoots = browsing.groups[1].rootNodeIndices.map { browsing.nodes[$0] }
    #expect(workRoots.map(\.id) == [projects])
    let projectsNode = workRoots[0]
    #expect(projectsNode.level == 0)
    #expect(projectsNode.isExpanded == true)
    #expect(projectsNode.toggleAction == .disclosureTapped(projects))
    #expect(projectsNode.selectAction == .rowSelected(projects))
    #expect(projectsNode.childIndices.count == 1)

    let designNode = browsing.nodes[projectsNode.childIndices[0]]
    #expect(designNode.id == design)
    #expect(designNode.level == 1)
    #expect(designNode.category == .violet)
    #expect(designNode.icon == .wrench)
    #expect(designNode.toggleAction == .disclosureTapped(design))
    #expect(designNode.childIndices.count == 1)

    let tokensNode = browsing.nodes[designNode.childIndices[0]]
    #expect(tokensNode.id == tokens)
    #expect(tokensNode.level == 2)
    #expect(tokensNode.childIndices.isEmpty)
    #expect(tokensNode.toggleAction == nil)

    let unnamedRoots = browsing.groups[2].rootNodeIndices.map { browsing.nodes[$0] }
    #expect(unnamedRoots.map(\.id) == [home])
    #expect(unnamedRoots[0].level == 0)
    #expect(unnamedRoots[0].category == .orange)
    #expect(unnamedRoots[0].icon == .house)
}

@Test func browsingCollapsedFolderKeepsChildrenAndTransfersHighlightToOutermostCollapsedAncestor() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects))
    let tokens = try store.createView(NewTaskView(title: "Tokens", parent: design))
    let list = try makeList(store)

    // Select deepest leaf while everything is expanded.
    #expect(list.send(.action(.rowSelected(tokens))) == nil)
    func node(_ id: ViewID) -> Browsing.Node? {
        list.model.browsing.nodes.first { $0.id == id }
    }
    #expect(node(projects)?.isSelected == false)
    #expect(node(design)?.isSelected == false)
    #expect(node(tokens)?.isSelected == true)

    // Collapse Design system: highlight moves to Design system, and Tokens stays in `nodes` for DisclosureGroup.
    #expect(list.send(.action(.disclosureTapped(design))) == nil)
    #expect(node(design)?.isExpanded == false)
    #expect(node(design)?.childIndices.count == 1)
    #expect(node(design)?.isSelected == true)
    #expect(node(tokens)?.isSelected == false)

    // Collapse Projects too: highlight moves to outermost collapsed ancestor (Projects).
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(node(projects)?.isExpanded == false)
    #expect(node(projects)?.isSelected == true)
    #expect(node(design)?.isSelected == false)
    #expect(node(tokens)?.isSelected == false)

    // Unfold Projects: Design system is still collapsed, so Design system carries the highlight.
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(node(projects)?.isExpanded == true)
    #expect(node(projects)?.isSelected == false)
    #expect(node(design)?.isSelected == true)

    // Uncover (Back on phone): nothing stays selected.
    #expect(list.send(.uncovered) == nil)
    #expect(list.model.browsing.nodes.allSatisfy { !$0.isSelected })
}

// MARK: - Menus and bottom bar

@Test func browsingMenusMatchPrototypeItemsAndCapabilities() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work))

    // iPhone: hasEditMode = true, opensWindowsBeside = false.
    let phoneList = try makeList(store, capabilities: iPhone)
    let phoneBrowsing = phoneList.model.browsing

    let projectsNode = try #require(phoneBrowsing.nodes.first { $0.id == projects })
    #expect(projectsNode.menu == Browsing.ContextMenu(sections: [
        .init(items: [
            .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(projects)),
            .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: projects)),
            .init(title: "Move to…", icon: .folder, isDestructive: false, action: .moveToMenuItemChosen(projects)),
        ]),
        .init(items: [
            .init(title: "Delete", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(projects)),
        ]),
    ]))

    let workHeader = try #require(phoneBrowsing.groups.compactMap(\.header).first { $0.id == work })
    #expect(workHeader.menu == Browsing.ContextMenu(sections: [
        .init(items: [
            .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(work)),
            .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: work)),
        ]),
        .init(items: [
            .init(title: "Delete area", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(work)),
        ]),
    ]))

    // Bottom bar on iPhone: More (secondary/m/ellipsis), Search (framed/m/magnifier), Add (primary/m/plus).
    #expect(phoneBrowsing.bar.more == Browsing.FloatingMenuButton(
        label: "More", icon: .ellipsis, variant: .secondary, size: .m,
        menu: .init(sections: [
            .init(items: [.init(title: "Edit", icon: .grip, isDestructive: false, action: .editMenuItemChosen)]),
        ])
    ))
    #expect(phoneBrowsing.bar.search == Browsing.SearchField(
        placeholder: "Search", variant: .framed, size: .m, leadingIcon: .magnifier
    ))
    #expect(phoneBrowsing.bar.add == Browsing.FloatingMenuButton(
        label: "Add", icon: .plus, variant: .primary, size: .m,
        menu: .init(sections: [
            .init(items: [
                .init(title: "New task", icon: .checkCircle, isDestructive: false, action: .newTaskMenuItemChosen),
                .init(title: "New list", icon: .list, isDestructive: false, action: .newListMenuItemChosen(in: nil)),
                .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
            ]),
        ])
    ))

    // iPad: opensWindowsBeside = true adds "Open in new window".
    let padList = try makeList(store, capabilities: iPad)
    let padProjects = try #require(padList.model.browsing.nodes.first { $0.id == projects })
    #expect(padProjects.menu.sections[0].items.map(\.title) == ["Rename", "New list", "Open in new window", "Move to…"])
    #expect(padProjects.menu.sections[0].items[2] == .init(
        title: "Open in new window", icon: .newWindow, isDestructive: false,
        action: .openInNewWindowMenuItemChosen(projects)
    ))

    // Mac: hasEditMode = false omits More button.
    let macList = try makeList(store, capabilities: mac)
    #expect(macList.model.browsing.bar.more == nil)
}

// MARK: - Deep chain without recursion (wasm32 64 KiB stack)

@Test func browsingReadsAThousandDeepChainIteratively() throws {
    let store = try makeStore()
    let stamp = HLC(millis: 1, counter: 0)
    var ops: [JournalOperation] = []
    var ids: [String] = []
    for depth in 0..<1_000 {
        let id = "deep-\(depth)"
        let fields: [(String, Value)] = [
            ("title", .text("d\(depth)")), ("parent", depth == 0 ? .null : .text(ids[depth - 1])),
            ("rank", .text(Rank.initial)), ("deleted", Value(false)),
        ]
        ops += fields.map {
            JournalOperation(entity: .view, entityID: id, field: $0.0, value: $0.1, clock: stamp, device: store.deviceID)
        }
        ids.append(id)
    }
    try store.apply(ops)

    let list = try makeList(store)
    let first = list.model.browsing
    let second = list.model.browsing
    #expect(first == second, "flat Equatable comparison does not recurse over depth")

    let deepNodes = first.nodes.filter { $0.id.rawValue.hasPrefix("deep-") }
    #expect(deepNodes.map(\.id.rawValue) == ids)
    #expect(deepNodes.map(\.level) == Array(0..<1_000))
    for i in 0..<999 {
        #expect(deepNodes[i].childIndices.count == 1)
        #expect(first.nodes[deepNodes[i].childIndices[0]].id.rawValue == ids[i + 1])
    }
    #expect(deepNodes[999].childIndices.isEmpty)
}
