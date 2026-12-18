import SwiftUI
import UniformTypeIdentifiers

struct SourcesScreen: View {
    @Environment(AppModel.self) private var model
    var healthOnly = false
    @State private var days = 30
    @State private var choosing = false
    @State private var busy = false
    @State private var preview: ImportBatch?
    @State private var unclearDates: URL?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        SheetBody {
            if model.isDemo {
                ContentUnavailableView("Private diary only", systemImage: "lock")
            } else if let preview {
                review(preview)
            } else if let url = unclearDates {
                VStack(alignment: .leading, spacing: 10) {
                    TileIcon(symbol: "calendar.badge.questionmark", size: 52)
                    Text("Which date comes first?").font(.rounded(.title, .bold))
                    Text("This export could be read two ways. Check the date format in LibreView before choosing.")
                        .foregroundStyle(Paint.dim)
                }
                VStack(spacing: 0) {
                    RowLink(icon: "calendar", title: "Day first", detail: "04/05 means 4 May") {
                        loadFile(url, order: .dayFirst)
                    }
                    Hairline()
                    RowLink(icon: "calendar", title: "Month first", detail: "04/05 means April 5") {
                        loadFile(url, order: .monthFirst)
                    }
                }.surface(padding: 15)
                Footnote("You’ll review the dates and record count before saving. No records have been added.")
                Button("Cancel import") { unclearDates = nil }.buttonStyle(ActionStyle(secondary: true))
            } else {
                if let error {
                    Footnote(error, icon: "exclamationmark.triangle").surface(Paint.apricot, radius: 16, padding: 14)
                }
                if busy { ProgressView("Reading records…").frame(maxWidth: .infinity).padding(.vertical, 8) }
                if healthOnly {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Import period", systemImage: "heart.fill").font(.rounded(.title3, .bold))
                        Text("Workouts and carbohydrates. Daily totals stay separate from meals.")
                            .font(.subheadline).foregroundStyle(Paint.dim)
                        Picker("Import period", selection: $days) {
                            ForEach([7, 30, 90], id: \.self) { Text("\($0) days").tag($0) }
                        }.pickerStyle(.segmented)
                        if AppleHealthReader.isAvailable {
                            Button("Review Apple Health data") { loadHealth() }.buttonStyle(ActionStyle(secondary: true))
                                .accessibilityIdentifier("readHealth")
                        } else {
                            Footnote("Apple Health isn’t available on this device.")
                        }
                    }.surface().disabled(busy)
                } else {
                    LibreSourceButton()
                        .disabled(busy)
                    InputCard("Import once") {
                        RowLink(icon: "doc.text", title: "LibreView CSV", detail: fileDetail) {
                            choosing = true
                        }.accessibilityIdentifier("importCSV")
                        Hairline()
                        RowLink(icon: "heart.fill", title: "Apple Health", detail: "Workouts and carbohydrates",
                                color: Paint.orange, fill: Paint.apricot) {
                            model.open(.healthImport)
                        }.accessibilityIdentifier("healthOptions")
                    }.disabled(busy)
                    Footnote("You’ll review each file or Health import before saving.", icon: "lock")
                }
            }
        }
        .sheetTitle(preview == nil ? (healthOnly ? "Apple Health" : "Data sources") : "Review import")
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            do { loadFile(try result.get()) }
            catch { self.error = "The file couldn’t be opened. Please choose another export." }
        }
        .onDisappear { task?.cancel() }
    }

    private func review(_ batch: ImportBatch) -> some View {
        let fresh = batch.newRecords(for: model.diary)
        let count = fresh.entries.count + fresh.sensor.count
        let duplicates = batch.entries.count + batch.sensor.count - count
        return Group {
            Text(batch.source).font(.rounded(.title, .bold))
            InputCard("Ready to add") {
                if count == 0 {
                    Text(duplicates > 0 ? "These records are already in your diary." :
                         "No records were available for this period. Check your read permissions in Health or try a longer period.")
                        .foregroundStyle(Paint.dim)
                }
                if !fresh.sensor.isEmpty {
                    LabeledContent("Glucose readings", value: "\(fresh.sensor.count)")
                    Text("Historical readings only · \(TimeZone.current.identifier)")
                        .font(.footnote).foregroundStyle(Paint.dim)
                    if let first = fresh.sensor.first, let last = fresh.sensor.last {
                        Text("\(first.time.formatted(date: .abbreviated, time: .shortened)) – \(last.time.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline).foregroundStyle(Paint.dim)
                    }
                }
                if !fresh.entries.isEmpty {
                    LabeledContent("Workouts", value: "\(fresh.entries.filter { $0.workoutEnd != nil }.count)")
                    LabeledContent("Food entries", value: "\(fresh.entries.filter { $0.meal != nil }.count)")
                    LabeledContent("Daily totals", value: "\(fresh.entries.filter { $0.workoutEnd == nil && $0.meal == nil }.count)")
                    Text(Set(fresh.entries.map { $0.source.name }).sorted().joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(Paint.dim)
                }
                if duplicates > 0 { LabeledContent("Already in diary", value: "\(duplicates)") }
                if batch.skipped > 0 { LabeledContent("Other or skipped rows", value: "\(batch.skipped)") }
            }
            if count > 0 {
                Button("Add \(count) \(count == 1 ? "record" : "records")") {
                    guard !model.isDemo else { return }
                    if model.change("New \(batch.source) records arrived.", { $0.apply(batch) }) {
                        model.day = fresh.latest ?? .now
                        model.show(.diary)
                        model.toast("Added \(count) \(count == 1 ? "record" : "records")")
                    }
                }.buttonStyle(ActionStyle()).accessibilityIdentifier("saveImport")
            }
            Button(healthOnly ? "Change dates" : "Back to sources") { preview = nil }.buttonStyle(ActionStyle(secondary: true))
            Footnote("Only the records above will be stored on this iPhone. The source file isn’t saved.", icon: "lock")
        }
    }

    private func loadHealth() {
        guard !model.isDemo else { return }
        busy = true
        error = nil
        let end = Date()
        let start = end.shifted(days: -days)
        task = Task {
            defer { busy = false }
            do {
                let data = try await AppleHealthReader.read(from: start, to: end)
                guard !Task.isCancelled, !model.isDemo else { return }
                preview = .health(data)
            } catch {
                if !Task.isCancelled { self.error = "Apple Health couldn’t be read. Check access in the Health app and try again." }
            }
        }
    }

    private var fileDetail: String {
        if let latest = model.diary.sensor.last(where: { $0.source == .libreView }) {
            return "Through \(latest.time.longDay) · \(latest.time.clock)"
        }
        return "Glucose history · \(TimeZone.current.identifier)"
    }

    private func loadFile(_ url: URL, order: LibreTimestamp.Order? = nil) {
        guard !model.isDemo else { return }
        unclearDates = nil
        busy = true
        error = nil
        task = Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                       size > 64 * 1024 * 1024 { throw FileError.tooLarge }
                    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                    guard data.count <= 64 * 1024 * 1024 else { throw FileError.tooLarge }
                    return try ImportBatch.libre(LibreViewReader.parse(data, dateOrder: order))
                }.value
                guard !Task.isCancelled, !model.isDemo else { return }
                preview = result
            } catch LibreViewReader.Failure.ambiguousDates {
                if !Task.isCancelled, !model.isDemo { unclearDates = url }
            } catch let failure as LibreViewReader.Failure {
                self.error = failure.localizedDescription
            } catch FileError.tooLarge {
                self.error = "Choose a smaller export, up to 64 MB."
            } catch {
                self.error = "This file couldn’t be read. Try a new LibreView export."
            }
        }
    }

    private enum FileError: Error { case tooLarge }
}
