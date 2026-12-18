import SwiftUI

struct DemoAISetupScreen: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var failure: String?
    @State private var request: Task<Void, Never>?
    private var agent: DemoAgent { model.demoAI }

    private var parts: [String] {
        code.trimmed.components(separatedBy: "#")
    }

    var body: some View {
        SheetBody {
            if model.isDemo {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        BotMark(size: 48, animated: request != nil || agent.state == .pending)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(agent.client == nil ? "Connect AI" : agent.summary)
                                .font(.rounded(.headline, .bold))
                            if agent.client != nil {
                                Text(agent.host).font(.footnote).foregroundStyle(Paint.dim)
                            }
                        }
                    }
                    if agent.client == nil {
                        SecureField("Paste connection code", text: $code)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("demoAICode")
                            .padding(14).background(Paint.canvas, in: RoundedRectangle(cornerRadius: 16))
                        if parts.count == 2, let host = URL(string: parts[0])?.host {
                            Text(host).font(.footnote).foregroundStyle(Paint.dim)
                        }
                        Footnote("This server can send your questions, recent chat and a fictional summary to OpenAI or Grok. Grok Bot can review the summary. Leave personal details out.", icon: "lock")
                    } else {
                        HStack {
                            Text("Grok Bot")
                            Spacer()
                            Text(agent.botEnabled ? agent.state.label : "Not configured").foregroundStyle(Paint.dim)
                        }.font(.subheadline)
                        if !agent.chatEnabled {
                            Footnote("Chat runs on this iPhone until the server has an API key.")
                        }
                    }
                    if let failure {
                        Text(failure).font(.subheadline).foregroundStyle(Paint.dim)
                    }
                    Button(request != nil ? "Connecting…" : agent.client == nil ? "Connect" : "Refresh connection") {
                        connect()
                    }.buttonStyle(ActionStyle())
                        .disabled(request != nil || (agent.client == nil && code.trimmed.isEmpty))
                        .accessibilityIdentifier("connectDemoAI")
                }.surface()
                if agent.client != nil {
                    if model.livePreview { LibreBotSharing().surface(padding: 15) }
                    Button("Disconnect", role: .destructive) {
                        agent.disconnect()
                        model.back()
                    }.disabled(request != nil)
                }
                Footnote("The connection ends when you quit or switch to your private diary.")
            }
        }
        .sheetTitle("Demo connection")
        .onDisappear {
            request?.cancel()
            code = ""
        }
    }

    private func connect() {
        failure = nil
        let session = agent.session
        request = Task {
            defer { request = nil }
            do {
                let client: DemoAIClient
                let host: String
                if let existing = agent.client {
                    client = existing
                    host = agent.host
                } else {
                    guard parts.count == 2, let address = URL(string: parts[0])?.host else {
                        throw DemoAIClientError.invalidConfiguration
                    }
                    client = try DemoAIClient(endpoint: parts[0], token: parts[1])
                    host = address
                }
                let status = try await client.connect()
                guard !Task.isCancelled, model.isDemo, agent.session == session else { return }
                agent.connect(client, host: host, diary: model.diary, status: status)
                code = ""
                if agent.chatEnabled { model.show(.assistant) }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }
}

struct LibreBotSharing: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    private var agent: DemoAgent { model.demoAI }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(agent.botEnabled ? "Share Libre with Grok Bot" : "One-time Libre invite", isOn: Binding(
                get: { agent.sharingLibre },
                set: { enabled in
                    if enabled { confirming = true } else { agent.stopSharing() }
                }
            ))
            .font(.rounded(.body, .semibold)).tint(Paint.green)
            .disabled(model.diary.watch?.status != .active)
            .accessibilityIdentifier("shareLibreWithBot")
            if model.diary.watch?.status != .active {
                Footnote("Resume the breakfast comparison to share readings.")
            } else if !agent.botEnabled {
                if let invitation = agent.invitation {
                    ShareLink(item: invitation) {
                        Label("Share private invite", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    Footnote("Your teammate can paste the invite into the connected Bot. It expires five minutes after the reading.")
                } else if agent.sharingLibre {
                    ProgressView("Preparing invite…")
                } else {
                    Footnote(agent.state == .unavailable ? "Invite expired or unavailable. Try again with a fresh reading." :
                        "Share one reading with the connected Bot without a webhook.")
                }
            } else if agent.sharingLibre {
                Footnote("Each breakfast review includes your latest reading if it’s under five minutes old.")
                Button("Send latest reading") { agent.shareLatest(in: model) }
                    .buttonStyle(ActionStyle(secondary: true)).disabled(agent.state == .pending)
            }
        }
        .confirmationDialog("Share real glucose with your teammate’s Bot?", isPresented: $confirming,
                            titleVisibility: .visible) {
            Button(agent.botEnabled ? "Share during this presentation" : "Create private invite") { agent.shareLatest(in: model) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(agent.botEnabled
                 ? "Your latest glucose, time and trend go through \(agent.host) to Grok Bot now and on each breakfast review. The Bot owner may see or retain them. Stopping prevents future shares."
                 : "Upload your latest glucose, time and trend to \(agent.host). Anyone with the invite and connector key can read them until expiry. The Bot owner may retain them.")
        }
    }
}
