// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsNameFields.swift
import SwiftUI
import TaskViewListFeature
import WestronUI

/// The composition `renaming-list-row` of `iphone-browsing.brief.md` ("Lists — Edit mode & Rename"; #270): the list's
/// `IconTile` beside a framed `TextField`, "List name", at the row's own indent, which a list's row is replaced by while
/// it is renamed, since a control in a `ListRow`'s title would fold into the row's one element. The indent, the padding
/// and the gap are `ListRow`'s own metrics (`ListsRowSpacing`); the vertical padding is `.space50`, scaled with the body
/// text, which with the framed field's `size.control.m` makes the row as high as the 44 pt `ListRow` it replaces on iOS,
/// so that the rows under it do not move as it opens (on the Mac, whose `ListRow` is 28 pt, the field's row is taller).
/// The field is at least a finger's target wide. The sentence that refused an empty name
/// stands under the field, in `footnote.regular` and `status.danger.text`, since a `TextField` has no error state of its
/// own.
struct ListsListNameRow: View {
    private let list: TaskViewList.Model.Browsing.ListField
    private let animateFromRow: Bool
    private let onTileWidthChange: ((CGFloat) -> Void)?
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space50
    @State private var tileWidth: CGFloat = 0

    private var guideWidth: CGFloat {
        #if os(iOS)
        sizeClass == .compact ? .stroke.regular : .stroke.thin
        #elseif os(watchOS)
        .stroke.regular
        #else
        .stroke.thin
        #endif
    }

    init(
        _ list: TaskViewList.Model.Browsing.ListField,
        animateFromRow: Bool = false,
        onTileWidthChange: ((CGFloat) -> Void)? = nil,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.list = list
        self.animateFromRow = animateFromRow
        self.onTileWidthChange = onTileWidthChange
        self.send = send
    }

    var body: some View {
        ListsRowSpacingReader { spacing in
            HStack(alignment: .firstTextBaseline, spacing: spacing.gap) {
                IconTile(list.icon)
                    .category(list.category)
                    .textRole(.body.regular)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        tileWidth = width
                        onTileWidthChange?(width)
                    }
                VStack(alignment: .leading, spacing: .space50) {
                    ListsNameField(list.field, style: .framed(animateFromRow: animateFromRow), send: send)
                        .frame(minWidth: .size.target.minimum)
                    if let error = list.error {
                        Text(error)
                            .textRole(.footnote.regular)
                            .foregroundStyle(.status.danger.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                            .onAppear { AccessibilityNotification.Announcement(error).post() }
                    }
                }
                .animation(reduceMotion ? .fade : (list.error != nil ? .enter : .leave), value: list.error != nil)
            }
            .padding(.leading, spacing.padding + CGFloat(list.level) * spacing.indent)
            .padding(.trailing, spacing.padding)
            .padding(.vertical, paddingVertical)
            .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
            .background {
                if list.level > 0 {
                    let offset = max(0, min(tileWidth / 2, spacing.indent - spacing.gap / 2))
                    ZStack(alignment: .leading) {
                        ForEach(0..<list.level, id: \.self) { ancestor in
                            let center = spacing.padding + CGFloat(ancestor) * spacing.indent + offset
                            Rectangle()
                                .fill(.border.guide)
                                .frame(width: guideWidth)
                                .padding(.leading, center - guideWidth / 2)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                }
            }
        }
    }
}

/// The composition `renaming-area-line` of `iphone-browsing.brief.md` (westron's decisions/0014, "Rule with a label; an
/// inline TextField in the label's place while it is named"; #270): an inline `TextField`, "Area name", holding the
/// area's name as it is stored, with "AREA" as its placeholder, in the label's place, in `heading.overline` and
/// `text.secondary`, then the rule's unlabelled line across the rest of the row. The field hugs its text, at least a
/// finger's target wide and no wider than the row leaves it beside a finger's target of the line, so that a long name
/// scrolls inside the field and the line stays on the screen; it stands far enough from the line for westron's focus
/// ring around it.
struct ListsAreaNameLine: View {
    private let field: TaskViewList.Model.Browsing.Field
    private let animateFromRow: Bool
    private let onFieldSizeChange: ((CGSize) -> Void)?
    private let send: (TaskViewList.UserAction) -> Void

    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space75

    init(
        _ field: TaskViewList.Model.Browsing.Field,
        animateFromRow: Bool = false,
        onFieldSizeChange: ((CGSize) -> Void)? = nil,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.field = field
        self.animateFromRow = animateFromRow
        self.onFieldSizeChange = onFieldSizeChange
        self.send = send
    }

    var body: some View {
        ListsRowSpacingReader { spacing in
            HStack(alignment: .center, spacing: .space150) {
                ListsHuggingWidth {
                    ListsNameField(field, style: .inline(animateFromRow: animateFromRow), send: send)
                        .textRole(.heading.overline)
                        .foregroundStyle(.text.secondary)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                            onFieldSizeChange?(size)
                        }
                }
                .frame(minWidth: .size.target.minimum, alignment: .leading)
                .layoutPriority(1)
                WestronUI.Rule()
                    .frame(minWidth: .size.target.minimum)
            }
            .padding(.horizontal, spacing.padding)
            .padding(.vertical, paddingVertical)
            .frame(maxWidth: .infinity, minHeight: .size.target.minimum, alignment: .leading)
        }
    }
}

/// The quiet capsule fill and high-contrast border of a framed single-line name field, shared by the live field and its
/// departing exit pose so enter and exit chrome match pixel-for-pixel (#287).
struct ListsFramedFieldCapsule: View {
    let isIncreasedContrast: Bool

