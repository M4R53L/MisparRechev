import Foundation

/// A plain-language reading of a lookup for someone considering the car:
/// what must be clarified, what deserves a question, and what looks fine.
///
/// Pure rules over the open government data, so it only ever says what that
/// data can support. It knows nothing about accidents, liens or theft (the
/// open data has none of them) and says so in `BuyingVerdict.limits`.
struct BuyingVerdict: Equatable {
    enum Severity: Int, Comparable {
        case good, attention, warning
        static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    struct Finding: Identifiable, Equatable {
        let severity: Severity
        let title: String
        /// What it means or what to do about it. Empty for self-explanatory
        /// good findings.
        var detail: String = ""
        /// Shown as its own row even when good, instead of being folded into
        /// the one-line list of fine things (e.g. the owner count).
        var ownRow: Bool = false
        var id: String { title }
    }

    /// Most serious first; within a severity, in the order the rules ran.
    let findings: [Finding]

    static let limits = "במאגר אין מידע על תאונות, עיקולים, שעבודים או גניבות. לפני שקונים, קחו את הרכב לבדיקה במכון."

    /// Typical yearly mileage in Israel, used as the yardstick: a private car
    /// does 18,000–20,000 km a year, a leasing/rental/company car 25,000–30,000.
    static let privateKmPerYear = 18_000...20_000
    static let fleetKmPerYear = 25_000...30_000

    var warnings: [Finding] { findings.filter { $0.severity == .warning } }
    var attentions: [Finding] { findings.filter { $0.severity == .attention } }
    var goods: [Finding] { findings.filter { $0.severity == .good } }
    var worst: Severity { findings.map(\.severity).max() ?? .good }

    /// Findings that get a row of their own: everything flagged, plus good
    /// findings marked `ownRow`. Most serious first.
    var rows: [Finding] { findings.filter { $0.severity != .good || $0.ownRow } }
    /// The remaining good findings, shown together on one line.
    var foldedGoods: [Finding] { goods.filter { !$0.ownRow } }

    var headline: String {
        switch worst {
        case .warning:   return "יש דברים שחייבים לברר לפני שקונים"
        case .attention: return "יש כמה דברים שכדאי לברר"
        case .good:      return "לא מצאנו נורות אדומות במאגר"
        }
    }

