import Testing
import TestSupport
import DesignSystemComponents
import FeatureModule
import SQLiteKit
import TaskViewListFeature
import TodoCore

/// The areas' labels a model draws, in order: uppercased name, "AREA" in edit mode for an unnamed area, and nil for
/// an unnamed area's rule outside it.
private func areaLabels(in model: TaskViewList.Model) -> [String?] {
    model.browsing.items.compactMap { item in
        switch item.kind {
        case .area(let rule): .some(rule.label)
        case .areaRow(let row): .some(row.label)
        case .areaField, .list, .listField: nil
        }
    }
}

/// Edit mode, from "…", takes the counts off the rows and shows a label on every area, "Area" standing in for a missing
/// name, so that a tap on it renames it; a tap on any row opens its field instead of declaring its list (Lists screen
/// spec, sections 1 and 7). The list declared stays open, and the model is the one the Rename menu item opens on that
/// row in edit mode.
@Test func editModeHidesCountsLabelsEveryAreaAndATapRenames() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Buy milk"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(listItem(inbox, in: list.model).map(drawnCount) == "1", "the Inbox counts its task; this is the setup")
    #expect(areaLabels(in: list.model) == ["WORK", nil])
    #expect(list.send(.action(.editMenuItemChosen)) == nil)
    #expect(list.model.isEditing)
    #expect(list.model.browsing.items.compactMap { listItem($0).map(drawnCount) } == Array(repeating: "", count: 6))
    #expect(areaLabels(in: list.model) == ["WORK", "AREA"])
    #expect(list.model.browsing.items.map(\.id) == builtIns + [work, clients, unnamed])
    #expect(list.send(.action(.rowSelected(clients))) == nil)
    #expect(list.destination.pushed == .init(head: .init(view: inbox)), "no list declared")
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.editMenuItemChosen))
    _ = reference.send(.action(.renameMenuItemChosen(clients)))
    #expect(list.model == reference.model)
    #expect(draft(of: try rowBeingNamed(in: list.model)) == "Clients")
    #expect(list.send(.action(.rowSelected(unnamed))) == nil)
    #expect(try rowBeingNamed(in: list.model).id == unnamed, "an area's line opens its field too")
    #expect(draft(of: try rowBeingNamed(in: list.model)) == "")
    #expect(list.destination.pushed == .init(head: .init(view: inbox)))
}

/// Done settles an open field as Return does and leaves edit mode, so the module ends as one made now on the store
/// draws it: the name in, the field closed, the counts back and nothing said. With no field open, Done ends edit mode
/// and moves nothing else.
@Test func doneKeepsTheOpenNameAndLeavesEditMode() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Buy milk"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    let before = list.model
    #expect(list.send(.action(.editMenuItemChosen)) == nil)
    #expect(list.send(.action(.doneButtonTapped)) == nil)
    #expect(list.model == before)
    #expect(list.send(.action(.editMenuItemChosen)) == nil)
    #expect(list.send(.action(.rowSelected(BuiltInTaskViews.today))) == nil)
    #expect(list.send(.action(.titleFieldChanged("Tomorrow"))) == nil)
    #expect(list.send(.action(.doneButtonTapped)) == nil)
    #expect(try store.view(BuiltInTaskViews.today)?.title == "Tomorrow")
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(!list.model.isEditing)
    #expect(listItem(inbox, in: list.model).map(drawnCount) == "1")
}

/// Where the platform has no edit mode, as on the Mac, nothing offers Edit, and Edit sent all the same moves nothing:
/// the module stays out of edit mode and its model is the one it had (Lists screen plan, Task 9).
@Test func editIsIgnoredWhereThePlatformHasNoEditMode() throws {
    let store = try makeStore()
    let mac = WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .wide, day: testDay, capabilities: mac)
    let before = list.model
    #expect(list.send(.action(.editMenuItemChosen)) == nil)
    #expect(!list.model.isEditing)
    #expect(list.model == before)
}

