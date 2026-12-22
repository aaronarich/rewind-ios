import SwiftUI

/// Playful, tactile Family.co-inspired onboarding screen with an interactive mini cassette
/// hero, warm rounded inputs, and crisp pill CTAs (zero Liquid Glass).
struct SetupView: View {
    @Environment(AppContainer.self) private var container
    @State private var serverURL: String = AppContainer.defaultServerURL
    @State private var username: String = ""
    @State private var apiToken: String = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @State private var cassetteWound: Double = 0.25

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RewindMetrics.sectionSpacing) {
                // Playful Brand & Cassette Hero Card
                FamilyCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            BrandMark(size: .lg)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Rewind")
                                    .font(RewindFont.displayTitle)
                                    .foregroundStyle(RewindColor.ink)
                                Text("Your personal listening archive")
                                    .font(RewindFont.caption)
                                    .foregroundStyle(RewindColor.inkMuted)
                            }
                            Spacer()
                            Button {
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
                                    cassetteWound = cassetteWound >= 0.99 ? 0.15 : 1.0
                                }
                            } label: {
                                CassetteTapeArtwork(
                                    wound: cassetteWound,
                                    angle: cassetteWound * 6.0,
                                    isWinding: false,
                                    clock: 0,
                                    shellColor: RewindColor.brand,
                                    pixelSize: 0.65
                                )
                            }
                            .buttonStyle(TactilePressStyle(scale: 0.94))
                            .accessibilityLabel("Playful cassette tape")
                            .accessibilityHint("Tap to wind or unspool the tape")
                        }

                        Text("Connect your Rewind server to automatically mirror your entire listening history into a fast offline SQLite library and scrobble Apple Music plays.")
                            .font(RewindFont.body)
                            .foregroundStyle(RewindColor.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Connection Form Card
                FamilyCard(padding: 20) {
                    VStack(alignment: .leading, spacing: 16) {
                        fieldGroup(
                            label: "Server URL",
                            hint: "Your self-hosted Rewind instance"
                        ) {
                            TextField("https://rewind.aarich.dev", text: $serverURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(RewindFont.monoMetric)
                        }

                        fieldGroup(
                            label: "Username",
                            hint: "Optional if you provide an API token below"
                        ) {
                            TextField("aaron", text: $username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(RewindFont.monoMetric)
                        }

                        fieldGroup(
                            label: "API Token (recommended)",
                            hint: "Create one in Rewind → Settings → API Tokens for Apple Music scrobbling and faster sync"
                        ) {
                            SecureField("ListenBrainz / Rewind token", text: $apiToken)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(RewindFont.monoMetric)
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(RewindFont.caption)
                                .foregroundStyle(RewindColor.danger)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RewindColor.danger.opacity(0.09),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }

                        VStack(spacing: 10) {
                            FamilyButton(
                                title: isConnecting ? "Connecting…" : "Connect & Sync",
                                systemImage: "arrow.right",
                                variant: .primary,
                                isBusy: isConnecting
                            ) {
                                dismissKeyboard()
                                Task { await connect() }
                            }

                            FamilyButton(
                                title: "Explore Demo Library",
                                systemImage: "sparkles",
                                variant: .secondary,
                                isEnabled: !isConnecting
                            ) {
                                dismissKeyboard()
                                Task { await container.enterDemoMode() }
                            }
                            .accessibilityLabel("Explore Demo Library")
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding(.horizontal, RewindMetrics.gutter)
            .padding(.vertical, 20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(RewindColor.paper)
        .onAppear {
            if !container.serverURLString.isEmpty {
                serverURL = container.serverURLString
            }
            if !container.username.isEmpty && !container.isDemoMode {
                username = container.username
            }
        }
    }

    private func fieldGroup<Content: View>(
        label: String,
        hint: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(RewindFont.pillLabel)
                .foregroundStyle(RewindColor.ink)
            content()
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(RewindColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(RewindColor.rule, lineWidth: 1)
                )
            Text(hint)
                .font(RewindFont.caption)
                .foregroundStyle(RewindColor.inkSubtle)
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func connect() async {
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            try await container.connectAccount(
                serverURL: serverURL,
                username: username,
                apiToken: apiToken.isEmpty ? nil : apiToken
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
