// Apps/Apple/Sources/TodoAppleUI/DesignSystem/Accessories.swift
import DesignSystemComponents
import SwiftUI

/// What stands at the right of a row or of a line as its models describe it (`AccessoryModel`), in the order given,
/// each as high as what it stands on, and the gap after the last: a text set against the right of a cell at least the
/// text's minimum width, or as wide as it reads where what it stands on gives none; a chevron or a grip centred in a
/// cell at least the cell's minimum width and as wide as the glyph on this platform; and a space as wide as it says.
/// Every size is the model's of what the accessories stand on, a list's row (`ListRowView.End`) or an area's line
/// (`AreaLine`), so the view picks none but the glyph's own width, which is the platform's. The chevron sends the action its model holds; the rest
/// send nothing.
///
/// `Accessories` was probed free as `DesignSystem` was: unresolved in a file importing SwiftUI, Foundation and
/// Observation for macOS 14, iOS 17 and watchOS 10 with Xcode 27.1 (2026-10-31).
struct Accessories<Action: Equatable & Sendable>: View {
    private let models: [AccessoryModel<Action>]
    private let cellMinimumWidth: Double
    private let textMinimumWidth: Double?
    private let endGap: Double
    private let height: Double
    private let send: (Action) -> Void

    /// Whether a person asked for less motion, which only the view can read: the chevron then turns without its
    /// animation (`DesignSystem.Animation`).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The accessories in cells at least `cellMinimumWidth` wide and `height` high, a text's at least
    /// `textMinimumWidth` wide where it is given, with `endGap` after them, in points.
    init(
        _ models: [AccessoryModel<Action>], cellMinimumWidth: Double, textMinimumWidth: Double?, endGap: Double,
        height: Double, send: @escaping (Action) -> Void
    ) {
        self.models = models
        self.cellMinimumWidth = cellMinimumWidth
        self.textMinimumWidth = textMinimumWidth
        self.endGap = endGap
        self.height = height
        self.send = send
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(models.indices, id: \.self) { index in
                accessory(models[index], reduceMotion: reduceMotion)
            }
            Color.clear.frame(width: endGap, height: 1)
        }
    }

    /// One accessory in its cell, through the one switch over what stands at a row's right, every case drawn and none
    /// by `default` (`docs/style.md`, "Views"); the chevron turns without its animation where a person asked for less
    /// motion.
    @ViewBuilder private func accessory(_ model: AccessoryModel<Action>, reduceMotion: Bool) -> some View {
        switch model {
        case .text(let text):
            Text(text)
                .lineLimit(1)
                .frame(minWidth: textMinimumWidth.map { CGFloat($0) }, alignment: .trailing)
        case .chevron(let chevron):
            Button { send(chevron.action) } label: {
                Icon(chevron.icon)
                    .rotationEffect(.degrees(chevron.style.rotation))
                    .animation(reduceMotion ? nil : Animation(chevron.style.animation), value: chevron.style.rotation)
                    .frame(minWidth: cellMinimumWidth, minHeight: height, maxHeight: height)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(chevron.accessibilityLabel)
        case .grip(let grip):
            // The drag is the screen's, from anywhere on the row, so the grip says that the row drags and takes no
            // gesture of its own, and VoiceOver passes it by.
            Icon(grip)
                .accessibilityHidden(true)
                .frame(minWidth: cellMinimumWidth, minHeight: height, maxHeight: height)
        case .space(let width):
            // Room and nothing drawn: a spacer, which lays out and draws no layer.
            Spacer(minLength: 0)
                .frame(width: width, height: height)
        }
    }
}
