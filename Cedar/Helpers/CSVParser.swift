import Foundation

/// Parses raw CSV data into rows suitable for transaction import.
enum CSVParser {

    struct ParsedRow {
        var date: Date
        var amount: Decimal
        var merchant: String
        var note: String?
    }

    struct ParseError: Error {
        var reason: String
    }

    /// Parses CSV data and returns a result per row (success or failure with reason).
    /// Expected columns (case-insensitive): date, amount, merchant/description, note (optional)
    static func parse(_ data: Data) -> [Result<ParsedRow, ParseError>] {
        guard let csv = String(data: data, encoding: .utf8) else {
            return [.failure(ParseError(reason: "CSV data is not valid UTF-8"))]
        }
        var lines = csv.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let header = lines.first else { return [] }
        lines = Array(lines.dropFirst())

        let columns = header.components(separatedBy: ",").map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        guard let dateIndex = columns.firstIndex(of: "date"),
              let amountIndex = columns.firstIndex(of: "amount"),
              let merchantIndex = columns.firstIndex(where: { $0 == "merchant" || $0 == "description" })
        else {
            return [.failure(ParseError(reason: "Missing required columns: date, amount, merchant/description"))]
        }
        let noteIndex = columns.firstIndex(of: "note")

        let formatter = ISO8601DateFormatter()

        return lines.compactMap { line -> Result<ParsedRow, ParseError>? in
            guard !line.isEmpty else { return nil }
            let fields = parseCSVLine(line)
            guard fields.count > max(dateIndex, amountIndex, merchantIndex) else {
                return .failure(ParseError(reason: "Row has too few columns: \(line)"))
            }
            guard let date = formatter.date(from: fields[dateIndex]) else {
                return .failure(ParseError(reason: "Invalid date format: \(fields[dateIndex])"))
            }
            guard let amount = Decimal(string: fields[amountIndex]) else {
                return .failure(ParseError(reason: "Invalid amount: \(fields[amountIndex])"))
            }
            let merchant = fields[merchantIndex].trimmingCharacters(in: .whitespaces)
            guard !merchant.isEmpty else {
                return .failure(ParseError(reason: "Merchant/description is empty"))
            }
            let note = noteIndex.flatMap { $0 < fields.count ? fields[$0] : nil }
            return .success(ParsedRow(date: date, amount: amount, merchant: merchant, note: note?.isEmpty == true ? nil : note))
        }
    }

    /// Minimal CSV line parser handling quoted fields.
    private static func parseCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false

        for char in line {
            if char == "\"" {
                inQuotes.toggle()
            } else if char == "," && !inQuotes {
                fields.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        fields.append(current)
        return fields
    }
}
