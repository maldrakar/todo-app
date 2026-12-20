// Tests/TaskViewListFeatureTests/TaskViewListBrowsingTests.swift
import FeatureModule
import SQLiteKit
@testable import TaskViewListFeature
import Testing
import TestSupport
import TodoCore
import WestronContract
import WestronTokens

private typealias Action = TaskViewList.UserAction
private typealias Browsing = TaskViewList.Model.Browsing

private let iPad = WindowCapabilities(opensWindowsBeside: true, hasEditMode: true)
private let mac = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)

private func makeList(
    _ store: Store, width: WindowWidth = .narrow, capabilities: WindowCapabilities = iPhone
) throws -> TaskViewList {
    try TaskViewList(store: store, route: .init(list: nil), width: width, day: testDay, capabilities: capabilities)
}

private func listItem(_ id: ViewID, in browsing: Browsing) -> Browsing.ListItem? {
    for item in browsing.items where item.id == id {
        if case .list(let list) = item.kind { return list }
    }
    return nil
}

private func areaRule(_ id: ViewID, in browsing: Browsing) -> Browsing.AreaRule? {
    for item in browsing.items where item.id == id {
        if case .area(let rule) = item.kind { return rule }
    }
    return nil
}

private func areaRow(_ id: ViewID, in browsing: Browsing) -> Browsing.AreaRow? {
    for item in browsing.items where item.id == id {
        if case .areaRow(let row) = item.kind { return row }
    }
    return nil
}

private func listField(_ id: ViewID, in browsing: Browsing) -> Browsing.ListField? {
    for item in browsing.items where item.id == id {
        if case .listField(let field) = item.kind { return field }
    }
    return nil
}

private func areaField(_ id: ViewID, in browsing: Browsing) -> Browsing.Field? {
    for item in browsing.items where item.id == id {
        if case .areaField(let field) = item.kind { return field }
    }
    return nil
}

private func browsingBar(_ browsing: Browsing) -> Browsing.BrowsingBar? {
    if case .browsing(let bar) = browsing.bar { return bar }
    return nil
}

// MARK: - Color and icon mapping (tested through TaskViewList.model.browsing)

@Test func browsingMapsStoredColorsToWestronCategories() throws {
    let store = try makeStore()
    let expectedByColor: [(TaskViewColor, Westron.Category?)] = [
        (.blue, .blue),
        (.amber, .amber),
        (.rose, .pink),     // Upcoming's seed color -> pink (owner decision, 2026-12-12)
        (.green, .green),
        (.stone, nil),      // Trash's seed color -> neutral tile (owner decision, 2026-12-12)
        (.indigo, .indigo),
        (.teal, .teal),
        (.pink, .pink),
        (.orange, .orange),
        (.violet, .violet),
        (.sky, .sky),
    ]
    var ids: [(ViewID, Westron.Category?)] = []
    for (color, expected) in expectedByColor {
        let id = try store.createView(NewTaskView(title: color.rawValue, color: color))
        ids.append((id, expected))
    }
    let absent = try store.createView(NewTaskView(title: "No color", color: nil))
    // Synced unknown color string from another device reads as neutral tile (nil).
    let unknownID = ViewID()
    let stamp = HLC(millis: 1, counter: 0)
    try store.apply([
        JournalOperation(entity: .view, entityID: unknownID.rawValue, field: "title", value: .text("Unknown"), clock: stamp, device: store.deviceID),
        JournalOperation(entity: .view, entityID: unknownID.rawValue, field: "color", value: .text("chartreuse"), clock: stamp, device: store.deviceID),
        JournalOperation(entity: .view, entityID: unknownID.rawValue, field: "rank", value: .text(Rank.initial), clock: stamp, device: store.deviceID),
        JournalOperation(entity: .view, entityID: unknownID.rawValue, field: "deleted", value: Value(false), clock: stamp, device: store.deviceID),
    ])

    let browsing = try makeList(store).model.browsing
    for (id, expected) in ids {
        #expect(listItem(id, in: browsing)?.category == expected)
    }
    #expect(listItem(absent, in: browsing)?.category == nil)
    #expect(listItem(unknownID, in: browsing)?.category == nil)
}

