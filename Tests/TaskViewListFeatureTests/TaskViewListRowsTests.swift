import Testing
import TestSupport
import DesignSystem
import DesignSystemComponents
import FeatureModule
import SQLiteKit
import TaskListFeature
import TaskScreenFeature
import TaskViewListFeature
import TodoCore

/// The Inbox, which a sidebar made on no list declares. Not private, since the edits' tests compare a sidebar on it
/// too.
let inbox = BuiltInTaskViews.inbox

/// What iPhone's window offers: no window beside it, and edit mode. Not private, since every test of the module that
/// is not about the platform makes its sidebar with it.
let iPhone = WindowCapabilities(opensWindowsBeside: false, hasEditMode: true)

/// The five views every store starts with, in the order the seed ranks them. Not private, since the edits' tests
/// compare the order of their rows with it too.
let builtIns = [
    inbox, BuiltInTaskViews.today, BuiltInTaskViews.upcoming, BuiltInTaskViews.logbook, BuiltInTaskViews.trash,
]

/// What the store keeps of a view the module made, which is what says where it went and what it looks like: its title,
/// its parent, its kind, its colour and its icon.
private func stored(_ id: ViewID, in store: Store) throws -> [String?] {
    let view = try #require(try store.view(id))
    return [view.title, view.parent?.rawValue, view.kind.rawValue, view.color?.rawValue, view.icon]
}

/// The row a field is open on, the one `renaming` names, which is how a test finds the row a New list or a New area
/// just made. Not private, since the edits' tests find the row a tap in edit mode opened with it too.
func rowBeingNamed(in model: TaskViewList.Model) throws -> TaskViewList.Model.Row {
    try #require(model.rows.first { $0.id == model.renaming })
}

/// The text of the field open on a row, its draft, and nil on a row with no field open, read over its kind as a view
/// reads it. Not private, since every test of the module reads drafts with it.
func draft(of row: TaskViewList.Model.Row) -> String? {
    switch row.kind {
    case .area(let line): line.field?.text
    case .list(let list): list.field?.text
    }
}

/// The key the sidebar keeps its folds under in the device's own state, as the module names it (ADR-0010). Not
/// private, since the edits' tests read the unfold a move writes under it too.
let collapsedViewsKey = "taskViewList.collapsed"

/// Opens the field on Today, types a blank name and submits it, so that the list holds a field open on a refused
/// draft and the sentence that refused it, which an event that moves nothing leaves where they are. Not private, since
/// the edits' tests hold a refused name through a dialog's actions with it too.
func refusingAName(_ list: TaskViewList) {
    _ = list.send(.action(.renameMenuItemChosen(BuiltInTaskViews.today)))
    _ = list.send(.action(.titleFieldChanged(" ")))
    _ = list.send(.action(.titleFieldSubmitted))
}

/// The list's row a view's row draws, and nil for an area's line: what a test reads a tile, a font and a count off.
/// Not private, since the edits' and the components' tests read the rows with it too.
func listRow(_ row: TaskViewList.Model.Row) -> ListRowModel<TaskViewList.UserAction>? {
    guard case .list(let list) = row.kind else { return nil }
    return list
}

/// The list's row the model draws for a view, and nil when no row holds the view or its row is an area's line. Not
/// private, since the edits' and the components' tests read a count, a fold and a row whole off it too.
func listRow(_ id: ViewID, in model: TaskViewList.Model) -> ListRowModel<TaskViewList.UserAction>? {
    model.rows.first { $0.id == id }.flatMap(listRow)
}

/// The ids of the rows that carry the highlight, read over their kinds as a view drawing row by row reads them, a
/// list's row on the fill colour: an area's line never does, since an area never opens. Not private, since the
/// module's tests read the highlight with it too.
func highlighted(in model: TaskViewList.Model) -> [ViewID] {
    model.rows.filter { listRow($0)?.style.background == .fill }.map(\.id)
}

/// The count a list's row draws, read over its accessories as a view reads them, and empty where it draws none. Not
/// private, since the edits' and the components' tests read a count with it too.
func drawnCount(of list: ListRowModel<TaskViewList.UserAction>) -> String {
    for accessory in list.accessories {
        if case .text(let count) = accessory { return count.text }
    }
    return ""
}

/// The chevron a list's row draws, read over its accessories as a view reads them, and nil where it draws none. Not
/// private, since the components' tests read a chevron with it too.
func drawnChevron(of list: ListRowModel<TaskViewList.UserAction>) -> AccessoryModel<TaskViewList.UserAction>.Chevron? {
    for accessory in list.accessories {
        if case .chevron(let chevron) = accessory { return chevron }
    }
    return nil
}

/// Whether the model draws a view's row folded: its chevron turned a quarter left, and false for a row with no
/// chevron, where no fold is drawn; nil when no list's row holds the view. Not private, since the edits' tests read a
/// fold with it too.
func isFolded(_ id: ViewID, in model: TaskViewList.Model) -> Bool? {
    listRow(id, in: model).map { drawnChevron(of: $0)?.style.rotation == -90 }
}

/// Whether two models agree in all the screen draws beside the tree, the field and the sentence: edit mode, the bar, the
/// "+" menu, the drag, the delete's confirmation and Move to…'s picker, which a field closing leaves as they were. Not
/// private, since the list's own tests compare a model after Esc with it too.
func agreeBesideTheTree(_ a: TaskViewList.Model, _ b: TaskViewList.Model) -> Bool {
    a.isEditing == b.isEditing && a.bar == b.bar && a.addMenu == b.addMenu && a.drag == b.drag
        && a.confirmation == b.confirmation && a.movePicker == b.movePicker
}

