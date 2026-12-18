import SwiftUI
import UniformTypeIdentifiers

struct SourcesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var busy = false
    @State private var days = 30
    @State private var preview: ImportBatch?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        SheetBody {
            if model.isDemo {
                ContentUnavailableView("Private diary only", systemImage: "lock")
            } else if let preview {
                review(preview)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Bring your records together").font(.rounded(.title, .bold)).tracking(-0.65)
                    Text("You’ll review each import before it’s saved. Your original records won’t change.")
                        .foregroundStyle(Paint.dim)
                }
                if let error {
                    Footnote(error, icon: "exclamationmark.triangle").surface(Paint.apricot, radius: 16, padding: 14)
                }
                if busy { ProgressView("Reading records…").frame(maxWidth: .infinity).padding(.vertical, 8) }
                VStack(alignment: .leading, spacing: 14) {
                    Label("LibreView", systemImage: "drop.fill").font(.rounded(.title3, .bold))
                    Text("Choose a glucose CSV from LibreView. The times will use this iPhone’s time zone. This isn’t a live connection.")
                        .font(.subheadline).foregroundStyle(Paint.dim)
                    if let last = model.diary.sensor.last {
                        Text("History through \(last.time.longDay), \(last.time.clock)")
                            .font(.rounded(.footnote)).foregroundStyle(Paint.tint)
                    }
                    Button("Choose CSV file") { choosing = true }.buttonStyle(ActionStyle(secondary: true))
                        .accessibilityIdentifier("importCSV")
                }.surface().disabled(busy)
                VStack(alignment: .leading, spacing: 14) {
                    Label("Apple Health", systemImage: "heart.fill").font(.rounded(.title3, .bold))
                    Text("Read workout times and dietary carbohydrates. Some sources send daily totals instead of individual foods.")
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
                Footnote("The diary reads data only. It won’t edit LibreLink, change its alarms or write to Apple Health. Old records never trigger log checks.", icon: "lock")
            }
        }
        .sheetTitle(preview == nil ? "Data sources" : "Review import")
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
                    if let first = fresh.sensor.first, let last = fresh.sensor.last {
                        Text("\(first.time.longDay), \(first.time.clock) – \(last.time.longDay), \(last.time.clock)")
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
            Button("Back to sources") { preview = nil }.buttonStyle(ActionStyle(secondary: true))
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

    private func loadFile(_ url: URL) {
        guard !model.isDemo else { return }
        busy = true
        error = nil
        task = Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                    guard data.count <= 64 * 1024 * 1024 else { throw FileError.tooLarge }
                    return try ImportBatch.libre(LibreViewReader.parse(data))
                }.value
                guard !Task.isCancelled, !model.isDemo else { return }
                preview = result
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
