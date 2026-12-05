import CloudKit
import Foundation

/// Turns a `SyncRecord` into a `CKRecord` and back.
///
/// Every row travels as one record type, `CedarRow`, with the row's columns
/// JSON-encoded in a single `payload` field. CloudKit never sees individual
/// columns, so the iCloud schema is four fields that never change: a column
/// added to Cedar's database later needs no CloudKit schema deploy.
enum CloudRecordMapper {

    static let recordType = "CedarRow"

    private enum Field {
        static let table = "table"
        static let payload = "payload"
        static let modifiedAt = "modifiedAt"
        static let schema = "schema"
    }

    static func ckRecord(from record: SyncRecord, zoneID: CKRecordZone.ID) throws -> CKRecord {
        let ckRecord = record.systemFields.flatMap(unarchive)
            ?? CKRecord(recordType: recordType,
                        recordID: CKRecord.ID(recordName: record.recordName, zoneID: zoneID))
        ckRecord[Field.table] = record.table as NSString
        ckRecord[Field.payload] = try record.encodedFields() as NSData
        ckRecord[Field.modifiedAt] = record.modifiedAt as NSDate
        ckRecord[Field.schema] = record.schema as NSString
        return ckRecord
    }

    /// `nil` for a record that isn't one of Cedar's rows.
    static func syncRecord(from ckRecord: CKRecord) -> SyncRecord? {
        guard ckRecord.recordType == recordType,
              let payload = ckRecord[Field.payload] as? Data,
              let fields = try? SyncRecord.decodeFields(payload)
        else { return nil }
        return SyncRecord(
            recordName: ckRecord.recordID.recordName,
            fields: fields,
            modifiedAt: ckRecord[Field.modifiedAt] as? Date ?? .distantPast,
            schema: ckRecord[Field.schema] as? String ?? "",
            systemFields: archive(ckRecord))
    }

    static func modifiedAt(of ckRecord: CKRecord) -> Date {
        ckRecord[Field.modifiedAt] as? Date ?? .distantPast
    }

    /// CloudKit's own bookkeeping for a record (its change tag), which must
    /// accompany the next save of it or the save is refused as a conflict.
    static func archive(_ ckRecord: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        ckRecord.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func unarchive(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}