/// Whether a row is an area's line with the label, nil for the line alone.
private func isAreaLine(_ row: TaskViewList.Model.Row?, labelled label: String?) -> Bool {
    guard case .area(let line)? = row?.kind else { return false }
    return line.label?.text == label
}

/// A tile's three sizes, its side, its corner radius and its glyph's size, in points, which is what the width class
/// and the drawn depth decide of a tile.
private func sizes(of row: TaskViewList.Model.Row) -> [Double]? {
    listRow(row).map { [$0.tile.style.side, $0.tile.style.cornerRadius, $0.tile.style.glyphSize] }
}

/// Each list's row carries the tile it is drawn with, its colour and its icon read from the store's names as the
/// design system's, and the count of its open tasks as text, nothing for a count of zero and for a list with no count
/// (spec section 4); in a narrow window a row at the root's depth has the canvas's 30 pt tile. A name this app does
/// not know, and no name at all, read as the default glyph and the stone colour, which the module picks so that a
/// platform draws every value it is given (ADR-0007, amendment of 2026-10-26).
@Test func theRowsCarryTheirKindTileAndCount() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Buy milk"))
    try store.createTask(NewTask(title: "Call the plumber"))
    let filed = try store.createTask(NewTask(title: "File the taxes"))
    try store.update(task: filed, [.status(.done)])
    let garden = try store.createView(NewTaskView(title: "Garden", color: .green, icon: "watering-can"))
    let reading = try store.createView(NewTaskView(title: "Reading", icon: "book"))
    let model = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    ).model
    func tile(_ color: DesignSystem.Color.Components.Tile, _ icon: DesignSystem.Icon) -> TileModel {
        TileModel(
            icon: icon,
            style: TileStyle(color: color, side: 30, cornerRadius: 8, glyphSize: 19, glyphWeight: .medium)
        )
    }
    #expect(model.rows.map(\.id) == builtIns + [garden, reading])
    #expect(listRow(inbox, in: model)?.tile == TileModel(
        icon: .tray,
        style: TileStyle(color: .blue, side: 30, cornerRadius: 8, glyphSize: 19, glyphWeight: .medium)
    ))
    #expect(model.rows.map { listRow($0)?.tile } == [
        tile(.blue, .tray), tile(.amber, .sun), tile(.rose, .calendar), tile(.green, .logbook), tile(.stone, .trash),
        tile(.green, .bullets), tile(.stone, .book),
    ])
    // The Logbook holds the filed task and counts nothing, since nothing in it is open; the two lists with no rule and
    // nothing inside have no count at all, and read the same.
    #expect(model.rows.map { listRow($0).map(drawnCount) } == ["2", "", "", "", "", "", ""])
}

/// Made wide, the rows take the sidebar's tiles by their drawn depth, 22 pt at the root's depth, an area's lists among
/// them, and 18 deeper (`Mac.dc.html`, `tileSize`). Told the window narrowed, the rows take the phone's tiles by their
/// drawn depth, 30 pt at the root's depth and 26 deeper (`Phone.dc.html`, `tileSize`), from what the module holds: a
/// view written since, with no change sent, is not among the rows, so the width moved the tiles with no read of the
/// store. Widened again, it is the model it was made with.
@Test func aWideWindowsRowsCarryTheSidebarsTiles() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", color: .indigo, icon: "briefcase"))
    try store.createView(NewTaskView(title: "Reviews", parent: work, color: .indigo, icon: "pen"))
    let home = try store.createView(NewTaskView(title: "Home", kind: .area))
    try store.createView(NewTaskView(title: "Garden", parent: home, color: .green, icon: "house"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .wide, day: testDay, capabilities: iPhone)
    let wide = list.model
    let narrow = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    ).model
    #expect(wide.rows.map(sizes(of:)) == Array(repeating: [22, 6, 14], count: 6) + [[18, 5, 12], nil, [22, 6, 14]])
    try store.createView(NewTaskView(title: "Unseen"))
    #expect(list.send(.widthChanged(.narrow)) == nil)
    #expect(list.model == narrow, "the narrow tiles, and no read: the view written since is not among the rows")
    #expect(list.model.rows.map(sizes(of:)) == Array(repeating: [30, 8, 19], count: 6) + [[26, 7, 16], nil, [30, 8, 19]])
    #expect(list.send(.widthChanged(.wide)) == nil)
    #expect(list.model == wide)
}

/// A row's title is one of the design system's four, chosen by the module (ADR-0007, amendment of 2026-10-26): in a
/// narrow window the row title at the root's drawn depth, an area's lists among them, and the nested row title deeper,
/// each emphasized when the row has lists inside it; in a wide window the row title at every depth, which a platform
/// draws at its sidebar's size, emphasized where the row has lists inside it or is highlighted, as the Inbox is here
/// (`Mac.dc.html`, the title's weight).
@Test func aRowsTitleFontFollowsItsDepthAndChildren() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    try store.createView(NewTaskView(title: "Garden", parent: home))
    try store.createView(NewTaskView(title: "Errands"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    try store.createView(NewTaskView(title: "Acme", parent: clients))
    let builtIns: [DesignSystem.Font?] = Array(repeating: .rowTitle, count: 5)
    let narrow = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    ).model
    #expect(narrow.rows.dropFirst(5).map { listRow($0)?.title.style.font } == [
        .rowTitleEmphasized, .nestedRowTitleEmphasized, .nestedRowTitle, .rowTitle, nil, .rowTitleEmphasized,
        .nestedRowTitle,
    ])
    #expect(narrow.rows.prefix(5).map { listRow($0)?.title.style.font } == builtIns)
    let wide = try TaskViewList(
        store: store, route: .init(list: nil), width: .wide, day: testDay, capabilities: iPhone
    ).model
    #expect(wide.rows.dropFirst(5).map { listRow($0)?.title.style.font } == [
        .rowTitleEmphasized, .rowTitleEmphasized, .rowTitle, .rowTitle, nil, .rowTitleEmphasized, .rowTitle,
    ])
    #expect(wide.rows.prefix(5).map { listRow($0)?.title.style.font } == [.rowTitleEmphasized] + builtIns.dropFirst())
}

