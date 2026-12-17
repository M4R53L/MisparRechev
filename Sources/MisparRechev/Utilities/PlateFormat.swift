import Foundation

/// Road formatting for plate digits. 7 digits read 12-345-67, 8 digits read
/// 123-45-678; other lengths are left as typed.
enum PlateFormat {
    static func dashed(_ digits: String) -> String {
        let d = Array(digits)
        switch d.count {
        case 7: return "\(String(d[0..<2]))-\(String(d[2..<5]))-\(String(d[5..<7]))"
        case 8: return "\(String(d[0..<3]))-\(String(d[3..<5]))-\(String(d[5..<8]))"
        default: return digits
        }
    }

    static func dashed(_ plate: Int) -> String { dashed(String(plate)) }
}
