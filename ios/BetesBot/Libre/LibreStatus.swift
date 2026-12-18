import SwiftUI

/// The age belongs to the measurement, never to the time of the HTTP response.
struct LibrePresentation: Equatable {
    let title: String
    let fresh: Bool
    var trend: LibreTrend?

    @MainActor
    init(_ reading: Reading, feed: LibreFeed, now: Date, connected: Bool, conflict: Bool = false) {
        fresh = connected && !conflict && feed.isFresh(reading, at: now)
        if fresh {
            let age = Int(now.timeIntervalSince(reading.time) / 60)
            title = age == 0 ? "Just now" : "\(age) min ago"
            trend = feed.current?.trend.flatMap(LibreTrend.init)
        } else if conflict {
            title = "Conflicting readings"
        } else if !connected || !Calendar.current.isDate(now, inSameDayAs: reading.time) {
            title = "Saved · \(reading.time.clock)"
        } else if feed.issue != nil {
            title = "Paused · \(reading.time.clock)"
        } else if feed.lastCheck == nil {
            title = "Saved · \(reading.time.clock)"
        } else {
            title = "Delayed · \(reading.time.clock)"
        }
    }
}

struct LibreStatus: View {
    @Environment(AppModel.self) private var model
    let reconnect: () -> Void

    var body: some View {
        let feed = model.libre
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let last = model.diary.sensor.last(where: { $0.source == .libreLinkUp })
            let fresh = last.map { feed.isFresh($0, at: context.date) } ?? false
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    TileIcon(symbol: fresh ? "wave.3.right" : "clock",
                             color: fresh ? Paint.green : Paint.tint,
                             background: fresh ? Paint.mint : Paint.sky)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(feed.issue == nil ? (fresh ? "Connected" : "Waiting for readings") : "Updates paused")
                            .font(.rounded(.headline, .bold))
                        if let last {
                            Text("Last reading · \(last.time.shortDay), \(last.time.clock)")
                                .foregroundStyle(Paint.dim).font(.footnote)
                        }
                    }
                    Spacer(minLength: 0)
                    if feed.refreshing { ProgressView() }
                }
                if let issue = feed.issue {
                    Text(issue.explanation).font(.subheadline).foregroundStyle(Paint.dim)
                } else {
                    Text("Checks about once a minute while the private diary is open.")
                        .font(.subheadline).foregroundStyle(Paint.dim)
                }
                if feed.issue?.shouldSignInAgain == true {
                    Button("Sign in again", action: reconnect)
                        .buttonStyle(ActionStyle()).accessibilityIdentifier("reconnectLibre")
                } else if feed.issue != .service(.updateRequired) {
                    let wait = feed.issue == .service(.rateLimited) && (feed.nextCheck ?? .distantPast) > context.date
                    Button { feed.requestRefresh() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }.buttonStyle(ActionStyle(secondary: true)).disabled(feed.refreshing || wait)
                        .accessibilityIdentifier("refreshLibre")
                }
            }.surface()
        }
        Footnote("This unofficial feed can be delayed. Use LibreLink for alarms and treatment decisions.", icon: "info.circle")
    }
}

struct LibreAttention: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RowLink(icon: "wave.3.right", title: "LibreLinkUp",
                detail: model.libre.issue == nil ? "Waiting for readings" : "Updates paused · Check connection") {
            model.open(.libre)
        }
        .surface(padding: 13)
        .accessibilityIdentifier("checkLibre")
    }
}
