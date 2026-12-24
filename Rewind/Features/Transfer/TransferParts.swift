import SwiftUI
import UIKit

/// iOS suspends the app when the screen locks, so it is kept awake while a transfer is working.
@MainActor
enum KeepAwake {
    private static var workers = 0

    static func set(_ working: Bool) {
        workers = max(0, workers + (working ? 1 : -1))
        UIApplication.shared.isIdleTimerDisabled = workers > 0
    }
}

/// A centered column for the state of a transfer: what is happening and what to press.
struct TransferStatus<Content: View>: View {
    var errorMessage: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 16) {
            if let errorMessage {
                Text(errorMessage)
                    .font(RewindFont.body)
                    .foregroundStyle(RewindColor.danger)
                    .multilineTextAlignment(.center)
            }
            content
        }
        .frame(maxWidth: .infinity)
        .padding(RewindMetrics.gutter)
        .padding(.vertical, 16)
    }
}

struct TransferExplanation: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(RewindFont.body)
            .foregroundStyle(RewindColor.inkMuted)
            .multilineTextAlignment(.center)
    }
}

/// The one main button of a transfer screen.
struct TransferAction: View {
    let title: String
    let perform: () -> Void

    init(_ title: String, perform: @escaping () -> Void) {
        self.title = title
        self.perform = perform
    }

    var body: some View {
        Button(title, action: perform)
            .font(RewindFont.bodyMedium)
            .buttonStyle(.glassProminent)
            .tint(RewindColor.brand)
            .controlSize(.large)
    }
}

struct TransferWorking: View {
    let label: String
    let done: Int
    let total: Int
    let stop: () -> Void

    var body: some View {
        DitherLoader(size: 36)
        Text(total > 0 ? "\(label) \(done) of \(total)" : done > 0 ? "\(label) \(done)" : label)
            .font(RewindFont.monoLabel)
            .monospacedDigit()
            .foregroundStyle(RewindColor.inkMuted)
            .multilineTextAlignment(.center)
        TransferExplanation("Keep Rewind open. If you leave, you can carry on later.")
        TagButton(title: "Stop", action: stop)
    }
}