/// An area is a line across the tree, and the lists under it stand at the root's drawn depth, their own lists one
/// deeper (spec sections 1 and 3): an area with two lists, one inside the other, draws at 0, 0 and 1. A named line
/// carries its name as its label, and an unnamed one is the line alone.
@Test func anAreaIsALineAndItsListsStandAtTheRootsDepth() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    let unnamed = try store.createView(NewTaskView(title: "", kind: .area))
    let model = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    ).model
    let past = model.rows.dropFirst(5)
    #expect(past.map(\.id) == [work, clients, acme, unnamed], "past the five built-in views")
    #expect(past.map(\.depth) == [0, 0, 1, 0])
    #expect(isAreaLine(past.first, labelled: "Work"))
    #expect(isAreaLine(past.last, labelled: nil))
    #expect(past.map { listRow($0)?.title.text } == [nil, "Clients", "Acme", nil])
    #expect(past.map { listRow($0).map { drawnChevron(of: $0) != nil } } == [nil, true, false, nil])
}

/// A sidebar made on no list on a day, the device's as the root hands it on.
private func sidebar(_ store: Store, on day: DeviceDay) throws -> TaskViewList {
    try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: day, capabilities: iPhone)
}

/// The counts are by the day the sidebar is given, the device's, and never by a clock of its own (spec section 8): a
/// task due on the test's day is counted in Today on that day, and on the day before it in Upcoming, since it is
/// tomorrow's then.
@Test func theCountsAreByTheDayTheSidebarIsGiven() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Call the bank", when: testDay.day))
    let onTheDay = try sidebar(store, on: testDay).model
    let onTheDayBefore = try sidebar(store, on: deviceDay(testDay.day.advanced(by: -1))).model
    let counted = { (model: TaskViewList.Model) in
        [BuiltInTaskViews.today, BuiltInTaskViews.upcoming].map { listRow($0, in: model).map(drawnCount) }
    }
    #expect(counted(onTheDay) == ["1", ""])
    #expect(counted(onTheDayBefore) == ["", "1"])
}

/// A new day rereads the counts and not the rows, since a count is what the day moves in the sidebar: Today counts
/// the task due on the new day, a view written since with no change sent stays out of the rows, and the field open on
/// a refused name keeps its draft and its sentence, since the day answers nobody. It answers nothing.
@Test func aNewDayRereadsTheCountsAndNotTheRows() throws {
    let store = try makeStore()
    try store.createTask(NewTask(title: "Call the bank", when: testDay.day))
    let list = try sidebar(store, on: deviceDay(testDay.day.advanced(by: -1)))
    refusingAName(list)
    #expect(list.model.problem == "A title cannot be empty.", "the refusal is the setup; without it this proves nothing")
    let reference = try sidebar(store, on: testDay)
    refusingAName(reference)
    try store.createView(NewTaskView(title: "Docs"))
    #expect(list.send(.dayChanged(testDay)) == nil)
    #expect(listRow(BuiltInTaskViews.today, in: list.model).map(drawnCount) == "1")
    #expect(list.model == reference.model, "the count moved, Docs is missing, and the draft and the sentence stayed")
}

/// The day the sidebar already has, told again, reads nothing: a task written since, with no change sent, is not
/// counted, where a sidebar made anew counts it, so a reread would have. A new day then counts it.
@Test func theSameDayAgainReadsNothing() throws {
    let store = try makeStore()
    let list = try sidebar(store, on: testDay)
    let before = list.model
    try store.createTask(NewTask(title: "Buy milk"))
    #expect(list.send(.dayChanged(testDay)) == nil)
    #expect(list.model == before)
    #expect(list.model != (try sidebar(store, on: testDay)).model, "a sidebar made anew counts the task")
    let next = deviceDay(testDay.day.advanced(by: 1))
    #expect(list.send(.dayChanged(next)) == nil)
    #expect(list.model == (try sidebar(store, on: next)).model)
}

/// Every edit to a task can move any count, so a change naming only tasks reads the counts again and not the rows: the
/// Inbox's count moves, a view written since with no change sent stays out of the rows, and the field open on a
/// refused name keeps its draft and its sentence, since a change answers nobody (spec section 4).
@Test func aChangeToATaskRereadsTheCountsAndNotTheRows() throws {
    let store = try makeStore()
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(list)
    #expect(list.model.problem == "A title cannot be empty.", "the refusal is the setup; without it this proves nothing")
    let created = try changeSet(of: store) { try store.createTask(NewTask(title: "Buy milk")) }
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    refusingAName(reference)
    try store.createView(NewTaskView(title: "Docs"))
    #expect(list.send(.changed(created)) == nil)
    #expect(listRow(inbox, in: list.model).map(drawnCount) == "1")
    #expect(list.model == reference.model, "the count moved, Docs is missing, and the draft and the sentence stayed")
}