/// A name refused by Done keeps the field open on what was typed, as Return's refusal does, and edit mode with it,
/// since the person is mid-word; the next Done with a name settles both.
@Test func aRefusedNameKeepsEditMode() throws {
    let store = try makeStore()
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    let written = try store.journal(after: 0).count
    _ = list.send(.action(.editMenuItemChosen))
    _ = list.send(.action(.rowSelected(BuiltInTaskViews.today)))
    _ = list.send(.action(.titleFieldChanged(" ")))
    #expect(list.send(.action(.doneButtonTapped)) == nil)
    #expect(list.model.isEditing)
    #expect(list.model.problem == "A title cannot be empty.")
    #expect(draft(of: try rowBeingNamed(in: list.model)) == " ")
    #expect(try store.journal(after: 0).count == written)
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.editMenuItemChosen))
    _ = reference.send(.action(.renameMenuItemChosen(BuiltInTaskViews.today)))
    _ = reference.send(.action(.titleFieldChanged(" ")))
    _ = reference.send(.action(.titleFieldSubmitted))
    #expect(list.model == reference.model, "Done's refusal is Return's")
    _ = list.send(.action(.titleFieldChanged("Soon")))
    #expect(list.send(.action(.doneButtonTapped)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
}

/// In edit mode a tap on the row whose field is already open moves nothing: the field keeps what was typed and the
/// sentence a refusal set, since the person tapped the row they are naming, and a field opened afresh would throw the
/// draft away for the stored title. A tap on another row moves the field, as the Rename menu item does.
@Test func anEditModeTapOnTheRowBeingRenamedMovesNothing() throws {
    let store = try makeStore()
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    _ = list.send(.action(.editMenuItemChosen))
    _ = list.send(.action(.rowSelected(BuiltInTaskViews.today)))
    _ = list.send(.action(.titleFieldChanged("Tomor")))
    let typing = list.model
    #expect(list.send(.action(.rowSelected(BuiltInTaskViews.today))) == nil)
    #expect(list.model == typing)
    _ = list.send(.action(.titleFieldChanged(" ")))
    _ = list.send(.action(.doneButtonTapped))
    let refused = list.model
    #expect(refused.problem == "A title cannot be empty.", "the refusal is the setup; without it this proves nothing")
    #expect(list.send(.action(.rowSelected(BuiltInTaskViews.today))) == nil)
    #expect(list.model == refused)
    #expect(list.send(.action(.rowSelected(inbox))) == nil)
    #expect(try rowBeingNamed(in: list.model).id == inbox)
    #expect(draft(of: try rowBeingNamed(in: list.model)) == "Inbox")
}

/// The sentence a write the store refuses reads as, the module's one sentence for every refusal of a write.
private let couldNotSave = "The change could not be saved, so nothing was written."
private let couldNotDeleteArea = "The area could not be deleted, so some of its lists may have moved already."

/// Delete always asks (Lists screen spec, section 6): the menu item puts the confirmation up and writes nothing, and
/// Cancel takes it down and leaves the module as it was. A row that is not there asks nothing.
@Test func deleteAsksFirstAndCancelDeletesNothing() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    try store.createView(NewTaskView(title: "Home", parent: projects))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    let before = list.model
    let written = try store.journal(after: 0).count
    #expect(list.send(.action(.deleteMenuItemChosen(projects))) == nil)
    #expect(list.model.confirmation?.title == "Delete “Projects”?")
    #expect(list.model.confirmation?.message == "One list inside it goes with it. No task is deleted.")
    #expect(list.model.browsing.items == before.browsing.items)
    #expect(try store.journal(after: 0).count == written, "asking writes nothing")
    #expect(list.send(.action(.deleteCancelled)) == nil)
    #expect(list.model == before)
    #expect(try store.journal(after: 0).count == written)
    #expect(list.send(.action(.deleteMenuItemChosen(ViewID()))) == nil)
    #expect(list.model == before)
}

