import Foundation

/// LibreView normally exports local device time without an offset. An account's
/// date order can differ from the iPhone's region and from the export metadata.
struct LibreTimestamp {
    enum Order: Sendable { case dayFirst, monthFirst }

    let dayFirst: Date?
    let monthFirst: Date?
    let evidence: Order?
    let separator: Character

    /// Reuse a compiled pattern within one import. Require a four-digit year and a clock.
    struct Format {
        let calendar: Calendar
        fileprivate let pattern = #/([0-9]{1,4})([.\/-])([0-9]{1,2})\2([0-9]{1,4})(?:\s+|T)([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?(?:\s*([aApP][mM]))?/#
    }

    init?(_ text: String, format: Format) {
        let calendar = format.calendar
        guard let match = text.wholeMatch(of: format.pattern), let separator = match.2.first,
              let first = Int(match.1), let middle = Int(match.3), let last = Int(match.4),
              var hour = Int(match.5), let minute = Int(match.6) else { return nil }
        self.separator = separator

        let second = match.7.flatMap { Int($0) } ?? 0
        if let period = match.8 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (period.lowercased() == "pm" ? 12 : 0)
        }
        guard hour < 24, minute < 60, second < 60 else { return nil }

        func resolve(year: Int, month: Int, day: Int) -> Date? {
            guard (1...12).contains(month), (1...31).contains(day) else { return nil }
            let parts = DateComponents(year: year, month: month, day: day,
                                       hour: hour, minute: minute, second: second)
            // Calendar normalizes invalid dates and missing spring-forward times.
            guard let date = calendar.date(from: parts),
                  calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date) == parts,
                  let interval = calendar.dateInterval(of: .day, for: date) else { return nil }

            // Only a day with a backward clock change can have a repeated hour.
            guard interval.duration > 24 * 60 * 60 else { return date }
            guard let first = calendar.date(bySettingHour: hour, minute: minute, second: second,
                                             of: date, matchingPolicy: .strict, repeatedTimePolicy: .first),
                  let last = calendar.date(bySettingHour: hour, minute: minute, second: second,
                                            of: date, matchingPolicy: .strict, repeatedTimePolicy: .last),
                  first == last else { return nil }
            return date
        }

        if match.1.count == 4 && match.4.count <= 2 {
            dayFirst = resolve(year: first, month: middle, day: last)
            monthFirst = dayFirst
            evidence = nil
        } else if match.4.count == 4 && match.1.count <= 2 {
            dayFirst = resolve(year: last, month: middle, day: first)
            monthFirst = first == middle ? dayFirst : resolve(year: last, month: first, day: middle)
            // A missing DST time in one interpretation isn't date-order evidence.
            evidence = first > 12 ? .dayFirst : middle > 12 ? .monthFirst : nil
        } else {
            return nil
        }
        guard dayFirst != nil || monthFirst != nil else { return nil }
    }

    func date(using order: Order?) throws -> Date? {
        switch order {
        case .dayFirst: return dayFirst
        case .monthFirst: return monthFirst
        case nil:
            guard dayFirst == monthFirst else { throw LibreViewReader.Failure.ambiguousDates }
            return dayFirst
        }
    }
}
