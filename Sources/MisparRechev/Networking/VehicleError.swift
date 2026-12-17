import Foundation

/// Errors surfaced by `VehicleService`, mapped to friendly Hebrew messages
/// via `localizedDescription`.
enum VehicleError: LocalizedError, Equatable {
    case invalidPlate
    case notFound
    case network(URLError)
    case decoding(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidPlate:
            return "במספר רכב יש 6 עד 8 ספרות. בדקו את המספר ונסו שוב."
        case .notFound:
            return "חיפשנו רכב פרטי, מסחרי, ציבורי, אופנוע, יבוא אישי וגם רכבים שירדו מהכביש, ולא מצאנו את המספר הזה. בדקו שלא התבלבלתם בספרה."
        case .network(let urlError):
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "אין אינטרנט. בדקו את החיבור ונסו שוב."
            case .timedOut:
                return "זה לוקח יותר מדי זמן. נסו שוב."
            default:
                return "יש בעיה בחיבור. נסו שוב עוד כמה דקות."
            }
        case .decoding:
            return "המידע ממשרד התחבורה הגיע משובש. נסו שוב."
        case .server:
            return "המאגר של משרד התחבורה לא זמין כרגע. נסו שוב עוד כמה דקות."
        }
    }

    static func == (lhs: VehicleError, rhs: VehicleError) -> Bool {
        switch (lhs, rhs) {
        case (.invalidPlate, .invalidPlate), (.notFound, .notFound):
            return true
        case (.network(let a), .network(let b)):
            return a.code == b.code
        case (.decoding(let a), .decoding(let b)):
            return a == b
        case (.server(let a), .server(let b)):
            return a == b
        default:
            return false
        }
    }
}