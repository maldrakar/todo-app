// Apps/Apple/Sources/TodoAppleUI/ListsScreen/ListsNameFields.swift
#if os(macOS)
import AppKit
#endif
import SwiftUI
import TaskViewListFeature
import WestronUI

/// The composition `renaming-list-row` of `iphone-browsing.brief.md` ("Lists — Edit mode & Rename"; #270): the list's
/// `IconTile` beside a framed `TextField`, "List name", at the row's own indent, which a list's row is replaced by while
/// it is renamed, since a control in a `ListRow`'s title would fold into the row's one element. The indent, the padding
/// and the gap are `ListRow`'s own metrics (`ListsRowSpacing`); the vertical padding is `.space75` on iOS (`.space50` on
/// macOS), scaled with the body text, which with the framed field's `size.control.m` makes the row match the ~48 pt
/// `ListRow` it replaces on iOS (#289), so that the rows under it do not move as it opens (on the Mac, whose `ListRow`
/// is 28 pt, the field's row is taller). The field is at least a finger's target wide and uses `.fontWeight(.medium)`
/// to match resting list titles (framed `WestronUI` `TextField` sets `typography.body.regular`'s font internally,
/// overriding an ancestor `.textRole(.body.medium)`, while `.fontWeight(.medium)` composes into the resolved font). The
/// sentence that refused an empty name stands under the field, in `footnote.regular` and `status.danger.text`, since a
/// `TextField` has no error state of its own.
struct ListsListNameRow: View {
    private let list: TaskViewList.Model.Browsing.ListField
    private let animateFromRow: Bool
    private let send: (TaskViewList.UserAction) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space75
    #else
    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space50
    #endif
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
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.list = list
        self.animateFromRow = animateFromRow
        self.send = send
    }

    var body: some View {
        ListsRowSpacingReader { spacing in
            HStack(alignment: .firstTextBaseline, spacing: spacing.gap) {
                IconTile(list.icon)
                    .category(list.category)
                    .textRole(.body.regular)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tileWidth = $0 }
                VStack(alignment: .leading, spacing: .space50) {
                    ListsNameField(list.field, variant: .framed, animateFromRow: animateFromRow, send: send)
                        .fontWeight(.medium)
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
    private let send: (TaskViewList.UserAction) -> Void

    @ScaledMetric(relativeTo: .body) private var paddingVertical: CGFloat = .space75

    init(_ field: TaskViewList.Model.Browsing.Field, send: @escaping (TaskViewList.UserAction) -> Void) {
        self.field = field
        self.send = send
    }

    var body: some View {
        ListsRowSpacingReader { spacing in
            HStack(alignment: .center, spacing: .space150) {
                ListsHuggingWidth {
                    ListsNameField(field, variant: .inline, send: send)
                        .textRole(.heading.overline)
                        .foregroundStyle(.text.secondary)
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

/// `ListRow`'s horizontal metrics, `container.paddingHorizontal`, `container.indent` per level, `container.gap`,
/// `container.trailingGap`, and `Disclosure`'s chevron cell width, as the row scales them with the body text: no
/// further than `xxxLarge`, so that at the accessibility text sizes a row the Lists screen draws of its own, a name
/// field's, stands in the column of the `ListRow`s around it, the drag counts the finger's sideways travel in the
/// rows' own indent, and pinned grip hit-testing matches `ListRow` without per-row scroll geometry observers.
struct ListsRowSpacing: Equatable {
    let padding: CGFloat
    let indent: CGFloat
    let gap: CGFloat
    let trailingGap: CGFloat
    let disclosureCellWidth: CGFloat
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
    @ScaledMetric(relativeTo: .body) private var trailingGap: CGFloat = .space100
    @ScaledMetric(relativeTo: .body) private var disclosureIndicatorDiameter: CGFloat = .size.control.s

    var body: some View {
        #if os(watchOS)
        let cellWidth: CGFloat = 0
        #else
        let cellWidth = max(CGFloat.size.target.minimum, disclosureIndicatorDiameter)
        #endif
        content(ListsRowSpacing(
            padding: padding,
            indent: indent,
            gap: gap,
            trailingGap: trailingGap,
            disclosureCellWidth: cellWidth
        ))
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

/// The name field itself, a view of its own so that each field watches its own focus (for both the Lists screen and the
/// sidebar): it opens with the caret in it and its text selected where its model says so (#192), sends its model's
/// actions for Return, Esc and a lost focus, and `titleFieldChanged` for the text as it is typed. What it shows is kept in
/// `TypedText` (#250), so that a render drawn from an earlier prefix never takes back the letters typed after it. Framed
/// list name fields use `WestronUI`'s `.textFieldStyle(.framed)` with `.textFieldAnimatesFromRow(_:)` (#287), and inline
/// area fields use `.textFieldStyle(.inline)`.
private struct ListsNameField: View {
    private let field: TaskViewList.Model.Browsing.Field
    private let variant: TextFieldVariant
    private let animateFromRow: Bool
    private let send: (TaskViewList.UserAction) -> Void

    /// Whether the caret is in this field, which only the view can know.
    @FocusState private var isFocused: Bool

    /// Whether this field is still on screen: a lost focus settles the rename in the module, and the caret is asked
    /// back only if the field stayed open after that update, which happens when the module refused an empty name
    /// (#248).
    @State private var isOpen = true

    /// What the field shows while what it sent up comes back to it late (`TypedText`; #250).
    @State private var typed: TypedText

    #if os(macOS)
    /// Incremented whenever the field stays open after losing focus (empty name refused) so `MacFocusAnchor` restores
    /// AppKit first-responder status reliably even in non-key headless windows (#248, #301).
    @State private var refocusGeneration: UInt64 = 0
    #endif

    init(
        _ field: TaskViewList.Model.Browsing.Field,
        variant: TextFieldVariant,
        animateFromRow: Bool = false,
        send: @escaping (TaskViewList.UserAction) -> Void
    ) {
        self.field = field
        self.variant = variant
        self.animateFromRow = animateFromRow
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
        .accessibilityLabel(field.accessibilityLabel)
        .focused($isFocused)
        #if os(macOS)
        .background {
            MacFocusAnchor(
                isOpen: isOpen,
                refocusGeneration: refocusGeneration,
                expectedAccessibilityLabel: field.accessibilityLabel
            )
        }
        #endif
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
                if isOpen {
                    isFocused = true
                    #if os(macOS)
                    refocusGeneration += 1
                    #endif
                }
            }
            withTransaction(transaction) { send(field.lostFocus) }
            typed.settled()
        }
        .onChange(of: field.text) { _, text in typed.modelHolds(text) }
        .textFieldStyle(variant)
        .textFieldAnimatesFromRow(animateFromRow)
    }
}

#if os(macOS)
/// Initial-focus and refused-name refocus helper for `ListsNameField` on macOS: when a newly inserted field mounts
/// inside an `NSWindow` during Frame-0 insertion layout (including off-screen headless windows), SwiftUI's one-shot
/// `.onAppear { isFocused = true }` can be dropped before the underlying `NSTextField` is ready; and when a field
/// stays open after losing focus because an empty name was refused, SwiftUI's `isFocused = true` can fail to reclaim
/// AppKit first responder while `WestronUI`'s framed field finishes resigning (#248, #301). Initial focus runs once
/// and never steals focus from another control; explicit refocus runs only when `refocusGeneration` advances while
/// `isOpen` remains true.
private struct MacFocusAnchor: NSViewRepresentable {
    let isOpen: Bool
    let refocusGeneration: UInt64
    let expectedAccessibilityLabel: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.isOpen = isOpen
        context.coordinator.expectedAccessibilityLabel = expectedAccessibilityLabel
        if isOpen {
            if nsView.window != nil {
                context.coordinator.ensureInitialFocusIfNeeded(from: nsView)
                context.coordinator.refocusIfNeeded(generation: refocusGeneration, from: nsView)
            }
        } else {
            context.coordinator.cancelPending()
        }
    }

    static func dismantleNSView(_ nsView: AnchorView, coordinator: Coordinator) {
        coordinator.dismantle()
    }

    @MainActor
    final class AnchorView: NSView {
        weak var coordinator: Coordinator?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                coordinator?.ensureInitialFocusIfNeeded(from: self)
                coordinator?.scheduleAsyncFocusCheck(from: self)
            } else {
                coordinator?.cancelPending()
            }
        }
    }

    @MainActor
    final class Coordinator {
        var isOpen = true
        var expectedAccessibilityLabel = ""
        private var hasAcquiredInitialFocus = false
        private var handledRefocusGeneration: UInt64 = 0
        private var isDismantled = false
        private var pendingFocusWork: DispatchWorkItem?
        private var pendingRefocusWork: DispatchWorkItem?

        func scheduleAsyncFocusCheck(from anchorView: NSView) {
            cancelPending()
            guard !isDismantled, isOpen, !hasAcquiredInitialFocus else { return }
            let work = DispatchWorkItem { [weak self, weak anchorView] in
                MainActor.assumeIsolated {
                    guard let self, let anchorView else { return }
                    self.ensureInitialFocusIfNeeded(from: anchorView)
                }
            }
            pendingFocusWork = work
            DispatchQueue.main.async(execute: work)
        }

        func cancelPending() {
            pendingFocusWork?.cancel()
            pendingFocusWork = nil
            pendingRefocusWork?.cancel()
            pendingRefocusWork = nil
        }

        func dismantle() {
            isDismantled = true
            cancelPending()
        }

        func refocusIfNeeded(generation: UInt64, from anchorView: NSView) {
            guard !isDismantled, isOpen, generation > handledRefocusGeneration else { return }
            handledRefocusGeneration = generation
            restoreFocus(from: anchorView)
            pendingRefocusWork?.cancel()
            let work = DispatchWorkItem { [weak self, weak anchorView] in
                MainActor.assumeIsolated {
                    guard let self, let anchorView else { return }
                    self.restoreFocus(from: anchorView)
                }
            }
            pendingRefocusWork = work
            DispatchQueue.main.async(execute: work)
        }

        private func restoreFocus(from anchorView: NSView) {
            guard !isDismantled, isOpen, let window = anchorView.window else { return }
            guard let textField = findEditableTextField(from: anchorView) else { return }
            guard textField.window === window, !textField.isHiddenOrHasHiddenAncestor else { return }
            if (window.firstResponder as? NSText)?.delegate === textField {
                return
            }
            _ = window.makeFirstResponder(textField)
        }

        func ensureInitialFocusIfNeeded(from anchorView: NSView) {
            guard !isDismantled, isOpen, !hasAcquiredInitialFocus, let window = anchorView.window else { return }
            guard let textField = findEditableTextField(from: anchorView) else { return }

            if (window.firstResponder as? NSText)?.delegate === textField {
                hasAcquiredInitialFocus = true
                return
            }

            guard window.firstResponder == nil || window.firstResponder === window else { return }
            guard textField.window === window, !textField.isHiddenOrHasHiddenAncestor else { return }

            if window.makeFirstResponder(textField),
               (window.firstResponder as? NSText)?.delegate === textField {
                hasAcquiredInitialFocus = true
            }
        }

        private func findEditableTextField(from anchorView: NSView) -> NSTextField? {
            let maxLevels = 4
            var current = anchorView.superview
            var level = 0
            while let container = current, level < maxLevels {
                if let textField = firstEditableTextField(in: container, excluding: anchorView) {
                    return textField
                }
                if container is NSScrollView { break }
                current = container.superview
                level += 1
            }
            return nil
        }

        private func firstEditableTextField(in root: NSView, excluding excluded: NSView) -> NSTextField? {
            var queue: [NSView] = [root]
            var index = 0
            var fallback: NSTextField?
            while index < queue.count {
                let view = queue[index]
                index += 1
                if view === excluded { continue }
                if let textField = view as? NSTextField,
                   textField.isEditable,
                   textField.isEnabled,
                   textField.accessibilityLabel() != "Search"
                {
                    if !expectedAccessibilityLabel.isEmpty,
                       textField.accessibilityLabel() == expectedAccessibilityLabel
                    {
                        return textField
                    }
                    if fallback == nil {
                        fallback = textField
                    }
                }
                queue.append(contentsOf: view.subviews)
            }
            return fallback
        }
    }
}
#endif