/// The confirmation says how many lists go with the one deleted, every list under it however deep, the ones a fold
/// hides among them: none, one or three (Lists screen spec, section 6).
@Test func theConfirmationNamesHowManyListsGo() throws {
    let store = try makeStore()
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let projects = try store.createView(NewTaskView(title: "Projects"))
    try store.createView(NewTaskView(title: "Home", parent: projects))
    let clients = try store.createView(NewTaskView(title: "Clients"))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    try store.createView(NewTaskView(title: "Contracts", parent: acme))
    try store.createView(NewTaskView(title: "Billing", parent: clients))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    _ = list.send(.action(.disclosureTapped(acme)))
    let asked: [(ViewID, String, String)] = [
        (errands, "Delete “Errands”?", "No task is deleted."),
        (projects, "Delete “Projects”?", "One list inside it goes with it. No task is deleted."),
        (clients, "Delete “Clients”?", "3 lists inside it go with it. No task is deleted."),
    ]
    for (id, title, message) in asked {
        #expect(list.send(.action(.deleteMenuItemChosen(id))) == nil)
        #expect(list.model.confirmation?.title == title)
        #expect(list.model.confirmation?.message == message)
        #expect(list.send(.action(.deleteCancelled)) == nil)
    }
}

/// Delete confirmed takes the list and every list under it in one transaction, `Store.delete(viewTree:)`, and no task
/// (Lists screen spec, section 6): the module ends as one made now draws the store, the confirmation down and nothing
/// said. A field open on a list inside goes with it, and says nothing, since the person deleted it.
@Test func deletingAListTakesTheListsInsideItAndNoTask() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects, filter: .status([.open])))
    let garden = try store.createView(NewTaskView(title: "Garden", parent: home))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    try store.createTask(NewTask(title: "Buy milk"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    _ = list.send(.action(.renameMenuItemChosen(garden)))
    _ = list.send(.action(.titleFieldChanged("Allotment")))
    #expect(list.send(.action(.deleteMenuItemChosen(projects))) == nil)
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(list.model.browsing.items.map(\.id) == builtIns + [errands])
    #expect(try [projects, home, garden].map { try store.view($0) } == [nil, nil, nil])
    #expect(try store.allTasks(includeTrashed: true).map(\.title) == ["Buy milk"])
}

/// An area's deletion leaves its lists where they stand: the line goes, so they stand under the line above, at the end
/// of that area, or, when the area was the first, at the root above every line, after the last list there (Lists screen
/// spec, sections 3 and 6). They keep their order, and the lists inside them go along. The confirmation names the area,
/// or says "the area" for an unnamed one, and that its lists stay.
@Test func deletingAnAreaMovesItsListsToTheAreaAboveOrAboveTheFirstArea() throws {
    let store = try makeStore()
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    let billing = try store.createView(NewTaskView(title: "Billing", parent: work))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let garden = try store.createView(NewTaskView(title: "Garden", parent: unnamed))
    let chores = try store.createView(NewTaskView(title: "Chores", parent: unnamed))
    let later = try store.createView(NewTaskView(title: "Later", kind: .area))
    let someday = try store.createView(NewTaskView(title: "Someday", parent: later))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)

    #expect(list.send(.action(.deleteMenuItemChosen(unnamed))) == nil)
    #expect(list.model.confirmation?.title == "Delete the area?")
    #expect(list.model.confirmation?.message == "Its lists stay.")
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(list.model.browsing.items.map(\.id) == builtIns + [errands, work, clients, acme, billing, garden, chores, later, someday])
    #expect(try [garden, chores].map { try store.view($0)?.parent } == [work, work])

    #expect(list.send(.action(.deleteMenuItemChosen(work))) == nil)
    #expect(list.model.confirmation?.title == "Delete the “Work” area?")
    #expect(list.model.confirmation?.message == "Its lists stay.")
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(list.model.browsing.items.map(\.id) == builtIns + [errands, clients, acme, billing, garden, chores, later, someday])
    #expect(list.model.browsing.items.map(depth(of:)) == Array(repeating: 0, count: 7) + [1, 0, 0, 0, 0, 0])
    #expect(try [clients, billing, garden, chores].map { try store.view($0)?.parent } == [nil, nil, nil, nil])
    #expect(try store.view(work) == nil)
}

