import Observation
import SwiftUI
import UIKit

/// Shades a cover is dithered to.
enum DitherPalette: String, Sendable {
    /// Four shades per colour channel.
    case colour
    /// The Game Boy's own four greens.
    case gameBoy
}

/// The playful layer: loose pixels, notices, hold-to-rewind and Game Boy mode, mirroring `resources/js/lib/whimsy.ts`.
///
/// It is part of how Rewind looks, so it has no switch of its own. All of it stands down under Reduce Motion, and
/// every screen must work and read the same without it.
@MainActor
@Observable
final class Whimsy {
    @ObservationIgnored let field = PixelField()
    /// Whether playful effects should run right now.
    private(set) var isPlayful = !UIAccessibility.isReduceMotionEnabled
    /// A line shown briefly in the corner of the screen.
    private(set) var notice: String?
    /// True while the logo is held and the page is winding back to the top.
    private(set) var isRewinding = false
    private var wantsGameBoy = false

    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Task { [weak self] in
            let changes = NotificationCenter.default.notifications(
                named: UIAccessibility.reduceMotionStatusDidChangeNotification
            )
            for await _ in changes.map({ _ in () }) {
                guard let self else { return }
                self.isPlayful = !UIAccessibility.isReduceMotionEnabled
                if !self.isPlayful {
                    self.endRewind()
                    self.field.finishFlood()
                }
            }
        }
    }

    var palette: DitherPalette { wantsGameBoy && isPlayful ? .gameBoy : .colour }

    func toggleGameBoy() {
        guard isPlayful else { return }
        wantsGameBoy.toggle()
        announce(wantsGameBoy ? "Game Boy mode" : "Back to colour")
    }

    /// Shows a line in the corner for `seconds`, or until `announce(nil)` when that is nil.
    func announce(_ text: String?, for seconds: Double? = 2.5) {
        noticeTask?.cancel()
        notice = text
        guard text != nil, let seconds else { return }
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled {
                notice = nil
            }
        }
    }

    // MARK: - Hold to rewind

    func beginRewind() {
        guard isPlayful, !isRewinding else { return }
        isRewinding = true
        field.setTracking(true)
        announce("◀◀ Rew", for: nil)
    }

    func endRewind() {
        guard isRewinding else { return }
        isRewinding = false
        field.setTracking(false)
        announce(nil)
    }

    // MARK: - Milestones

    /// Takes note of an account's lifetime total, and throws confetti when it has passed a round number since this
    /// phone last saw it. A first look has nothing to compare with, so it only takes note.
    func noteLifetimePlays(_ total: Int, account: String) {
        let key = "plays-seen:\(account)"
        let before = defaults.object(forKey: key) as? Int ?? total
        defaults.set(max(before, total), forKey: key)
        guard let milestone = Milestone.between(before, total) else { return }

        let line = "★ \(milestone.formatted()) scrobbles"
        AccessibilityNotification.Announcement("\(milestone.formatted()) scrobbles reached").post()
        guard isPlayful else { return }
        Task {
            repeat {
                try? await Task.sleep(for: .milliseconds(500))
            } while UIApplication.shared.applicationState != .active
            field.confetti()
            announce(line, for: 6)
        }
    }
}

/// Round numbers worth a party.
enum Milestone {
    /// The gap between milestones for a library of this size.
    static func step(for total: Int) -> Int {
        switch total {
        case ..<1_000: 100
        case ..<10_000: 1_000
        case ..<100_000: 5_000
        default: 10_000
        }
    }

    /// The round number passed on the way from `before` to `after` plays, if there was one.
    static func between(_ before: Int, _ after: Int) -> Int? {
        let step = step(for: after)
        let milestone = after / step * step
        return milestone > before && milestone > 0 ? milestone : nil
    }
}

/// The pixel field and the corner notice, laid over the whole app.
struct WhimsyOverlay: View {
    let whimsy: Whimsy

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            PixelSurface(animation: whimsy.field, grid: .cells(PixelField.cell))
                .ignoresSafeArea()
                .accessibilityHidden(true)
            if let notice = whimsy.notice {
                Text(notice)
                    .font(RewindFont.pillLabel)
                    .foregroundStyle(RewindColor.primaryActionInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(RewindColor.primaryAction, in: Capsule())
                    .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
                    // Clear of the tab bar and the Now Playing bar above it.
                    .padding(.leading, RewindMetrics.gutter)
                    .padding(.bottom, 124)
                    .transition(.scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity))
                    .id(notice)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .animation(.snappy(duration: 0.15), value: whimsy.notice)
        .allowsHitTesting(false)
    }
}
