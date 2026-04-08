import Foundation

/// Exports transactions matching the given filter to CSV or JSON.
struct ExportTransactionsUseCase {

    struct Input {
        var filter: TransactionFilter
        var format: ExportFormat
    }

    private let transactions: TransactionRepositoryProtocol

    init(transactions: TransactionRepositoryProtocol) {
        self.transactions = transactions
    }

    func execute(_ input: Input) throws -> Data {
        let results = try transactions.fetchAll(filter: input.filter)
        switch input.format {
        case .csv:
            return exportCSV(results)
        case .json:
            return try exportJSON(results)
        }
    }

    private func exportCSV(_ transactions: [Transaction]) -> Data {
        var lines = ["id,date,merchant,amount,categoryId,note,accountId,isPending,isRecurring"]
        let formatter = ISO8601DateFormatter()
        for t in transactions {
            let line = [
                t.id.uuidString,
                formatter.string(from: t.date),
                "\"\(t.merchant.replacingOccurrences(of: "\"", with: "\"\""))\"",
                "\(t.amount)",
                t.categoryId?.uuidString ?? "",
                "\"\(t.note?.replacingOccurrences(of: "\"", with: "\"\"") ?? "")\"",
                t.accountId.uuidString,
                t.isPending ? "true" : "false",
                t.isRecurring ? "true" : "false"
            ].joined(separator: ",")
            lines.append(line)
        }
        return lines.joined(separator: "\n").data(using: .utf8) ?? Data()
    }

    private func exportJSON(_ transactions: [Transaction]) throws -> Data {
        let formatter = ISO8601DateFormatter()
        let jsonArray = transactions.map { t -> [String: Any] in
            var dict: [String: Any] = [
                "id": t.id.uuidString,
                "date": formatter.string(from: t.date),
                "merchant": t.merchant,
                "amount": "\(t.amount)",
                "accountId": t.accountId.uuidString,
                "isPending": t.isPending,
                "isRecurring": t.isRecurring
            ]
            if let categoryId = t.categoryId { dict["categoryId"] = categoryId.uuidString }
            if let note = t.note { dict["note"] = note }
            if let rule = t.recurrenceRule { dict["recurrenceRule"] = rule }
            if let pairId = t.transferPairId { dict["transferPairId"] = pairId.uuidString }
            return dict
        }
        return try JSONSerialization.data(withJSONObject: jsonArray, options: .prettyPrinted)
    }
}
