import Testing
import TestSupport
import FeatureModule
import TaskListFeature
import TaskScreenFeature
import TaskViewListFeature
import TodoCore

/// The keys of the tree, which a view reports by the key and the module reads (#165): ↑ and ↓ move the highlight over
/// the lists' rows a person sees and open the list as a click does, → and ← unfold and fold the lit list as its chevron
/// does, Return opens its field as its menu's Rename does, and ⌘⌫ asks to delete it as its menu's Delete does.

/// A tree with every kind of row an arrow key passes: past the five built-in views, Projects with Home inside it and
/// Garden inside Home, Errands, a leaf, and the Work area's line with Clients under it.
private struct Tree {
    let store: Store
    let projects: ViewID
    let home: ViewID
    let garden: ViewID
    let errands: ViewID
    let work: ViewID
    let clients: ViewID

    init() throws {
        store = try makeStore()
        projects = try store.createView(NewTaskView(title: "Projects"))
        home = try store.createView(NewTaskView(title: "Home", parent: projects))
        garden = try store.createView(NewTaskView(title: "Garden", parent: home))
        errands = try store.createView(NewTaskView(title: "Errands"))
        work = try store.createView(NewTaskView(title: "Work", kind: .area))
        clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    }

    /// A sidebar on the tree with the list of a view declared, or with none.
    func sidebar(on view: ViewID?) throws -> TaskViewList {
        try TaskViewList(
            store: store, route: .init(list: view.map { .init(head: .init(view: $0)) }), width: .narrow, day: testDay,
            capabilities: iPhone
        )
    }
}

/// The six keys, for the tests that ask that none of them moves anything.
private let keys: [TaskViewList.UserAction] = [
    .upArrowKeyPressed, .downArrowKeyPressed, .leftArrowKeyPressed, .rightArrowKeyPressed, .returnKeyPressed,
    .commandDeleteKeyPressed,
]

/// ↓ moves the highlight to the next list's row the tree draws, past an area's line and the rows a fold hides, and ↑
/// to the one before, each declaring that list as a click on its row does: the model and the route are the ones a
/// sidebar declared on it has. At either end nothing moves, the rows do not wrap, and the list open there is not
/// declared again, which would close the task open in it.
@Test func theArrowKeysMoveTheHighlightOverTheListsDrawn() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: BuiltInTaskViews.trash)
    #expect(list.send(.action(.disclosureTapped(tree.home))) == nil)
    let down = [tree.projects, tree.home, tree.errands, tree.clients]
    for view in down {
        #expect(list.send(.action(.downArrowKeyPressed)) == nil)
        #expect(list.destination.pushed == .init(head: .init(view: view)))
        #expect(list.model == (try sidebarOn(view, in: tree.store)), "as a click on its row declares it")
    }
    let up = [tree.errands, tree.home, tree.projects] + builtIns.reversed()
    for view in up {
        #expect(list.send(.action(.upArrowKeyPressed)) == nil)
        #expect(list.destination.pushed == .init(head: .init(view: view)))
        #expect(list.model == (try sidebarOn(view, in: tree.store)))
    }
    let first = list.model
    #expect(list.send(.action(.upArrowKeyPressed)) == nil)
    #expect(list.model == first)
    #expect(list.route == .init(list: .init(head: .init(view: BuiltInTaskViews.inbox))))
    let task = try tree.store.createTask(NewTask(title: "Call the client"))
    let atTheEnd = TaskViewList.Route(
        list: .init(head: .init(view: tree.clients), tail: .task(TaskScreen.Route(head: task)))
    )
    let last = try TaskViewList(store: tree.store, route: atTheEnd, width: .narrow, day: testDay, capabilities: iPhone)
    let before = last.model
    #expect(last.send(.action(.downArrowKeyPressed)) == nil)
    #expect(last.model == before)
    #expect(last.route == atTheEnd, "the last row's list is not declared again")
}