/// A fold on a list with lists inside it hides the branch, the lists under it however deep, and the rows after the
/// branch stay, the next one at its depth or above and those under that. The fold is the device's own (ADR-0010,
/// amendment of 2026-10-26), written on every fold as the folded ids, so a module made anew, as at the next launch,
/// reads it back, a fold inside a folded branch included. Unfolded, the branch is back as it was, the fold inside it
/// kept, and with nothing folded the set written is empty. A fold is no answer to anything a person was told, so a
/// field open on a refused name keeps its draft and its sentence throughout.
@Test func aFoldHidesTheBranchAndIsReadBackByAModuleMadeAnew() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    try store.createView(NewTaskView(title: "Garden", parent: home))
    let office = try store.createView(NewTaskView(title: "Office", parent: projects))
    let desk = try store.createView(NewTaskView(title: "Desk", parent: office))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(list)
    let open = list.model
    #expect(list.send(.action(.disclosureTapped(home))) == nil)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, home, office, desk, errands])
    #expect(isFolded(home, in: list.model) == true)
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, errands], "the branch goes whole, and the row after it stays")
    #expect(isFolded(projects, in: list.model) == true)
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self).map(Set.init) == [projects.rawValue, home.rawValue])
    let made = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(made)
    #expect(list.model == made.model, "a module made anew reads both folds back")
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, home, office, desk, errands], "the fold inside it stays")
    #expect(list.send(.action(.disclosureTapped(home))) == nil)
    #expect(list.model == open)
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self) == [])
}

/// The chevron is on a list with lists inside it, and a fold anywhere else is no fold: on a leaf, on an area's line,
/// which defines its area and never folds although lists stand under it, and on an id no row holds, it moves nothing,
/// the field and its sentence included, and writes nothing.
@Test func aFoldOnALeafOrALineMovesNothing() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    try store.createView(NewTaskView(title: "Clients", parent: work))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    refusingAName(list)
    let before = list.model
    for id in [errands, work, ViewID()] {
        #expect(list.send(.action(.disclosureTapped(id))) == nil)
        #expect(list.model == before)
    }
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self) == nil, "nothing was written")
}

/// The folds read back are the device's state, written by a version of the app that may be older, newer or wrong
/// (`docs/style.md`, "Data from outside"), so a stale set reads as what it can: a view deleted since, an id no view
/// ever had, a text that is no id at all and an area, whose line never folds, are dropped, and the fold a list's row
/// holds stands. The next fold writes back what the module holds, without them.
@Test func aFoldOnAnIdNoRowHoldsIsDropped() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    try store.createView(NewTaskView(title: "Home", parent: projects))
    let archive = try store.createView(NewTaskView(title: "Archive"))
    try store.createView(NewTaskView(title: "2025", parent: archive))
    try store.delete(viewTree: archive)
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    try store.setDeviceState(collapsedViewsKey, [
        archive.rawValue, projects.rawValue, ViewID().rawValue, "not an id", work.rawValue,
    ])
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, work, clients])
    #expect(isFolded(projects, in: list.model) == true)
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self) == [], "the stale ids were dropped when the folds were read")
}

/// Only a list folds, an area's line never, even one that was folded as a list. An area that arrived nested, moved
/// by an app older than the kind, reads as a list with no rule (ADR-0004, amendment of 2026-10-25), so its chevron
/// folds its branch; when a peer moves it back to the root it reads as an area again, and its lists stand under its
/// line, a list inside one of them too, whatever the module still holds, since no chevron on the line could unfold
/// them.
@Test func aFoldedListThatComesToReadAsAnAreaHidesNothing() throws {
    let peer = Store.newDeviceID()
    func parent(of id: ViewID, _ value: Value, at millis: Int64) -> JournalOperation {
        JournalOperation(entity: .view, entityID: id.rawValue, field: "parent", value: value, clock: HLC(millis: millis, counter: 0), device: peer)
    }
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    _ = try store.apply([parent(of: work, .text(projects.rawValue), at: 1_800_000_000_000)])
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(
        listRow(work, in: list.model).flatMap(drawnChevron) != nil,
        "nested, the area reads as a list; this is the setup"
    )
    #expect(list.send(.action(.disclosureTapped(work))) == nil)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, work], "folded as a list")
    let moved = try changeSet(of: store) { _ = try store.apply([parent(of: work, .null, at: 1_800_000_000_001)]) }
    #expect(list.send(.changed(moved)) == nil)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, work, clients, acme])
    #expect(isAreaLine(list.model.rows.first { $0.id == work }, labelled: "Work"))
}