/// A delete the store refuses says so, a list's with the module's one sentence for a refused write and an area's with
/// a sentence of its own, since its several writes may have moved lists before one was refused. It takes the
/// confirmation down and reads the rows back: a list a peer deleted before the change saying so arrived is gone from
/// them. An area is refused at the first of its lists a peer deleted, after the lists before it moved, and stays, so
/// that the next attempt finishes it and says nothing (Lists screen spec, "Risks").
@Test func aDeleteTheStoreRefusesSaysSoAndTheNextAttemptFinishesAnArea() throws {
    let store = try makeStore()
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let billing = try store.createView(NewTaskView(title: "Billing", parent: work))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.deleteMenuItemChosen(errands))) == nil)
    try store.delete(view: errands)
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model.problem == couldNotSave)
    #expect(list.model.confirmation == nil)
    #expect(list.model.browsing.items == (try sidebarOn(inbox, in: store)).browsing.items, "the rows read back, Errands gone")

    #expect(list.send(.action(.deleteMenuItemChosen(work))) == nil)
    try store.delete(view: billing)
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model.problem == couldNotDeleteArea)
    #expect(list.model.confirmation == nil)
    #expect(list.model.browsing.items.map(\.id) == builtIns + [clients, work], "Clients moved and the area stayed")
    #expect(list.send(.action(.deleteMenuItemChosen(work))) == nil)
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(list.model.browsing.items.map(\.id) == builtIns + [clients])
}

/// A dialog goes with the row it is up for when a read no longer holds the row, the list a confirmation would delete,
/// and says nothing, as the highlight goes with its row: the row leaving the tree says
/// what happened. It stays gone when a peer brings the row back, since nobody asked again, and an open field and its
/// sentence stay throughout.
@Test func aDialogGoesWithTheRowItIsUpFor() throws {
    let peer = Store.newDeviceID()
    func deleted(_ id: ViewID, _ flag: Bool, at millis: Int64) -> [JournalOperation] {
        [JournalOperation(entity: .view, entityID: id.rawValue, field: "deleted", value: Value(flag), clock: HLC(millis: millis, counter: 0), device: peer)]
    }
    let store = try makeStore()
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(list)
    #expect(list.send(.action(.deleteMenuItemChosen(errands))) == nil)
    let gone = try changeSet(of: store) { _ = try store.apply(deleted(errands, true, at: 1_800_000_000_000)) }
    #expect(list.send(.changed(gone)) == nil)
    let back = try changeSet(of: store) { _ = try store.apply(deleted(errands, false, at: 1_800_000_000_001)) }
    #expect(list.send(.changed(back)) == nil)
    #expect(list.model.browsing.items.map(\.id).contains(errands), "the list is back; without it this proves nothing")
    #expect(list.model.confirmation == nil)
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    refusingAName(reference)
    #expect(list.model == reference.model)
}

/// The built-ins are default views and nothing more (Lists screen spec, sections 1 and 6): the Logbook is dropped into
/// an area, and the Trash is deleted from the confirmation, like any list.
@Test func aBuiltInMovesAndDeletesLikeAnyList() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.rowDropped(BuiltInTaskViews.logbook, after: work, depth: 0))) == nil)
    #expect(try store.view(BuiltInTaskViews.logbook)?.parent == work)
    #expect(list.send(.action(.deleteMenuItemChosen(BuiltInTaskViews.trash))) == nil)
    #expect(list.model.confirmation?.title == "Delete “Trash”?")
    #expect(list.model.confirmation?.message == "No task is deleted.")
    #expect(list.send(.action(.deleteConfirmed)) == nil)
    #expect(list.model == (try sidebarOn(inbox, in: store)))
    #expect(list.model.browsing.items.map(\.id) == [inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, work, BuiltInTaskViews.logbook])
}