    var body: some View {
        ZStack {
            Capsule(style: .continuous)
                .fill(.background.muted)
            if isIncreasedContrast {
                Capsule(style: .continuous)
                    .strokeBorder(.border.strong, lineWidth: .stroke.thin)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Concentric focus ring outside a framed single-line name field's capsule edge, shared by live and departing states
/// (#287).
struct ListsFramedFieldFocusRing: View {
    var body: some View {
        Capsule(style: .continuous)
            .strokeBorder(.border.focus, lineWidth: .stroke.focus)
            .padding(-.stroke.focus)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Focus ring around an inline area name field (`space.100` across, `space.50` up and down, `radius.control` corners),
/// shared by live and departing states (#287).
struct ListsInlineFieldFocusRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: .radius.control, style: .continuous)
            .strokeBorder(.border.focus, lineWidth: .stroke.focus)
            .padding(.horizontal, -.space100)
            .padding(.vertical, -.space50)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// `ListRow`'s horizontal metrics, `container.paddingHorizontal`, `container.indent` per level and `container.gap`, as
/// the row scales them with the body text: no further than `xxxLarge`, so that at the accessibility text sizes a row the
/// Lists screen draws of its own, a name field's, stands in the column of the `ListRow`s around it, and the drag counts
/// the finger's sideways travel in the rows' own indent.
struct ListsRowSpacing {
    let padding: CGFloat
    let indent: CGFloat
    let gap: CGFloat
}

/// Hands its content `ListsRowSpacing`, read under the text size capped at `xxxLarge`, as westron's `ListRow` reads its
/// own, the content laid out under the person's own text size.
struct ListsRowSpacingReader<Content: View>: View {
    @ViewBuilder let content: (ListsRowSpacing) -> Content
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ListsCappedRowSpacing(size: size, content: content)
            .environment(\.dynamicTypeSize, min(size, .xxxLarge))
    }
}

private struct ListsCappedRowSpacing<Content: View>: View {
    let size: DynamicTypeSize
    let content: (ListsRowSpacing) -> Content

    @ScaledMetric(relativeTo: .body) private var padding: CGFloat = .space150
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = .space300
    @ScaledMetric(relativeTo: .body) private var gap: CGFloat = .space150

    var body: some View {
        content(ListsRowSpacing(padding: padding, indent: indent, gap: gap))
            .environment(\.dynamicTypeSize, size)
    }
}

/// Gives its one subview its ideal width, the width of its text, as `fixedSize` would, but no wider than the width
/// offered.
private struct ListsHuggingWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let ideal = subview.sizeThatFits(ProposedViewSize(width: nil, height: proposal.height))
        let width = min(ideal.width, proposal.width ?? ideal.width)
        return subview.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// The name field itself, a view of its own so that each field watches its own focus, as `TitleField` does for the
/// sidebar: it opens with the caret in it and its text selected where its model says so (#192), sends its model's
/// actions for Return, Esc and a lost focus, and `titleFieldChanged` for the text as it is typed. What it shows is kept in
/// `TypedText` (#250), so that a render drawn from an earlier prefix never takes back the letters typed after it. When
/// entering from an existing row (`animateFromRow == true`), the framed surface blooms its capsule and focus ring on
/// `.fade` while gliding its text from `0` to `.space150` on `.toggle` (no horizontal travel under Reduce Motion; #287).
private struct ListsNameField: View {
    enum Style {
        case framed(animateFromRow: Bool)
        case inline(animateFromRow: Bool)

        var animateFromRow: Bool {
            switch self {
            case .framed(let animate), .inline(let animate): animate
            }
        }
    }

    private let field: TaskViewList.Model.Browsing.Field
    private let style: Style
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var fieldHorizontalPadding: CGFloat = .space150

    /// Whether the caret is in this field, which only the view can know.
    @FocusState private var isFocused: Bool

    /// Whether this field is still on screen: a lost focus settles the rename in the module, and the caret is asked
    /// back only if the field stayed open after that update, which happens when the module refused an empty name
    /// (#248).
    @State private var isOpen = true

    /// Whether the entry transition from an existing row has reached its resting open-field pose.
    @State private var hasEntered: Bool

    /// What the field shows while what it sent up comes back to it late (`TypedText`; #250).
    @State private var typed: TypedText

    init(
        _ field: TaskViewList.Model.Browsing.Field,
        style: Style,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.field = field
        self.style = style
        self.send = send
        _hasEntered = State(initialValue: !style.animateFromRow)
        _typed = State(initialValue: TypedText(field.text))
    }

    private var showsFocusRing: Bool {
        hasEntered && isFocused
    }

    var body: some View {
        let textField = TextField(
            field.accessibilityLabel,
            text: Binding(get: { typed.text }, set: { text in
                if typed.typed(text, goesUp: isFocused) { send(.titleFieldChanged(text)) }
            }),
            prompt: Text(field.placeholder)
        )
        .textFieldStyle(.plain)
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
            if !hasEntered {
                hasEntered = true
            }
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

        switch style {
        case .framed:
            framedSurface(textField)
        case .inline:
            inlineSurface(textField)
        }
    }

    private func framedSurface(_ textField: some View) -> some View {
        textField
            .textRole(.body.regular)
            .foregroundStyle(.text.primary)
            .padding(.leading, (hasEntered || reduceMotion) ? fieldHorizontalPadding : 0)
            .animation(reduceMotion ? nil : .toggle, value: hasEntered)
            .padding(.trailing, fieldHorizontalPadding)
            .padding(.vertical, .space50)
            .frame(maxWidth: .infinity, minHeight: .size.control.m, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                ListsFramedFieldCapsule(isIncreasedContrast: contrast == .increased)
                    .opacity(hasEntered ? 1 : 0)
                    .animation(.fade, value: hasEntered)
            }
            .overlay {
                ListsFramedFieldFocusRing()
                    .opacity(showsFocusRing ? 1 : 0)
                    .animation(.fade, value: showsFocusRing)
            }
            .contentShape(Capsule(style: .continuous))
            .onTapGesture { isFocused = true }
    }

    private func inlineSurface(_ textField: some View) -> some View {
        textField
            .fixedSize(horizontal: false, vertical: true)
            .overlay {
                ListsInlineFieldFocusRing()
                    .opacity(showsFocusRing ? 1 : 0)
                    .animation(.fade, value: showsFocusRing)
            }
    }
}