/// "+ → New list" puts the list where the line says it belongs (Lists screen spec, section 3): with no area, at the
/// root's end, and with areas, last in the last of them, so that it stands under the last line. Either way it is
/// titled "New list", has no colour, since nothing is above it to take one from, and has the list icon.
@Test func newListFromPlusGoesIntoTheLastAreaOrToTheEndOfTheRoot() throws {
    let bare = try makeStore()
    let atTheRoot = try TaskViewList(
        store: bare, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    #expect(atTheRoot.send(.action(.newListMenuItemChosen(in: nil))) == nil)
    let last = try rowBeingNamed(in: atTheRoot.model)
    #expect(atTheRoot.model.rows.map(\.id) == builtIns + [last.id])
    #expect(last.depth == 0)
    #expect(try stored(last.id, in: bare) == ["New list", nil, "list", nil, "list"])

    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let home = try store.createView(NewTaskView(title: "Home", kind: .area))
    let garden = try store.createView(NewTaskView(title: "Garden", parent: home, color: .green))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.newListMenuItemChosen(in: nil))) == nil)
    let made = try rowBeingNamed(in: list.model)
    #expect(list.model.rows.map(\.id) == builtIns + [work, clients, home, garden, made.id])
    #expect(made.depth == 0)
    #expect(try stored(made.id, in: store) == ["New list", home.rawValue, "list", nil, "list"])
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.renameMenuItemChosen(made.id)))
    #expect(list.model == reference.model)
}

/// New list from a list's menu makes it inside that list, last among the lists already there, with that list's colour
/// and the list icon, and the branch it was made in unfolds, written to the device's state as every fold is, so that
/// the field the new list opens is on screen (Lists screen spec, section 6).
@Test func newListFromAListsMenuGoesInsideItWithItsColourAndUnfoldsIt() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects", color: .teal, icon: "folder"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(isFolded(projects, in: list.model) == true, "the branch is folded; this is the setup")
    #expect(list.send(.action(.newListMenuItemChosen(in: projects))) == nil)
    let made = try rowBeingNamed(in: list.model)
    #expect(list.model.rows.map(\.id) == builtIns + [projects, home, made.id, errands])
    #expect(isFolded(projects, in: list.model) == false)
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self) == [])
    #expect(made.depth == 1)
    #expect(listRow(made)?.tile == TileModel(
        icon: .list,
        style: TileStyle(color: .teal, side: 26, cornerRadius: 7, glyphSize: 16, glyphWeight: .medium)
    ))
    #expect(try stored(made.id, in: store) == ["New list", projects.rawValue, "list", "teal", "list"])
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.renameMenuItemChosen(made.id)))
    #expect(list.model == reference.model, "a module made anew reads the branch unfolded")
}

/// New list from an area's menu makes it last under the area's line with no colour, even where the area holds a
/// colour of its own from another device, since an area has no tile to give one (Lists screen spec, section 6); it
/// stands at the root's drawn depth like the area's other lists, and its tile is stone's.
@Test func newListInAnAreaHasNoColour() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area, color: .rose))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work, color: .violet))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.newListMenuItemChosen(in: work))) == nil)
    let made = try rowBeingNamed(in: list.model)
    #expect(list.model.rows.map(\.id) == builtIns + [work, clients, made.id])
    #expect(made.depth == 0)
    #expect(listRow(made)?.tile == TileModel(
        icon: .list,
        style: TileStyle(color: .stone, side: 30, cornerRadius: 8, glyphSize: 19, glyphWeight: .medium)
    ))
    #expect(try stored(made.id, in: store) == ["New list", work.rawValue, "list", nil, "list"])
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.renameMenuItemChosen(made.id)))
    #expect(list.model == reference.model)
}

/// The new list opens its name field with its title as the draft, so the first keystroke replaces it, and declares
/// nothing: the list open beside the sidebar, with the task in it, and the highlight stay where they were, since on a
/// narrow window a list declared now would be pushed over the sidebar while the field is open (Lists screen plan,
/// "Self-review"). A New list on a row that is not there makes nothing.
@Test func aNewListOpensItsFieldAndDeclaresNoList() throws {
    let store = try makeStore()
    let task = try store.createTask(NewTask(title: "Buy milk"))
    let route = TaskViewList.Route(list: .init(head: .init(view: inbox), tail: .task(TaskScreen.Route(head: task))))
    let list = try TaskViewList(store: store, route: route, width: .narrow, day: testDay, capabilities: iPhone)
    let before = list.model
    let written = try store.journal(after: 0).count
    #expect(list.send(.action(.newListMenuItemChosen(in: ViewID()))) == nil)
    #expect(list.model == before)
    #expect(try store.journal(after: 0).count == written, "nothing was made")
    #expect(list.send(.action(.newListMenuItemChosen(in: nil))) == nil)
    let made = try rowBeingNamed(in: list.model)
    #expect(draft(of: made) == "New list")
    #expect(list.destination.pushed == route.list)
    #expect(list.route == route)
    let reference = try TaskViewList(store: store, route: route, width: .narrow, day: testDay, capabilities: iPhone)
    _ = reference.send(.action(.renameMenuItemChosen(made.id)))
    #expect(list.model == reference.model, "the field on the new row, the highlight on the Inbox, and nothing said")
}

/// "+ → New area" adds the line at the root's end, after every list and area there, with its name field open and
/// empty, and declares nothing (Lists screen spec, section 3).
@Test func aNewAreaGoesToTheEndOfTheRootWithItsNameFieldOpen() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(list.send(.action(.newAreaMenuItemChosen)) == nil)
    let made = try rowBeingNamed(in: list.model)
    #expect(list.model.rows.map(\.id) == builtIns + [work, clients, made.id])
    #expect(isAreaLine(made, labelled: nil))
    #expect(made.depth == 0)
    #expect(draft(of: made) == "")
    #expect(try stored(made.id, in: store) == ["", nil, "area", nil, nil])
    #expect(list.destination.pushed == .init(head: .init(view: inbox)))
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    _ = reference.send(.action(.renameMenuItemChosen(made.id)))
    #expect(list.model == reference.model)
}

