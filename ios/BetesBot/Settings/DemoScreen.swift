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

    var prompt: String {
        switch self {
        case .photo: "How much of this breakfast did you eat?"
        case .link: "Check for a matching food entry."
        case .workout: "Add the morning workout."
        case .readings: "The workout is here. Add the glucose history."
        case .answer: "Did you eat before or after the gym?"
        case .review: "See how the breakfast changed the comparison."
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
}

struct DemoScreen: View {
    @Environment(AppModel.self) private var model
    @State private var restart: Restart?
    private enum Restart: String, Identifiable { case photo, question; var id: String { rawValue } }
    private var step: DemoStep { DemoStep(model.diary) }

    var body: some View {
        SheetBody {
            if model.isDemo {
                VStack(alignment: .leading, spacing: 9) {
                    Text("The late breakfast").font(.rounded(.title, .bold)).tracking(-0.7)
                    Text("Six mornings, one open question. See what happens when the time someone ate differs from the time they logged it.")
                        .foregroundStyle(Paint.dim)
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 13) {
                        Image("Oats").resizable().scaledToFill().frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                            .accessibilityLabel("Two jars of overnight oats")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Overnight oats").font(.rounded(.headline, .bold))
                            Text("Saved at 09:30 · 48 g carbs").font(.subheadline).foregroundStyle(Paint.dim)
                        }
                    }
                    Hairline()
                    status("Photo reviewed", complete: step != .photo)
                    status("Food entry reviewed", complete: step != .photo && step != .link)
                    status("Workout · 08:00 – 09:00", complete: model.diary.entry(DemoDiary.workoutID) != nil)
                    status("Glucose · 06:00 – 12:00", complete: model.diary.hasDemoTrace)
                    status("Breakfast reviewed", complete: step == .review)
                    Button(step.actionTitle) { advance() }.buttonStyle(ActionStyle())
                        .padding(.top, 4)
                        .accessibilityIdentifier("advanceDemo")
                }.surface()
                if step == .review && model.diary.entry("meal-7") == nil {
                    Button("Sync an eighth morning") {
                        if model.change("An earlier breakfast arrived in a late sync.", { DemoDiary.addEarlierMorning(to: &$0) }) {
                            model.show(.insights)
                            model.toast("One more morning reviewed")
                        }
                    }.buttonStyle(ActionStyle(secondary: true)).accessibilityIdentifier("syncEighth")
                }
                if step == .review, model.diary.watch?.status == .active,
                   model.diary.comparison.mornings.contains(where: { $0.id == DemoDiary.photoID }) {
                    Button("Try another answer") { model.openTiming(DemoDiary.photoID, correction: true) }
                        .buttonStyle(ActionStyle(secondary: true))
                }
                VStack(spacing: 0) {
                    if step == .answer {
                        RowLink(icon: "waveform", title: "Receive a demo reply", detail: "Review a time from the voice demo") {
                            model.open(.demoReply)
                        }.accessibilityIdentifier("pairReply")
                        Hairline()
                    }
                    RowLink(icon: "camera", title: "Start from the photo", detail: "Replay from six mornings") {
                        restart = .photo
                    }.accessibilityIdentifier("restartPhoto")
                    Hairline()
                    RowLink(icon: "clock.arrow.circlepath", title: "Reset to check-in", detail: "Jump to the seventh breakfast") {
                        restart = .question
                    }.accessibilityIdentifier("resetCheck")
                }.surface(padding: 15)
                Footnote("This is an offline rehearsal with fictional data, local calculations and a staged photo. It never uses your private diary.", icon: "play.circle")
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

    private func status(_ text: String, complete: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(complete ? Paint.green : Paint.faint)
            Text(text).font(.rounded(.subheadline, .medium)).foregroundStyle(complete ? Paint.ink : Paint.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text), \(complete ? "complete" : "pending")")
    }

    private func advance() {
        guard model.isDemo else { return }
        switch step {
        case .photo: model.open(.photo)
        case .link: model.open(.match(DemoDiary.photoID, DemoDiary.nutritionID))
        case .workout:
            model.change("A morning workout was added.") { DemoDiary.addWorkout(to: &$0) }
        case .readings:
            if model.change("Glucose history arrived for the workout day.", { DemoDiary.addTrace(to: &$0) }) {
                model.day = model.diary.demoDay ?? .now
                model.show(.diary)
                model.toast("Glucose history added")
            }
        case .answer: model.openTiming(DemoDiary.photoID)
        case .review: model.open(.investigation)
        }
    }
}