/// The highlight a fold passed to the folded list that hides the open one is where the arrows start: ↓ from Home, lit
/// for Garden under it, goes to the row after the branch, and ↑ to the row before Home.
@Test func theArrowsStartFromTheFoldedListThatHidesTheOpenOne() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: tree.garden)
    #expect(list.send(.action(.disclosureTapped(tree.home))) == nil)
    #expect(highlighted(in: list.model) == [tree.home], "the fold lit Home; this is the setup")
    #expect(list.send(.action(.downArrowKeyPressed)) == nil)
    #expect(list.destination.pushed == .init(head: .init(view: tree.errands)))
    let again = try tree.sidebar(on: tree.garden)
    #expect(again.send(.action(.upArrowKeyPressed)) == nil)
    #expect(again.destination.pushed == .init(head: .init(view: tree.projects)))
}

/// With no row lit, after Back or on a view no list's row holds, an area's line among them, ↓ opens the first list and
/// ↑ the last, as a sidebar's list does with nothing selected; the other keys act on the lit row, and with none they
/// move nothing.
@Test func withNoRowLitTheArrowsOpenTheFirstOrTheLastList() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: tree.errands)
    #expect(list.send(.uncovered) == nil)
    #expect(highlighted(in: list.model).isEmpty, "Back took the highlight; this is the setup")
    let unlit = list.model
    for key in [TaskViewList.UserAction.leftArrowKeyPressed, .rightArrowKeyPressed, .returnKeyPressed, .commandDeleteKeyPressed] {
        #expect(list.send(.action(key)) == nil)
        #expect(list.model == unlit)
        #expect(list.destination.pushed == nil)
    }
    #expect(list.send(.action(.downArrowKeyPressed)) == nil)
    #expect(list.destination.pushed == .init(head: .init(view: BuiltInTaskViews.inbox)))
    let onTheArea = try tree.sidebar(on: tree.work)
    #expect(highlighted(in: onTheArea.model).isEmpty, "an area's line is never lit; this is the setup")
    #expect(onTheArea.send(.action(.upArrowKeyPressed)) == nil)
    #expect(onTheArea.destination.pushed == .init(head: .init(view: tree.clients)))
}

/// → unfolds the lit list where it has lists inside it and is folded, and ← folds it where it is open, as its chevron
/// does, the fold written to the device's state; → on an open list, ← on a folded one, and both on a leaf, which has
/// nothing to fold, move nothing and write nothing. Unfolding the list a fold lit for the open one inside it lights the
/// open one's row again.
@Test func theSidewaysArrowsFoldAndUnfoldTheLitList() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: tree.projects)
    let open = list.model
    #expect(list.send(.action(.rightArrowKeyPressed)) == nil)
    #expect(list.model == open, "open already")
    #expect(try tree.store.deviceState(collapsedViewsKey, as: [String].self) == nil, "nothing was written")
    #expect(list.send(.action(.leftArrowKeyPressed)) == nil)
    #expect(isFolded(tree.projects, in: list.model) == true)
    #expect(list.model.browsing.items.dropFirst(5).map(\.id) == [tree.projects, tree.errands, tree.work, tree.clients])
    #expect(try tree.store.deviceState(collapsedViewsKey, as: [String].self) == [tree.projects.rawValue])
    let folded = list.model
    #expect(list.send(.action(.leftArrowKeyPressed)) == nil)
    #expect(list.model == folded, "folded already")
    #expect(list.send(.action(.rightArrowKeyPressed)) == nil)
    #expect(list.model == open)
    let leaf = try tree.sidebar(on: tree.errands)
    let before = leaf.model
    for key in [TaskViewList.UserAction.leftArrowKeyPressed, .rightArrowKeyPressed] {
        #expect(leaf.send(.action(key)) == nil)
        #expect(leaf.model == before)
    }
    #expect(try tree.store.deviceState(collapsedViewsKey, as: [String].self) == [])
    let inside = try tree.sidebar(on: tree.garden)
    #expect(inside.send(.action(.disclosureTapped(tree.home))) == nil)
    #expect(highlighted(in: inside.model) == [tree.home], "the fold lit Home; this is the setup")
    #expect(inside.send(.action(.rightArrowKeyPressed)) == nil)
    #expect(highlighted(in: inside.model) == [tree.garden])
}

/// Return opens the lit row's field on its title, the state the menu's Rename opens, and declares nothing.
@Test func returnOpensTheLitRowsFieldAsRenameDoes() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: BuiltInTaskViews.today)
    let reference = try tree.sidebar(on: BuiltInTaskViews.today)
    #expect(list.send(.action(.returnKeyPressed)) == nil)
    #expect(reference.send(.action(.renameMenuItemChosen(BuiltInTaskViews.today))) == nil)
    #expect(list.model.renaming == BuiltInTaskViews.today)
    #expect(list.model == reference.model)
    #expect(list.route == reference.route)
}

