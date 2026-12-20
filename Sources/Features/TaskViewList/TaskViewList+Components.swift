// Sources/Features/TaskViewList/TaskViewList+Components.swift
import DesignSystemComponents
import TodoCore

/// The menu-bar "+" menu and delete confirmation models built by `TaskViewList`.
extension TaskViewList {
    /// The menu of the platform's "+", in and out of edit mode alike: with its shortcuts where the platform has no
    /// edit mode, and without them where it has (`AppScene.NewItemCommands`).
    static func addMenu(hasEditMode: Bool) -> MenuModel<UserAction> {
        hasEditMode ? addMenuWithoutShortcuts : addMenuWithShortcuts
    }

    /// The confirmation of a delete (Lists screen spec, section 6): the question, which names the list or the area, and
    /// what the delete takes with it and what it leaves, computed from the rows on every read, so that a list a peer
    /// puts under the one being deleted is counted among those that go with it; then Delete, which destroys, and
    /// Cancel.
    static func confirmation(deleting row: ReadRow, among rows: [ReadRow]) -> ConfirmationModel<UserAction> {
        let title: String
        let message: String
        switch row.kind {
        case .area:
            // An unnamed area has no name to put in the question, and an invented one is worse than none.
            title = row.title.isEmpty ? "Delete the area?" : "Delete the “\(row.title)” area?"
            message = "Its lists stay."
        case .list:
            let inside = subtree(of: row.id, in: rows).count - 1
            let going = switch inside {
            case 0: ""
            case 1: "One list inside it goes with it. "
            default: "\(inside) lists inside it go with it. "
            }
            title = "Delete “\(row.title)”?"
            message = going + "No task is deleted."
        }
        return ConfirmationModel(
            title: title, message: message,
            confirm: ChoiceModel(title: Words.delete, isDestructive: true, action: .deleteConfirmed),
            cancel: ChoiceModel(title: Words.cancel, isDestructive: false, action: .deleteCancelled)
        )
    }

    private static let addMenuWithoutShortcuts = makeAddMenu(newTask: nil, newList: nil)

    private static let addMenuWithShortcuts = makeAddMenu(
        newTask: AddMenuShortcuts.newTask.menuModel,
        newList: AddMenuShortcuts.newList.menuModel
    )

    private static func makeAddMenu(
        newTask: MenuModel<UserAction>.Item.Shortcut?, newList: MenuModel<UserAction>.Item.Shortcut?
    ) -> MenuModel<UserAction> {
        MenuModel(sections: [
            .init(items: [
                .init(
                    title: "New Task", icon: .checkCircle, isDestructive: false, shortcut: newTask,
                    action: .newTaskMenuItemChosen
                ),
                .init(
                    title: Words.newList, icon: .list, isDestructive: false, shortcut: newList,
                    action: .newListMenuItemChosen(in: nil)
                ),
                .init(
                    title: Words.newArea, icon: .divider, isDestructive: false, shortcut: nil,
                    action: .newAreaMenuItemChosen
                ),
            ]),
        ])
    }

    /// Words repeated across builders, kept in one place (`docs/style.md`).
    private enum Words {
        static let newList = "New List"
        static let newArea = "New Area"
        static let delete = "Delete"
        static let cancel = "Cancel"
    }
}

extension TaskViewList {
    /// Shared shortcut definitions for the "+" / New Item menu so the menu bar (`TaskViewList.addMenu`) and the Mac
    /// sidebar bottom bar (`Model.Browsing`) never drift.
    enum AddMenuShortcuts {
        enum Modifier {
            case command, shift
        }

        struct Spec {
            let key: Character
            let modifiers: [Modifier]

            var browsing: Model.Browsing.ContextMenu.Item.Shortcut {
                .init(
                    key: key,
                    modifiers: modifiers.map { modifier in
                        switch modifier {
                        case .command: .command
                        case .shift: .shift
                        }
                    }
                )
            }

            var menuModel: MenuModel<UserAction>.Item.Shortcut {
                .init(
                    key: key,
                    modifiers: modifiers.map { modifier in
                        switch modifier {
                        case .command: .command
                        case .shift: .shift
                        }
                    }
                )
            }
        }

        static let newTask = Spec(key: "n", modifiers: [.command])
        static let newList = Spec(key: "n", modifiers: [.shift, .command])
    }
}
