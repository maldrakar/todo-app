// Apps/Apple/Sources/TodoAppleUI/ListScreen/BottomInsetReader.swift
import SwiftUI

/// Reads into its binding how far the content it is put on, which ignores the container's region of the safe area at
/// the bottom, goes under it: how much further a clear view ignoring that region reaches than the frame the content was
/// laid out in. The keyboard's region is not ignored, so the content and the clear view end at the keyboard's top
/// while it is up, and the inset is none.
///
/// The safe area's own inset at the bottom, read on that frame, is all the region past it: the home indicator's 34 pt
/// on an iPhone 17, and the keyboard's 335 with the keyboard up, which the content already ends above, so that the
/// list counted the keyboard twice and scrolled that far past its end (the iOS 26.3 simulator, 2026-12-08, #202). A
/// view ignoring the keyboard's region reads the same there, since the inset is read on the frame it was laid out in.
///
/// `BottomInsetReader` was probed free as `DesignSystem` was: unresolved in a file importing SwiftUI, Foundation and
/// Observation for macOS 14, iOS 17 and watchOS 10 with Xcode 27.1 (2026-11-07).
struct BottomInsetReader: ViewModifier {
    @Binding var inset: CGFloat

    /// The height of the frame the content was laid out in.
    @State private var laidOut: CGFloat = 0

    /// The height the clear view reaches, ignoring what the content ignores.
    @State private var reached: CGFloat = 0

    func body(content: Content) -> some View {
        content.background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { reached = $0 }
                .ignoresSafeArea(.container, edges: .bottom)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { laidOut = $0 }
        }
        .onChange(of: reached - laidOut, initial: true) { _, past in inset = max(0, past) }
    }
}
