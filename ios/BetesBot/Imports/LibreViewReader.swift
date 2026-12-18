import CryptoKit
import Foundation

struct ImportedGlucose: Equatable, Sendable {
    let id: String
    let time: Date
    let mmol: Double
}

struct GlucoseImport: Sendable {
    let readings: [ImportedGlucose]
    /// Nonblank data records excluded as unrelated, invalid or duplicated in this file.
    let skippedRows: Int
}

enum LibreViewReader {
    enum Failure: LocalizedError {
        case invalidEncoding, malformedCSV, missingColumns, unsupportedUnits
        case ambiguousDates, conflictingDates, noReadings

        var errorDescription: String? {
            switch self {
            case .invalidEncoding: "Choose a UTF-8 or UTF-16 LibreView CSV file."
            case .malformedCSV: "The CSV has broken quotes. Download a fresh copy from LibreView."
            case .missingColumns: "The file needs LibreView device timestamps and historic or scan glucose columns."
            case .unsupportedUnits: "Glucose columns must specify mmol/L or mg/dL."
            case .ambiguousDates: "The day and month are ambiguous. Export again with year-month-day dates."
            case .conflictingDates: "The file mixes day-first and month-first dates. Export with year-month-day dates."
            case .noReadings: "No valid historic or scan glucose readings with unambiguous times were found."
            }
        }
    }

    /// Interprets device time in the supplied time zone, always using the
    /// Gregorian calendar. Call off the main thread for large exports.
    static func parse(_ data: Data, calendar: Calendar = .current, dateOrder: LibreTimestamp.Order? = nil) throws -> GlucoseImport {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        let format = LibreTimestamp.Format(calendar: local)
        var csv = try LibreCSV(data)
        let header = try Header.find(in: &csv)
        var pending: [(stamp: LibreTimestamp, kind: Kind, mmol: Double)] = []
        var orders: [Character: LibreTimestamp.Order] = [:]
        var count = 0

        while let row = try csv.nextRow() {
            if row.allSatisfy(\.isEmpty) { continue }
            count += 1
            guard let (kind, mmol) = header.glucose(in: row),
                  let stamp = LibreTimestamp(row[header.time].trimmingCharacters(in: .whitespaces),
                                             format: format) else { continue }
            if let evidence = stamp.evidence {
                if let dateOrder, dateOrder != evidence { throw Failure.conflictingDates }
                if orders.values.contains(where: { $0 != evidence }) { throw Failure.conflictingDates }
                orders[stamp.separator] = evidence
            }
            pending.append((stamp, kind, mmol))
        }

        // Resolve early dates using evidence from the same format anywhere
        // in the file. A day-first dotted date cannot disambiguate 04/05.
        var readings: [ImportedGlucose] = []
        var seen = Set<String>()
        for item in pending {
            guard let time = try item.stamp.date(using: orders[item.stamp.separator] ?? dateOrder) else { continue }
            // Stable across row order, serial number changes and formatting. Keep
            // historic and scan events distinct even when timestamps coincide.
            let key = "\(item.kind.rawValue)|\(time.timeIntervalSince1970)|\(item.mmol)"
            let id = "libre-" + Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
            if seen.insert(id).inserted {
                readings.append(ImportedGlucose(id: id, time: time, mmol: item.mmol))
            }
        }
        guard !readings.isEmpty else { throw Failure.noReadings }
        readings.sort { $0.time == $1.time ? $0.id < $1.id : $0.time < $1.time }
        return GlucoseImport(readings: readings, skippedRows: count - readings.count)
    }

    private enum Kind: String { case historic = "0", scan = "1" }

    private enum Unit: String {
        case mmol = "mmoll", mg = "mgdl"

        func glucose(_ number: Double) -> Double? {
            // Reportable Libre sensor ranges. Never assign a numeric value to HI or LO.
            switch self {
            case .mmol: return (2.2...27.8).contains(number) ? number : nil
            case .mg: return (40...500).contains(number) ? number / 18 : nil
            }
        }
    }

    private struct Header {
        let time: Int
        let type: Int?
        let columns: [Kind: (index: Int, unit: Unit)]
        let width: Int
        private let decimal = #/[0-9]{1,3}(?:[.,][0-9]{1,2})?/#

        static func find(in csv: inout LibreCSV) throws -> Header {
            while let row = try csv.nextRow(findingHeader: true) {
                let names = row.map { field in
                    field.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX"))
                        .filter { $0.isLetter || $0.isNumber }
                }
                let timestamps = ["devicetimestamp", "geratezeitstempel", "zeitstempeldesgerats",
                                  "casoverazitkozarizeni", "casovapeciatkazariadenia", "horodatagedelappareil"]
                guard let time = names.firstIndex(where: timestamps.contains) else { continue }
                let types = ["recordtype", "aufzeichnungstyp", "datensatztyp", "typzaznamu", "typedenregistrement"]
                let type = names.firstIndex(where: types.contains)
                var columns: [Kind: (Int, Unit)] = [:]

                for (index, name) in names.enumerated() {
                    let unit = [Unit.mmol, .mg].first { name.hasSuffix($0.rawValue) }
                    let label = String(name.dropLast(unit?.rawValue.count ?? 0))
                    let kind: Kind
                    switch label {
                    case "historicglucose", "historicalglucose", "glukosewertverlauf",
                         "historischeglukose", "historickaglukoza", "historiqueglucose", "glucosehistorique":
                        kind = .historic
                    case "scanglucose", "glukosescan", "gescannteglukose", "skenovanaglukoza",
                         "naskenovanaglukoza", "glucosescanne":
                        kind = .scan
                    default: continue
                    }
                    guard let unit else { throw Failure.unsupportedUnits }
                    guard columns[kind] == nil else { throw Failure.missingColumns }
                    columns[kind] = (index, unit)
                }
                guard !columns.isEmpty else { throw Failure.missingColumns }
                return Header(time: time, type: type, columns: columns, width: row.count)
            }
            throw Failure.missingColumns
        }

        func glucose(in row: [String]) -> (Kind, Double)? {
            guard row.count <= width, row.indices.contains(time) else { return nil }
            func field(_ index: Int) -> String {
                row.indices.contains(index) ? row[index].trimmingCharacters(in: .whitespaces) : ""
            }

            // Ignore notes, strip tests, ketones and other non-CGM records.
            let recordType = type.map(field)
            var result: (Kind, Double)?
            for (kind, column) in columns {
                let value = field(column.index)
                guard !value.isEmpty else { continue }
                guard result == nil, recordType == nil || recordType == kind.rawValue,
                      value.wholeMatch(of: decimal) != nil,
                      let number = Double(value.replacingOccurrences(of: ",", with: ".")),
                      let mmol = column.unit.glucose(number) else { return nil }
                result = (kind, mmol)
            }
            return result
        }
    }
}
