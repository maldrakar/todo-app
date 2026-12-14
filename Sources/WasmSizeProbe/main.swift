// Sources/WasmSizeProbe/main.swift
import AppFeature
import FeatureModule
import TaskListFeature
import TodoCore
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// What the wasm size job measures: the root module and the core a web client ships with it.
///
/// It is not part of the product, nothing imports it and no platform ships it. The budget is about the web client, and
/// the `todo` demo is the wrong stand-in for one: the demo carries an argument parser, a formatter and a usage text no
/// browser will ever load, so its size says as much about `TodoCLI` as about the core. This executable does what a web
/// entry point will: it builds the root module over a store in memory from a window's path, which is the web's address
/// bar, and drives every module of the window — a selection, a rename, a new list, a list made inside it, a fold, a new
/// area, a drop into it, a drop back to the root, edit mode and Done, a delete asked and cancelled, and New task in
/// the sidebar, a link applied as `.route` through the window's stack, quick entry creating a task, a tap in the list
/// sent to its element of the stack, which opens the task's card, Open full screen, which pushes the task, the way back
/// as the shorter path, the window narrowing, the day turning, Cancel, a list over a list and a group over its list by
/// link, a tag picked, a block folded, Show as's columns and the list again, a block's title pushing a list inside and a
/// day's group, the day turning under the group, every write of the list screen, and Open in New Window, whose path it
/// writes down — with the change each write produced, and a
/// path the routes refuse, and it reads the layout the root cuts for the window's width and the sidebar's component
/// models, its rows with the numbers of that width, its bar in and out of edit mode and the bar of a root made with no
/// edit mode, as the Mac's window is, the confirmation and the look of the drag in both widths, each
/// through the switches their views have. Beside that it calls the core's public API directly, and each group of calls
/// has a client that ships it. The writes, the reads, a page and search are what the modules M3 adds will call. The
/// filter codec and the journal exchange are the web host's own, which is where the spec leaves the gaps #23 found in
/// them ("Goals and non-goals"). The snapshot is what a web page persists, reopened under the platform clock a web
/// entry point passes. A group dropped because no module makes its calls would take out code the web client still
/// ships. What a client calls is what the linker has to keep, so the number the job prints is the root module and the
/// core a web client cannot dead-strip its way out of shipping.
///
/// Every value it produces reaches a `print`. A result nobody reads is a call the optimizer may delete, and
/// a deleted call is a measurement of a binary nobody will ship.
private enum WasmSizeProbe {
    /// The clock the stores are opened with: a fixed one, because the probe asserts nothing about time and a
    /// platform clock is one more thing that differs between the host build and the wasm build (#53).
    /// `HybridClock` counts inside the millisecond, so stamps still order. The one store opened with
    /// `Store.systemNow` instead is the exception, and it is there because a web client opens its store that
    /// way and the platform clock has to be in the measurement.
    private static let fixedNow: Int64 = 1_760_000_000_000

