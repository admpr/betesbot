import SwiftUI

struct ChartDetails: View {
    @Environment(AppModel.self) private var model
    @State private var hours = 6
    @State private var inspected: Reading?
    @State private var allReadings = false

    var body: some View {
        let readings = model.diary.readings(on: model.day)
        let entries = model.diary.entries(on: model.day)
        let window = TraceWindow(day: model.day, samples: readings, hours: hours)
        let fullDay = TraceWindow(day: model.day, samples: readings, hours: 24)
        SheetBody {
            VStack(alignment: .leading, spacing: 15) {
                if let sample = inspected ?? readings.last {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(sample.mmol.oneDecimal).font(.rounded(.largeTitle, .bold)).monospacedDigit()
                        Text("mmol/L").font(.rounded(.subheadline)).foregroundStyle(Paint.dim)
                        Spacer()
                        Text(sample.time.clock).font(.rounded(.headline)).monospacedDigit()
                    }
                    Text("\(sample.source.name) · \(sample.time.longDay)").font(.subheadline)
                        .foregroundStyle(Paint.dim).padding(.top, -12)
                }
                Picker("Chart interval", selection: $hours) {
                    ForEach([3, 6, 12, 24], id: \.self) { Text("\($0)h").tag($0) }
                }
                .pickerStyle(.segmented)
                GlucosePlot(window: window, entries: entries, height: 194) { inspected = $0 }
                Text("Drag along the curve to inspect a reading.").font(.footnote).foregroundStyle(Paint.dim)
            }.surface()
            if let last = model.diary.sensor.last {
                Footnote("LibreView history ends on \(last.time.shortDay) at \(last.time.clock). This is an imported file, with no live readings or alarms.", icon: "clock")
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
                            Text("\(reading.mmol.oneDecimal) mmol/L").font(.rounded(.subheadline, .bold))
                        }.padding(.vertical, 12)
                    }
                }
            }
            .font(.rounded(.headline))
            .surface()
        }
        .sheetTitle("Glucose history")
    }
}