/// Every field the sidebar opens selects its draft as it takes the focus, so that what is typed replaces it, as the
/// canvas's name inputs do (`Phone.dc.html`, `selectAll`; #192): New List's "New list", New Area's empty name, and a
/// rename's name, by the menu on a list New List made, on a built-in and on an area, and by a tap in edit mode.
@Test func everyTitleFieldSelectsItsDraft() throws {
    let store = try makeStore()
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    func selectsAll() throws -> Bool? {
        switch try rowBeingNamed(in: list.model).kind {
        case .area(let line): line.field?.selectsAllOnFocus
        case .list(let list): list.field?.selectsAllOnFocus
        }
    }
    _ = list.send(.action(.newListMenuItemChosen(in: nil)))
    let made = try rowBeingNamed(in: list.model).id
    #expect(try selectsAll() == true, "New List")
    _ = list.send(.action(.titleFieldSubmitted))
    _ = list.send(.action(.newAreaMenuItemChosen))
    let area = try rowBeingNamed(in: list.model).id
    #expect(try selectsAll() == true, "New Area")
    _ = list.send(.action(.titleFieldSubmitted))
    for id in [made, BuiltInTaskViews.today, area] {
        _ = list.send(.action(.renameMenuItemChosen(id)))
        #expect(try selectsAll() == true, "Rename")
        _ = list.send(.action(.titleFieldCancelled))
    }
    _ = list.send(.action(.editMenuItemChosen))
    _ = list.send(.action(.rowSelected(made)))
    #expect(try selectsAll() == true, "a tap in edit mode")
}

/// An area may go unnamed and a list may not (Lists screen spec, sections 3 and 6): Return on the new area's empty
/// field keeps it unnamed, a name given later is its label, and a name cleared, spaces and all, leaves it unnamed
/// again, each without a sentence; the empty name on a list is refused with the sentence it is refused with today, and
/// its field stays open.
@Test func anAreaAcceptsTheEmptyNameAndAListRefusesIt() throws {
    let store = try makeStore()
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    _ = list.send(.action(.newAreaMenuItemChosen))
    let area = try rowBeingNamed(in: list.model).id
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(list.model.problem == nil)
    #expect(list.model.rows.allSatisfy { draft(of: $0) == nil })
    #expect(isAreaLine(list.model.rows.last, labelled: nil))
    _ = list.send(.action(.renameMenuItemChosen(area)))
    _ = list.send(.action(.titleFieldChanged("Home")))
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(isAreaLine(list.model.rows.last, labelled: "Home"))
    _ = list.send(.action(.renameMenuItemChosen(area)))
    #expect(draft(of: try rowBeingNamed(in: list.model)) == "Home", "the field opens on the area's name")
    _ = list.send(.action(.titleFieldChanged("  ")))
    #expect(list.send(.action(.titleFieldLostFocus)) == nil)
    #expect(list.model.problem == nil)
    #expect(isAreaLine(list.model.rows.last, labelled: nil))
    #expect(try stored(area, in: store) == ["", nil, "area", nil, nil])

    _ = list.send(.action(.newListMenuItemChosen(in: nil)))
    let made = try rowBeingNamed(in: list.model).id
    _ = list.send(.action(.titleFieldChanged("")))
    #expect(list.send(.action(.titleFieldSubmitted)) == nil)
    #expect(list.model.problem == "A title cannot be empty.")
    #expect(try rowBeingNamed(in: list.model).id == made, "the field stays open on the list")
    #expect(try stored(made, in: store) == ["New list", area.rawValue, "list", nil, "list"])
}

/// An area never opens (Lists screen spec, section 2), so a tap on its line and Open in New Window on it move nothing:
/// no list is declared, the one open stays, and an open field and its sentence stay where they are.
@Test func aTapOrOpenInNewWindowOnAnAreasLineMovesNothing() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let list = try TaskViewList(
        store: store, route: .init(list: .init(head: .init(view: BuiltInTaskViews.upcoming))), width: .narrow, day: testDay,
        capabilities: iPhone
    )
    refusingAName(list)
    let before = list.model
    #expect(list.send(.action(.rowSelected(work))) == nil)
    #expect(list.model == before)
    #expect(list.destination.pushed == .init(head: .init(view: BuiltInTaskViews.upcoming)))
    #expect(list.send(.action(.openInNewWindowMenuItemChosen(work))) == nil)
    #expect(list.model == before)
}

/// New task is quick entry, which is the root's to open over the window (Lists screen spec, section 5), so the module
/// asks for it and moves nothing of its own, an open field and its sentence included.
@Test func newTaskAsksTheRootForQuickEntry() throws {
    let list = try TaskViewList(
        store: try makeStore(), route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    refusingAName(list)
    let before = list.model
    #expect(list.send(.action(.newTaskMenuItemChosen)) == .newTaskRequested)
    #expect(list.model == before)
    #expect(list.destination.pushed == .init(head: .init(view: inbox)))
}

/// The folds are the device's, so two windows of one device share them: a fold made in one is read by the other at its
/// next read of the rows, which a change naming a view brings, and not at a change naming only tasks, which reads the
/// counts alone; a fold the other makes then writes the set with the first window's fold in it (Lists screen spec,
/// section 5; ADR-0010).
@Test func aFoldMadeInAnotherWindowIsReadAtTheNextReread() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    try store.createView(NewTaskView(title: "Home", parent: projects))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    try store.createView(NewTaskView(title: "Chores", parent: errands))
    let first = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    let second = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(first.send(.action(.disclosureTapped(projects))) == nil)
    let filed = try changeSet(of: store) { try store.createTask(NewTask(title: "Buy milk")) }
    #expect(second.send(.changed(filed)) == nil)
    #expect(isFolded(projects, in: second.model) == false, "a change to a task reads the counts alone")
    let created = try changeSet(of: store) { try store.createView(NewTaskView(title: "Docs")) }
    #expect(second.send(.changed(created)) == nil)
    #expect(
        second.model == (
            try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
        ).model
    )
    #expect(isFolded(projects, in: second.model) == true)
    #expect(second.send(.action(.disclosureTapped(errands))) == nil)
    #expect(try store.deviceState(collapsedViewsKey, as: [String].self).map(Set.init) == [projects.rawValue, errands.rawValue])
}

