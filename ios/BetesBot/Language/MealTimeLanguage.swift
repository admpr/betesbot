enum TimingReply: Equatable, Sendable {
    case minutesBefore(Int), minutesAfter(Int), clock(hour: Int, minute: Int)
    case unknown, needsClarification
}

enum MealTimeLanguage {
    static func parse(_ text: String) -> TimingReply {
        let reply = text.lowercased()
            .split { $0.isWhitespace || ".,!;".contains($0) }.joined(separator: " ")
        if reply.wholeMatch(of: #/(?:i )?(?:can['’]?t|cannot|don['’]?t) (?:remember|recall|know)/#) != nil
            || reply.wholeMatch(of: #/(?:i['’]?m |i am )?(?:not sure|unsure)|unknown|no idea|i forgot/#) != nil {
            return .unknown
        }

        // Discard a time only when the speaker explicitly attributes it to logging.
        // All remaining words must describe one meal time, including after a correction.
        var answer = reply[...]
        let corrected = #/(?:after|before) (?:the |my )?(?:gym|workout|training) (?:wait )?(?:that['’]?s|that was) when i logged it /#
        let recorded = #/i logged (?:it|breakfast) at [0-9]{1,2}:[0-9]{2}(?: ?[ap] ?m)? (?:but )?/#
        if let log = answer.prefixMatch(of: corrected) ?? answer.prefixMatch(of: recorded) {
            answer = answer[log.range.upperBound...]
            guard answer.hasPrefix("i ate ") || answer.hasPrefix("ate ") else { return .needsClarification }
        }
        if let meal = answer.prefixMatch(of: #/(?:(?:i )?(?:ate(?: breakfast)?|started eating|had breakfast)|breakfast was|it was) /#) {
            answer = answer[meal.range.upperBound...]
        }
        if let time = answer.wholeMatch(of: #/(?:at )?([0-9]{1,2}):([0-9]{2})(?: ?([ap]) ?m)?/#),
           var hour = Int(time.1), let minute = Int(time.2), hour < 24, minute < 60 {
            if let period = time.3 {
                guard (1...12).contains(hour) else { return .needsClarification }
                hour = hour % 12 + (period == "p" ? 12 : 0)
            }
            return .clock(hour: hour, minute: minute)
        }
        if let offset = answer.wholeMatch(of: #/([0-9]+|[a-z]+(?:[ -][a-z]+)?) ?(?:minutes?|mins?) (before|after)(?: (?:my |the )?(?:workout|training|gym|exercise))?/#),
           let minutes = minuteCount(offset.1), (1..<1440).contains(minutes) {
            return offset.2 == "before" ? .minutesBefore(minutes) : .minutesAfter(minutes)
        }
        return .needsClarification
    }

    private static func minuteCount(_ text: Substring) -> Int? {
        if let number = Int(text) { return number }
        let small = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                     "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                     "eighteen", "nineteen"]
        if let index = small.firstIndex(of: String(text)) { return index + 1 }
        let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        let parts = text.split { $0 == "-" || $0 == " " }
        guard let first = parts.first, let index = tens.firstIndex(of: String(first)) else { return nil }
        let base = (index + 2) * 10
        if parts.count == 1 { return base }
        guard let units = small.prefix(9).firstIndex(of: String(parts[1])) else { return nil }
        return base + units + 1
    }
}