    /// "2 אזהרות, 1 לבירור" — for list rows. Nil when there is nothing to flag.
    var shortSummary: String? {
        var parts: [String] = []
        if !warnings.isEmpty {
            parts.append(warnings.count == 1 ? "אזהרה אחת" : "\(warnings.count) אזהרות")
        }
        if !attentions.isEmpty {
            parts.append(attentions.count == 1 ? "דבר אחד לבירור" : "\(attentions.count) לבירור")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: - Rules

    static func assess(_ result: LookupResult, now: Date = .now) -> BuyingVerdict {
        let vehicle = result.vehicle
        var found: [Finding] = []
        func add(_ severity: Severity, _ title: String, _ detail: String = "", ownRow: Bool = false) {
            found.append(Finding(severity: severity, title: title, detail: detail, ownRow: ownRow))
        }

        // Off the road: nothing else matters as much.
        if vehicle.isDeregistered {
            add(.warning, "הרכב ירד מהכביש",
                "הרישום של הרכב בוטל סופית. אסור לנסוע בו, ואי אפשר להעביר עליו בעלות כרגיל.")
        }

        // Recalls.
        switch result.recalls.count {
        case 0:
            add(.good, "אין ריקולים פתוחים")
        case 1:
            add(.warning, "יש ריקול שלא טופל",
                "היבואן מתקן את זה בחינם. בקשו מהמוכר לטפל בזה לפני שאתם קונים.")
        default:
            add(.warning, "יש \(result.recalls.count) ריקולים שלא טופלו",
                "היבואן מתקן אותם בחינם. בקשו מהמוכר לטפל בהם לפני שאתם קונים.")
        }

        // Annual test.
        if !vehicle.isDeregistered, let raw = vehicle.tokef_dt, let expiry = PlateDates.parse(raw) {
            let calendar = Calendar.current
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                               to: expiry).day ?? 0
            switch PlateDates.validity(of: raw, now: now) {
            case .expired:
                add(.warning, "אין טסט בתוקף",
                    "אסור לנסוע בלי טסט. שאלו את המוכר למה לא עשו.")
            case .expiringSoon:
                add(.attention, days <= 1 ? "הטסט נגמר ממש בקרוב" : "הטסט נגמר בעוד \(days) ימים",
                    "אם תקנו עכשיו, הטסט והתיקונים שיצטרכו בשבילו יהיו עליכם. אפשר לבקש מהמוכר להעביר טסט לפני המכירה.")
            case .valid:
                add(.good, "הטסט בתוקף")
            case .unknown:
                break
            }
        }

        // Reported changes.
        if let mileage = result.mileage {
            if mileage.structuralChange {
                add(.warning, "נרשם שינוי במבנה הרכב",
                    "שינוי כזה צריך אישור של משרד הרישוי. בקשו לראות את האישור ושאלו מה שינו.")
            }
            if mileage.colorChange {
                add(.attention, "נרשם שינוי בצבע הרכב",
                    "לפעמים צובעים רכב אחרי פחחות. שאלו למה צבעו אותו.")
            }
            if mileage.lpgInstalled {
                add(.attention, "הותקנה ברכב מערכת גז (גפ״מ)",
                    "ודאו שיש אישור להתקנה ושהמערכת עוברת בדיקה בטסט.")
            }
            if mileage.tireChange {
                add(.attention, "נרשם שינוי במידת הצמיגים",
                    "הצמיגים לא במידה המקורית של הרכב.")
            }
        }

        // Mileage against the car's age, benchmarked by how long it spent in
        // a fleet (leasing/rental/company drive more) versus private hands.
        if let perYear = kmPerYear(result, now: now),
           let expected = expectedKmPerYear(result, now: now) {
            let number = { (n: Int) in n.formatted(.number.locale(Locale(identifier: "en_US"))) }
            let shown = number(perYear / 100 * 100)
            let typical = expected.range
            let typicalText = "\(number(typical.lowerBound)) עד \(number(typical.upperBound))"
            let kind: String
            if expected.fleetYears < 0.5 {
                kind = "ברכב פרטי רגיל"
            } else if expected.fleetYears > expected.totalYears - 0.5 {
                kind = "ברכב ליסינג או חברה רגיל"
            } else {
                let fleetYears = Int(expected.fleetYears.rounded())
                let yearsText = fleetYears == 1 ? "כשנה" : "כ־\(fleetYears) שנים"
                kind = "שמתאימים לרכב שהיה \(yearsText) בליסינג או בחברה ובשאר הזמן אצל בעלים פרטי"
            }
            // Flag only clearly above the range (25% over its top).
            if perYear > typical.upperBound * 5 / 4 {
                add(.attention, "הרבה קילומטרים לגיל הרכב",
                    "בערך \(shown) ק״מ בשנה, לעומת \(typicalText) \(kind). צפוי יותר בלאי.")
            } else if perYear < 6_000, (vehicleAgeYears(result, now: now) ?? 0) >= 3 {
                add(.attention, "מעט מאוד קילומטרים לגיל הרכב",
                    "בערך \(shown) ק״מ בשנה. יכול להיות שפשוט נסעו בו מעט. בדקו את זה מול ספר הטיפולים והחשבוניות מהמוסך.")
            } else {
                // Same wording as the value estimate, which moves by a few
                // percent inside this unflagged band.
                let percent = ValueEstimate.mileageAdjustment(result, now: now)?.percent ?? 0
                add(.good, percent > 0 ? "פחות קילומטרים מהרגיל לגיל הרכב"
                         : percent < 0 ? "קצת יותר קילומטרים מהרגיל"
                         : "קילומטראז׳ סביר לגיל הרכב")
            }
        }

        // Ownership history (the registry's timeline starts in 2017).
        let ownerTypes = result.ownership.compactMap(\.ownerType)
        let everyType = ownerTypes + [vehicle.ownershipType].compactMap { $0 }
        if everyType.contains(where: { $0.contains("מונית") }) {
            add(.warning, "הרכב היה מונית",
                "מונית עושה הרבה יותר קילומטרים מרכב פרטי, ולכן היא שווה הרבה פחות.")
        }
        if everyType.contains(where: isDrivingSchool) {
            add(.attention, "הרכב היה של בית ספר לנהיגה",
                "ברכב כזה יש יותר בלאי בקלאץ׳, בברקסים ובגיר, ולכן הוא שווה פחות.")
        }
        let fleet = orderedUnique(ownerTypes.filter { isFleet($0) && !$0.contains("מונית") })
        if !fleet.isEmpty {
            add(.attention, "הרכב היה רשום כ\(fleet.joined(separator: " ו"))",
                "ברכב השכרה נוהגים הרבה אנשים. ברכב ליסינג יש בדרך כלל נהג אחד. בקשו לראות את ספר הטיפולים.")
        }
        // Number of owners ("ידיים"), always shown when the timeline exists:
        // green up to 3, flagged from 4. Dealer periods are not a hand in
        // Israel. The timeline starts in 2017, so for older cars the count
        // is a floor and says so.
        let owners = result.ownership.filter { !$0.isDealer }
        if !owners.isEmpty {
            let complete = (firstRegistrationYear(result) ?? 0) >= 2017
            let title = handsTitle(owners.count, complete: complete)
            let dealers = result.ownership.count - owners.count
            var notes: [String] = []
            if dealers > 0 {
                notes.append(dealers == 1 ? "הרכב עבר גם דרך סוחר. זה לא נספר כיד."
                                          : "הרכב עבר גם דרך סוחרים, \(dealers) פעמים. זה לא נספר כיד.")
            }
            if !complete { notes.append("במאגר רשומים בעלים רק מ־2017. יכול להיות שהיו עוד ידיים לפני כן.") }
            // More hands than is usual for the car's age (one, plus one per
            // four years on the road), or four and up at any age.
            let usual = usualOwnerCount(ageYears: vehicleAgeYears(result, now: now))
            if owners.count >= 4 || owners.count >= usual + 2 {
                notes.insert("כשרכב עובר ידיים הרבה, לפעמים יש בו בעיה שחוזרת. שאלו למה מוכרים אותו שוב.", at: 0)
                add(.attention, title, notes.joined(separator: " "), ownRow: true)
            } else if owners.count == 1, complete, owners.first?.ownerType == "פרטי" {
                add(.good, "\(title), פרטי מהיום שעלה לכביש", notes.joined(separator: " "), ownRow: true)
            } else {
                add(.good, title, notes.joined(separator: " "), ownRow: true)
            }
        }

        if let current = vehicle.ownershipType, isFleet(current), !fleet.contains(current) {
            add(.attention, "רשום היום כ\(current)",
                "הרכב לא רשום היום על שם אדם פרטי.")
        }

        // Personal import.
        if vehicle.importType != nil {
            add(.attention, "רכב ביבוא אישי",
                "הרכב לא הגיע דרך היבואן הרשמי, ולכן הוא נמכר בדרך כלל בפחות. בררו איפה מטפלים בו, אם יש חלקים, ומי מטפל בריקולים.")
        }

        // Safety equipment.
        if let level = vehicle.ramat_eivzur_betihuty ?? result.spec?.safetyEquipmentLevel {
            if level <= 2 {
                add(.attention, "רמת אבזור בטיחותי נמוכה (\(level) מתוך 8)",
                    "יש בו פחות מערכות בטיחות מאשר ברכבים חדשים.")
            } else if level >= 6 {
                add(.good, "רמת אבזור בטיחותי גבוהה (\(level) מתוך 8)")
            }
        }

        // Stable sort: most serious first, rule order preserved within a level.
        let ordered = found.enumerated().sorted {
            $0.element.severity != $1.element.severity
                ? $0.element.severity > $1.element.severity
                : $0.offset < $1.offset
        }.map(\.element)
        return BuyingVerdict(findings: ordered)
    }

    // MARK: - Helpers

    static func isFleet(_ type: String) -> Bool {
        ["ליסינג", "השכרה", "החכר", "חברה", "מונית", "ממשלתי"].contains { type.contains($0) }
    }

    static func isDrivingSchool(_ type: String) -> Bool {
        type.contains("לימוד") || type.contains("נהיגה")
    }

    /// How many owners are unremarkable at this age: one, plus one for every
    /// four years on the road. Our own yardstick, shared with `ValueEstimate`.
    static func usualOwnerCount(ageYears: Double?) -> Int {
        1 + Int(max(0, ageYears ?? 0) / 4)
    }

    /// "יד שלישית" when the timeline covers the car's whole life, else
    /// "3 ידיים מאז 2017". Dealer periods are already excluded.
    static func handsTitle(_ count: Int, complete: Bool) -> String {
        guard complete else {
            return count == 1 ? "יד אחת מאז 2017" : "\(count) ידיים מאז 2017"
        }
        let ordinals = ["ראשונה", "שנייה", "שלישית", "רביעית", "חמישית", "שישית"]
        return count <= ordinals.count ? "יד \(ordinals[count - 1])" : "יד \(count)"
    }

    static func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    static func firstRegistration(_ result: LookupResult) -> Date? {
        if let raw = result.vehicle.moed_aliya_lakvish, let date = PlateDates.parse(raw) { return date }
        if let raw = result.mileage?.rishum_rishon_dt, let date = PlateDates.parse(raw) { return date }
        if let year = result.vehicle.shnat_yitzur {
            return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: 7))
        }
        return nil
    }

