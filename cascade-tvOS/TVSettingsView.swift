import SwiftUI

struct TVSettingsView: View {
    @EnvironmentObject private var sessionStore: SessionStore
    @EnvironmentObject private var settingsStore: SettingsStore

    @State private var isChoosingQuality = false
    @State private var errorMessage: String?
    @FocusState private var isQualityButtonFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 44) {
                    settingsSection("Playback Quality") {
                        qualityControls
                    }

                    settingsSection("Show Next Episode") {
                        ForEach(NextEpisodeTiming.allCases) { timing in
                            Button {
                                settingsStore.nextEpisodeTiming = timing
                            } label: {
                                settingsRow(timing.title, isCurrent: timing == settingsStore.nextEpisodeTiming)
                            }
                        }
                    }

                    settingsSection("Servers") {
                        let servers = sessionStore.availableServers()
                        if servers.isEmpty {
                            Text("No saved servers yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(servers, id: \.absoluteString) { url in
                                Button {
                                    if url != sessionStore.activeServer {
                                        sessionStore.switchServer(to: url)
                                    }
                                } label: {
                                    settingsRow(serverLabel(for: url),
                                                isCurrent: url == sessionStore.activeServer)
                                }
                                .contextMenu {
                                    Button("Remove Server", systemImage: "trash", role: .destructive) {
                                        sessionStore.removeServer(url)
                                    }
                                }
                            }
                        }
                    }

                    settingsSection("Users") {
                        let accounts = sessionStore.accountsForCurrentServer()
                        if accounts.isEmpty {
                            Text("No saved users for this server yet.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(accounts) { account in
                                Button {
                                    if account.id != sessionStore.activeAccount?.id {
                                        sessionStore.switchAccount(to: account)
                                    }
                                } label: {
                                    settingsRow(account.username,
                                                isCurrent: account.id == sessionStore.activeAccount?.id)
                                }
                            }
                        }

                        Button {
                            sessionStore.prepareForNewUserSignIn()
                        } label: {
                            settingsRow("Sign In Another User")
                        }
                    }

                    settingsSection("Session") {
                        Button(role: .destructive) {
                            Task {
                                errorMessage = nil
                                do {
                                    try await sessionStore.signOut()
                                } catch {
                                    errorMessage = error.localizedDescription
                                }
                            }
                        } label: {
                            settingsRow("Sign Out")
                        }

                        Button(role: .destructive) {
                            sessionStore.disconnect()
                        } label: {
                            settingsRow("Disconnect Server")
                        }

                        if let errorMessage {
                            Text(errorMessage).foregroundStyle(.red)
                        }
                    }
                }
                .frame(maxWidth: 1280)
                .padding(64)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .navigationTitle("Settings")
        }
    }

    private var qualityControls: some View {
        VStack(alignment: .leading, spacing: 24) {
            Button {
                isChoosingQuality.toggle()
            } label: {
                HStack {
                    Text(settingsStore.playbackQuality.title)
                    Spacer()
                    Image(systemName: isChoosingQuality ? "chevron.up" : "chevron.down")
                        .accessibilityHidden(true)
                }
                .tvActionLabel()
            }
            .focused($isQualityButtonFocused)
            .accessibilityLabel("Playback Quality")
            .accessibilityValue(settingsStore.playbackQuality.title)

            if isChoosingQuality {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 24)], spacing: 24) {
                    ForEach(PlaybackQualityPreset.allCases) { preset in
                        Button {
                            settingsStore.setPlaybackQuality(preset)
                            isChoosingQuality = false
                            isQualityButtonFocused = true
                        } label: {
                            Text(preset.title)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .accessibilityAddTraits(preset == settingsStore.playbackQuality ? .isSelected : [])
                    }
                }
                .focusSection()
            }
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func settingsRow(_ title: String, isCurrent: Bool = false) -> some View {
        HStack {
            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if isCurrent {
                Label("Current", systemImage: "checkmark")
                    .font(.callout)
            }
        }
        .tvActionLabel()
    }

    private func serverLabel(for url: URL) -> String {
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        if let port = url.port { return "\(host):\(port)" }
        return host
    }
}

#Preview {
    TVSettingsView()
        .environmentObject(SettingsStore())
        .environmentObject(SessionStore())
        .buttonStyle(.card)
}