/// ⌘⌫ asks to delete the lit row, the confirmation the menu's Delete puts up, and deletes nothing.
@Test func commandDeleteAsksToDeleteTheLitRowAsDeleteDoes() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: tree.projects)
    let reference = try tree.sidebar(on: tree.projects)
    #expect(list.send(.action(.commandDeleteKeyPressed)) == nil)
    #expect(reference.send(.action(.deleteMenuItemChosen(tree.projects))) == nil)
    #expect(list.model.confirmation != nil)
    #expect(list.model == reference.model)
    #expect(try tree.store.view(tree.projects) != nil, "asked, and nothing deleted")
}

/// A field settled by its Return or cancelled by Esc closes with the caret still in it, and the module says the tree
/// takes the keys back; one that lost the focus leaves them where the focus went. It is false before any field closed
/// and while one is open, a Return the module refused included, and falls back to false as the next field opens, from
/// Return on the tree as from the menu, and not before: a key on the tree meanwhile leaves it as it is.
@Test func aFieldClosedByItsReturnOrEscGivesTheTreeTheKeysBack() throws {
    let tree = try Tree()
    let list = try tree.sidebar(on: tree.projects)
    #expect(list.model.treeTakesKeysBack == false, "no field has closed")
    #expect(list.send(.action(.returnKeyPressed)) == nil)
    #expect(list.model.treeTakesKeysBack == false, "a field is open")
    #expect(list.send(.action(.titleFieldChanged(" "))) == nil)
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(list.model.renaming == tree.projects, "the empty name was refused; this is the setup")
    #expect(list.model.treeTakesKeysBack == false, "the refused field is still open")
    #expect(list.send(.action(.titleFieldChanged("Plans"))) == nil)
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(list.model.renaming == nil)
    #expect(list.model.treeTakesKeysBack == true, "Return settled the field")
    #expect(list.send(.action(.downArrowKeyPressed)) == nil)
    #expect(list.model.treeTakesKeysBack == true, "no field has opened since")
    #expect(list.send(.action(.returnKeyPressed)) == nil)
    #expect(list.model.treeTakesKeysBack == false, "the next field opened")
    #expect(list.send(.action(.titleFieldCancelled)) == nil)
    #expect(list.model.treeTakesKeysBack == true, "Esc cancelled the field")
    #expect(list.send(.action(.renameMenuItemChosen(tree.errands))) == nil)
    #expect(list.model.treeTakesKeysBack == false, "the menu's Rename opened the next field")
    #expect(list.send(.action(.titleFieldLostFocus)) == nil)
    #expect(list.model.renaming == nil, "the lost focus settled the field; this is the setup")
    #expect(list.model.treeTakesKeysBack == false, "the focus went elsewhere")
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(list.send(.action(.titleFieldCancelled)) == nil)
    #expect(list.model.treeTakesKeysBack == false, "with no field open, Return and Esc are no field's")
}

/// The keys are the tree's only while nothing else has them: with a field open they are the field's, Return settling
/// it and the arrows moving its caret, with a dialog up they are the dialog's, and in edit mode, where a tap renames a
/// row and no row has a menu, they move nothing either. Each moves nothing then, the draft, the sentence, the dialog
/// and the list declared included.
@Test func theKeysMoveNothingWhileAFieldADialogOrEditModeHasThem() throws {
    let tree = try Tree()
    let renaming = try tree.sidebar(on: tree.projects)
    refusingAName(renaming)
    let asking = try tree.sidebar(on: tree.projects)
    _ = asking.send(.action(.deleteMenuItemChosen(tree.projects)))
    let editing = try tree.sidebar(on: tree.projects)
    _ = editing.send(.action(.editMenuItemChosen))
    for list in [renaming, asking, editing] {
        let before = list.model
        for key in keys {
            #expect(list.send(.action(key)) == nil)
            #expect(list.model == before)
            #expect(list.route == .init(list: .init(head: .init(view: tree.projects))))
        }
    }
    #expect(try tree.store.deviceState(collapsedViewsKey, as: [String].self) == nil, "nothing was folded")
}
