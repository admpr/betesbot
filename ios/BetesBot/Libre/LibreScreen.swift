import SwiftUI

struct LibreSourceButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.open(.libre) } label: {
            HStack(spacing: 14) {
                SignalMark(size: 60)
                VStack(alignment: .leading, spacing: 5) {
                    Text("LibreLinkUp").font(.rounded(.title3, .bold))
                    Text(detail).font(.subheadline).foregroundStyle(Paint.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Forward()
            }
            .foregroundStyle(Paint.ink)
            .multilineTextAlignment(.leading)
            .padding(18)
            .background(LinearGradient(colors: [Paint.mist, Paint.sky, Paint.lilac.opacity(0.7)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier("openLibre")
    }

    private var detail: String {
        if model.diary.linkedKey == nil { return "Connect glucose readings" }
        if model.libre.issue != nil { return "Updates paused" }
        return "Connected · Manage"
    }
}

private struct SignalMark: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Paint.blue.opacity(0.09))
            Circle().strokeBorder(Paint.blue.opacity(0.18), lineWidth: 1)
            Circle().fill(Paint.blue.opacity(0.14)).padding(size * 0.095)
            Circle().fill(LinearGradient(colors: [Color(rgb: 0x508CFF), Paint.action],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(size * 0.185)
            Image(systemName: "drop.fill").font(.system(size: size * 0.32))
                .foregroundStyle(.white)
            Circle().fill(Paint.paper).frame(width: size * 0.15)
                .overlay(Circle().fill(Paint.green).padding(size * 0.033))
                .offset(x: size * 0.29, y: -size * 0.29)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct LibreScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @State private var email = ""
    @State private var password = ""
    @State private var permitted = false
    @State private var profiles: LibreProfiles?
    @State private var selectedID: String?
    @State private var problem: LibreIssue?
    @State private var reconnecting = false
    @State private var request: Task<Void, Never>?
    @State private var confirmDisconnect = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }
    private var busy: Bool { request != nil }

    var body: some View {
        SheetBody {
            if model.isDemo {
                ContentUnavailableView("Private diary only", systemImage: "lock")
            } else if let profiles {
                profileForm(profiles)
            } else if model.diary.linkedKey != nil && !reconnecting {
                LibreStatus { reconnecting = true }
                Button("Disconnect", role: .destructive) { confirmDisconnect = true }
                    .font(.rounded(.body)).frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("disconnectLibre")
                    .confirmationDialog("Disconnect LibreLinkUp?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
                        Button("Disconnect and keep readings", role: .destructive) {
                            if model.libre.disconnect(in: model) { model.back() }
                        }.accessibilityIdentifier("confirmDisconnectLibre")
                    } message: {
                        Text("This removes your saved sign-in. Readings already in the diary stay on this iPhone.")
                    }
            } else {
                signInForm
            }
        }
        .sheetTitle("LibreLinkUp")
        .primaryAction(!model.isDemo && (profiles != nil || model.diary.linkedKey == nil || reconnecting)) {
            if let profiles {
                Button { connect(profiles) } label: {
                    if busy { ProgressView().tint(.white) } else { Text("Connect my readings") }
                }
                .buttonStyle(ActionStyle()).disabled(selectedID == nil || busy)
                .accessibilityIdentifier("confirmLibre")
            } else {
                Button { signIn() } label: {
                    if busy { ProgressView().tint(.white) } else { Text("Find my profile") }
                }
                .buttonStyle(ActionStyle()).disabled(!permitted || email.trimmed.isEmpty || password.isEmpty || busy)
                .accessibilityIdentifier("signInLibre")
            }
        }
        .privacySensitive()
        .onChange(of: phase) { _, value in
            if value == .background { reset() }
        }
        .onDisappear { reset() }
    }

    @ViewBuilder private var signInForm: some View {
        VStack(spacing: 8) {
            if !type.isAccessibilitySize && focus == nil { SignalMark(size: 80).padding(.bottom, 4) }
            Text("Connect your glucose").font(.rounded(.title2, .bold)).tracking(-0.5)
            Text("Use the LibreLinkUp account that received your invitation.")
                .font(.subheadline).foregroundStyle(Paint.dim).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)

        VStack(spacing: 0) {
            HStack(spacing: 13) {
                fieldIcon("envelope")
                TextField("Follower email", text: $email)
                    .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($focus, equals: .email)
                    .submitLabel(.next).onSubmit { focus = .password }
                    .accessibilityIdentifier("libreEmail")
            }.frame(minHeight: 54)
            Hairline()
            HStack(spacing: 13) {
                fieldIcon("lock")
                SecureField("Password", text: $password)
                    .textContentType(.password).focused($focus, equals: .password)
                    .submitLabel(.done).onSubmit { focus = nil }
                    .accessibilityIdentifier("librePassword")
            }.frame(minHeight: 54)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 4)
        .background(Paint.paper, in: RoundedRectangle(cornerRadius: 22))
        .disabled(busy)

        VStack(alignment: .leading, spacing: 10) {
            Text("This unofficial connection reads from Abbott while BetesBot is open. [Abbott’s terms](https://files.libreview.io/files/documents/sk-SK/LLU_EULA_2026-07-30.html) restrict automated access.")
                .font(.footnote).foregroundStyle(Paint.dim).fixedSize(horizontal: false, vertical: true)
            Toggle("I’m authorized for automated access", isOn: $permitted)
                .font(.rounded(.subheadline)).tint(Paint.action).disabled(busy)
                .accessibilityIdentifier("librePermission")
        }
        if let problem { problemText(problem) }
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("In LibreLink, open Connected apps → LibreLinkUp → Manage. Invite a second email address you control.")
                Text("Register that email in LibreLinkUp and accept the invitation. Check that you see your own readings there first.")
                Link("Get LibreLinkUp", destination: URL(string: "https://apps.apple.com/sk/app/librelinkup/id1234323923")!)
                    .font(.rounded(.subheadline))
                Text("Sign-in goes directly to Abbott. BetesBot keeps a session in this iPhone’s Keychain and discards your password.")
            }.padding(.top, 10).font(.subheadline).foregroundStyle(Paint.dim)
        } label: {
            Label("Set up a follower account", systemImage: "person.badge.plus")
                .font(.rounded(.subheadline))
        }
        .surface(radius: 18, padding: 15)
    }

    @ViewBuilder private func profileForm(_ profiles: LibreProfiles) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Is this you?").font(.rounded(.title, .bold)).tracking(-0.6)
            Text("Only connect your own readings to this diary.").foregroundStyle(Paint.dim)
        }
        VStack(spacing: 0) {
            ForEach(profiles.people) { person in
                if person.id != profiles.people.first?.id { Hairline() }
                Button {
                    selectedID = person.id
                    problem = nil
                } label: {
                    HStack(spacing: 12) {
                        TileIcon(symbol: "person.fill", size: 38)
                        Text(person.name).font(.rounded(.body)).multilineTextAlignment(.leading)
                            .foregroundStyle(Paint.ink)
                        Spacer()
                        Image(systemName: person.id == selectedID ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(person.id == selectedID ? Paint.tint : Paint.faint)
                    }.padding(.vertical, 10).contentShape(.rect)
                }
                .buttonStyle(TouchStyle())
                .accessibilityAddTraits(person.id == selectedID ? .isSelected : [])
            }
        }
        .surface(padding: 14)
        .disabled(busy)
        Footnote("Adds recent glucose history and checks about once a minute while your private diary is open. Readings can be delayed. Keep using LibreLink for alarms and treatment decisions.", icon: "clock")
        if let problem { problemText(problem) }
        Button("Use a different account") { reset() }
            .font(.rounded(.subheadline)).frame(maxWidth: .infinity, minHeight: 44)
    }

