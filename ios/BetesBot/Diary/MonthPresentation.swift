import SwiftUI

struct PresentationSetup: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SheetBody {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "calendar").font(.system(size: 30, weight: .medium)).foregroundStyle(Paint.tint)
                if model.presentingMonth {
                    Text("Return to your saved diary?").font(.rounded(.title2, .bold))
                    Text("This ends the live display, disconnects demo AI and discards changes made in the presentation.")
                        .foregroundStyle(Paint.dim)
                    Button("End presentation") { model.endPresentation() }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier("endPresentation")
                } else {
                    Text("30 days of sample history").font(.rounded(.title2, .bold))
                    Text("Meals, workouts, insulin logs and past glucose curves are fictional. Nothing is saved to either diary.")
                        .font(.subheadline).foregroundStyle(Paint.dim)
                    Button("Show my Libre trace today") { model.presentMonth(live: true) }
                        .buttonStyle(ActionStyle()).accessibilityIdentifier("presentLive")
                    Footnote("Anyone watching will see your real Libre readings. Sharing with Grok Bot is off until you enable it.", icon: "eye")
                    Button("Use only sample data") { model.presentMonth(live: false) }
                        .buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("presentSamples")
                }
            }.surface()
        }.sheetTitle("Presentation")
    }
}

struct MonthStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private var anchor: Date { model.diary.demoDay ?? Calendar.current.startOfDay(for: .now) }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(-30...0, id: \.self) { offset in
                        let date = anchor.shifted(days: offset)
                        let selected = Calendar.current.isDate(date, inSameDayAs: model.day)
                        Button { model.day = date } label: {
                            VStack(spacing: 5) {
                                Text(date.formatted(.dateTime.weekday(.narrow)))
                                    .font(.rounded(.caption2, .medium)).foregroundStyle(selected ? Paint.paper : Paint.dim)
                                Text(date, format: .dateTime.day())
                                    .font(.rounded(.body, .semibold)).monospacedDigit()
                            }
                            .frame(width: 40, height: 56)
                            .foregroundStyle(selected ? Paint.paper : Paint.ink)
                            .background(selected ? Paint.ink : .clear, in: Capsule())
                            .frame(width: 48, height: 58).contentShape(.rect)
                        }.buttonStyle(TouchStyle())
                            .accessibilityLabel(date.longDay)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("monthDay.\(offset)")
                            .id(date)
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
            .onChange(of: model.day) { _, selected in
                withAnimation(reducedMotion ? nil : .snappy) {
                    reader.scrollTo(Calendar.current.startOfDay(for: selected), anchor: .center)
                }
            }
        }
    }
}

/// Display only. The plot never receives meal markers, a demo range or an AI action.
struct LiveTraceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let feed = model.libre
        TimelineView(.periodic(from: .now, by: 10)) { tick in
            let points = feed.previewTrace.filter { Calendar.current.isDate($0.time, inSameDayAs: tick.date) }
            VStack(alignment: .leading, spacing: 9) {
                if let latest = points.last {
                    let window = TraceWindow(day: tick.date, samples: points, hours: 6)
                    let conflict = window.conflicts.contains(latest.time)
                    let status = LibrePresentation(latest, feed: feed, now: tick.date, connected: true, conflict: conflict)
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                        AnyLayout(HStackLayout(alignment: .center))
                    layout {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(conflict ? "—" : latest.mmol.oneDecimal)
                                .font(.system(size: 62, weight: .semibold, design: .rounded)).monospacedDigit().tracking(-3)
                                .contentTransition(.numericText())
                            if let trend = status.trend {
                                Image(systemName: trend.symbol).font(.title2.bold()).accessibilityLabel(trend.description)
                            }
                            Text("mmol/L").font(.subheadline).foregroundStyle(Paint.dim)
                        }.lineLimit(1).minimumScaleFactor(0.65)
                        if !type.isAccessibilitySize { Spacer(minLength: 4) }
                        VStack(alignment: type.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                            HStack(spacing: 5) {
                                Circle().fill(status.fresh ? Paint.green : Paint.orange).frame(width: 7, height: 7)
                                Text(status.fresh ? "Live Libre" : "LibreLinkUp")
                            }.font(.rounded(.subheadline, .semibold))
                            Text(status.title).font(.footnote).foregroundStyle(Paint.dim)
                        }
                    }
                    if points.count > 1 {
                        GlucosePlot(window: window, height: 112, summary: true,
                                    edgeInsets: EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 12))
                            .padding(.leading, -20).padding(.trailing, -12)
                    }
                } else if let problem = feed.issue {
                    Footnote(problem.explanation, icon: "wifi.exclamationmark")
                } else if feed.lastCheck != nil {
                    Footnote("No Libre readings for today yet.", icon: "clock")
                } else {
                    HStack { ProgressView(); Text("Checking LibreLinkUp…").font(.subheadline) }
                }
                if model.demoAI.sharingLibre {
                    Button { model.demoAI.stopSharing() } label: {
                        Label("Stop sharing with Grok Bot", systemImage: "stop.circle")
                            .font(.rounded(.footnote, .semibold)).foregroundStyle(Paint.tint)
                            .frame(minHeight: 44)
                    }.buttonStyle(TouchStyle())
                }
            }.privacySensitive().accessibilityIdentifier("liveDisplay")
        }
    }
}
