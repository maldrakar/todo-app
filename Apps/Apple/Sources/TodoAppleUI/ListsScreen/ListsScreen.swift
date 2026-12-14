// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsScreen.swift
import SwiftUI
import TaskViewListFeature

/// The Lists screen on a phone, at the root of a narrow window's stack, as the approved westron prototype draws it
/// (`iphone-browsing.html`; Lists screen spec, sections 1, 6 and 7): the tree built from `WestronUI` while browsing, in
/// edit mode and with a name field open (`ListsBrowsingView`; #258, #270), with no title and no navigation bar, the
/// system's bottom toolbar, and the confirmation of a delete as the system's alert (`ListsDialogs`). Everything it draws
/// arrives finished in the model's westron vocabulary (`TaskViewList.Model.Browsing`), and each gesture is sent as the
/// action its control's model holds. The wide window's sidebar draws the tree of its own (`ListsSidebar`).
struct ListsScreen: View {
    private let model: TaskViewList.Model
    private let send: (TaskViewList.UserAction) -> Void

    init(model: TaskViewList.Model, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.model = model
        self.send = send
    }

    var body: some View {
        ListsBrowsingView(browsing: model.browsing, send: send)
            #if !os(macOS)
            // The westron prototype has no title and no bar over the tree; the screens pushed over it keep theirs. The
            // placement is unavailable on macOS.
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .modifier(ListsDialogs(model: model, send: send))
    }
}