/// The confirmation's actions with no confirmation up move nothing, the sentence and an open field included: a tap that
/// arrives after its dialog went lands here (Lists screen plan, Task 6).
@Test func aDialogActionWithNoDialogUpMovesNothing() throws {
    let store = try makeStore()
    try store.createView(NewTaskView(title: "Errands"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(list)
    let written = try store.journal(after: 0).count
    let before = list.model
    for action: TaskViewList.UserAction in [.deleteConfirmed, .deleteCancelled] {
        #expect(list.send(.action(action)) == nil)
        #expect(list.model == before)
    }
    #expect(try store.journal(after: 0).count == written)
}

/// A drop the store refuses says so with the module's one sentence for a refused write and reads the rows back: a list
/// a peer deleted before the change saying so arrived, the row the drop was let go after, is gone from them.
@Test func aDropTheStoreRefusesSaysSo() throws {
    let tree = try Tree()
    let dropping = try tree.sidebar()
    try tree.store.delete(view: tree.office)
    #expect(dropping.send(.action(.rowDropped(tree.errands, after: tree.office, depth: 1))) == nil)
    #expect(dropping.model.problem == couldNotSave)
    #expect(dropping.model.browsing.items == (try sidebarOn(inbox, in: tree.store)).browsing.items, "the rows read back, Office gone")
    #expect(try tree.store.view(tree.errands)?.parent == nil)
}

/// The tree the drop's tests move rows about in, past the five built-in views, each drawn at the depth beside it:
/// Projects 0, with Home 1 and Office 1 inside, Home with Garden 2 and Garden with Seeds 3; Errands 0 at the root; the
/// area Work 0, with Clients 0, which holds Acme 1, and Billing 0; and the area Later 0, with Someday 0.
private struct Tree {
    let store: Store
    let projects, home, garden, seeds, office, errands, work, clients, acme, billing, later, someday: ViewID

    init() throws {
        store = try makeStore()
        projects = try store.createView(NewTaskView(title: "Projects"))
        home = try store.createView(NewTaskView(title: "Home", parent: projects))
        garden = try store.createView(NewTaskView(title: "Garden", parent: home))
        seeds = try store.createView(NewTaskView(title: "Seeds", parent: garden))
        office = try store.createView(NewTaskView(title: "Office", parent: projects))
        errands = try store.createView(NewTaskView(title: "Errands"))
        work = try store.createView(NewTaskView(title: "Work", kind: .area))
        clients = try store.createView(NewTaskView(title: "Clients", parent: work))
        acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
        billing = try store.createView(NewTaskView(title: "Billing", parent: work))
        later = try store.createView(NewTaskView(title: "Later", kind: .area))
        someday = try store.createView(NewTaskView(title: "Someday", parent: later))
    }

    /// A sidebar made on the tree, on no list.
    func sidebar() throws -> TaskViewList {
        try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    }

    /// The lists and areas a parent holds in the store, in rank order, nil for the root's.
    func children(of parent: ViewID?) throws -> [ViewID] {
        try store.children(ofView: parent).map(\.id)
    }
}

/// A row let go one level deeper than the row above it becomes that row's first child, before the lists already inside
/// it, and the row above unfolds when it was folded, so that the row is on screen where it went (Lists screen spec,
/// section 5). The module then draws what one made now on the store draws, and says nothing.
@Test func aDropDeeperMakesTheRowTheFirstChildOfTheRowAbove() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    _ = list.send(.action(.disclosureTapped(tree.home)))
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.home, depth: 2))) == nil)
    #expect(try tree.children(of: tree.home) == [tree.errands, tree.garden])
    #expect(try tree.store.deviceState(collapsedViewsKey, as: [String].self) == [])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
    #expect(list.model.browsing.items.dropFirst(5).map(depth(of:)) == [0, 1, 2, 2, 3, 1, 0, 0, 1, 0, 0, 0])
}

