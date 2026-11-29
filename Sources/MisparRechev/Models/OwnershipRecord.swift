import Foundation

/// A single ownership-transfer record from the "היסטוריית כלי רכב פרטיים (2)"
/// resource (`bb2355dc`). A plate has one of these per ownership period since
/// 2017, sorted ascending by `baalut_dt`.
struct OwnershipRecord: Codable, Hashable {
    let mispar_rechev: Int
    /// תאריך תחילת הבעלות בפורמט YYYYMM (למשל 202106 = יוני 2021).
    let baalut_dt: Int?
    /// סוג בעלות (פרטי / סוחר / ליסינג / חברה / השכרה …).
    let baalut: String?

    var ownerType: String? {
        baalut?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
    }

    /// A dealer (סוחר) holding the car between owners. In Israel these
    /// periods are not counted as a "hand" (יד).
    var isDealer: Bool { ownerType?.contains("סוחר") ?? false }
}

extension Array where Element == OwnershipRecord {
    /// Number of owners ("ידיים") as counted in Israel: every record except
    /// dealer periods. E.g. 64986301: החכר, פרטי, 3× סוחר, פרטי → 3.
    var ownerCount: Int { filter { !$0.isDealer }.count }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}