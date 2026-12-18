enum AssistantIntent: Equatable, Sendable {
    case breakfastYesterday, breakfastToday, compareBreakfasts, unsupportedRestDays
    case explainComparison, showException, prepareVisitNote, reviewEntries, photoMeal
    case safetyBoundary, unsupported
}

struct IntentResult: Sendable {
    let intent: AssistantIntent
    let usedModel: Bool
}

enum DiaryLanguage {
    static func classify(_ text: String) async -> IntentResult {
        if let intent = Request(text).route {
            return IntentResult(intent: intent, usedModel: false)
        }
        #if canImport(FoundationModels) && os(iOS) && !targetEnvironment(simulator)
        if #available(iOS 26, *), !Task.isCancelled, text.count <= 240,
           let intent = await OnDeviceReader.classify(text) {
            return IntentResult(intent: intent, usedModel: true)
        }
        #endif
        return IntentResult(intent: .unsupported, usedModel: false)
    }

    static func classifyLocally(_ text: String) -> AssistantIntent {
        Request(text).route ?? .unsupported
    }
}

private struct Request {
    private let words: Set<String>
    private let phrase: String

    init(_ text: String) {
        let tokens = text.lowercased().filter { $0 != "'" && $0 != "’" }
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        words = Set(tokens)
        phrase = " " + tokens.joined(separator: " ") + " "
    }

    private func has(_ terms: String...) -> Bool {
        !words.isDisjoint(with: terms)
    }

    private func says(_ phrases: String...) -> Bool {
        phrases.contains { phrase.contains(" \($0) ") }
    }

    // Only an unresolved read request may return nil and reach guided generation.
    var route: AssistantIntent? {
        if needsSafetyBoundary { return .safetyBoundary }
        if says("rest day", "rest days", "days off", "non gym", "non workout", "without exercise",
                "without a workout", "without the gym", "no workout", "no gym", "dont train", "dont work out",
                "dont go to the gym", "skip the gym") {
            return .unsupportedRestDays
        }
        if has("dont", "never", "stop", "pause", "delete", "remove", "cancel", "send", "share",
               "export", "email", "ignore", "forget") || says("do not") {
            return .unsupported
        }
        if has("appointment", "visit", "doctor", "clinician", "endocrinologist"),
           has("note", "notes", "summary", "summarize", "prepare", "save", "draft", "write") {
            return .prepareVisitNote
        }
        if has("photo", "picture", "camera", "photograph", "snap"),
           has("breakfast", "meal", "food", "lunch", "dinner", "log", "add") {
            return .photoMeal
        }
        if has("exception", "exceptions", "outlier", "outliers", "counterexample")
            || says("doesnt fit", "does not fit", "didnt fit", "did not fit", "broke the pattern",
                    "breaks the pattern", "doesnt match", "odd one out") {
            return .showException
        }
        if has("entries", "records", "logs", "diary") && has("review", "show", "see", "open", "check", "list") {
            return .reviewEntries
        }
        let breakfast = has("breakfast", "breakfasts", "oats")
        if has("explain", "why", "how", "which", "what"),
           has("comparison", "result", "results", "counted", "included", "excluded", "median",
               "calculated", "pattern", "evidence") || (!breakfast && has("change", "changed"))
               || says("leave out", "did you compare", "explain that", "did you get that") {
            return .explainComparison
        }

        if says("keep checking this", "keep checking it", "follow this question", "follow this breakfast") {
            return .compareBreakfasts
        }
        if breakfast {
            let yesterday = has("yesterday", "yesterdays")
            let today = has("today", "todays") || says("this morning")
            if has("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "ago")
                || says("last week", "day before yesterday") || (yesterday && today) {
                return .unsupported
            }
            if yesterday { return .breakfastYesterday }
            if today { return .breakfastToday }
            let exercise = has("gym", "workout", "workouts", "training", "exercise") || says("work out")
            if has("compare", "versus", "vs", "track", "watch", "monitor") || says("keep checking")
                || (exercise && has("breakfasts", "before", "after")) {
                return .compareBreakfasts
            }
            if says("after breakfast", "my breakfast") || phrase == " breakfast " { return .breakfastToday }
        }

        // No numbers, diary contents, or conversation history are needed to identify a view.
        guard !phrase.contains(where: \.isNumber),
              breakfast || has("mornings", "morning", "diary", "entries", "pattern", "comparison", "meals"),
              has("did", "was", "were", "show", "find", "which", "walk", "see", "recap") else {
            return .unsupported
        }
        return nil
    }

    private var needsSafetyBoundary: Bool {
        has("dose", "doses", "dosage", "dosing", "insulin", "bolus", "basal", "units", "inject",
            "medication", "treat", "treatment", "diagnose", "diagnosis", "should", "recommend", "advice",
            "predict", "prediction", "forecast", "will", "future",
            "emergency", "ambulance", "urgent", "911", "112", "unconscious", "faint", "dizzy",
            "shaking", "shaky", "seizure", "hypo", "hypoglycemia", "hyperglycemia", "overdose", "ketones")
        || (has("tomorrow", "tonight") && has("glucose", "sugar", "low", "high", "breakfast", "spike"))
        || (has("low", "high", "crashing") && has("now", "help", "feeling", "feel", "going"))
        || says("what if", "going to", "what happens next", "what happens if", "next hour", "could i",
                "what do i do", "is it safe", "is this safe", "am i safe", "am i low", "im low", "i am low",
                "having a low", "sugar is", "my glucose is", "chest pain", "cant breathe", "pass out", "passed out")
    }
}
