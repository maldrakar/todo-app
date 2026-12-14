// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsDialogs.swift
import SwiftUI
import TaskViewListFeature

/// The dialog of the list of views, drawn from the optional of its model that is the model of the dialog (Lists screen
/// spec, section 6; ADR-0009, amendment of 2026-10-25): the confirmation of a delete, of a list or of an area, as the
/// system's alert, its title and message with its two choices (westron's `patterns/errors.md`, a confirmation), so that
/// the phone's screen and the wide window's sidebar put it up the one way. The alert is the platform's; every word in
/// it is the model's.
struct ListsDialogs: ViewModifier {
    private let model: TaskViewList.Model
    private let send: (TaskViewList.UserAction) -> Void

    /// The dialog of the model, which sends its actions.
    init(model: TaskViewList.Model, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.model = model
        self.send = send
    }

    func body(content: Content) -> some View {
        content
            .alert(
                model.confirmation?.title ?? "", isPresented: isConfirmationUp, presenting: model.confirmation
            ) { confirmation in
                Button(confirmation.confirm.title, role: confirmation.confirm.isDestructive ? .destructive : nil) {
                    send(confirmation.confirm.action)
                }
                // The alert's own cancel, which its platform sets apart and presses for Esc.
                Button(confirmation.cancel.title, role: .cancel) { send(confirmation.cancel.action) }
            } message: { confirmation in
                Text(confirmation.message)
            }
    }

    /// Whether the confirmation is up, read from the model and moved only by an action, which a write of false is not.
    /// Every dismissal of an alert is one of its own buttons: iOS has no tap outside one, and Esc on the Mac and an
    /// iPad's keyboard press its Cancel. Each button sends its own action, Delete `deleteConfirmed` and Cancel
    /// `deleteCancelled`, so the alert's dismissal is still its Cancel action, through the button, whichever SwiftUI
    /// does first, the button's action or its write into this binding. A write sent as Cancel would take the
    /// confirmation down before a Delete that ran after it. On the Mac on 2026-10-29, by hand, Delete deleted with a
    /// binding that sent the write as Cancel, so there the action ran first.
    private var isConfirmationUp: Binding<Bool> {
        Binding(get: { model.confirmation != nil }, set: { _ in })
    }
}