/// A row let go at the depth of the row above it becomes that row's next sibling, in the same parent: after Office in
/// Projects, and, with Home folded, after Home, since the drop reads the rows as they are drawn, where the row under a
/// folded list is the one after its branch.
@Test func aDropAtTheSameDepthMakesItTheNextSibling() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.office, depth: 1))) == nil)
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.office, tree.errands])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
    _ = list.send(.action(.disclosureTapped(tree.home)))
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.home, depth: 1))) == nil)
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.errands, tree.office])
    #expect(isFolded(tree.home, in: list.model) == true, "the fold stays")
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// A row let go shallower than the row above it becomes the next sibling of that row's ancestor at the depth it was let
/// go at, found by walking up the parents: after Seeds at depth 2 it follows Garden in Home, and at depth 1 Home in
/// Projects. Under an area the drawn depths start at its line's, so after Acme at depth 0 a row follows Clients in the
/// area and does not go to the root (Lists screen spec, sections 3 and 5).
@Test func aDropShallowerMakesItTheNextSiblingOfTheAncestorAtThatDepth() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.seeds, depth: 2))) == nil)
    #expect(try tree.children(of: tree.home) == [tree.garden, tree.errands])
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.seeds, depth: 1))) == nil)
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.errands, tree.office])
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.acme, depth: 0))) == nil)
    #expect(try tree.children(of: tree.work) == [tree.clients, tree.errands, tree.billing])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// A list let go right under an area's line goes into the area, first under the line, at whatever depth it was let go,
/// and never onto the root (Lists screen spec, section 7).
@Test func aDropUnderAnAreasLineGoesIntoTheArea() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.work, depth: 0))) == nil)
    #expect(try tree.children(of: tree.work) == [tree.errands, tree.clients, tree.billing])
    #expect(list.send(.action(.rowDropped(tree.office, after: tree.later, depth: 3))) == nil)
    #expect(try tree.children(of: tree.later) == [tree.office, tree.someday])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// A row let go at the top of the tree, after no row, goes to the start of the root, at whatever depth it was let go.
@Test func aDropAtTheTopGoesToTheStartOfTheRoot() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    #expect(list.send(.action(.rowDropped(tree.seeds, after: nil, depth: 2))) == nil)
    #expect(try tree.children(of: nil).first == tree.seeds)
    #expect(list.model.browsing.items.first?.id == tree.seeds)
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// The depth a view sends is clamped to what the rows allow and never trusted (Lists screen plan, global constraints):
/// no deeper than one past the row above, and no shallower than the row below once the row being moved and the lists
/// inside it are passed over, so that Garden, let go under Home with its Seeds, can follow Home.
@Test func aDepthOutsideWhatTheRowsAllowIsClamped() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.office, depth: 7))) == nil)
    #expect(try tree.children(of: tree.office) == [tree.errands])
    #expect(list.send(.action(.rowDropped(tree.errands, after: tree.seeds, depth: -3))) == nil)
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.errands, tree.office])
    #expect(list.send(.action(.rowDropped(tree.garden, after: tree.home, depth: -1))) == nil)
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.garden, tree.errands, tree.office])
    #expect(try tree.children(of: tree.garden) == [tree.seeds])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// Dragging a single area's divider line up between root lists moves only the line: lists above the new position stay