@Test func browsingMapsStoredIconsToWestronIconsWithFallback() throws {
    let store = try makeStore()
    var ids: [(ViewID, Westron.Icon)] = []
    for icon in Westron.Icon.allCases {
        let id = try store.createView(NewTaskView(title: icon.rawValue, icon: icon.rawValue))
        ids.append((id, icon))
    }
    let absent = try store.createView(NewTaskView(title: "No icon", icon: nil))
    let empty = try store.createView(NewTaskView(title: "Empty icon", icon: ""))
    let unknown = try store.createView(NewTaskView(title: "Unknown icon", icon: "nonexistent-glyph"))

    let browsing = try makeList(store).model.browsing
    for (id, expected) in ids {
        #expect(listItem(id, in: browsing)?.icon == expected)
    }
    #expect(listItem(absent, in: browsing)?.icon == .fallback)
    #expect(listItem(empty, in: browsing)?.icon == .fallback)
    #expect(listItem(unknown, in: browsing)?.icon == .fallback)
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

    let lists = browsing.items.compactMap { item -> Browsing.ListItem? in
        guard case .list(let list) = item.kind else { return nil }
        return list
    }
    #expect(browsing.items.count == 5)
    #expect(lists.map(\.title) == ["Inbox", "Today", "Upcoming", "Logbook", "Trash"])
    #expect(lists.map(\.icon) == [.tray, .sun, .calendar, .logbook, .trash])
    #expect(lists.map(\.category) == [.blue, .amber, .pink, .green, nil])
    #expect(lists.map(\.level) == [0, 0, 0, 0, 0])
    #expect(lists.map(\.count) == ["1", "1", "1", nil, nil])
    #expect(lists.map(\.isSelected) == [true, false, false, false, false])
    #expect(lists.allSatisfy { $0.toggleAction == nil })
}

@Test func browsingBuildsFlatVisibleItemsForNamedAndUnnamedAreasAndNestedFolders() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects, color: .violet, icon: "wrench"))
    let tokens = try store.createView(NewTaskView(title: "Tokens", parent: design, color: .violet, icon: "bullets"))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let home = try store.createView(NewTaskView(title: "Home", parent: unnamed, color: .orange, icon: "house"))

    let list = try makeList(store)
    let browsing = list.model.browsing

    // 5 built-ins + Work + Projects + Design system + Tokens + unnamed + Home
    #expect(browsing.items.map(\.id).suffix(6) == [work, projects, design, tokens, unnamed, home])
    #expect(areaRule(work, in: browsing)?.label == "WORK")
    #expect(areaRule(unnamed, in: browsing)?.label == nil)

    let projectsItem = try #require(listItem(projects, in: browsing))
    #expect(projectsItem.level == 0)
    #expect(projectsItem.isExpanded == true)
    #expect(projectsItem.toggleAction == .disclosureTapped(projects))
    #expect(projectsItem.selectAction == .rowSelected(projects))

    let designItem = try #require(listItem(design, in: browsing))
    #expect(designItem.level == 1)
    #expect(designItem.category == .violet)
    #expect(designItem.icon == .wrench)
    #expect(designItem.toggleAction == .disclosureTapped(design))

    let tokensItem = try #require(listItem(tokens, in: browsing))
    #expect(tokensItem.level == 2)
    #expect(tokensItem.toggleAction == nil)

    let homeItem = try #require(listItem(home, in: browsing))
    #expect(homeItem.level == 0)
    #expect(homeItem.category == .orange)
    #expect(homeItem.icon == .house)
    #expect(homeItem.toggleAction == nil)
}

