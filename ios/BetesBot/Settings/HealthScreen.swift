import SwiftUI

struct HealthSourceButton: View {
    @Environment(AppModel.self) private var model

    private var detail: String {
        if model.diary.healthLink == nil { return "Workouts and carbs" }
        return model.health.failed ? "Couldn’t update · Review" : "Sync on open · Manage"
    }

    var body: some View {
        Button { model.open(.healthImport) } label: {
            HStack(spacing: 14) {
                HealthMark()
                VStack(alignment: .leading, spacing: 5) {
                    Text("Apple Health").font(.rounded(.title3, .bold))
                    Text(detail).font(.subheadline).foregroundStyle(Paint.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Forward()
            }
            .foregroundStyle(Paint.ink)
            .multilineTextAlignment(.leading)
            .padding(18)
            .background(LinearGradient(colors: [Paint.apricot, Paint.lilac.opacity(0.7)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24))
            .contentShape(.rect)
        }
        .buttonStyle(TouchStyle())
        .accessibilityIdentifier("healthOptions")
    }
}

private struct HealthMark: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.pink.opacity(0.10))
            Circle().strokeBorder(Color.pink.opacity(0.17), lineWidth: 1)
            Circle().fill(Color.pink.opacity(0.14)).padding(6)
            Circle().fill(LinearGradient(colors: [Color(rgb: 0xFF685A), Color(rgb: 0xDE2163)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)).padding(11)
            Image(systemName: "heart.fill").font(.system(size: 19)).foregroundStyle(.white)
        }
        .frame(width: 60, height: 60)
        .accessibilityHidden(true)
    }
}

struct HealthScreen: View {
    @Environment(AppModel.self) private var model
    @State private var days = 30
    @State private var preview: HealthPreview?
    @State private var problem = false
    @State private var request: Task<Void, Never>?
    @State private var confirmStop = false

    var body: some View {
        SheetBody {
            if model.isDemo {
                ContentUnavailableView("Private diary only", systemImage: "lock")
            } else {
                if model.diary.healthLink != nil {
                    status
                } else if let preview {
                    review(preview)
                } else {
                    setup
                }
                help
            }
        }
        .sheetTitle("Apple Health")
        .primaryAction(!model.isDemo && model.diary.healthLink == nil && preview == nil && model.health.available) {
            Button(action: load) {
                if request != nil { ProgressView().tint(.white) }
                else { Text("Review Apple Health data") }
            }
            .buttonStyle(ActionStyle()).disabled(request != nil)
            .accessibilityIdentifier("readHealth")
        }
        .privacySensitive()
        .onDisappear {
            request?.cancel()
            request = nil
        }
    }

