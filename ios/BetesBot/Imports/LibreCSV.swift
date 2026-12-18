import Foundation

/// Reads one record at a time so long exports don't retain arrays of notes and device identifiers.
struct LibreCSV {
    private var bytes: Substring.UTF8View
    private var separator: UInt8?

    init(_ data: Data) throws {
        let utf16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        guard let text = String(data: data, encoding: utf16 ? .utf16 : .utf8),
              !text.utf8.contains(0) else {
            throw LibreViewReader.Failure.invalidEncoding
        }
        bytes = text.drop(while: { $0 == "\u{FEFF}" }).utf8
    }

    /// The metadata and column header may use different delimiters. Lock the
    /// delimiter only once the caller has identified the actual header.
    mutating func nextRow(findingHeader: Bool = false) throws -> [String]? {
        if findingHeader { separator = nil }
        guard !bytes.isEmpty else { return nil }

        var row: [String] = []
        var field: [UInt8] = []
        var quoted = false
        var closed = false
        let quote = UInt8(ascii: "\"")
        let space = UInt8(ascii: " ")
        let cr = UInt8(ascii: "\r")
        let lf = UInt8(ascii: "\n")

        while let byte = bytes.popFirst() {
            if quoted {
                if byte != quote {
                    field.append(byte)
                } else if bytes.first == quote {
                    bytes.removeFirst()
                    field.append(quote)
                } else {
                    quoted = false
                    closed = true
                }
            } else if byte == lf || byte == cr {
                if byte == cr && bytes.first == lf { bytes.removeFirst() }
                break
            } else if byte == separator || (separator == nil && ",;\t".utf8.contains(byte)) {
                separator = byte
                row.append(String(decoding: field, as: UTF8.self))
                field.removeAll(keepingCapacity: true)
                closed = false
            } else if byte == quote {
                guard !closed, field.allSatisfy({ $0 == space }) else {
                    throw LibreViewReader.Failure.malformedCSV
                }
                field.removeAll(keepingCapacity: true)
                quoted = true
            } else if closed {
                guard byte == space else { throw LibreViewReader.Failure.malformedCSV }
            } else {
                field.append(byte)
            }
        }
        guard !quoted else { throw LibreViewReader.Failure.malformedCSV }
        row.append(String(decoding: field, as: UTF8.self))
        return row
    }
}