/// at the root and lists below it join the area ahead of its existing lists in their original visual order, while
/// dragging it down across its own lists graduates those lists back to the root. Dropping to the very top (`after: nil`)
/// puts every top-level list into the area, and dropping right back where the line stands writes nothing.
@Test func anAreaDividerLineMovesBetweenRootListsToTopAndDownAcrossItsOwnLists() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    let billing = try store.createView(NewTaskView(title: "Billing", parent: work))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)

    // 1. Drag Work up after Upcoming: Inbox, Today, Upcoming stay at root; Logbook, Trash join Work before Clients, Billing.
    #expect(list.send(.action(.rowDropped(work, after: BuiltInTaskViews.upcoming, depth: 0))) == nil)
    #expect(try store.children(ofView: nil).map(\.id) == [
        BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, work,
    ])
    #expect(try store.children(ofView: work).map(\.id) == [
        BuiltInTaskViews.logbook, BuiltInTaskViews.trash, clients, billing,
    ])
    #expect(try store.children(ofView: clients).map(\.id) == [acme], "nested sublists stay under their parent list")
    #expect(list.model == (try sidebarOn(inbox, in: store)))

    // 2. Drop Work right back where it already stands (after Upcoming): zero writes, tree unchanged.
    let written = try store.journal(after: 0).count
    let beforeNoOp = list.model
    #expect(list.send(.action(.rowDropped(work, after: BuiltInTaskViews.upcoming, depth: 0))) == nil)
    #expect(try store.journal(after: 0).count == written, "no-op area drop wrote to the journal")
    #expect(list.model == beforeNoOp)

    // 3. Drag Work to the very top (`after: nil`): every top-level list moves into Work in its visual order.
    #expect(list.send(.action(.rowDropped(work, after: nil, depth: 2))) == nil)
    #expect(try store.children(ofView: nil).map(\.id) == [work])
    #expect(try store.children(ofView: work).map(\.id) == [
        BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming,
        BuiltInTaskViews.logbook, BuiltInTaskViews.trash, clients, billing,
    ])
    #expect(try store.children(ofView: clients).map(\.id) == [acme])
    #expect(list.model == (try sidebarOn(inbox, in: store)))

    // 4. Drag Work down across its own current child lists (after Clients): lists above graduate to root.
    #expect(list.send(.action(.rowDropped(work, after: clients, depth: 0))) == nil)
    #expect(try store.children(ofView: nil).map(\.id) == [
        BuiltInTaskViews.inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming,
        BuiltInTaskViews.logbook, BuiltInTaskViews.trash, clients, work,
    ])
    #expect(try store.children(ofView: work).map(\.id) == [billing])
    #expect(try store.children(ofView: clients).map(\.id) == [acme])
    #expect(list.model == (try sidebarOn(inbox, in: store)))
}

