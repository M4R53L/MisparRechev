import Foundation

/// A record from "כלי רכב עם תג חניה לנכה" (`c8b9f9c8…`): the plate has a
/// disabled-parking permit registered to it. Absence of a record means none.
///
/// The resource's field names are UPPERCASE **with spaces** ("MISPAR RECHEV"),
/// unlike every other resource, hence the explicit coding keys.
struct DisabledPermit: Codable, Equatable {
    let plate: Int
    /// תאריך הפקת התג as a yyyyMMdd integer (e.g. 20230419).
    let issuedOn: Int?
    /// סוג התו (1 / 2). The portal does not document the codes, so the value
    /// is kept but never shown.
    let kind: Int?

    enum CodingKeys: String, CodingKey {
        case plate = "MISPAR RECHEV"
        case issuedOn = "TAARICH HAFAKAT TAG"
        case kind = "SUG TAV"
    }

    /// The issue date as "yyyy-MM-dd", the form `PlateDates` parses.
    var issuedOnString: String? {
        guard let issuedOn, issuedOn > 19000101 else { return nil }
        return String(format: "%04d-%02d-%02d",
                      issuedOn / 10000, (issuedOn / 100) % 100, issuedOn % 100)
    }
}