@Test func browsingCollapsedFolderOmitsDescendantsAndTransfersHighlightToOutermostCollapsedAncestor() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects))
    let tokens = try store.createView(NewTaskView(title: "Tokens", parent: design))
    let list = try makeList(store)

    // Select deepest leaf while everything is expanded.
    #expect(list.send(.action(.rowSelected(tokens))) == nil)
    #expect(listItem(projects, in: list.model.browsing)?.isSelected == false)
    #expect(listItem(design, in: list.model.browsing)?.isSelected == false)
    #expect(listItem(tokens, in: list.model.browsing)?.isSelected == true)

    // Collapse Design system: Tokens is omitted from visible items, Design system keeps its chevron and takes highlight.
    #expect(list.send(.action(.disclosureTapped(design))) == nil)
    #expect(listItem(design, in: list.model.browsing)?.isExpanded == false)
    #expect(listItem(design, in: list.model.browsing)?.toggleAction == .disclosureTapped(design))
    #expect(listItem(design, in: list.model.browsing)?.isSelected == true)
    #expect(listItem(tokens, in: list.model.browsing) == nil)

    // Collapse Projects too: Design system and Tokens are omitted, Projects takes highlight.
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(listItem(projects, in: list.model.browsing)?.isExpanded == false)
    #expect(listItem(projects, in: list.model.browsing)?.toggleAction == .disclosureTapped(projects))
    #expect(listItem(projects, in: list.model.browsing)?.isSelected == true)
    #expect(listItem(design, in: list.model.browsing) == nil)
    #expect(listItem(tokens, in: list.model.browsing) == nil)

    // Unfold Projects: Design system reappears still collapsed and carries the highlight.
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(listItem(projects, in: list.model.browsing)?.isExpanded == true)
    #expect(listItem(projects, in: list.model.browsing)?.isSelected == false)
    #expect(listItem(design, in: list.model.browsing)?.isExpanded == false)
    #expect(listItem(design, in: list.model.browsing)?.isSelected == true)
    #expect(listItem(tokens, in: list.model.browsing) == nil)

    // Uncover (Back on phone): nothing stays selected.
    #expect(list.send(.uncovered) == nil)
    let anySelected = list.model.browsing.items.contains { item in
        if case .list(let list) = item.kind { return list.isSelected }
        return false
    }
    #expect(!anySelected)
}

// MARK: - Menus and bottom bar