/// An unnamed area has no name to say, so a field open on one that a peer deleted says that the area is gone without
/// a name, by either way the news arrives: as a change, which drops the field, or as the refusal of Return. One fact,
/// one sentence, so the two end in the same rows and sentence, the area's line gone and no field open; only Return,
/// which closed the field with the caret in it, gives the tree the keys back.
@Test func anUnnamedAreaGoneMidRenameIsSaidWithoutAName() throws {
    let store = try makeStore()
    let area = try store.createView(NewTaskView(title: "", kind: .area))
    let viaChange = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    let viaReturn = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    for list in [viaChange, viaReturn] {
        _ = list.send(.action(.renameMenuItemChosen(area)))
        _ = list.send(.action(.titleFieldChanged("Home")))
    }
    let deleted = try changeSet(of: store) { try store.delete(view: area) }
    #expect(viaChange.send(.changed(deleted)) == nil)
    #expect(viaReturn.send(.action(.titleFieldSubmitted)) == nil)
    #expect(viaChange.model.problem == "The area is no longer there, so the new name was not saved.")
    #expect(viaChange.model.rows == viaReturn.model.rows)
    #expect(viaChange.model.problem == viaReturn.model.problem)
    #expect(viaChange.model.renaming == nil && viaReturn.model.renaming == nil)
    #expect(agreeBesideTheTree(viaChange.model, viaReturn.model))
    #expect(!viaChange.model.treeTakesKeysBack && viaReturn.model.treeTakesKeysBack)
    #expect(
        viaChange.model.rows == (
            try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
        ).model.rows
    )
}

/// A fold is drawn only on a list with lists inside it, where a chevron can take it back: a leaf whose id the device's
/// state holds shows none, nor does a folded list whose lists are gone. The fold is kept for the list all the same,
/// so a list that comes back inside it comes back folded, under a chevron that unfolds it.
@Test func aFoldIsDrawnOnlyOnAListWithListsInside() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    let errands = try store.createView(NewTaskView(title: "Errands"))
    try store.setDeviceState(collapsedViewsKey, [projects.rawValue, errands.rawValue])
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(isFolded(projects, in: list.model) == true)
    #expect(isFolded(errands, in: list.model) == false, "a leaf the device's state names")
    let deleted = try changeSet(of: store) { try store.delete(view: home) }
    #expect(list.send(.changed(deleted)) == nil)
    #expect(isFolded(projects, in: list.model) == false, "its lists are gone")
    let garden = try changeSet(of: store) { try store.createView(NewTaskView(title: "Garden", parent: projects)) }
    #expect(list.send(.changed(garden)) == nil)
    #expect(isFolded(projects, in: list.model) == true)
    #expect(list.model.rows.dropFirst(5).map(\.id) == [projects, errands], "the list that came back inside it is folded")
    #expect(
        list.model == (
            try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
        ).model
    )
}

/// A fold that hides the open list's row lights the row that hides it, the folded list a person can still see, as the
/// Finder lights a folder that closes over the selection (the owner, 2026-10-29, #158): the highlight is on it, and
/// the model is the one a sidebar declared on that list draws. With two folds above the open list the outer one is lit,
/// since it is the one drawn. Only the light moves: the list declared, with the task in it, stays open, and the folds
/// taken back light its own row again.
@Test func aFoldOverTheOpenListLightsTheFoldedListThatHidesIt() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    let garden = try store.createView(NewTaskView(title: "Garden", parent: home))
    try store.createView(NewTaskView(title: "Errands"))
    let task = try store.createTask(NewTask(title: "Buy seeds"))
    let route = TaskViewList.Route(list: .init(head: .init(view: garden), tail: .task(TaskScreen.Route(head: task))))
    let list = try TaskViewList(store: store, route: route, width: .narrow, day: testDay, capabilities: iPhone)
    let open = list.model
    #expect(highlighted(in: open) == [garden], "the open list's row is lit; this is the setup")
    #expect(list.send(.action(.disclosureTapped(home))) == nil)
    #expect(highlighted(in: list.model) == [home])
    #expect(list.model == (try sidebarOn(home, in: store)), "Home lit, as a sidebar declared on it draws it")
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(highlighted(in: list.model) == [projects], "the outer fold, the one drawn")
    #expect(list.model == (try sidebarOn(projects, in: store)))
    #expect(list.destination.pushed == route.list, "the light moved and the declaration did not")
    #expect(list.route == route)
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(list.model == (try sidebarOn(home, in: store)), "Home still hides Garden")
    #expect(list.send(.action(.disclosureTapped(home))) == nil)
    #expect(list.model == open)
}

