import SwiftUI
import UniformTypeIdentifiers

/// The invitation lives only while this screen is open. It is never saved with the diary.
struct DemoReplyScreen: View {
    @Environment(AppModel.self) private var model
    @State private var session: DemoReplySession?
    @State private var invalidReply = false
    @State private var copied = false

    var body: some View {
        SheetBody {
            if model.isDemo, let session {
                VStack(spacing: 12) {
                    BotMark(size: 66, animated: true).padding(.bottom, 6)
                    Text("Bring back a demo answer").font(.rounded(.title2, .bold)).tracking(-0.4)
                    Text("Use this code with your team’s voice demo. Keep this screen open while you switch apps.")
                        .foregroundStyle(Paint.dim)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    invitation(session, now: context.date)
                }
                if invalidReply {
                    Footnote("That reply didn’t match this code. Check the code and try the final answer again.",
                             icon: "exclamationmark.circle")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Label("Seventh breakfast only", systemImage: "fork.knife")
                        .font(.rounded(.headline, .bold))
                    Text("Open the answer link on this iPhone. You’ll review the time before it changes the fictional diary.")
                        .font(.subheadline).foregroundStyle(Paint.dim)
                }.surface(Paint.sky)
                Footnote("This screen doesn’t start a call or send diary records. Closing it cancels the code.", icon: "lock")
            } else {
                ContentUnavailableView("No open check-in", systemImage: "checkmark.circle",
                    description: Text("Open a new check-in from the demo diary."))
            }
        }
        .sheetTitle("Demo reply")
        .onAppear { renew() }
        .onDisappear { session = nil }
        .onOpenURL { url in
            guard model.isDemo, model.modal != nil, model.path.last == .demoReply, var current = session else { return }
            guard let proposal = current.receive(url, diary: model.diary) else {
                invalidReply = true
                return
            }
            session = nil
            model.path[model.path.count - 1] = .timing(current.request, proposal: proposal)
        }
    }

    private func invitation(_ session: DemoReplySession, now: Date) -> some View {
        let remaining = Int(ceil(session.expiresAt.timeIntervalSince(now)))
        return VStack(spacing: 16) {
            if remaining > 0 {
                Text("One-time code").font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                Text(session.code)
                    .font(.system(.largeTitle, design: .monospaced, weight: .bold)).tracking(3)
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .accessibilityIdentifier("demoCode")
                Text("Expires in \(remaining / 60):\(String(format: "%02d", remaining % 60))")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Paint.dim)
                Button {
                    guard session.expiresAt > .now, self.session?.code == session.code else { return }
                    UIPasteboard.general.setItems([[UTType.plainText.identifier: session.code]],
                        options: [.localOnly: true, .expirationDate: session.expiresAt])
                    copied = true
                } label: {
                    Label(copied ? "Code copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ActionStyle())
            } else {
                Label("Code expired", systemImage: "timer").font(.rounded(.headline))
            }
            Button(remaining > 0 ? "Replace code" : "Get a new code") { renew() }
                .font(.rounded(.subheadline)).frame(minHeight: 44)
                .accessibilityIdentifier("newDemoCode")
        }
        .frame(maxWidth: .infinity)
        .surface()
    }

    private func renew() {
        guard model.isDemo else { return }
        session = DemoReplySession(diary: model.diary)
        invalidReply = false
        copied = false
    }
}
