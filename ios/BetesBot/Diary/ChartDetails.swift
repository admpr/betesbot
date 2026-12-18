import SwiftUI

struct ChartDetails: View {
    @Environment(AppModel.self) private var model
    @State private var hours = 6
    @State private var inspected: TraceSelection?
    @State private var allReadings = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let readings = model.diary.readings(on: model.day)
        let entries = model.diary.entries(on: model.day)
        let window = TraceWindow(day: model.day, samples: readings, hours: hours)
        let fullDay = TraceWindow(day: model.day, samples: readings, hours: 24)
        SheetBody {
            VStack(alignment: .leading, spacing: 15) {
                if let item = inspected ?? readings.last.map({ window.selection(near: $0.time) }) {
                    switch item {
                    case .reading(let sample):
                        let header = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                        header {
                            Text(sample.displayValue(in: model.diary.chartRange)).font(.rounded(.largeTitle, .bold)).monospacedDigit()
                                .foregroundStyle(model.diary.zone(for: sample)?.ink ?? Paint.ink)
                            Text("mmol/L").font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                            if !type.isAccessibilitySize { Spacer() }
                            Text(sample.time.clock).font(.rounded(.headline)).monospacedDigit()
                        }
                        let context = type >= .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                                     : AnyLayout(HStackLayout(spacing: 8))
                        context {
                            Text("\(sample.source.name) · \(sample.time.longDay)").font(.footnote)
                                .foregroundStyle(Paint.dim)
                            if let zone = model.diary.zone(for: sample) {
                                if type < .xLarge { Spacer(minLength: 0) }
                                ZoneLabel(zone: zone)
                            }
                        }.padding(.top, -9)
                    case .missing(let time):
                        unavailable("No reading here", at: time)
                    case .conflict(let time):
                        unavailable("Values disagree", at: time)
                    }
                }
                Picker("Chart interval", selection: $hours) {
                    ForEach([3, 6, 12, 24], id: \.self) { Text("\($0)h").tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: hours) { _, _ in inspected = nil }
                GlucosePlot(window: window, entries: entries, height: 194, range: model.diary.chartRange,
                            selected: inspected) { inspected = $0 }
                    .accessibilityIdentifier("interactivePlot")
                let footer = type >= .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                             : AnyLayout(HStackLayout(spacing: 8))
                footer {
                    if let range = model.diary.chartRange {
                        Text("Range \(range.lowerBound.compact)–\(range.upperBound.compact) mmol/L")
                            .font(.rounded(.footnote, .medium)).foregroundStyle(Paint.dim)
                        if type < .xLarge { Spacer(minLength: 0) }
                    }
                    if inspected == nil {
                        Text(model.diary.chartRange == nil ? "Tap or drag to inspect a reading." : "Tap to inspect")
                            .font(.footnote).foregroundStyle(Paint.dim)
                    } else {
                        Button("Show latest") { inspected = nil }
                            .font(.rounded(.footnote)).frame(minHeight: 44)
                            .accessibilityIdentifier("resetPlot")
                    }
                }.frame(minHeight: 44).padding(.vertical, -12)
            }.surface()
            if model.diary.linkedKey != nil {
                RowLink(icon: "wave.3.right", title: "LibreLinkUp",
                        detail: model.libre.issue == nil ? "Manage connection" : "Updates paused") {
                    model.open(.libre)
                }.surface(padding: 13).accessibilityIdentifier("chartLibre")
                Footnote("Readings can be delayed. Check LibreLink for alarms and treatment decisions.", icon: "clock")
            } else if let last = model.diary.sensor.last {
                Footnote("\(last.source.name) history through \(last.time.shortDay) at \(last.time.clock). No live readings or alarms.", icon: "clock")
            }
            if !fullDay.conflicts.isEmpty {
                InputCard("Readings that disagree") {
                    Footnote("Open circles show different values recorded at the same time. I won’t use these as the start or end of a comparison.")
                    ForEach(fullDay.conflicts.sorted(), id: \.self) { date in
                        let values = Set(readings.filter { $0.time == date }.map(\.mmol)).sorted().map(\.compact)
                        LabeledContent(date.clock, value: values.joined(separator: " / ") + " mmol/L")
                            .font(.rounded(.subheadline))
                    }
                }
            }
            if !fullDay.gaps.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Gaps in this day").font(.rounded(.headline, .bold))
                    ForEach(fullDay.gaps.indices, id: \.self) { i in
                        let gap = fullDay.gaps[i]
                        Text("\(gap.0.clock) – \(gap.1.clock)").font(.rounded(.subheadline)).monospacedDigit()
                    }
                    Text("Intervals longer than 20 minutes are left blank.").font(.footnote).foregroundStyle(Paint.dim)
                }.surface()
            }
            if !entries.isEmpty {
                VStack(spacing: 0) {
                    ForEach(entries) { EntryRow(entry: $0) }
                }.surface(padding: 14)
            }
            DisclosureGroup("All readings (\(readings.count))", isExpanded: $allReadings) {
                LazyVStack(spacing: 0) {
                    ForEach(readings.reversed()) { reading in
                        Hairline()
                        HStack {
                            Text(reading.time.clock).font(.rounded(.subheadline)).monospacedDigit()
                            Text(reading.source.name).font(.footnote).foregroundStyle(Paint.dim)
                            Spacer()
                            Text("\(reading.displayValue(in: model.diary.chartRange)) mmol/L").font(.rounded(.subheadline, .bold))
                        }.padding(.vertical, 12)
                    }
                }
            }
            .font(.rounded(.headline))
            .surface()
        }
        .sheetTitle("Glucose history")
        .onChange(of: readings) {
            if let inspected {
                self.inspected = inspected.time < window.start ? nil : window.selection(near: inspected.time)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Chart colors", systemImage: "paintpalette") { model.open(.range) }
                    .labelStyle(.iconOnly).accessibilityIdentifier("chartColors")
            }
        }
    }

    private func unavailable(_ title: String, at time: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.rounded(.title2, .bold))
            Text("\(time.longDay) · \(time.clock)").font(.subheadline).foregroundStyle(Paint.dim)
        }.frame(minHeight: 62, alignment: .leading)
    }
}