@Test func browsingMenusMatchPrototypeItemsAndCapabilities() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work))

    // iPhone: hasEditMode = true, opensWindowsBeside = false.
    let phoneBrowsing = try makeList(store, capabilities: iPhone).model.browsing

    let projectsItem = try #require(listItem(projects, in: phoneBrowsing))
    #expect(projectsItem.menu == Browsing.ContextMenu(sections: [
        .init(items: [
            .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(projects)),
            .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: projects)),
        ]),
        .init(items: [
            .init(title: "Delete", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(projects)),
        ]),
    ]))

    let workRule = try #require(areaRule(work, in: phoneBrowsing))
    #expect(workRule.menu == Browsing.ContextMenu(sections: [
        .init(items: [
            .init(title: "Rename", icon: .pen, isDestructive: false, action: .renameMenuItemChosen(work)),
            .init(title: "New list", icon: .plus, isDestructive: false, action: .newListMenuItemChosen(in: work)),
        ]),
        .init(items: [
            .init(title: "Delete area", icon: .trash, isDestructive: true, action: .deleteMenuItemChosen(work)),
        ]),
    ]))

    // Bottom toolbar on iPhone: More (secondary/ellipsis), Search (magnifier), Add (primary/plus).
    let phoneBar = try #require(browsingBar(phoneBrowsing))
    #expect(phoneBar.more == Browsing.ToolbarMenu(
        label: "More", icon: .ellipsis, variant: .secondary,
        menu: .init(sections: [
            .init(items: [.init(title: "Edit", icon: .grip, isDestructive: false, action: .editMenuItemChosen)]),
        ])
    ))
    #expect(phoneBar.search == Browsing.SearchItem(
        placeholder: "Search", icon: .magnifier
    ))
    #expect(phoneBar.add == Browsing.ToolbarMenu(
        label: "Add", icon: .plus, variant: .primary,
        menu: .init(sections: [
            .init(items: [
                .init(title: "New task", icon: .checkCircle, isDestructive: false, action: .newTaskMenuItemChosen),
                .init(title: "New list", icon: .list, isDestructive: false, action: .newListMenuItemChosen(in: nil)),
                .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
            ]),
        ])
    ))

    // iPad: opensWindowsBeside = true adds "Open in new window".
    let padBrowsing = try makeList(store, capabilities: iPad).model.browsing
    let padProjects = try #require(listItem(projects, in: padBrowsing))
    let padMenu = try #require(padProjects.menu)
    #expect(padMenu.sections[0].items.map(\.title) == ["Rename", "New list", "Open in new window"])
    #expect(padMenu.sections[0].items[2] == .init(
        title: "Open in new window", icon: .newWindow, isDestructive: false,
        action: .openInNewWindowMenuItemChosen(projects)
    ))

    // Mac: hasEditMode = false omits More button, uses secondary Add menu with ⌘N / ⇧⌘N shortcuts, and allows dragging
    // rows at any time while no rename field is open.
    let macList = try makeList(store, width: .wide, capabilities: mac)
    let macBrowsing = macList.model.browsing
    let macBar = try #require(browsingBar(macBrowsing))
    #expect(macBar.more == nil)
    #expect(macBar.add == Browsing.ToolbarMenu(
        label: "Add", icon: .plus, variant: .secondary,
        menu: .init(sections: [
            .init(items: [
                .init(
                    title: "New task", icon: .checkCircle, isDestructive: false,
                    shortcut: .init(key: "n", modifiers: [.command]), action: .newTaskMenuItemChosen
                ),
                .init(
                    title: "New list", icon: .list, isDestructive: false,
                    shortcut: .init(key: "n", modifiers: [.shift, .command]), action: .newListMenuItemChosen(in: nil)
                ),
                .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
            ]),
        ])
    ))
    #expect(macBrowsing.dragsRows == true)

    // Opening a list or area name field on Mac pauses row dragging until it closes.
    _ = macList.send(.action(.renameMenuItemChosen(projects)))
    #expect(macList.model.browsing.dragsRows == false)
    _ = macList.send(.action(.titleFieldCancelled))
    #expect(macList.model.browsing.dragsRows == true)
    _ = macList.send(.action(.renameMenuItemChosen(work)))
    #expect(macList.model.browsing.dragsRows == false)
    _ = macList.send(.action(.titleFieldCancelled))
    #expect(macList.model.browsing.dragsRows == true)

    // iPad: hasEditMode = true keeps primary Add menu without shortcuts and only drags rows in edit mode.
    let padList = try makeList(store, width: .wide, capabilities: iPad)
    #expect(padList.model.browsing.dragsRows == false)
    #expect(try #require(browsingBar(padList.model.browsing)).add.variant == .primary)
    _ = padList.send(.action(.editMenuItemChosen))
    #expect(padList.model.browsing.dragsRows == true)
    _ = padList.send(.action(.rowSelected(projects)))
    #expect(padList.model.browsing.dragsRows == false)
}

// MARK: - Edit mode

/// In edit mode (`iphone-browsing.brief.md`, "Lists — Edit mode & Rename") the counts leave the rows, every list's
/// row ends with the grip, no row is highlighted or has a menu, a tap on any row opens its name field, the areas are
/// pressable rows labelled WORK and AREA, the bar is Variant 1's Done and the neutral "+" with New list and New area
/// alone, and a long press drags rows; Done puts browsing back.
@Test func browsingEditModeShowsGripsAndAreaRowsAndTheEditingBar() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Inbox task"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let projects = try store.createView(NewTaskView(title: "Projects", parent: work, color: .indigo, icon: "folder"))
    _ = try store.createView(NewTaskView(title: "Design system", parent: projects))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let list = try makeList(store)
    #expect(list.model.browsing.dragsRows == false)

    #expect(list.send(.action(.editMenuItemChosen)) == nil)
    let browsing = list.model.browsing
    let lists = browsing.items.compactMap { item -> Browsing.ListItem? in
        guard case .list(let list) = item.kind else { return nil }
        return list
    }
    #expect(lists.count == 7)
    #expect(lists.allSatisfy { $0.count == nil && $0.showsGrip && $0.menu == nil && !$0.isSelected })
    let inbox = try #require(listItem(BuiltInTaskViews.inbox, in: browsing))
    #expect(inbox.selectAction == .rowSelected(BuiltInTaskViews.inbox))
    let projectsItem = try #require(listItem(projects, in: browsing))
    #expect(projectsItem.toggleAction == .disclosureTapped(projects))
    #expect(areaRule(work, in: browsing) == nil)
    #expect(areaRow(work, in: browsing) == Browsing.AreaRow(label: "WORK", selectAction: .rowSelected(work)))
    #expect(areaRow(unnamed, in: browsing) == Browsing.AreaRow(label: "AREA", selectAction: .rowSelected(unnamed)))
    #expect(browsing.bar == .editing(Browsing.EditingBar(
        done: Browsing.ToolbarButton(label: "Done", icon: .check, action: .doneButtonTapped),
        add: Browsing.ToolbarMenu(
            label: "Add", icon: .plus, variant: .secondary,
            menu: .init(sections: [
                .init(items: [
                    .init(title: "New list", icon: .list, isDestructive: false, action: .newListMenuItemChosen(in: nil)),
                    .init(title: "New area", icon: .divider, isDestructive: false, action: .newAreaMenuItemChosen),
                ]),
            ])
        )
    )))
    #expect(browsing.dragsRows)
    #expect(browsing.renaming == nil)

    #expect(list.send(.action(.doneButtonTapped)) == nil)
    let after = list.model.browsing
    #expect(browsingBar(after) != nil)
    #expect(after.dragsRows == false)
    #expect(listItem(BuiltInTaskViews.inbox, in: after)?.count == "1")
    #expect(listItem(BuiltInTaskViews.inbox, in: after)?.showsGrip == false)
    #expect(areaRule(work, in: after)?.label == "WORK")
}