    static func firstRegistrationYear(_ result: LookupResult) -> Int? {
        firstRegistration(result).map { Calendar(identifier: .gregorian).component(.year, from: $0) }
    }

    static func vehicleAgeYears(_ result: LookupResult, now: Date) -> Double? {
        firstRegistration(result).map { now.timeIntervalSince($0) / (365.25 * 86_400) }
    }

    struct ExpectedMileage: Equatable {
        /// Time-weighted typical km/year, rounded to 500.
        let range: ClosedRange<Int>
        let fleetYears: Double
        let totalYears: Double
    }

    /// The typical yearly mileage for this car's own history: each period is
    /// weighted by its length at the fleet rate (leasing, rental, company…) or
    /// the private rate. The registry's timeline starts in 2017, so time
    /// before the first record counts as private, and so does time at a
    /// dealer. A car with no timeline but a fleet owner today counts as fleet
    /// for its whole life. A diesel is expected to do a fifth more. Measured
    /// over the same window as `kmPerYear`.
    static func expectedKmPerYear(_ result: LookupResult, now: Date = .now) -> ExpectedMileage? {
        guard let start = firstRegistration(result) else { return nil }
        let end = result.vehicle.mivchan_acharon_dt.flatMap(PlateDates.parse) ?? now
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return nil }