    // `private` would be the type's own scope and the top-level code below is outside it, so this is as
    // tight as the call site allows.
    fileprivate static func run() throws {
        let today = try Day("2026-09-20")
        let store = try Store.openInMemory(device: Store.newDeviceID(), now: { fixedNow })
        var notified = 0
        store.onChange = { _ in notified += 1 }

        // Writes: the tags, tasks and views a person builds, and every way of editing one.
        let work = try store.createTag(title: "work")
        let inside = try store.createTag(title: "inside", parent: work, at: .start)
        try store.update(tag: inside, [.title("deep work")])
        try store.move(tag: inside, to: nil, at: .end)
        try store.move(tag: inside, at: .after(work))
        let review = try store.createTask(NewTask(title: "Review the spec", notes: "the wasm size budget", when: today, tags: [work]))
        let ship = try store.createTask(NewTask(title: "Ship the web client", deadline: today.advanced(by: 7), parent: review), at: .start)
        try store.update(task: ship, [.title("Ship the web client"), .status(.done), .when(nil)])
        try store.move(task: ship, to: nil, at: .after(review))
        try store.move(task: ship, at: .start)
        try store.add(tag: inside, to: ship)
        try store.remove(tag: inside, from: ship)
        let gone = try store.createTag(title: "gone")
        try store.delete(tag: gone)
        let scratch = try store.createTask(NewTask(title: "Scratch"))
        try store.trash(task: scratch)
        try store.restore(task: scratch)
        try store.delete(task: scratch)

        // A view is a filter, a sort and a grouping, and a manual list on top of them.
        let filter = Filter.and([.status([.open, .done]), .not(.hasTag(inside)), .parent(nil), .trashed(false), .or([.when(.onOrBefore(0)), .deadline(.between(0, 7)), .listedIn(BuiltInTaskViews.inbox)])])
        let folder = try store.createView(NewTaskView(title: "Folder"))
        let view = try store.createView(NewTaskView(title: "Work", parent: folder, filter: filter, sort: [SortKey(.when), SortKey(.title, descending: true)], groupBy: .status), at: .start)
        try store.update(view: view, [.title("Work, open"), .sort([SortKey(.rank)]), .groupBy(.status), .filter(filter)])
        try store.move(view: view, to: nil, at: .after(folder))
        try store.pin(task: review, in: view, at: .start)
        try store.pin(task: ship, in: view)
        try store.unpin(task: ship, from: view)
        try store.delete(view: folder)

        // A list made on the list screen, which lists itself.
        let heading = try store.createManualList("Heading", in: view, color: .teal)

        // Reads: a page and the tasks its rules completed, the flat list behind a picker, the sidebar, and one task
        // with its notes.
        let page = try store.page(of: view, today: today)
        let strip = try store.doneTasks(in: view, since: 0, today: today)
        let inbox = try store.page(of: BuiltInTaskViews.inbox, today: today)
        let listed = try store.tasks(in: view, today: today)
        let reread = try store.view(view)?.title ?? ""
        let sidebar = try store.children(ofView: nil)
        let roots = try store.children(of: nil, includeTrashed: true)
        let notes = try store.notes(of: review)
        let title = try store.task(review)?.title ?? ""
        let tagTitle = try store.tag(work)?.title ?? ""
        let pinned = try store.manualList(of: view)

        // Search: the two the search field needs, and the kinds they answer with.
        let quick = try store.quickFind("spec", limit: 10)
        let ranked = try store.searchNotes("wasm", limit: 10)

        // The filter codec, which is how a view built in the browser reaches a peer and comes back.
        let json = String(decoding: try JSONEncoder().encode(filter), as: UTF8.self)
        let decoded = try Filter(json: json)

        // Sync: the journal out, a peer taking it, and a round through a transport.
        let exported = try store.journal(after: 0, limit: 1_000)
        let replayed = try store.apply(exported)
        let peer = try Store.openInMemory(device: Store.newDeviceID(), now: { fixedNow })
        let received = try peer.receive(exported)
        let relay = InMemoryRelay()
        let pushed = try SyncEngine.sync(store, via: relay)

        // The snapshot a page persists, reopened under the clock a web entry point passes (`Store.systemNow`).
        let snapshot = try store.snapshot()
        let restored = try Store.openInMemory(snapshot: snapshot, device: Store.newDeviceID(), now: Store.systemNow)
        let restoredTasks = try restored.allTasks(includeTrashed: true)
        let clock = HybridClock(now: { fixedNow })
        if let seen = exported.last?.clock { clock.observe(seen) }
        let stamp = clock.next()

        // The root module, driven as a web client will drive it. The store is its own, because a host owns
        // its store's `onChange` and the first store's is already counting. A change a write produces is
        // queued and delivered after the `send` that wrote it has returned, which is the one rule the host
        // holds (spec section 5): delivered from inside `onChange`, it would reach the root in the middle
        // of the update that caused it.
        let appStore = try Store.openInMemory(device: Store.newDeviceID(), now: { fixedNow })
        var pending: [ChangeSet] = []
        appStore.onChange = { pending.append($0) }
        // Made wide, as a browser window opens, and narrowed further down, so that the layout the root cuts by the
        // width, and the sidebar's numbers, are in the measurement in both their shapes; told a window can open beside
        // it, so that the menus are in it with every item they can hold, and that it has edit mode, so that the edit
        // bar is in it too. A second root, made as the Mac's window is, with no edit mode, has the other bar. Both
        // open on a fixed day, `today` begun at midnight UTC, as the stores open on a fixed clock: the day is the
        // platform's reading, and the probe has no platform to read it from.
        let day = DeviceDay(day: today, began: 1_789_862_400_000)
        let app = try AppModule(
            store: appStore, route: try AppModule.Route(path: "/"), width: .wide, day: day,
            capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: true)
        )
        let withoutEditMode = try AppModule(
            store: appStore, width: .wide, day: day,
            capabilities: WindowCapabilities(opensWindowsBeside: true, hasEditMode: false)
        )
        @discardableResult
        func perform(_ event: AppModule.Event) -> AppModule.Output? {
            let output = app.send(event)
            while !pending.isEmpty { _ = app.send(.changed(pending.removeFirst())) }
            return output
        }
        perform(.action(.taskViewList(.rowSelected(BuiltInTaskViews.today))))
        perform(.action(.taskViewList(.renameMenuItemChosen(BuiltInTaskViews.today))))
        perform(.action(.taskViewList(.titleFieldChanged(""))))
        perform(.action(.taskViewList(.titleFieldSubmitted)))
        let refusedField = browsingLine(of: app.model)
        perform(.action(.taskViewList(.titleFieldChanged("Today, open"))))
        perform(.action(.taskViewList(.titleFieldSubmitted)))
        let renamed = rowTitle(of: BuiltInTaskViews.today, in: app.model) ?? "none"
        // New list from "+", named as it opens; a list made inside it, which takes its colour and unfolds it; the
        // outer list folded by its chevron; an area from "+", left unnamed, which an area may be; and New task, which
        // the sidebar asks the root for and the root answers with quick entry, which the link below keeps up. The
        // sidebar is read before the window narrows and after, through one switch over a row's kinds.
        perform(.action(.taskViewList(.newListMenuItemChosen(in: nil))))
        let newList = app.model.taskViewList.renaming
        let newListDraft = fieldText(in: app.model) ?? "none"
        perform(.action(.taskViewList(.titleFieldSubmitted)))
        if let newList {
            perform(.action(.taskViewList(.newListMenuItemChosen(in: newList))))
            perform(.action(.taskViewList(.titleFieldSubmitted)))
            perform(.action(.taskViewList(.disclosureTapped(newList))))
        }
        perform(.action(.taskViewList(.newAreaMenuItemChosen)))
        let newArea = app.model.taskViewList.renaming
        let areaField = browsingLine(of: app.model)
        perform(.action(.taskViewList(.titleFieldSubmitted)))
        // The outer list let go under the new area's line, which moves it into the area, and then after Today at the
        // root's depth, each of which the sidebar reads into a parent and a place.
        var moved = "nowhere"
        var dropped = "nowhere"
        if let newList, let newArea {
            perform(.action(.taskViewList(.rowDropped(newList, after: newArea, depth: 0))))
            moved = app.model.taskViewList.rows.firstIndex { $0.id == newList }.map { "at row \($0)" } ?? "gone"
            perform(.action(.taskViewList(.rowDropped(newList, after: BuiltInTaskViews.today, depth: 0))))
            dropped = app.model.taskViewList.rows.firstIndex { $0.id == newList }.map { "at row \($0)" } ?? "gone"
        }
        // The bar out of edit mode and in it, which Done ends, and the confirmation of a delete, put up and cancelled.
        let bar = barLine(of: app.model)
        perform(.action(.taskViewList(.editMenuItemChosen)))
        let editBar = barLine(of: app.model)
        let editBrowsing = browsingLine(of: app.model)
        perform(.action(.taskViewList(.doneButtonTapped)))
        perform(.action(.taskViewList(.deleteMenuItemChosen(BuiltInTaskViews.trash))))
        let asked = app.model.taskViewList.confirmation.map { "\($0.title) \($0.confirm.title) or \($0.cancel.title)" }
        perform(.action(.taskViewList(.deleteCancelled)))
        let drag = dragLine(of: app.model)
        perform(.action(.taskViewList(.newTaskMenuItemChosen)))
        let askedForQuickEntry = app.model.quickEntry != nil
        let wideSidebar = sidebarLine(of: app.model)
        // A link, read from its path and followed through the window's stack, with quick entry up over the Inbox;
        // quick entry files a task, whose change reaches the list; a tap on the list's element, in the column,
        // pushes the task, and the way back, the detail's path one shorter, which is empty, pops it and leaves the
        // list; the window narrows, which moves the layout alone; the day turns, which the sidebar's counts and the
        // list read again; quick entry opened again is cancelled; and a view asks for a window of its own, whose route
        // is written down. The layout is read for what stands over the sidebar, each id and its screen's model, and
        // printed through one switch over its shapes, as the root view draws it.
        perform(.route(try AppModule.Route(path: "/view/\(BuiltInTaskViews.inbox)?quick-entry")))
        perform(.action(.quickEntry(.titleFieldChanged("Buy milk"))))
        perform(.action(.quickEntry(.addButtonTapped)))
        let list = idsOverTheSidebar(in: app.model.layout).first
        let filed = list.flatMap { firstRow(of: app.model.screens[$0]) }
        if let list, let filed {
            perform(.action(.screen(list, .list(.rowTapped(filed.id)))))
            perform(.action(.screen(list, .list(.openFullScreenTapped))))
        }
        let taskRoute = app.route.path
        let opened = label(idsOverTheSidebar(in: app.model.layout).last.flatMap { app.model.screens[$0] })
        perform(.action(.wentBack(to: [])))
        perform(.widthChanged(.narrow))
        perform(.dayChanged(DeviceDay(day: today.advanced(by: 1), began: day.began + 86_400_000)))
        let narrowSidebar = sidebarLine(of: app.model)
        let narrowDrag = dragLine(of: app.model)
        perform(.action(.quickEntryButtonTapped))
        let drafted = app.model.quickEntry?.draft ?? "none"
        perform(.action(.quickEntry(.cancelButtonTapped)))
        // The list screen: a list with a list inside it, their tasks tagged, due and with notes, on the day the window
        // has now; a link to the list inside over the list, both read through the layout's and a row's switches, and
        // Back to the outer one; on it a tag picked, the list inside folded, Show as's columns read and the list again,
        // and the list inside's title tapped, which pushes it; a link to Upcoming, whose day block's title pushes its
        // group, read, and the day turning under the group's screen, which follows it.
        let listDay = today.advanced(by: 1)
        let errandTag = try appStore.createTag(title: "errand")
        let homeTag = try appStore.createTag(title: "home")
        let projects = try appStore.createView(NewTaskView(title: "Projects", color: .indigo, filter: .status([.open])))
        let house = try appStore.createView(
            NewTaskView(title: "House", parent: projects, color: .teal, filter: .hasTag(homeTag))
        )
        try appStore.createTask(NewTask(title: "Fix the door", notes: "the hinge", deadline: listDay, tags: [homeTag]))
        try appStore.createTask(NewTask(title: "Post the letter", when: listDay.advanced(by: 2), tags: [errandTag]))
        perform(.route(try AppModule.Route(path: "/view/\(projects)/view/\(house)")))
        let chain = idsOverTheSidebar(in: app.model.layout).map { listLine(of: app.model.screens[$0]) }
        let chainRoute = app.route.path
        perform(.action(.wentBack(to: Array(idsOverTheSidebar(in: app.model.layout).prefix(1)))))
        var columns = "no list"
        var wide = "no list"
        if let outer = idsOverTheSidebar(in: app.model.layout).first {
            perform(.action(.screen(outer, .list(.tagChipTapped(errandTag)))))
            perform(.action(.screen(outer, .list(.blockChevronTapped(.list(house))))))
            perform(.action(.screen(outer, .list(.showAsChosen(.columns)))))
            columns = listLine(of: app.model.screens[outer])
            // The window widened and narrowed again: the pane's numbers for the board and for the list, read through
            // the same line, and the phone's back.
            perform(.widthChanged(.wide))
            wide = listLine(of: app.model.screens[outer])
            perform(.action(.screen(outer, .list(.showAsChosen(.list)))))
            wide += "; " + listLine(of: app.model.screens[outer])
            perform(.widthChanged(.narrow))
            perform(.action(.screen(outer, .list(.showAsChosen(.columns)))))
            perform(.action(.screen(outer, .list(.showAsChosen(.list)))))
            perform(.action(.screen(outer, .list(.blockTitleTapped(.list(house))))))
        }
        let pushedInside = app.route.path
        perform(.route(try AppModule.Route(path: "/view/\(BuiltInTaskViews.upcoming)")))
        if let upcoming = idsOverTheSidebar(in: app.model.layout).first {
            perform(.action(.screen(upcoming, .list(.blockTitleTapped(.own(.day(listDay.advanced(by: 2))))))))
        }
        let group = listLine(of: idsOverTheSidebar(in: app.model.layout).last.flatMap { app.model.screens[$0] })
        let groupRoute = app.route.path
        perform(.dayChanged(DeviceDay(day: listDay.advanced(by: 1), began: day.began + 2 * 86_400_000)))
        let nextDay = listLine(of: idsOverTheSidebar(in: app.model.layout).last.flatMap { app.model.screens[$0] })
        // Every write of the list screen, once, on the list with a list inside it: "+" and its card, its title, notes and
        // subtasks, each field's every end; "+ Add task" and the strip, a strip row's card and its check; "+ Add list" and
        // its name, in both layouts; the swipe and the menu's Delete; and a reorder and a move, each read back through the
        // switches the list's view has. The day begins where the fixed clock stands, so that what is completed here is
        // completed today and the strip holds it.
        perform(.dayChanged(DeviceDay(day: today, began: fixedNow)))
        perform(.route(try AppModule.Route(path: "/view/\(projects)")))
        var edits = "no list"
        if let outer = idsOverTheSidebar(in: app.model.layout).first {
            func tap(_ action: AppModule.ScreenAction) { perform(.action(.screen(outer, action))) }
            func model() -> AppModule.ScreenModel? { app.model.screens[outer] }
            tap(.list(.addTaskButtonTapped))
            tap(.list(.titleFieldChanged("Buy stamps")))
            tap(.list(.titleFieldSubmitted))
            tap(.list(.notesFieldChanged("a book of them")))
            tap(.list(.notesFieldLostFocus))
            tap(.list(.addSubtaskTapped))
            tap(.list(.subtaskFieldChanged("Find the post office")))
            tap(.list(.subtaskFieldSubmitted))
            tap(.list(.subtaskFieldChanged("Ask the way")))
            tap(.list(.subtaskFieldLostFocus))
            tap(.list(.addSubtaskTapped))
            tap(.list(.subtaskFieldCancelled))
            let card = cardLine(of: model())
            tap(.list(.titleFieldLostFocus))
            tap(.list(.openFullScreenTapped))
            perform(.action(.wentBack(to: [outer])))
            if let subtask = firstSubtask(of: model()) { tap(.list(.subtaskCheckTapped(subtask))) }
            tap(.list(.titleFieldCancelled))
            let block = firstBlock(of: model())
            if let block { tap(.list(.addTaskRowTapped(in: block))) }
            tap(.list(.escapeKeyPressed))
            let moved = rows(of: model()).map(\.id)
            if let block, let last = moved.last, let first = moved.first {
                tap(.list(.rowDropped(last, from: block, in: block, after: nil)))
                tap(.list(.rowDropped(first, from: block, in: .list(house), after: nil)))
            }
            if let first = moved.dropFirst().first { tap(.list(.deleteSwiped(first))) }
            if let first = moved.dropFirst(2).first { tap(.list(.deleteMenuItemChosen(first))) }
            if let first = rows(of: model()).first {
                tap(.list(.checkTapped(first.id)))
                tap(.list(.doneStripTapped))
                tap(.list(.rowTapped(first.id)))
            }
            tap(.list(.backgroundTapped))
            let strip = stripLine(of: model())
            if let done = doneRow(of: model()) { tap(.list(.checkTapped(done))) }
            tap(.list(.doneStripTapped))
            tap(.list(.addListTapped))
            tap(.list(.listNameFieldChanged("Errands")))
            tap(.list(.listNameFieldSubmitted))
            tap(.list(.addListTapped))
            tap(.list(.listNameFieldCancelled))
            tap(.list(.showAsChosen(.columns)))
            tap(.list(.addListTapped))
            tap(.list(.listNameFieldChanged("Chores")))
            tap(.list(.listNameFieldLostFocus))
            edits = "\(card); \(strip); \(listLine(of: model()))"
            tap(.list(.showAsChosen(.list)))
            // Back with a card open, which writes its title as it closes, then the list.
            tap(.list(.addTaskButtonTapped))
            tap(.list(.titleFieldChanged("Return the book")))
            tap(.list(.backButtonTapped))
            edits += "; back to \(app.route.path)"
        }
        let window: String
        switch perform(.action(.taskViewList(.openInNewWindowMenuItemChosen(BuiltInTaskViews.today)))) {
        case .openWindow(let route)?: window = route.path
        case nil: window = "none"
        }
        let root = app.model
        let refusal: RouteError?
        do {
            _ = try AppModule.Route(path: "/view/inbox")
            refusal = nil
        } catch {
            refusal = error
        }

