import Foundation
import GRDB

/// Re-anchors calendar-day transaction dates from UTC midnight to local
/// midnight.
///
/// Plaid sync and the debug API used to parse their YYYY-MM-DD dates at
/// midnight UTC while the UI formats in the local zone, so every such row
/// rendered one day early west of Greenwich. Both parsers now anchor to
/// local midnight; this migration moves the rows stored before the fix.
///
/// Exactly `00:00:00.000` UTC is the fingerprint of those parsers — rows
/// entered through the UI carry a real time-of-day and are untouched (a
/// hand-entered moment landing on UTC midnight to the millisecond is
/// vanishingly unlikely). Runs in the machine's current zone, matching how
/// the same rows are displayed and how new imports are now parsed; each
/// day resolves through the local calendar, so DST offsets stay correct
/// per row.
enum Migration_010_LocalMidnightDates {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("010_LocalMidnightDates") { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, date FROM "transaction" WHERE date LIKE '% 00:00:00.000'
                """)
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            let local = Calendar.current
            for row in rows {
                let id: String = row["id"]
                let stored: Date = row["date"]
                var comps = utc.dateComponents([.year, .month, .day], from: stored)
                comps.hour = 0
                comps.minute = 0
                comps.second = 0
                guard let shifted = local.date(from: comps), shifted != stored else { continue }
                try db.execute(
                    sql: "UPDATE \"transaction\" SET date = ? WHERE id = ?",
                    arguments: [shifted, id])
            }
        }
    }
}
