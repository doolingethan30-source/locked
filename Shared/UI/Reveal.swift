import SwiftUI

/// One-time entrance: content fades in and settles up into place with a soft spring.
/// Runs once per appearance (no looping animation, so it costs nothing while scrolling)
/// and respects Reduce Motion.
struct RevealOnAppear: ViewModifier {
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .scaleEffect(shown || reduceMotion ? 1 : 0.985, anchor: .top)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(response: 0.55, dampingFraction: 0.85).delay(delay)) { shown = true }
                }
            }
    }
}

extension View {
    /// Fade-and-rise entrance. Pass increasing `order` values to stagger siblings.
    func reveal(_ order: Int = 0) -> some View {
        modifier(RevealOnAppear(delay: Double(order) * 0.06))
    }
}