/// With two areas, dragging either divider line moves only that line while every list keeps its visual order and nested
/// sublists stay intact: Area 2 up into Area 1's lists, Area 2 above Area 1 (and to the top), Area 1 down into Area 2's
/// lists, and an area to the very end (leaving it empty). Dropping after a nested list (`depth >= 1`) places the line
/// right after that list's top-level (`depth == 0`) ancestor so a parent list is never split from its nested sublists.
@Test func multipleAreaDividerLinesReassignCrossedListsAndNeverSplitNestedSubtrees() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    let roots = builtIns + [tree.projects, tree.errands]

    // 1. Drag Later up into Work's lists, targeting Acme (depth 1 under Clients): lands after Clients' whole subtree.
    #expect(list.send(.action(.rowDropped(tree.later, after: tree.acme, depth: 1))) == nil)
    #expect(try tree.children(of: nil) == roots + [tree.work, tree.later])
    #expect(try tree.children(of: tree.work) == [tree.clients])
    #expect(try tree.children(of: tree.later) == [tree.billing, tree.someday])
    #expect(try tree.children(of: tree.clients) == [tree.acme], "Clients kept its nested child Acme")
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 2. Drag Later above Work, targeting Seeds (depth 3 under Projects): lands after Projects' whole subtree,
    //    taking Errands into Later while Work keeps Clients, Billing, Someday.
    #expect(list.send(.action(.rowDropped(tree.later, after: tree.seeds, depth: 3))) == nil)
    #expect(try tree.children(of: nil) == builtIns + [tree.projects, tree.later, tree.work])
    #expect(try tree.children(of: tree.later) == [tree.errands])
    #expect(try tree.children(of: tree.work) == [tree.clients, tree.billing, tree.someday])
    #expect(try tree.children(of: tree.projects) == [tree.home, tree.office])
    #expect(try tree.children(of: tree.home) == [tree.garden])
    #expect(try tree.children(of: tree.garden) == [tree.seeds])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 3. Drag Later down across Work into Work's lists (after Billing): Errands graduates to root, Work stands first
    //    holding Clients + Billing, and Later stands after Billing holding Someday.
    #expect(list.send(.action(.rowDropped(tree.later, after: tree.billing, depth: 0))) == nil)
    #expect(try tree.children(of: nil) == roots + [tree.work, tree.later])
    #expect(try tree.children(of: tree.work) == [tree.clients, tree.billing])
    #expect(try tree.children(of: tree.later) == [tree.someday])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 4. Drag Later down across its own child Someday to the very end: Someday joins Work (area above), Later is empty.
    #expect(list.send(.action(.rowDropped(tree.later, after: tree.someday, depth: 0))) == nil)
    #expect(try tree.children(of: nil) == roots + [tree.work, tree.later])
    #expect(try tree.children(of: tree.work) == [tree.clients, tree.billing, tree.someday])
    #expect(try tree.children(of: tree.later) == [])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 5. Drag Later to the very top (`after: nil`): all root lists join Later down to Work; Work keeps its lists.
    #expect(list.send(.action(.rowDropped(tree.later, after: nil, depth: 0))) == nil)
    #expect(try tree.children(of: nil) == [tree.later, tree.work])
    #expect(try tree.children(of: tree.later) == roots)
    #expect(try tree.children(of: tree.work) == [tree.clients, tree.billing, tree.someday])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 6. Drag Later down into Work's lists (after Acme, depth 1 under Clients): roots graduate back to root, Work holds
    //    Clients (with Acme), and Later holds Billing and Someday.
    #expect(list.send(.action(.rowDropped(tree.later, after: tree.acme, depth: 0))) == nil)
    #expect(try tree.children(of: nil) == roots + [tree.work, tree.later])
    #expect(try tree.children(of: tree.work) == [tree.clients])
    #expect(try tree.children(of: tree.later) == [tree.billing, tree.someday])
    #expect(try tree.children(of: tree.clients) == [tree.acme])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))

    // 7. Drag Work down to the very end (after Someday): Clients graduates to root, Later holds Billing + Someday, Work is empty.
    #expect(list.send(.action(.rowDropped(tree.work, after: tree.someday, depth: 0))) == nil)
    #expect(try tree.children(of: nil) == roots + [tree.clients, tree.later, tree.work])
    #expect(try tree.children(of: tree.later) == [tree.billing, tree.someday])
    #expect(try tree.children(of: tree.work) == [])
    #expect(list.model == (try sidebarOn(inbox, in: tree.store)))
}

/// A drop names rows a view drew, and one naming a row the module does not draw moves nothing: an id or an `after` no
/// row holds, or a row hidden in a folded branch, beside which no slot is drawn. Nor can a list be put inside itself,
/// or an area dropped after itself. Nothing moves, an open field and its sentence included, and nothing is written.
@Test func aDropOfOrOntoARowTheModuleDoesNotHoldMovesNothing() throws {
    let tree = try Tree()
    let list = try tree.sidebar()
    refusingAName(list)
    _ = list.send(.action(.disclosureTapped(tree.home)))
    let before = list.model
    let written = try tree.store.journal(after: 0).count
    let drops: [(ViewID, ViewID?, Int)] = [
        (ViewID(), tree.errands, 0), (tree.errands, ViewID(), 0), (tree.errands, tree.garden, 2),
        (tree.garden, tree.office, 1), (tree.projects, tree.projects, 0), (tree.projects, tree.office, 1),
        (tree.work, ViewID(), 0), (tree.work, tree.garden, 0), (tree.work, tree.work, 0),
    ]
    for (id, after, depth) in drops {
        #expect(list.send(.action(.rowDropped(id, after: after, depth: depth))) == nil)
        #expect(list.model == before)
    }
    #expect(try tree.store.journal(after: 0).count == written)
}
