import SwiftUI

/// Onboarding & server connection view styled in Rewind's editorial cobalt/paper aesthetic.
struct SetupView: View {
    @Environment(AppContainer.self) private var container
    @State private var serverURL: String = AppContainer.defaultServerURL
    @State private var username: String = ""
    @State private var apiToken: String = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Header band
                HStack(spacing: 12) {
                    BrandMark(size: .lg)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("REWIND")
                            .font(RewindFont.mono(16, bold: true, relativeTo: .headline))
                            .tracking(1.6)
                            .foregroundStyle(RewindColor.ink)
                        Text("Native iOS Companion")
                            .font(RewindFont.caption)
                            .foregroundStyle(RewindColor.inkMuted)
                    }
                }
                .padding(20)

                EditorialRule()

                VStack(alignment: .leading, spacing: 8) {
                    Text("CONNECT YOUR INSTANCE")
                        .font(RewindFont.monoLabelBold)
                        .foregroundStyle(RewindColor.accent)
                    Text("Fast offline browsing & native scrobbling")
                        .font(RewindFont.displayTitle)
                        .foregroundStyle(RewindColor.ink)
                    Text("Mirrors your Rewind listening history into an on-device SQLite + FTS5 cache and pushes Apple Music plays straight to /1/submit-listens.")
                        .font(RewindFont.body)
                        .foregroundStyle(RewindColor.inkMuted)
                }
                .padding(20)

                EditorialRule()

                VStack(alignment: .leading, spacing: 18) {
                    fieldGroup(
                        label: "SERVER URL",
                        hint: "Your self-hosted Rewind URL"
                    ) {
                        TextField("https://rewind.aarich.dev", text: $serverURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(RewindFont.monoMetric)
                    }

                    fieldGroup(
                        label: "USERNAME",
                        hint: "Optional if you provide an API token below"
                    ) {
                        TextField("aaron", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(RewindFont.monoMetric)
                    }

                    fieldGroup(
                        label: "API TOKEN (RECOMMENDED)",
                        hint: "Create one in Rewind → Settings → API Tokens for Apple Music scrobbling & incremental sync"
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
                            .background(RewindColor.danger.opacity(0.08))
                            .overlay(Rectangle().strokeBorder(RewindColor.danger, lineWidth: 1))
                    }

                    VStack(spacing: 12) {
                        Button {
                            dismissKeyboard()
                            Task { await connect() }
                        } label: {
                            HStack(spacing: 8) {
                                if isConnecting {
                                    DitherLoader(size: 16, tint: .white)
                                }
                                Text(isConnecting ? "CONNECTING…" : "CONNECT & SYNC")
                                    .font(RewindFont.monoLabelBold)
                                    .tracking(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RewindColor.brand)
                        .controlSize(.large)
                        .disabled(isConnecting)

                        Button {
                            dismissKeyboard()
                            Task { await container.enterDemoMode() }
                        } label: {
                            Text("EXPLORE DEMO LIBRARY")
                                .font(RewindFont.monoLabelBold)
                                .foregroundStyle(RewindColor.ink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .disabled(isConnecting)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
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
                .font(RewindFont.monoLabelBold)
                .foregroundStyle(RewindColor.ink)
            content()
                .padding(.horizontal, 12)
                .frame(minHeight: RewindMetrics.minTapTarget)
                .background(RewindColor.surface)
                .overlay(Rectangle().strokeBorder(RewindColor.rule, lineWidth: 1))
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