    private func problemText(_ issue: LibreIssue) -> some View {
        Footnote(issue.explanation, icon: "exclamationmark.triangle")
            .surface(Paint.apricot, radius: 16, padding: 14)
            .accessibilityIdentifier("libreError")
    }

    private func fieldIcon(_ name: String) -> some View {
        Image(systemName: name).foregroundStyle(Paint.dim).frame(width: 21).accessibilityHidden(true)
    }

    private func signIn() {
        guard permitted, !busy, !model.isDemo, phase == .active else { return }
        focus = nil
        problem = nil
        let secret = password
        password = ""
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do {
                let found = try await model.libre.signIn(email: email, password: secret, in: model)
                guard !Task.isCancelled else { return }
                profiles = found
                selectedID = found.people.count == 1 ? found.people.first?.id : nil
                email = ""
            } catch {
                if !Task.isCancelled { problem = LibreIssue(error) }
            }
        }
    }

    private func connect(_ profiles: LibreProfiles) {
        guard let id = selectedID, permitted, !busy, !model.isDemo, phase == .active else { return }
        problem = nil
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do { try await model.libre.connect(profiles, id: id, in: model) }
            catch { if !Task.isCancelled { problem = LibreIssue(error) } }
        }
    }

    private func reset() {
        request?.cancel()
        request = nil
        email = ""
        password = ""
        selectedID = nil
        profiles = nil
        problem = nil
        permitted = false
    }
}