    @ViewBuilder private var setup: some View {
        VStack(spacing: 10) {
            HealthMark()
            Text("Workouts & carbs").font(.rounded(.title2, .bold))
            Text("Review your history, then decide whether to sync when you open BetesBot.")
                .font(.subheadline).foregroundStyle(Paint.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)

        VStack(spacing: 16) {
            Picker("History", selection: $days) {
                ForEach([7, 30, 90], id: \.self) { Text("\($0) days").tag($0) }
            }.pickerStyle(.segmented)
            if !model.health.available {
                Footnote("Apple Health isn’t available on this device.")
            }
            Footnote("Read only. Your diary stays on this iPhone.", icon: "lock")
        }.surface().disabled(request != nil)
        if problem { errorNotice }
    }

    @ViewBuilder private func review(_ preview: HealthPreview) -> some View {
        let batch = preview.changes.batch
        let fresh = batch.newRecords(for: model.diary)
        let count = fresh.entries.count
        VStack(alignment: .leading, spacing: 8) {
            Text("Last \(days) days").font(.rounded(.title2, .bold))
            Text(batch.entries.isEmpty ? "No records visible. Check Health access or start syncing future entries." :
                 count == 0 ? "These records are already in your diary." :
                 "\(count) new \(count == 1 ? "record" : "records")")
                .font(.subheadline).foregroundStyle(Paint.dim)
        }
        HealthSummary(entries: batch.entries)
        VStack(spacing: 10) {
            Button("Sync on open") { save(preview, automatic: true) }
                .buttonStyle(ActionStyle()).accessibilityIdentifier("connectHealth")
            Footnote("Adds this history and checks for changes each time you open your private diary. Your edits stay here.")
            if count > 0 {
                Button("Import once") { save(preview, automatic: false) }
                    .buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("saveImport")
            }
            Button("Change dates") { self.preview = nil }
                .font(.rounded(.subheadline)).frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    @ViewBuilder private var status: some View {
        let health = model.health
        let saved = model.diary.entries.filter { $0.source.isHealth }
        HStack(spacing: 14) {
            HealthMark()
            VStack(alignment: .leading, spacing: 5) {
                Text("Sync on open").font(.rounded(.title3, .bold)).foregroundStyle(Paint.ink)
                if health.checking {
                    Text("Checking Apple Health…")
                } else if health.failed {
                    Text("Update paused")
                } else if let last = health.lastCheck {
                    Text("Last checked \(last.clock)")
                }
            }
            .font(.subheadline).foregroundStyle(Paint.dim)
            Spacer(minLength: 0)
            if health.checking { ProgressView() }
        }
        if health.failed { errorNotice }
        VStack(alignment: .leading, spacing: 10) {
            Text("In your diary").font(.rounded(.headline, .bold))
            HealthSummary(entries: saved)
        }
        VStack(spacing: 6) {
            Button { health.requestRefresh() } label: {
                Label("Sync now", systemImage: "arrow.clockwise")
            }
            .buttonStyle(ActionStyle(secondary: true)).disabled(health.checking)
            .accessibilityIdentifier("refreshHealth")
            Button("Stop syncing", role: .destructive) { confirmStop = true }
                .font(.rounded(.subheadline)).frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("stopHealth")
                .confirmationDialog("Stop Apple Health sync?", isPresented: $confirmStop, titleVisibility: .visible) {
                    Button("Stop and keep entries", role: .destructive) {
                        if health.stop(in: model) { model.back() }
                    }
                } message: { Text("Your existing diary entries stay on this iPhone.") }
        }
    }

    private var errorNotice: some View {
        Footnote("Couldn’t update from Apple Health. Unlock your iPhone and check Health access, then try again.",
                 icon: "exclamationmark.triangle")
            .surface(Paint.apricot, radius: 16, padding: 14)
    }

    private var help: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("In Liftag, go to Profile → Health Sync and turn on Save workouts.")
                Text("In Kalorické Tabuľky, connect Apple Health and allow writing carbohydrates.")
                Text("In Health, open your profile → Apps → BetesBot and allow reading both categories.")
                Text("Daily totals stay separate. A food’s saved time may differ from when you ate.")
            }.padding(.top, 10).font(.subheadline).foregroundStyle(Paint.dim)
        } label: {
            Label("Connect your apps", systemImage: "questionmark.circle")
                .font(.rounded(.subheadline))
        }
        .surface(radius: 18, padding: 15)
    }

    private func load() {
        guard request == nil else { return }
        problem = false
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do { preview = try await model.health.preview(days: days, in: model) }
            catch { if !Task.isCancelled { problem = true } }
        }
    }

    private func save(_ preview: HealthPreview, automatic: Bool) {
        let latest = preview.changes.batch.newRecords(for: model.diary).latest
        if model.health.save(preview, automatic: automatic, in: model) {
            self.preview = nil
            model.day = automatic ? .now : (latest ?? .now)
            model.show(.diary)
            model.toast(automatic ? "Apple Health sync is on" : "Added to your diary")
        }
    }
}

private struct HealthSummary: View {
    let entries: [Entry]

    var body: some View {
        let workouts = entries.filter { $0.workoutEnd != nil }
        let foods = entries.filter { $0.meal != nil }
        let totals = entries.filter { if case .dailyTotal = $0.details { true } else { false } }
        VStack(spacing: 14) {
            row("Workouts", "dumbbell.fill", workouts, training: true)
            Hairline()
            row("Food entries", "fork.knife", foods)
            if !totals.isEmpty {
                Hairline()
                row("Daily carb totals", "sum", totals)
            }
        }.surface()
    }

    private func row(_ title: String, _ symbol: String, _ records: [Entry], training: Bool = false) -> some View {
        let sources = Set(records.map { $0.source.name }).sorted().joined(separator: ", ")
        return HStack(spacing: 12) {
            TileIcon(symbol: symbol, color: training ? Paint.green : Paint.orange,
                     background: training ? Paint.mint : Paint.apricot, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.rounded(.body))
                if !sources.isEmpty {
                    Text(sources).font(.footnote).foregroundStyle(Paint.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 3)
            Text("\(records.count)").font(.rounded(.title3, .bold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