// MARK: - Name fields

/// A list's name field replaces its row, at its tile and level, holding the draft as typed, "List name" its placeholder
/// and its name, its text selected as it opens; an empty name Return cannot settle is refused under the field, and the
/// status line does not repeat it; typing again takes the refusal away.
@Test func browsingListFieldCarriesTheDraftAndTheRefusalOfAnEmptyName() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects", color: .indigo, icon: "folder"))
    let design = try store.createView(NewTaskView(title: "Design system", parent: projects, color: .violet, icon: "wrench"))
    let list = try makeList(store)

    #expect(list.send(.action(.renameMenuItemChosen(design))) == nil)
    var browsing = list.model.browsing
    #expect(browsing.renaming == design)
    #expect(browsing.dragsRows == false)
    #expect(listItem(design, in: browsing) == nil)
    #expect(listField(design, in: browsing) == Browsing.ListField(
        icon: .wrench, category: .violet, level: 1,
        field: Browsing.Field(
            text: "Design system", placeholder: "List name", accessibilityLabel: "List name", selectsAllOnFocus: true,
            submitted: .titleFieldSubmitted, cancelled: .titleFieldCancelled, lostFocus: .titleFieldLostFocus
        ),
        error: nil
    ))
    // The other rows keep browsing's look and menus while a field is open outside edit mode.
    #expect(listItem(projects, in: browsing)?.menu != nil)

    _ = list.send(.action(.titleFieldChanged("  ")))
    #expect(listField(design, in: list.model.browsing)?.field.text == "  ")
    _ = list.send(.action(.titleFieldSubmitted))
    browsing = list.model.browsing
    #expect(list.model.problem == "A title cannot be empty.")
    #expect(listField(design, in: browsing)?.error == "A title cannot be empty.")
    #expect(browsing.problem == nil, "the refusal stands under the field, not on the status line")

    _ = list.send(.action(.titleFieldChanged("Design")))
    browsing = list.model.browsing
    #expect(listField(design, in: browsing)?.error == nil)
    #expect(browsing.problem == nil)
    _ = list.send(.action(.titleFieldSubmitted))
    #expect(list.model.browsing.renaming == nil)
    #expect(listItem(design, in: list.model.browsing)?.title == "Design")
}

/// In edit mode a tap on a list's row opens its field, and Done with an empty name stays in edit mode with the field
/// open and the refusal under it.
@Test func browsingEditModeTapOpensTheFieldAndDoneKeepsARefusedOne() throws {
    let store = try makeStore()
    let list = try makeList(store)
    _ = list.send(.action(.editMenuItemChosen))
    _ = list.send(.action(.rowSelected(BuiltInTaskViews.today)))
    #expect(list.model.browsing.renaming == BuiltInTaskViews.today)
    #expect(list.model.browsing.dragsRows == false)
    _ = list.send(.action(.titleFieldChanged("")))
    _ = list.send(.action(.doneButtonTapped))
    let browsing = list.model.browsing
    #expect(list.model.isEditing)
    #expect(browsing.renaming == BuiltInTaskViews.today)
    #expect(listField(BuiltInTaskViews.today, in: browsing)?.error == "A title cannot be empty.")
    if case .editing = browsing.bar {} else { Issue.record("edit mode's bar stays") }
}

