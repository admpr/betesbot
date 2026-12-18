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
