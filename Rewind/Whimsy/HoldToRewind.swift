import SwiftUI

extension View {
    /// Winds the scroll view back to the top like a tape, faster and faster, for as long as `isRewinding` holds.
    func rewindsToTop(while isRewinding: Bool) -> some View {
        modifier(RewindingScroll(isRewinding: isRewinding))
    }
}

private struct RewindingScroll: ViewModifier {
    let isRewinding: Bool

    /// Points a second, and how much faster every second the logo is held.
    private static let speed = 600.0
    private static let acceleration = 5_200.0

    @State private var position = ScrollPosition()
    @State private var place = Place()

    /// Held by reference so scrolling never redraws the screen.
    private final class Place {
        var offset: CGFloat = 0
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                place.offset = offset
            }
            .task(id: isRewinding) {
                guard isRewinding else { return }
                let started = Date.now
                var last = started
                var offset = Double(place.offset)
                while offset > 0 {
                    try? await Task.sleep(for: .milliseconds(8))
                    guard !Task.isCancelled else { return }
                    let now = Date.now
                    let speed = Self.speed + Self.acceleration * now.timeIntervalSince(started)
                    offset = max(0, offset - speed * now.timeIntervalSince(last))
                    last = now
                    if offset > 0 {
                        position.scrollTo(y: offset)
                    } else {
                        position.scrollTo(edge: .top)
                    }
                }
            }
    }
}