/// An area's name field holds its name as it is stored, not in capitals, with "AREA" as its placeholder and "Area name"
/// its name; a new area's is empty, and Return on it leaves the area unnamed.
@Test func browsingAreaFieldHoldsTheStoredNameWithItsPlaceholder() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let list = try makeList(store)
    _ = list.send(.action(.editMenuItemChosen))
    _ = list.send(.action(.rowSelected(work)))
    #expect(list.model.browsing.renaming == work)
    #expect(areaField(work, in: list.model.browsing) == Browsing.Field(
        text: "Work", placeholder: "AREA", accessibilityLabel: "Area name", selectsAllOnFocus: true,
        submitted: .titleFieldSubmitted, cancelled: .titleFieldCancelled, lostFocus: .titleFieldLostFocus
    ))
    _ = list.send(.action(.titleFieldCancelled))

    _ = list.send(.action(.newAreaMenuItemChosen))
    let area = try #require(list.model.browsing.renaming)
    #expect(areaField(area, in: list.model.browsing)?.text == "")
    _ = list.send(.action(.titleFieldSubmitted))
    #expect(list.model.browsing.renaming == nil)
    #expect(areaRow(area, in: list.model.browsing)?.label == "AREA")
    #expect(list.model.problem == nil)
}

// MARK: - Empty state

/// A tree with any row draws no empty state; once every view is deleted, the built-ins too, the screen's empty state
/// is the neutral `bullets` tile, the words of the prototype and the one action, New list, which runs "+" → New list's
/// action (`iphone-browsing.brief.md`, `Screen "Lists", empty`; westron's `patterns/empty-state.md`), with the bottom
/// bar kept. The first row takes it away again (rule 7).
@Test func browsingShowsTheEmptyStateOnlyWhenEveryViewIsDeleted() throws {
    let store = try makeStore()
    let list = try makeList(store)
    #expect(list.model.browsing.empty == nil, "the built-ins are rows")

    for id in [BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, BuiltInTaskViews.logbook] {
        _ = list.send(.action(.deleteMenuItemChosen(id)))
        _ = list.send(.action(.deleteConfirmed))
    }
    #expect(list.model.browsing.empty == nil, "the Trash is left")
    _ = list.send(.action(.deleteMenuItemChosen(BuiltInTaskViews.trash)))
    _ = list.send(.action(.deleteConfirmed))

    let browsing = list.model.browsing
    #expect(browsing.items.isEmpty)
    #expect(browsing.empty == Browsing.EmptyState(
        icon: .bullets, title: "No lists yet", message: "Lists you make with New list will show up here.",
        actionTitle: "New list", action: .newListMenuItemChosen(in: nil)
    ))
    #expect(browsingBar(browsing).map { $0.more != nil && $0.add.label == "Add" } == true, "the bottom bar stays")

    let action = try #require(browsing.empty?.action)
    #expect(list.send(.action(action)) == nil)
    #expect(list.model.browsing.empty == nil)
    #expect(list.model.browsing.items.count == 1)
    #expect(list.model.renaming == list.model.browsing.items.first?.id, "its name field opens")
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

    let deepItems = first.items.filter { $0.id.rawValue.hasPrefix("deep-") }
    #expect(deepItems.map(\.id.rawValue) == ids)
    let levels = deepItems.compactMap { item -> Int? in
        guard case .list(let list) = item.kind else { return nil }
        return list.level
    }
    #expect(levels == Array(0..<1_000))
    for i in 0..<999 {
        guard case .list(let list) = deepItems[i].kind else { Issue.record("expected list"); continue }
        #expect(list.toggleAction == .disclosureTapped(deepItems[i].id))
    }
    if case .list(let leaf) = deepItems[999].kind {
        #expect(leaf.toggleAction == nil)
    }
}