/// Under an area's line the lists stand at the line's own depth (Lists screen spec, section 3), and a fold among them
/// lights the same way: the folded list that hides the open one, the outer of two, and not the list after the branch,
/// which stands at the same drawn depth as the outer one.
@Test func aFoldOverTheOpenListUnderAnAreaLightsTheFoldedListThatHidesIt() throws {
    let store = try makeStore()
    let work = try store.createView(NewTaskView(title: "Work", kind: .area))
    let clients = try store.createView(NewTaskView(title: "Clients", parent: work))
    let acme = try store.createView(NewTaskView(title: "Acme", parent: clients))
    let contracts = try store.createView(NewTaskView(title: "Contracts", parent: acme))
    try store.createView(NewTaskView(title: "Billing", parent: work))
    let list = try TaskViewList(
        store: store, route: .init(list: .init(head: .init(view: contracts))), width: .narrow, day: testDay, capabilities: iPhone
    )
    let open = list.model
    #expect(highlighted(in: open) == [contracts], "the open list's row is lit; this is the setup")
    #expect(list.send(.action(.disclosureTapped(acme))) == nil)
    #expect(list.model == (try sidebarOn(acme, in: store)))
    #expect(list.send(.action(.disclosureTapped(clients))) == nil)
    #expect(highlighted(in: list.model) == [clients])
    #expect(list.model == (try sidebarOn(clients, in: store)))
    #expect(list.destination.pushed == .init(head: .init(view: contracts)))
    #expect(list.send(.action(.disclosureTapped(clients))) == nil)
    #expect(list.send(.action(.disclosureTapped(acme))) == nil)
    #expect(list.model == open)
}

/// The lit list is a row like any other, so a click on it declares its own list, which closes the one open under the
/// fold, as a click on any row declares that row's (`rowSelected`); unfolded, the light stays where the click put it.
@Test func aClickOnTheLitFoldedListDeclaresItsOwnList() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects"))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects))
    let list = try TaskViewList(
        store: store, route: .init(list: .init(head: .init(view: home))), width: .narrow, day: testDay, capabilities: iPhone
    )
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(highlighted(in: list.model) == [projects], "the fold lit Projects; this is the setup")
    #expect(list.send(.action(.rowSelected(projects))) == nil)
    #expect(list.destination.pushed == .init(head: .init(view: projects)))
    #expect(list.route == .init(list: .init(head: .init(view: projects))))
    #expect(list.send(.action(.disclosureTapped(projects))) == nil)
    #expect(list.model == (try sidebarOn(projects, in: store)), "unfolded, Projects is lit and Home is not")
}

/// A change naming only tags can move a count too, as a deleted tag takes its tasks out of every rule that names it,
/// so it reads the counts again, and not the rows: a view written since with no change sent stays out of them (Lists
/// screen spec, section 4).
@Test func aChangeToATagRereadsTheCountsAndNotTheRows() throws {
    let store = try makeStore()
    let errands = try store.createTag(title: "errands")
    try store.createTask(NewTask(title: "Buy milk", tags: [errands]))
    let shopping = try store.createView(NewTaskView(title: "Shopping", filter: .hasTag(errands)))
    let list = try TaskViewList(store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone)
    #expect(listRow(shopping, in: list.model).map(drawnCount) == "1", "the tag's task is counted; this is the setup")
    let deleted = try changeSet(of: store) { try store.delete(tag: errands) }
    #expect(deleted.tasks.isEmpty && deleted.views.isEmpty, "a change naming the tag alone; this is the setup")
    let reference = try TaskViewList(
        store: store, route: .init(list: nil), width: .narrow, day: testDay, capabilities: iPhone
    )
    try store.createView(NewTaskView(title: "Docs"))
    #expect(list.send(.changed(deleted)) == nil)
    #expect(listRow(shopping, in: list.model).map(drawnCount) == "")
    #expect(list.model == reference.model, "the count moved, and Docs is missing")
}

/// The list a person chose stays lit while a list inside it, or one of its own groups, stands over it: the chain is the
/// pane's history, and the sidebar lights what it opened, the base of the chain (spec section 9). A route with a list
/// over a list, and one with a group over its list, each light the base list's row, as a sidebar declared on that list
/// alone does.
@Test func theHighlightStaysOnTheBaseOfAChain() throws {
    let store = try makeStore()
    let projects = try store.createView(NewTaskView(title: "Projects", filter: .status([.open])))
    let home = try store.createView(NewTaskView(title: "Home", parent: projects, filter: .status([.open])))
    let overAList = TaskViewList.Route(
        list: .init(head: .init(view: projects), tail: .list(.init(head: .init(view: home))))
    )
    let list = try TaskViewList(store: store, route: overAList, width: .narrow, day: testDay, capabilities: iPhone)
    #expect(highlighted(in: list.model) == [projects])
    #expect(list.model == (try sidebarOn(projects, in: store)))
    let upcoming = BuiltInTaskViews.upcoming
    let overAGroup = TaskViewList.Route(
        list: .init(head: .init(view: upcoming), tail: .list(.init(head: .init(view: upcoming, group: .day(1)))))
    )
    let grouped = try TaskViewList(store: store, route: overAGroup, width: .narrow, day: testDay, capabilities: iPhone)
    #expect(highlighted(in: grouped.model) == [upcoming])
    #expect(grouped.model == (try sidebarOn(upcoming, in: store)))
    #expect(grouped.route == overAGroup, "the chain is the sidebar's route, whole")
}