        let calendar = Calendar(identifier: .gregorian)
        let periods: [(start: Date, fleet: Bool)] = result.ownership.compactMap { record in
            guard let ym = record.baalut_dt,
                  let date = calendar.date(from: DateComponents(year: ym / 100, month: ym % 100))
            else { return nil }
            return (date, record.ownerType.map(isFleet) ?? false)
        }.sorted { $0.start < $1.start }

        var fleetSeconds = 0.0
        if periods.isEmpty {
            if result.vehicle.ownershipType.map(isFleet) == true { fleetSeconds = total }
        } else {
            for (index, period) in periods.enumerated() where period.fleet {
                let from = max(period.start, start)
                let to = min(index + 1 < periods.count ? periods[index + 1].start : end, end)
                fleetSeconds += max(0, to.timeIntervalSince(from))
            }
        }
        let fleetShare = min(1, fleetSeconds / total)
        // A diesel is bought to drive more: expect a fifth more from it.
        let scale = (result.vehicle.sug_delek_nm?.contains("דיזל") ?? false) ? 1.2 : 1.0
        func blend(_ p: Int, _ f: Int) -> Int {
            Int(((Double(p) + (Double(f) - Double(p)) * fleetShare) * scale / 500).rounded()) * 500
        }
        let year = 365.25 * 86_400
        return ExpectedMileage(
            range: blend(privateKmPerYear.lowerBound, fleetKmPerYear.lowerBound)
                ... blend(privateKmPerYear.upperBound, fleetKmPerYear.upperBound),
            fleetYears: fleetSeconds / year,
            totalYears: total / year)
    }

    /// Kilometres per year between first registration and the last test (the
    /// moment the odometer was read). Nil without a reading or under a year.
    static func kmPerYear(_ result: LookupResult, now: Date = .now) -> Int? {
        guard let km = result.mileage?.kilometer_test_aharon, km > 0,
              let start = firstRegistration(result) else { return nil }
        let readAt = result.vehicle.mivchan_acharon_dt.flatMap(PlateDates.parse) ?? now
        let years = readAt.timeIntervalSince(start) / (365.25 * 86_400)
        guard years >= 1 else { return nil }
        return Int(Double(km) / years)
    }
}
