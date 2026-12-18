import SwiftUI

extension Diary {
    var hasDemoTrace: Bool { sensor.contains { $0.id == "current-360" } }
}

enum DemoStep {
    case photo, link, workout, readings, answer, review

    init(_ diary: Diary) {
        if diary.entry(DemoDiary.photoID) == nil { self = .photo }
        else if let meal = diary.entry(DemoDiary.photoID), diary.possibleMatch(for: meal) != nil { self = .link }
        else if diary.entry(DemoDiary.workoutID) == nil { self = .workout }
        else if !diary.hasDemoTrace { self = .readings }
        else if diary.pendingMorning?.id == DemoDiary.photoID { self = .answer }
        else { self = .review }
    }

    var progress: Double {
        switch self {
        case .photo: 0
        case .link: 0.2
        case .workout: 0.4
        case .readings: 0.6
        case .answer: 0.8
        case .review: 1
        }
    }

    var actionTitle: String {
        switch self {
        case .photo: "Review breakfast photo"
        case .link: "Review possible match"
        case .workout: "Add 08:00 workout"
        case .readings: "Import glucose history"
        case .answer: "Answer check-in"
        case .review: "See the evidence"
        }
    }

    @MainActor func advance(in model: AppModel) {
        guard model.isDemo, self == DemoStep(model.diary) else { return }
        switch self {
        case .photo: model.open(.photo)
        case .link:
            if let meal = model.diary.entry(DemoDiary.photoID),
               let other = model.diary.possibleMatch(for: meal) {
                model.open(.match(meal.id, other.id))
            }
        case .workout:
            model.change("A morning workout was added.") { DemoDiary.addWorkout(to: &$0) }
        case .readings:
            if model.change("Glucose history arrived for the workout day.", { DemoDiary.addTrace(to: &$0) }) {
                model.day = model.diary.demoDay ?? .now
                model.show(.diary)
            }
        case .answer: model.openTiming(DemoDiary.photoID)
        case .review: model.open(.investigation)
        }
    }
}

struct DemoScreen: View {
    @Environment(AppModel.self) private var model
    @State private var restart: Restart?
    private enum Restart: String, Identifiable { case photo, question; var id: String { rawValue } }
    private var step: DemoStep { DemoStep(model.diary) }

    var body: some View {
        SheetBody {
            if model.isDemo {
                let entry = model.diary.visibleEntries.first { $0.id == DemoDiary.photoID }
                if model.livePreview && model.demoAI.client != nil {
                    LibreBotSharing().surface(padding: 15)
                }
                VStack(alignment: .leading, spacing: 15) {
                    Image("Oats").resizable().scaledToFill().frame(maxWidth: .infinity).frame(height: 154)
                        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .accessibilityLabel("Staged photo of two jars of overnight oats")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry?.details.title ?? "Breakfast photo")
                            .font(.rounded(.title2, .bold)).tracking(-0.45)
                        if let entry {
                            Text("Saved \(entry.original.time.clock) · \(entry.details.amount)")
                                .font(.subheadline).foregroundStyle(Paint.dim)
                        }
                    }
                    if step != .review {
                        ProgressView(value: step.progress).tint(Paint.action)
                            .accessibilityLabel("Breakfast demo")
                    }
                    Button(step.actionTitle) { step.advance(in: model) }.buttonStyle(ActionStyle())
                        .accessibilityIdentifier("advanceDemo")
                }.surface(padding: 15)
                VStack(spacing: 0) {
                    RowLink(icon: "calendar", title: model.presentingMonth ? "End presentation" : "Present 30 days") {
                        model.open(.presentation)
                    }.accessibilityIdentifier("presentMonth")
                    Hairline()
                    RowLink(icon: "sparkles", title: model.demoAI.client == nil ? "Connect AI" : "AI connection",
                            detail: model.demoAI.client == nil ? nil : model.demoAI.summary) {
                        model.open(.demoAI)
                    }.accessibilityIdentifier("demoAISetup")
                    Hairline()
                    if step == .answer {
                        RowLink(icon: "waveform", title: "Receive a demo reply") {
                            model.open(.demoReply)
                        }.accessibilityIdentifier("pairReply")
                        Hairline()
                    }
                    if step == .review, model.diary.watch?.status == .active,
                       model.diary.comparison.mornings.contains(where: { $0.id == DemoDiary.photoID }) {
                        RowLink(icon: "arrow.triangle.2.circlepath", title: "Try another answer") {
                            model.openTiming(DemoDiary.photoID, correction: true)
                        }
                        Hairline()
                    }
                    if !model.presentingMonth && step == .review && model.diary.entry("meal-7") == nil {
                        RowLink(icon: "arrow.down.circle", title: "Sync an eighth morning") {
                            if model.change("An earlier breakfast arrived in a late sync.", { DemoDiary.addEarlierMorning(to: &$0) }) {
                                model.show(.insights)
                            }
                        }.accessibilityIdentifier("syncEighth")
                        Hairline()
                    }
                    if step != .photo {
                        RowLink(icon: "camera", title: "Start from the photo") {
                            restart = .photo
                        }.accessibilityIdentifier("restartPhoto")
                    }
                    if step != .answer {
                        if step != .photo { Hairline() }
                        RowLink(icon: "clock.arrow.circlepath", title: "Reset to check-in") {
                            restart = .question
                        }.accessibilityIdentifier("resetCheck")
                    }
                }.surface(padding: 15)
                Footnote(model.livePreview ? "Only today’s Libre graph is real. The diary is fictional." :
                         "Fictional records only. Your private diary stays separate.", icon: "play.circle")
            }
        }
        .sheetTitle("Demo diary")
        .confirmationDialog("Reset this fictional diary?", isPresented: Binding(
            get: { restart != nil }, set: { if !$0 { restart = nil } }
        ), titleVisibility: .visible, presenting: restart) { target in
            Button("Reset demo", role: .destructive) { model.resetDemo(staged: target == .photo) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Changes in the demo will be replaced. Your private diary won’t change.")
        }
    }
}
