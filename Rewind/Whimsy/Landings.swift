import SwiftUI

/// Which plays have turned up at the top of a list since it was last loaded, and haven't been seen landing yet.
@MainActor
final class Landings {
    private var known: Set<String>?
    private var due: Set<String> = []

    /// Call with every new version of the list, before showing it.
    func update(_ listens: [Listen]) {
        let keys = listens.map(Self.key)
        defer { known = Set(keys) }
        // Only a run at the top is new. One further down moved up because something above it was deleted, and a
        // list with nothing familiar in it is a different library.
        guard let known, let settled = keys.firstIndex(where: known.contains) else {
            due = []
            return
        }
        due.formUnion(keys[..<settled])
        due.formIntersection(keys)
    }

    /// True once for each new play.
    func land(_ listen: Listen) -> Bool {
        due.remove(Self.key(listen)) != nil
    }

    /// A play queued on this phone gets a new row once the server knows it, so its row id can't be used here.
    private static func key(_ listen: Listen) -> String {
        "\(Int(listen.playedAt.timeIntervalSince1970))|\(listen.artistName)|\(listen.trackName)"
    }
}

extension View {
    /// Drops this row into place with a puff of pixels the first time it is seen, if its play is new.
    @ViewBuilder
    func landing(_ listen: Listen, in landings: Landings?) -> some View {
        if let landings {
            modifier(LandingModifier(listen: listen, landings: landings))
        } else {
            self
        }
    }
}

private struct LandingModifier: ViewModifier {
    let listen: Listen
    let landings: Landings

    @Environment(AppContainer.self) private var container
    @Environment(\.bandPaint) private var paint
    @State private var drops = 0
    @State private var place = Place()

    /// Held by reference: the row's frame changes on every scrolled pixel, and nothing drawn depends on it.
    private final class Place {
        var frame = CGRect.zero
    }

    private struct Drop {
        var y: CGFloat = 0
        var opacity = 1.0
    }

    /// When the row first touches down.
    private static let touchdown = 0.264

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: Drop(), trigger: drops) { row, drop in
                row.offset(y: drop.y).opacity(drop.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.y) {
                    MoveKeyframe(-44)
                    LinearKeyframe(0, duration: Self.touchdown, timingCurve: .easeIn)
                    LinearKeyframe(-6, duration: 0.088, timingCurve: .easeOut)
                    LinearKeyframe(0, duration: 0.088, timingCurve: .easeIn)
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: Self.touchdown)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }
            .onScrollVisibilityChange(threshold: 0.6) { isVisible in
                guard isVisible, landings.land(listen), container.whimsy.isPlayful else { return }
                drops += 1
                Task {
                    try? await Task.sleep(for: .seconds(Self.touchdown))
                    container.whimsy.field.puff(under: place.frame, paint: paint)
                }
            }
    }
}
