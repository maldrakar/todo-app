// Tests/TaskViewListFeatureTests/TaskViewListComponentsTests.swift
import DesignSystemComponents
import FeatureModule
import TaskViewListFeature
import Testing
import TestSupport
import TodoCore

private typealias Action = TaskViewList.UserAction

/// What the iPad's window offers: a window beside it, and edit mode.
private let iPad = WindowCapabilities(opensWindowsBeside: true, hasEditMode: true)

/// What the Mac's window offers: a window beside it, and no edit mode.
private let mac = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)

/// A sidebar made on no list in a window of the width, on iPhone unless it is told what else its window offers.
private func sidebar(
    _ store: Store, width: WindowWidth = .narrow, capabilities: WindowCapabilities = iPhone
) throws -> TaskViewList {
    try TaskViewList(store: store, route: .init(list: nil), width: width, day: testDay, capabilities: capabilities)
}

/// The menu of "+": New Task, New List and New Area, with ⌘N and ⇧⌘N where the platform has no edit mode.
private func addMenu(withShortcuts: Bool) -> MenuModel<Action> {
    MenuModel(sections: [
        .init(items: [
            .init(
                title: "New Task", icon: .checkCircle, isDestructive: false,
                shortcut: withShortcuts ? .init(key: "n", modifiers: [.command]) : nil,
                action: .newTaskMenuItemChosen
            ),
            .init(
                title: "New List", icon: .list, isDestructive: false,
                shortcut: withShortcuts ? .init(key: "n", modifiers: [.shift, .command]) : nil,
                action: .newListMenuItemChosen(in: nil)
            ),
            .init(
                title: "New Area", icon: .divider, isDestructive: false, shortcut: nil,
                action: .newAreaMenuItemChosen
            ),
        ]),
    ])
}

/// `renaming` names the row whose field is open: nil before Rename, the row once the field opens, nil while a fold
/// hides the row, the row again once the fold is taken back, and nil once the name is in (the owner's 👍 on #160's
/// thread r4415002151).
@Test func renamingNamesTheRowWhoseFieldIsOpen() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    let list = try sidebar(store)
    #expect(list.model.renaming == nil)
    _ = list.send(.action(.renameMenuItemChosen(home)))
    _ = list.send(.action(.titleFieldChanged("House")))
    #expect(list.model.renaming == home)
    #expect(list.model.browsing.renaming == home)
    #expect(list.model.browsing.items.compactMap(draft(of:)) == ["House"], "one field, on the row it names")
    _ = list.send(.action(.disclosureTapped(projects)))
    #expect(list.model.renaming == nil, "no row on screen has its field open")
    _ = list.send(.action(.disclosureTapped(projects)))
    #expect(list.model.renaming == home)
    _ = list.send(.action(.titleFieldSubmitted))
    #expect(list.model.renaming == nil)
    #expect(list.model.browsing.items.compactMap(draft(of:)).isEmpty)
    #expect(listItem(home, in: list.model)?.title == "House")
}

/// The confirmation of a delete whole: the question and what goes, as before, and its two choices, Delete, which
/// destroys, and Cancel, each sending its action.
@Test func theConfirmationWhole() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    try store.createView(NewTaskView(title: "Home", parent: projects))
    let list = try sidebar(store)
    _ = list.send(.action(.deleteMenuItemChosen(projects)))
    let confirmation = ConfirmationModel<Action>(
        title: "Delete “Projects”?", message: "One list inside it goes with it. No task is deleted.",
        confirm: ChoiceModel(title: "Delete", isDestructive: true, action: .deleteConfirmed),
        cancel: ChoiceModel(title: "Cancel", isDestructive: false, action: .deleteCancelled)
    )
    #expect(list.model.confirmation == confirmation)
}

/// The "+" menu named once more for the app's menu bar is the platform's, in and out of edit mode alike: with ⌘N and
/// ⇧⌘N where the platform has no edit mode, and without them where it has (the controller's ruling on #149's hand
/// check: a closed menu's items answer no key on the Mac, so the menu bar draws them).
@Test func theAddMenuIsThePlatformsPlusMenu() throws {
    for width in [WindowWidth.narrow, .wide] {
        for (capabilities, shortcuts) in [(iPhone, false), (iPad, false), (mac, true)] {
            let list = try sidebar(try makeStore(), width: width, capabilities: capabilities)
            #expect(list.model.addMenu == addMenu(withShortcuts: shortcuts), "\(width) \(capabilities)")
            _ = list.send(.action(.editMenuItemChosen))
            #expect(list.model.addMenu == addMenu(withShortcuts: shortcuts), "in edit mode, \(width) \(capabilities)")
        }
    }
}
