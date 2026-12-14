// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsNameFields.swift
import SwiftUI
import TaskViewListFeature
import WestronUI

/// The composition `renaming-list-row` of `iphone-browsing.brief.md` ("Lists — Edit mode & Rename"; #270): the list's
/// `IconTile` beside a framed `TextField`, "List name", at the row's own indent, which a list's row is replaced by while
/// it is renamed, since a control in a `ListRow`'s title would fold into the row's one element. The indent, the padding
/// and the gap are `ListRow`'s own metrics (`container.paddingHorizontal`, `container.indent` per level,
/// `container.gap`, `container.paddingVertical`), scaled as the row's text is. The sentence that refused an empty name
/// stands under the field, in `footnote.regular` and `status.danger.text`, since a `TextField` has no error state of its
/// own.
struct ListsListNameRow: View {
    private let list: TaskViewList.Model.Browsing.ListField
    private let send: (TaskViewList.UserAction) -> Void

    @ScaledMetric(relativeTo: .body) private var padding: CGFloat = .space150
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = .space300
    @ScaledMetric(relativeTo: .body) private var gap: CGFloat = .space150
    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space75

    init(_ list: TaskViewList.Model.Browsing.ListField, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.list = list
        self.send = send
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: gap) {
            IconTile(list.icon)
                .category(list.category)
            VStack(alignment: .leading, spacing: .space50) {
                ListsNameField(list.field, variant: .framed, send: send)
                if let error = list.error {
                    Text(error)
                        .textRole(.footnote.regular)
                        .foregroundStyle(.status.danger.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .onAppear { AccessibilityNotification.Announcement(error).post() }
                }
            }
        }
        .padding(.leading, padding + CGFloat(list.level) * indent)
        .padding(.trailing, padding)
        .padding(.vertical, paddingVertical)
        .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
    }
}

/// The composition `renaming-area-line` of `iphone-browsing.brief.md` (westron's decisions/0014, "Rule with a label; an
/// inline TextField in the label's place while it is named"; #270): an inline `TextField`, "Area name", holding the
/// area's name as it is stored, with "AREA" as its placeholder, in the label's place, in `heading.overline` and
/// `text.secondary`, then the rule's unlabelled line across the rest of the row. The field hugs its text, at least a
/// finger's target wide, and stands far enough from the line for westron's focus ring around it.
struct ListsAreaNameLine: View {
    private let field: TaskViewList.Model.Browsing.Field
    private let send: (TaskViewList.UserAction) -> Void

    @ScaledMetric(relativeTo: .body) private var padding: CGFloat = .space150
    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space75

    init(_ field: TaskViewList.Model.Browsing.Field, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.field = field
        self.send = send
    }

    var body: some View {
        HStack(alignment: .center, spacing: .space150) {
            ListsNameField(field, variant: .inline, send: send)
                .textRole(.heading.overline)
                .foregroundStyle(.text.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: .size.target.minimum, alignment: .leading)
            WestronUI.Rule()
        }
        .padding(.horizontal, padding)
        .padding(.vertical, paddingVertical)
        .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
    }
}

/// The name field itself, a view of its own so that each field watches its own focus, as `TitleField` does for the
/// sidebar: it opens with the caret in it and its text selected where its model says so (#192), sends its model's
/// actions for Return, Esc and a lost focus, and `titleFieldChanged` for the text as it is typed. What it shows is kept in
/// `TypedText` (#250), so that a render drawn from an earlier prefix never takes back the letters typed after it. Each row
/// that opens a field makes a field of its own, with its own state and focus, since the tree draws a field in place of
/// the row and not inside it.
private struct ListsNameField: View {
    private let field: TaskViewList.Model.Browsing.Field
    private let variant: TextFieldVariant
    private let send: (TaskViewList.UserAction) -> Void

    /// Whether the caret is in this field, which only the view can know.
    @FocusState private var isFocused: Bool

    /// Whether this field is still on screen: a lost focus settles the rename in the module, and the caret is asked
    /// back only if the field stayed open after that update, which happens when the module refused an empty name
    /// (#248).
    @State private var isOpen = true

    /// What the field shows while what it sent up comes back to it late (`TypedText`; #250).
    @State private var typed: TypedText

    init(
        _ field: TaskViewList.Model.Browsing.Field, variant: TextFieldVariant,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.field = field
        self.variant = variant
        self.send = send
        _typed = State(initialValue: TypedText(field.text))
    }

    var body: some View {
        TextField(
            field.accessibilityLabel,
            text: Binding(get: { typed.text }, set: { text in
                if typed.typed(text, goesUp: isFocused) { send(.titleFieldChanged(text)) }
            }),
            prompt: Text(field.placeholder)
        )
        .textFieldStyle(variant)
        .accessibilityLabel(field.accessibilityLabel)
        .focused($isFocused)
        .onSubmit {
            send(field.submitted)
            typed.settled()
        }
        #if os(macOS)
        // Esc. iOS and watchOS lack the modifier.
        .onExitCommand { send(field.cancelled) }
        #endif
        .selectsAllOnFocus(field.selectsAllOnFocus)
        // A field opens for a person to type in, whether a tap in edit mode, a row's menu or the bar's "+" opened it.
        .onAppear {
            isOpen = true
            isFocused = true
        }
        .onDisappear { isOpen = false }
        .onChange(of: isFocused) { _, focused in
            guard !focused else { return }
            // Wait for the transaction `send` drives to finish before asking the caret back: a field that closes on
            // the lost focus has disappeared by then, while one the module kept open after refusing an empty name
            // takes it back (#248).
            var transaction = Transaction()
            transaction.addAnimationCompletion {
                if isOpen { isFocused = true }
            }
            withTransaction(transaction) { send(field.lostFocus) }
            typed.settled()
        }
        .onChange(of: field.text) { _, text in typed.modelHolds(text) }
    }
}
