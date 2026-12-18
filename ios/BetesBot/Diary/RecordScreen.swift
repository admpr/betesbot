import SwiftUI

struct RecordScreen: View {
    @Environment(AppModel.self) private var model
    let id: String
    @State private var restoring = false
    @State private var unlinking = false
    @State private var deleting = false

    var body: some View {
        let diary = model.diary
        SheetBody {
            if let raw = diary.entry(id) {
                let item = diary.visibleEntries.first(where: { $0.id == id }) ?? raw
                let samples = diary.readings(on: item.time)
                let morning = diary.comparison.mornings.first { $0.id == id }
                header(item)
                if let meal = item.meal, meal.timing != .confirmed {
                    let unknown = meal.timing == .unknown
                    Footnote(unknown
                             ? "You marked this time unknown. The meal stays out of comparisons."
                             : "This is when the entry was saved. It might be different from when you ate.",
                             icon: "clock.badge.questionmark")
                    if morning?.outcome == .timeNeeded && diary.watch?.status == .active {
                        Button("Check breakfast time") { model.openTiming(id) }.buttonStyle(GlassSaveStyle(tint: item.details.tint))
                            .accessibilityIdentifier("checkBreakfast")
                    }
                }
                if !samples.isEmpty, case .dailyTotal = item.details {
                    Footnote("This is an all-day total. It isn’t used as a single meal.")
                } else if !samples.isEmpty {
                    context(for: item, samples: samples)
                }
                if let morning, diary.watch?.status == .active {
                    HStack(alignment: .top, spacing: 12) {
                        TileIcon(symbol: "chart.xyaxis.line", color: Paint.tint, background: Paint.paper, size: 37)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(morning.outcome.counted ? "Included in gym breakfasts" : "Left out of gym breakfasts")
                                .font(.rounded(.subheadline, .bold))
                            Text(morning.outcome.rawValue).font(.subheadline).foregroundStyle(Paint.dim)
                        }
                    }.glassCard()
                }
                if !item.value.note.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel("Note")
                        Text(item.value.note).font(.body).textSelection(.enabled).glassCard()
                    }
                }
                sources(item)
                if !raw.history.isEmpty { history(raw) }
            } else {
                ContentUnavailableView("Entry unavailable", systemImage: "doc.questionmark")
            }
        }
        .sheetTitle("Diary entry")
        .primaryAction(model.diary.entry(id) != nil) { actions }
    }

    /// Edit in the kind color, delete in red. Both float over the bottom of the sheet.
    @ViewBuilder private var actions: some View {
        if let raw = model.diary.entry(id) {
            let item = model.diary.visibleEntries.first(where: { $0.id == id }) ?? raw
            HStack(spacing: 10) {
                if let page = editPage(item) {
                    Button { model.open(page) } label: { Label("Edit entry", systemImage: "pencil") }
                        .buttonStyle(GlassSaveStyle(tint: item.details.tint))
                        .accessibilityIdentifier("editEntry")
                }
                if raw.canDelete {
                    Button(role: .destructive) { deleting = true } label: { Label("Delete", systemImage: "trash") }
                        .buttonStyle(GlassSaveStyle(tint: Color(rgb: 0xFF453A)))
                        .accessibilityLabel("Delete entry")
                        .accessibilityIdentifier("deleteEntry")
                        .confirmationDialog("Delete this entry?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete entry", role: .destructive) { model.delete(id) }
                        } message: {
                            Text("It will be removed from your diary on this iPhone.")
                        }
                }
            }
        }
    }

    private func header(_ item: Entry) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if item.meal?.hasDemoPhoto == true {
                Image("Oats").resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 154)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel("Staged photo of two jars of overnight oats")
            }
            HStack(spacing: 14) {
                Image(systemName: item.details.symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color(rgb: 0x111111))
                    .frame(width: 54, height: 54)
                    .background(item.details.tint, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.details.title).font(.rounded(.title2, .bold)).tracking(-0.45)
                    Text(timeLabel(item)).font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                }
            }
            Text(item.details.amount).font(.rounded(.largeTitle, .bold)).tracking(-0.6)
            if let meal = item.meal {
                Text(item.source.isHealth ? meal.period.rawValue : "\(meal.period.rawValue) · \(meal.portion)")
                    .font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                    .padding(.top, -10)
            }
        }
        .glassCard()
    }

    private func timeLabel(_ item: Entry) -> String {
        if let end = item.workoutEnd { return "\(item.time.shortDay) · \(item.time.clock) – \(end.clock)" }
        if case .dailyTotal = item.details { return "\(item.time.shortDay) · All day" }
        if item.meal?.timing != nil && item.meal?.timing != .confirmed {
            return "\(item.time.shortDay) · Saved \(item.original.time.clock)"
        }
        return "\(item.time.shortDay) · \(item.time.clock)"
    }

    @ViewBuilder private func context(for item: Entry, samples: [Reading]) -> some View {
        let window = TraceWindow(day: item.time, samples: samples, hours: 6, focus: item.time.offset(minutes: 210))
        let confirmed = item.meal?.timing == .confirmed
        let pair = confirmed ? samples.window(at: item.time) : nil
        let focus = pair.map { $0.0.time...$0.1.time }
        VStack(alignment: .leading, spacing: 13) {
            Text(confirmed ? "Two hours after eating" : "Nearby glucose readings")
                .font(.rounded(.headline, .bold))
            if !window.samples.isEmpty {
                GlucosePlot(window: window, entries: model.diary.entries(on: item.time), focus: focus, height: 139,
                            range: model.diary.chartRange)
            }
            if let pair {
                Hairline()
                ReadingPair(start: pair.0, finish: pair.1)
            } else if confirmed {
                Footnote("There aren’t enough readings for this time window.", icon: "clock")
            } else if window.samples.isEmpty {
                Footnote("There are no readings near this entry.", icon: "clock")
            }
        }
        .glassCard()
    }

    @ViewBuilder private func sources(_ item: Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
          FieldLabel("Source")
          VStack(alignment: .leading, spacing: 13) {
            Label(item.source.name, systemImage: item.source.isHealth ? "heart.fill" : "doc.text")
                .font(.rounded(.subheadline))
            if let linkedID = item.meal?.nutritionID, let linked = model.diary.entry(linkedID) {
                Hairline()
                Label("\(linked.source.name) · \(linked.details.amount)", systemImage: "link")
                    .font(.rounded(.subheadline))
                Text("Recorded at \(linked.time.clock). Only the nutrition comes from this entry.")
                    .font(.footnote).foregroundStyle(Paint.dim)
                Button("Unlink entries") { unlinking = true }
                    .font(.rounded(.subheadline)).accessibilityIdentifier("unlink")
                    .confirmationDialog("Show these as two separate records?", isPresented: $unlinking, titleVisibility: .visible) {
                        Button("Unlink entries") {
                            if model.change("The two entries were unlinked.", { diary in
                                diary.match(meal: item.id, with: nil)
                                diary.dismissedPairs.insert(item.id + "|" + linkedID)
                            }) { model.close(); model.toast("Entries unlinked") }
                        }
                    } message: { Text("Both original records will be visible again.") }
            } else if let other = model.diary.possibleMatch(for: item, includeDismissed: true) {
                Button("Check possible match with \(other.source.name)") { model.open(.match(id, other.id)) }
                    .font(.rounded(.subheadline)).accessibilityIdentifier("reconsiderMatch")
            }
          }
          .glassCard()
        }
    }

    private func history(_ entry: Entry) -> some View {
        DisclosureGroup("History (\(entry.history.count))") {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(entry.history.indices.reversed(), id: \.self) { i in
                    let revision = entry.history[i]
                    let prior = revision.previous
                    Hairline()
                    VStack(alignment: .leading, spacing: 5) {
                        Text(i == 0 ? "Original entry" : "Earlier version").font(.rounded(.subheadline, .bold))
                        Text("\(prior.details.title) · \(prior.time.shortDay), \(prior.time.clock) · \(prior.details.amount)")
                            .font(.subheadline)
                        if !prior.note.isEmpty { Text(prior.note).font(.subheadline) }
                        Text("Changed \(revision.changedAt.shortDay) at \(revision.changedAt.clock)")
                            .font(.footnote).foregroundStyle(Paint.dim)
                    }
                }
                if entry.original != entry.value {
                    Button("Restore original entry") { restoring = true }.font(.rounded(.subheadline))
                }
            }.padding(.top, 12)
        }
        .font(.rounded(.headline)).glassCard()
        .confirmationDialog("Restore the original entry?", isPresented: $restoring, titleVisibility: .visible) {
            Button("Restore original") {
                if model.change("You restored the original entry.", { $0.correct(id, to: entry.original) }) {
                    model.day = entry.original.time
                    model.show(.diary)
                }
            }
        } message: { Text("This restores the first version, including its original time and nutrition link.") }
    }

    private func editPage(_ entry: Entry) -> Page? {
        switch entry.details {
        case .meal: .meal(entry.id)
        case .workout: .edit(.workout, entry.id)
        case .glucose: .edit(.glucose, entry.id)
        case .injection: .edit(.injection, entry.id)
        case .dailyTotal: nil
        }
    }
}