        print("tasks \(restoredTasks.count), tags \(try store.tags().count), views \(try store.views().count) of \(sidebar.count) at the root, roots \(roots.count)")
        print("page \(page.view.title): \(page.sections.count) sections, groups \(page.sections.flatMap(\.groups).map { label($0.key) }.joined(separator: "/")), listed \(listed.count), inbox \(inbox.sections.count)")
        print("rows \(page.sections.flatMap(\.groups).flatMap(\.tasks).map { "\($0.hasNotes ? "notes" : "none") \($0.subtasksDone)/\($0.subtasks)" }.joined(separator: ", ")), done \(strip.map(\.title).joined(separator: ", ")), \(today) is weekday \(today.weekday.rawValue) of \(Weekday.allCases.count)")
        print("task \(title) of \(reread) (\(tagTitle), notes \(notes.count) characters), pinned \(pinned.count), today \(today) to \(today.advanced(by: 7)) is \(today.advanced(by: 7) - today) days")
        print("manual list \(try store.view(heading)?.filter == .listedIn(heading))")
        print("quick find \(quick.count): \(quick.map(label).joined(separator: ", ")); notes search \(ranked.count), best \(ranked.first.map { "\($0.snippet) \($0.score < 0)" } ?? "none")")
        print("filter \(json.count) bytes, round-trips \(decoded == filter), sort \(SortField.allCases.count) fields, groups \(GroupBy.allCases.count)")
        print("journal \(exported.count) operations, first \(exported.first.map { "\($0.entity.rawValue).\($0.field) at \($0.clock.raw)" } ?? "none"), pair \(JournalOperation.pairID(view, review))")
        print("replay changed \(replayed.isEmpty ? 0 : replayed.tasks.count), peer took \(received.changes.tasks.count) tasks and refused \(received.refused), relay holds \(relay.log.count) after \(pushed.changes.isEmpty ? "no pull" : "a pull")")
        print("snapshot \(snapshot.count) bytes, schema \(try restored.schemaVersion()), device \(restored.deviceID.count) characters, clock \(stamp > (exported.last?.clock ?? stamp)), rank \(Rank.between(nil, Rank.initial)) valid \(Rank.isValid(Rank.initial))")
        print("root \(root.taskViewList.rows.count) rows, renamed \(renamed), new list \(newListDraft), quick entry from the sidebar \(askedForQuickEntry), problem \(root.taskViewList.problem != nil)")
        print("sidebar wide \(wideSidebar); narrow \(narrowSidebar)")
        print("browsing \(browsingLine(of: root)); without edit mode \(browsingLine(of: withoutEditMode.model))")
        print("browsing in edit mode \(editBrowsing); refused \(refusedField); new area \(areaField)")
        print("moved \(moved), then dropped \(dropped)")
        print("bar \(bar); in edit mode \(editBar); without edit mode \(barLine(of: withoutEditMode.model))")
        print("asked \(asked ?? "nothing"); drag \(drag), narrow \(narrowDrag)")
        print("route \(app.route.path), filed \(filed?.title ?? "none") and pushed \(opened) at \(taskRoute), \(label(root.layout, screens: root.screens)), quick entry \(drafted.isEmpty ? "empty" : drafted) then \(root.quickEntry == nil ? "closed" : "open")")
        print(
            "chain at \(chainRoute): \(chain.joined(separator: " under ")); columns \(columns); wide \(wide); "
                + "then \(pushedInside)"
        )
        print("group at \(groupRoute): \(group); the next day \(nextDay)")
        print("edits \(edits)")
        print("window \(window), refused \(refusal == .notAnID("inbox"))")
        print("notified \(notified) times, system clock \(Store.systemNow() > 0), statuses \(TaskStatus.allCases.count), kinds \(EntityKind.allCases.count)")
    }

    /// A group key as a list header would read it. The core keys a group by the field it grouped on and
    /// leaves the wording to the client, which is the one thing about a page a client cannot skip writing.
    private static func label(_ key: GroupKey?) -> String {
        switch key {
        case .day(let day): day.map(\.description) ?? "someday"
        case .tag(let tag): tag.map(\.rawValue) ?? "untagged"
        case .parent(let parent): parent.map(\.rawValue) ?? "root"
        case .status(let status): "status \(status.rawValue)"
        case nil: "everything"
        }
    }

    /// What a screen of the window's stack shows, whichever kind it is: one switch over the kinds, as the root
    /// view's, and one line here.
    private static func label(_ screen: AppModule.ScreenModel?) -> String {
        switch screen {
        case .list(let list)?: "a list of \(rows(of: screen).count) rows titled \(list.header.title.text)"
        case .task(let task)?: "the task \(task.title)"
        case nil: "nothing"
        }
    }

    /// The window's layout as a line, its shape and what stands in it: one switch over the shapes, as the root
    /// view's, and one line here.
    private static func label(_ layout: AppModule.Layout, screens: [StackElementID: AppModule.ScreenModel]) -> String {
        switch layout {
        case .narrow(let path):
            "narrow, \(path.map { label(screens[$0]) }.joined(separator: " under ")) over the sidebar"
        case .wide(let column, let path):
            "wide, \(label(column.flatMap { screens[$0] })) in the column and \(path.count) over it"
        }
    }

    /// The ids of the screens standing over the sidebar, bottom up, whichever the shape of the layout: the column,
    /// when a screen stands there, before the path.
    private static func idsOverTheSidebar(in layout: AppModule.Layout) -> [StackElementID] {
        switch layout {
        case .narrow(let path): path
        case .wide(let column?, let path): [column] + path
        case .wide(nil, let path): path
        }
    }

    /// The title of the sidebar's row that holds a view, and nil when no list's row does: through one switch over a
    /// row's kinds, as the sidebar's view has, an area's line holding no list.
    private static func rowTitle(of id: ViewID, in model: AppModule.Model) -> String? {
        for row in model.taskViewList.rows where row.id == id {
            switch row.kind {
            case .list(let list): return list.title.text
            case .area: continue
            }
        }
        return nil
    }

    /// The text of the sidebar's open field, on the row `renaming` names, and nil when no field is open: one switch over
    /// a row's kinds, as the sidebar's view has.
    private static func fieldText(in model: AppModule.Model) -> String? {
        for row in model.taskViewList.rows where row.id == model.taskViewList.renaming {
            switch row.kind {
            case .area(let line): return line.field?.text
            case .list(let list): return list.field?.text
            }
        }
        return nil
    }

    /// The sidebar as a line: how many lists it draws and how many of them are folded, its areas by their labels, and
    /// the first list's tile, count and title: one switch over a row's kinds, as the sidebar's view has, and one over a
    /// list's accessories, as the row's view has.
    private static func sidebarLine(of model: AppModule.Model) -> String {
        var lists = 0
        var folded = 0
        var areas: [String] = []
        var first = "no list"
        for row in model.taskViewList.rows {
            switch row.kind {
            case .area(let line):
                areas.append(line.label?.text ?? "unnamed")
            case .list(let list):
                var count = "uncounted"
                var isFolded = false
                for accessory in list.accessories {
                    switch accessory {
                    case .text(let text): count = text.text
                    case .chevron(let chevron): isFolded = chevron.style.rotation != 0
                    case .grip, .space: continue
                    }
                }
                if lists == 0 {
                    let emphasis = list.title.style.font.weight == .regular ? "plain" : "emphasized"
                    let tileStyle = list.tile.style
                    let tile = "\(tileStyle.side) pt \(tileStyle.color.rawValue) \(list.tile.icon.rawValue) tile"
                    let menu = list.menu?.sections.flatMap(\.items).map(\.title).joined(separator: "/") ?? "no menu"
                    let place = "at \(list.style.leading) pt needing \(list.style.need)"
                    first = "\(list.title.text) \(count) on a \(tile), \(emphasis), \(place), \(menu)"
                }
                lists += 1
                if isFolded { folded += 1 }
            }
        }
        return "\(lists) lists, \(folded) folded, areas \(areas.joined(separator: " and ")), first \(first)"
    }

    /// The westron browsing model as a line: visible items (areas and lists with icon, category, count, level, fold,
    /// selection, grip, actions, and context menus; edit mode's area rows; the name fields of a list and an area) and the
    /// bottom toolbar (More, Search, Add while browsing; Done and Add in edit mode), so nothing in
    /// `TaskViewList+Browsing`, `WestronTokens`, or `WestronContract` is dead-stripped behind the probe's back (#258,
    /// #270).
    private static func browsingLine(of model: AppModule.Model) -> String {
        let browsing = model.taskViewList.browsing
        var areas: [String] = []
        var lists = 0
        var folded = 0
        var selected = 0
        var grips = 0
        var fields: [String] = []
        var first = "no list"
        for item in browsing.items {
            switch item.kind {
            case .area(let rule):
                let menuCount = rule.menu.sections.flatMap(\.items).count
                areas.append("\(rule.label ?? "unnamed")(\(menuCount))")
            case .areaRow(let row):
                areas.append("\(row.label)[\(row.selectAction)]")
            case .list(let list):
                if !list.isExpanded { folded += 1 }
                if list.isSelected { selected += 1 }
                if list.showsGrip { grips += 1 }
                if lists == 0 {
                    let menu = list.menu.map { menu in
                        menu.sections.flatMap(\.items).map {
                            "\($0.title):\($0.icon.rawValue)\($0.isDestructive ? "!" : "")"
                        }.joined(separator: "/")
                    } ?? "none"
                    first = "\(list.title) [\(list.icon.rawValue)/\(list.category?.rawValue ?? "neutral")]"
                        + " lvl \(list.level) count \(list.count ?? "none")"
                        + " toggle \(list.toggleAction != nil) select \(list.selectAction) menu \(menu)"
                }
                lists += 1
            case .listField(let list):
                let field = list.field
                fields.append(
                    "list \"\(field.text)\" (\(field.placeholder), \(field.accessibilityLabel), "
                        + "selects \(field.selectsAllOnFocus), \(field.submitted)/\(field.cancelled)/\(field.lostFocus))"
                        + " [\(list.icon.rawValue)/\(list.category?.rawValue ?? "neutral")]"
                        + " lvl \(list.level) error \(list.error ?? "none")"
                )
            case .areaField(let field):
                fields.append(
                    "area \"\(field.text)\" (\(field.placeholder), \(field.accessibilityLabel), "
                        + "selects \(field.selectsAllOnFocus), \(field.submitted)/\(field.cancelled)/\(field.lostFocus))"
                )
            }
        }
        func menuLine(_ label: String, _ variant: String, _ icon: String, _ count: Int) -> String {
            "\(label)(\(variant)/\(icon)/\(count))"
        }
        let bar: String
        switch browsing.bar {
        case .browsing(let browsingBar):
            let more = browsingBar.more.map {
                menuLine($0.label, $0.variant.rawValue, $0.icon.rawValue, $0.menu.sections.flatMap(\.items).count)
            } ?? "no more"
            let search = "\(browsingBar.search.placeholder)(\(browsingBar.search.icon.rawValue))"
            let add = browsingBar.add
            bar = "\(more) | \(search) | "
                + menuLine(add.label, add.variant.rawValue, add.icon.rawValue, add.menu.sections.flatMap(\.items).count)
        case .editing(let editingBar):
            let done = "\(editingBar.done.label)(\(editingBar.done.icon.rawValue)/\(editingBar.done.action))"
            let add = editingBar.add
            bar = "\(done) | "
                + menuLine(add.label, add.variant.rawValue, add.icon.rawValue, add.menu.sections.flatMap(\.items).count)
        }
        let empty = browsing.empty.map {
            "empty \($0.icon.rawValue) \($0.title): \($0.message) [\($0.actionTitle) \($0.action)]"
        } ?? "not empty"
        let state = "renaming \(browsing.renaming?.rawValue ?? "none"), drags \(browsing.dragsRows), "
            + "problem \(browsing.problem ?? "none")"
        return "\(lists) lists (\(folded) folded, \(selected) selected, \(grips) grips), areas \(areas.joined(separator: ", ")), first \(first), fields \(fields.joined(separator: "; ")), \(empty), \(state), bar \(bar)"
    }

    /// The sidebar's bar as a line: its controls, a group's buttons among them, with what a press does and how many of
    /// a menu's items have a shortcut, the search field with its trailing glyph or none, and each on what it stands on,
    /// and whether a rule runs along its top, through one switch over the bar's items and one over what a control
    /// stands on, as the bar's view has.
    private static func barLine(of model: AppModule.Model) -> String {
        let bar = model.taskViewList.bar
        let controls = bar.items.flatMap { item in
            switch item {
            case .button(let button):
                return [(button.label.accessibilityLabel, "pressed", button.label.style.fill)]
            case .menuButton(let button):
                let items = button.menu.sections.flatMap(\.items)
                let shortcuts = "a menu of \(items.count) with \(items.compactMap(\.shortcut).count) shortcuts"
                return [(button.label.accessibilityLabel, shortcuts, button.label.style.fill)]
            case .search(let field):
                let glyph = field.trailingGlyph.map(\.icon.rawValue) ?? "nothing"
                return [(field.placeholder.text, "ending in \(glyph)", field.style.fill)]
            case .group(let buttons):
                return buttons.map { ($0.label.accessibilityLabel, "pressed", $0.label.style.fill) }
            }
        }
        let labels = controls.map { name, does, fill in
            let standing = switch fill {
            case .container: "on its container"
            case .color: "filled"
            }
            return "\(name) \(does) \(standing)"
        }
        let rule = bar.style.rule.map { "under a rule of \($0.width) pt" } ?? "with no rule"
        return "\(labels.joined(separator: ", ")), \(bar.style.height) pt high \(rule)"
    }

    /// The look of the sidebar's drag as a line: what marks a drop at depth 2, where it starts, and the card, through
    /// one switch over the drag's looks, as the drag's view has.
    private static func dragLine(of model: AppModule.Model) -> String {
        let drag = model.taskViewList.drag
        let tile = drag.indent.leading(atDepth: 2)
        switch drag.look {
        case .slot(let slot, let card):
            return "a slot \(slot.height) pt from \(tile - slot.inset), its card at \(card.scale)"
        case .indicator(let indicator, let card):
            return "a line \(indicator.line.width) pt from \(tile + indicator.lineOffset), its card \(card.width) wide"
        }
    }

    /// A list standing in the window's stack as a line: its header, its chips and how many are lit, its blocks or its
    /// board's columns with their headers and folds, its first row's check and meta line, Show as's disabled items and
    /// its empty state, through one switch over the layout's shapes and one over a row's kinds, as the list's view has;
    /// any other screen as its label.
    private static func listLine(of screen: AppModule.ScreenModel?) -> String {
        guard case .list(let list)? = screen else { return label(screen) }
        let header = list.header.title.text + (list.header.subtitle.map { " (\($0.text))" } ?? "")
            + " in \(list.header.style.horizontalPadding), then \(list.header.style.bottomMargin)"
        let chips = list.tagBar.map {
            "\($0.chips.count) chips, \($0.chips.filter(\.isLit).count) lit, \($0.style.topMargin) under, "
                + "\($0.style.endRoom) after, lit on \($0.chips.first?.style.animation.duration ?? 0), "
                + "tinting \($0.chips.first?.style.hover?.cornerRadius ?? 0)"
        } ?? "no tag bar"
        let shape: String
        let rows = switch list.layout {
        case .list(let blocks): blocks.flatMap(\.rows)
        case .columns(let board): board.columns.flatMap(\.rows)
        }
        switch list.layout {
        case .list(let blocks):
            let headers = blocks.compactMap { block in
                block.header.map {
                    "\($0.title.text) \($0.fold?.accessibilityLabel ?? "") \($0.style.hover?.color.light.opacity ?? 0)"
                }
            }
            let adds = blocks.compactMap(\.addTask)
                .map { "\($0.title.text) \($0.style.hover?.animation.duration ?? 0)" }.joined(separator: "/")
            shape = "\(blocks.count) blocks, marked \(blocks.first?.indicator?.height ?? 0), tinted "
                + "\(blocks.first?.dropStyle?.cornerRadius ?? 0), \(blocks.filter(\.keepsDroppedPlace).count) keeping a place, "
                + "\(blocks.filter(\.isFolded).count) folded, headed \(headers.joined(separator: "/")), adding \(adds), then \(list.addList?.title.text ?? "no list to add")"
        case .columns(let board):
            let headers = board.columns.compactMap { $0.column.map { "\($0.header.field?.text ?? $0.header.title.text) \($0.style.width) wide, tinting on \($0.style.dropAnimation.duration), \($0.isDropTarget ? "taking" : "refusing") a drop, hovered \($0.header.style.hover?.animation.duration ?? 0)/\($0.style.cardHover.map { "\($0.shadow.radius) on \($0.animation.duration)" } ?? "flat")" } }
            shape = "\(board.columns.count) columns, \(board.snaps ? "snapping" : "free"), \(board.endRoom) after, headed \(headers.joined(separator: "/")), then \(board.addList?.title.text ?? "no list to add")"
        }
        let first = rows.first.map { row in
            switch row {
            case .task(_, let task):
                "\(task.check.accessibilityLabel) [\(task.meta.map { $0.text?.text ?? "glyph" }.joined(separator: " "))], "
                    + "\(task.swipe?.accessibilityLabel ?? "no swipe"), menu "
                    + "\(task.menu?.sections.flatMap(\.items).map(\.title).joined(separator: "/") ?? "none"), "
                    + "\(row.lift.map { "lifts to \($0.scale), dims to \($0.opacity)" } ?? "stays"), swiped \(row.swipe != nil), "
                    + "on \(task.style.ground?.light.red ?? 0), "
                    + "\(task.style.fresh == nil ? "settled" : "fresh"), lands from \(task.style.landingScale ?? 1) "
                    + "on \(task.style.landingAnimation.duration), title on \(task.style.titleAnimation.duration), "
                    + "leaves by \(task.style.leaving.offset) on \(task.style.leaving.animation.delay), "
                    + "with no motion on \(task.style.leaving.reducedAnimation.duration), "
                    + "deleted on \(task.style.leaving.deleteAnimation.delay), "
                    + "\(task.style.leaving.titleColor.light.red) struck \(task.style.leaving.strike.light.red), "
                    + "check on \(task.check.style.fillAnimation.duration)/\(task.check.style.markAnimation.delay), "
                    + "pops to \(task.check.style.pop.dipScale) at \(task.check.style.pop.dipAt), "
                    + "\(task.check.style.pop.peakScale) at \(task.check.style.pop.peakAt), "
                    + "ticks through \(task.check.style.mark.points.map { [$0.x, $0.y] }) in \(task.check.style.mark.box), "
                    + "round \(task.check.style.mark.isRound), "
                    + "dims on \(task.style.lift?.dimAnimation.duration ?? 0), "
                    + "tints \(task.style.hover.map { "\($0.color.light.opacity)/\($0.animation.duration)" } ?? "no")"
            case .card(_, let card):
                "a card on \(card.title.text)"
            }
        } ?? "no row"
        let disabled = list.showAs.menu.sections.flatMap(\.items).filter(\.isDisabled).map(\.title)
        let checked = list.showAs.menu.sections.flatMap(\.items).filter(\.isChecked).map(\.title)
        let bar = list.style
        let fade = bar.fade.map { "fade \($0.color.light.red) \($0.height)/\($0.solidDepth)" } ?? "no fade"
        let glass = "\(list.back.label.accessibilityLabel) \(list.back.label.style.diameter) at "
            + "\(list.back.label.style.iconOffset), "
            + "\(list.showAs.label.accessibilityLabel) \(list.showAs.label.icon.style.size) "
            + "tinting \(list.showAs.label.style.hover?.cornerRadius ?? 0), "
            + "\(list.showAs.menu.heading ?? "no heading") "
            + "\(checked), bar \(bar.edgeInset)/\(bar.contentTop)/\(bar.contentBottom), \(fade), "
            + "on \(bar.background.light.red), content "
            + "\(bar.contentHorizontalPadding)/\(bar.contentMaxWidth ?? 0), "
            + (bar.capsule.map { "capsule \($0.height)/\($0.dividerHeight)" } ?? "no capsule")
        let empty = list.empty.map { "empty: \($0.title.text), \($0.style.bottomMargin) above what follows" } ?? "not empty"
        let plus = list.addTask.map { "\($0.accessibilityLabel) \($0.style.trailingMargin)/\($0.style.bottomMargin)" } ?? "no floating button"
        let glassPlus = list.glassAddTask.map {
            "glass \($0.label.accessibilityLabel) \($0.label.style.diameter)x\($0.label.style.height)"
        } ?? "no glass plus"
        return "\(header), \(chips), \(shape), first \(first), disabled \(disabled), \(glass), \(empty), \(plus), "
            + glassPlus
    }

    /// The open card of a list standing in the window's stack as a line, every part a view draws, and "no card" when none
    /// is open or the screen is no list.
    private static func cardLine(of screen: AppModule.ScreenModel?) -> String {
        for row in listRows(of: screen) {
            guard case .card(_, let card) = row else { continue }
            let subtasks = card.subtasks.map { "\($0.check.accessibilityLabel) \($0.title.text)" }
            let pills = card.pills.map(\.text.text)
            let circle = card.style.subtaskDraftCircle
            return "card \(card.title.text) (\(card.notes.text), \(card.notes.style.placeholder.light.opacity)), \(card.style.titleToNotes) then \(card.style.notesToSubtasks) under, in \(card.style.entrance.opacity)/\(card.style.entrance.scale)/\(card.style.entrance.offset) about \(card.style.entrance.anchorX),\(card.style.entrance.anchorY) on \(card.style.entrance.animation.duration), leaves by \(card.style.leaving.offset), struck \(card.style.titleStrike?.light.red ?? 0), sub on \(card.subtasks.first?.style.titleAnimation.duration ?? 0), \(card.style.subtasksOutdent) out, \(circle.diameter) ring \(circle.ringWidth), \(subtasks.joined(separator: "/")), field \(card.subtaskField?.placeholder ?? "closed"), \(card.addSubtask.title.text), \(pills.joined(separator: "/")), \(card.expand.label.accessibilityLabel) "
                + "tinting \(card.style.expandHover?.cornerRadius ?? 0)"
        }
        return "no card"
    }

    /// The first subtask's id in an open card, read from its check's action as a view sends it.
    private static func firstSubtask(of screen: AppModule.ScreenModel?) -> TaskID? {
        for row in listRows(of: screen) {
            guard case .card(_, let card) = row, case .subtaskCheckTapped(let id)? = card.subtasks.first?.check.action else { continue }
            return id
        }
        return nil
    }

    /// The Done strip of a list standing in the window's stack as a line, and the rows under it through one switch over a
    /// row's kinds, as the list's view has.
    private static func stripLine(of screen: AppModule.ScreenModel?) -> String {
        guard case .list(let list)? = screen else { return "no list" }
        let rows = list.doneRows.map { row in
            switch row {
            case .task(_, let task): task.title.text
            case .card(_, let card): "a card on \(card.title.text)"
            }
        }
        return "\(list.done?.label.text ?? "no strip") \(list.done?.chevron.accessibilityLabel ?? "") \(list.done?.style.capsuleToRows ?? 0) in \(list.done.map { let e = $0.style.rowsEntrance; return "\(e.opacity)/\(e.scale)/\(e.offset) about \(e.anchorX),\(e.anchorY) on \(e.animation.duration)" } ?? "none"), tints \(list.done?.style.hover?.animation.duration ?? 0), bumps to \(list.done?.style.bump.scale ?? 0) at \(list.done?.style.bump.peakAt ?? 0) on \(list.done?.style.bump.animation.duration ?? 0) over \(rows.joined(separator: "/"))"
    }

    /// The first task under an open strip, which the probe checks to reopen it.
    private static func doneRow(of screen: AppModule.ScreenModel?) -> TaskID? {
        guard case .list(let list)? = screen else { return nil }
        return list.doneRows.first?.id
    }

    /// The first block of a list standing in the window's stack, by its id.
    private static func firstBlock(of screen: AppModule.ScreenModel?) -> TaskList.Model.BlockID? {
        guard case .list(let list)? = screen else { return nil }
        return switch list.layout {
        case .list(let blocks): blocks.first?.id
        case .columns(let board): board.columns.first?.id
        }
    }

    /// The rows of a list standing in the window's stack, as they stand in its model.
    private static func listRows(of screen: AppModule.ScreenModel?) -> [TaskList.Model.Row] {
        guard case .list(let list)? = screen else { return [] }
        return switch list.layout {
        case .list(let blocks): blocks.flatMap(\.rows)
        case .columns(let board): board.columns.flatMap(\.rows)
        }
    }

    /// The first row of a list standing in the window's stack, which the probe taps, and nil for any other screen.
    private static func firstRow(of screen: AppModule.ScreenModel?) -> (id: TaskID, title: String)? {
        rows(of: screen).first
    }

    /// The rows of a list standing in the window's stack, each block's in turn, whichever its layout, and none for any
    /// other screen: one switch over the layout's shapes and one over a row's kinds, as the list's view has.
    private static func rows(of screen: AppModule.ScreenModel?) -> [(id: TaskID, title: String)] {
        guard case .list(let list)? = screen else { return [] }
        let blocks = switch list.layout {
        case .list(let blocks): blocks
        case .columns(let board): board.columns
        }
        return blocks.flatMap(\.rows).map { row in
            switch row {
            case .task(let id, let model): (id, model.title.text)
            case .card(let id, let card): (id, card.title.text)
            }
        }
    }

    /// The title of a quick-find hit, whichever of the three kinds it is: one list on screen, one line here.
    private static func label(_ hit: QuickFindHit) -> String {
        switch hit {
        case .task(let task): task.title
        case .tag(let tag): tag.title
        case .view(let view): view.title
        }
    }
}

do {
    try WasmSizeProbe.run()
} catch {
    // The probe has no input and no environment, so nothing here is a person's mistake: a failure is the
    // core refusing something a client is entitled to do, and a binary measured in that state is a binary
    // whose calls the linker dropped. It exits non-zero so that a run which measured nothing says so.
    print("probe failed: \(error)")
    exit(1)
}
