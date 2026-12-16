import Foundation

/// WLTP electric driving range for EVs and plug-in hybrids.
///
/// Israel's data.gov.il publishes no range data at all, so this is the one
/// value sourced elsewhere: the European Environment Agency's per-registration
/// database of every new car registered in the EU ("Monitoring of CO2
/// emissions from passenger cars"), exposed through DiscoData — a free,
/// key-less SQL-over-HTTPS JSON endpoint, same trust model as data.gov.il:
/// `https://discodata.eea.europa.eu/sql?query=<SQL>`.
///
/// Israeli vehicles are European type-approvals (`sug_tkina_nm` "אירופאית"),
/// so the EEA commercial name (`Cn`) matches `kinuy_mishari` directly
/// ("MODEL 3", "ATTO 3", …).
///
/// Verified quirks (don't "fix" these):
/// - The range column is `Zr` (km, WLTP), populated from ~2021 — the WLTP
///   era. Member states report it inconsistently (typos, omissions), so the
///   value is aggregated: most-registered value wins, never MIN/MAX.
/// - BEVs are filtered with `UPPER(Ft) = 'ELECTRIC'`; plug-in hybrids with
///   `UPPER(Fm) = 'P'` (fuel *mode* plug-in — covers petrol and diesel).
/// - `Ep (KW)` is motor power for BEVs (≈ hp × 0.7355) and disambiguates
///   trims sharing one `Cn` (Model 3 SR vs LR). For PHEVs it's the
///   combustion engine's power, which doesn't match the Israeli spec's
///   system horsepower — PHEVs aggregate across the whole model instead.
/// - Years 2010–2022 live in the consolidated `[latest].[co2cars]` table
///   (needs a `[Year]` filter); 2023+ are per-year tables whose names embed
///   the data-format version and change when the EEA republishes.
enum ElectricRange {

    enum Kind {
        case battery
        case plugInHybrid
    }

    /// The test cycle a range figure was measured on. They are not
    /// comparable (NEDC reads roughly a quarter longer than WLTP), so the
    /// standard always travels with the number and is shown beside it.
    /// Cars from before ~2021 only ever got an NEDC figure.
    enum Standard: String, Codable, CaseIterable {
        case wltp = "WLTP"
        case nedc = "NEDC"
        case epa = "EPA"
    }

    struct Value: Equatable {
        /// The range, or the shortest version's when `maxKm` is set.
        let km: Int
        let standard: Standard
        /// Set when the data holds clearly different versions of the car and
        /// nothing in its record says which one this is: the longest
        /// version's range. The app then shows "436–604" instead of guessing.
        var maxKm: Int? = nil
    }

    /// "420", or "436–604" when the version is unknown. The pair is isolated
    /// left-to-right so the short figure stays first inside Hebrew text.
    static func display(km: Int, maxKm: Int?) -> String {
        guard let maxKm, maxKm > km else { return String(km) }
        return "\u{2066}\(km)–\(maxKm)\u{2069}"
    }

    /// Row label, e.g. "טווח חשמלי (WLTP)". A missing standard is a result
    /// stored before the field existed, when everything was WLTP.
    static func label(_ standard: Standard?) -> String {
        "טווח חשמלי (\((standard ?? .wltp).rawValue))"
    }

    // MARK: - Vehicle classification

    /// `.battery` / `.plugInHybrid` when the vehicle is chargeable, else nil
    /// (includes regular hybrids — they have no plug-in range). The spec's
    /// drive technology is authoritative; the registration's fuel type covers
    /// spec-less vehicles (fallback datasets).
    static func kind(vehicle: Vehicle, spec: VehicleSpec?) -> Kind? {
        let tech = spec?.technologiat_hanaa_nm?.uppercased() ?? ""
        if tech.contains("PLUG") { return .plugInHybrid }
        if tech.contains("חשמלי") { return .battery }
        if vehicle.sug_delek_nm?.trimmingCharacters(in: .whitespacesAndNewlines) == "חשמל" {
            return .battery
        }
        return nil
    }

    // MARK: - Query building

    /// `kinuy_mishari` normalized for embedding in the SQL literal: uppercased,
    /// whitespace-collapsed, restricted to a safe character set (this also
    /// drops LIKE wildcards and quotes). nil when too little remains to match.
    static func queryName(from kinuy: String?) -> String? {
        guard let kinuy else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ./+-")
        // Diacritics folded first ("Ë-C4" → "E-C4"), same as the table
        // generator normalizes the EEA's names.
        let folded = kinuy.folding(options: .diacriticInsensitive, locale: nil).uppercased()
        let scalars = folded.unicodeScalars.filter { allowed.contains($0) }
        let collapsed = String(String.UnicodeScalarView(scalars))
            .split(separator: " ")
            .joined(separator: " ")
        return collapsed.count >= 2 ? collapsed : nil
    }

    /// Latin maker names the registry sometimes prefixes to the model
    /// ("BYD DOLPHIN", "TOYOTA BZ4X", "LEXUS NX450PHEV") where the European
    /// registers carry the bare model, or the other way round.
    private static let makerPrefixes: Set<String> = [
        "AION", "AIWAYS", "AUDI", "BMW", "BYD", "CHERY", "CITROEN", "CUPRA", "DEEPAL",
        "DONGFENG", "DS", "FIAT", "FORD", "GEELY", "GENESIS", "HONDA", "HONGQI",
        "HYUNDAI", "JAECOO", "JEEP", "KIA", "LEAPMOTOR", "LEXUS", "LYNKCO", "MAXUS",
        "MAZDA", "MERCEDES", "MG", "MINI", "NIO", "NISSAN", "OMODA", "OPEL", "ORA",
        "PEUGEOT", "POLESTAR", "PORSCHE", "RENAULT", "SEAT", "SERES", "SKODA",
        "SKYWELL", "SMART", "SUBARU", "SUZUKI", "TESLA", "TOYOTA", "VOLKSWAGEN",
        "VOLVO", "VOYAH", "WEY", "XPENG", "ZEEKR"
    ]

    /// Words that only say "this one plugs in"; the kind already says so.
    /// ("IV" is Skoda's badge for it.)
    private static let powertrainWords: Set<String> = [
        "PHEV", "EV", "BEV", "PLUG", "IN", "PLUG-IN", "PLUGIN", "HYBRID", "ELECTRIC", "RECHARGE", "IV"
    ]

    /// Letters and digits only: "E-C4" → "EC4", "ID.4" → "ID4".
    static func compact(_ text: String) -> String {
        String(text.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Spellings of a normalized `kinuy_mishari` to look up, most specific
    /// first, each compacted: the name as written, without powertrain words
    /// ("JAECOO7 PHEV" → "JAECOO7", "NX450PHEV" → "NX450"), and without a
    /// leading maker ("BYD DOLPHIN" → "DOLPHIN"). Last, trailing words are
    /// dropped ("EX30 SM" → "EX30", "XC60 RECHARGET8" → "XC60"), but only
    /// down to a model code with a digit in it: a bare word like "MODEL"
    /// would land on a sibling. The registry writes many names its own way,
    /// so a single spelling misses most of the fleet.
    static func nameCandidates(_ name: String) -> [String] {
        var candidates: [String] = []
        func add(_ words: [String]) {
            let joined = compact(words.joined())
            if joined.count >= 2, !candidates.contains(joined) { candidates.append(joined) }
        }
        func withoutMaker(_ words: [String]) -> [String] {
            guard words.count > 1, let first = words.first, makerPrefixes.contains(first) else { return words }
            return Array(words.dropFirst())
        }
        func addSpellings(of words: [String]) {
            add(words)
            let bare = words.compactMap { word -> String? in
                if powertrainWords.contains(word) { return nil }
                for suffix in ["PHEV", "EV"] where word.count > suffix.count + 2 && word.hasSuffix(suffix) {
                    return String(word.dropLast(suffix.count))
                }
                return word
            }
            add(bare)
            add(withoutMaker(bare))
            var leading = withoutMaker(bare)
            while leading.count > 1 {
                leading.removeLast()
                let code = compact(leading.joined())
                if code.count >= 3, code.contains(where: \.isNumber) { add(leading) }
            }
        }

        let words = name.split(separator: " ").map(String.init)
        addSpellings(of: words)
        // The registry's 15-character field abbreviates ("A3 SB E-TRON").
        let expanded = words.map { abbreviations[$0] ?? $0 }
        if expanded != words { addSpellings(of: expanded) }
        return candidates
    }

    private static let abbreviations = ["SB": "SPORTBACK", "SBACK": "SPORTBACK"]

    /// DiscoData table holding a production year's registrations; nil before
    /// the WLTP era (no `Zr` data worth querying). Years beyond the newest
    /// published table clamp to it — EU registrations lag model years.
    static func tableName(forYear year: Int) -> String? {
        switch year {
        case ..<2021: return nil
        case 2021, 2022: return "[CO2Emission].[latest].[co2cars]"
        case 2023: return "[CO2Emission].[latest].[co2cars_2023Fv28]"
        case 2024: return "[CO2Emission].[latest].[co2cars_2024Pv29]"
        default: return "[CO2Emission].[latest].[co2cars_2025Pv31]"
        }
    }

    /// Only the consolidated 2010–2022 table spans years and needs the filter.
    static func needsYearFilter(_ year: Int) -> Bool { year <= 2022 }

    /// Aggregation query: one row per (motor power, range) with a registration
    /// count. Unordered: `pick` weights by `n` itself.
    ///
    /// The shape is dictated by the EEA gateway's firewall (Azure WAF), which
    /// answers 403 before the query reaches the database when it sees a bare
    /// `Zr` in a condition (`Zr IS NOT NULL`, `Zr > 0`) or any `ORDER BY …
    /// DESC`. Every column is therefore bracketed and there is no ORDER BY.
    static func queryURL(table: String, name: String, kind: Kind, year: Int?) -> URL {
        var sql = "SELECT [Ep (KW)] AS ep, [Zr] AS zr, COUNT(*) AS n FROM \(table)"
        sql += " WHERE UPPER([Cn]) LIKE '%\(name)%' AND [Zr] IS NOT NULL"
        sql += kind == .battery ? " AND UPPER([Ft]) = 'ELECTRIC'" : " AND UPPER([Fm]) = 'P'"
        if let year { sql += " AND [Year] = \(year)" }
        sql += " GROUP BY [Ep (KW)], [Zr]"

        var components = URLComponents(string: "https://discodata.eea.europa.eu/sql")!
        components.queryItems = [
            URLQueryItem(name: "query", value: sql),
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "nrOfHits", value: "200")
        ]
        return components.url!
    }

    // MARK: - Response

    struct Row: Decodable, Equatable {
        let ep: Double?
        let zr: Double
        let n: Int
        /// Maximum permitted mass (kg); only the bundled table has it.
        var kg: Double? = nil
    }

    struct Response: Decodable {
        let results: [Row]?
    }

    // MARK: - Value selection

    private static func plausible(_ rows: [Row], _ kind: Kind) -> [Row] {
        let range: ClosedRange<Double> = kind == .battery ? 80...800 : 15...200
        return rows.filter { range.contains($0.zr) && $0.n > 0 }
    }

    /// Rows whose motor power matches the Israeli horsepower; empty when none
    /// do, or for plug-ins (their registers list the engine, not the system).
    /// The same figure to 2 kW wins over a merely close one: a Model 3
    /// Performance (377 kW) sits 11 kW from the Long Range.
    private static func matchingPower(_ rows: [Row], horsepower: Int?, kind: Kind) -> [Row] {
        guard kind == .battery, let hp = horsepower, hp > 0 else { return [] }
        let targetKW = Double(hp) * 0.7355
        let tolerance = max(10, targetKW * 0.08)
        func within(_ kw: Double) -> [Row] {
            rows.filter { row in row.ep.map { abs($0 - targetKW) <= kw } ?? false }
        }
        let same = within(2)
        return same.isEmpty ? within(tolerance) : same
    }

    /// Most-registered range (outlier typos lose naturally). A tie goes to
    /// the shorter one: VCA-sourced rows count variants, not registrations,
    /// so versions sharing one motor tie often, and the app would rather
    /// understate than promise the long-range battery.
    private static func mode(_ rows: [Row]) -> Int? {
        var weights: [Int: Int] = [:]
        for row in rows { weights[Int(row.zr.rounded()), default: 0] += row.n }
        return weights.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
    }

    /// The single best range: plausible rows, narrowed to the motor power
    /// when that helps, then the most-registered value.
    static func pick(rows: [Row], horsepower: Int?, kind: Kind) -> Int? {
        let all = plausible(rows, kind)
        let close = matchingPower(all, horsepower: horsepower, kind: kind)
        return mode(close.isEmpty ? all : close)
    }

    /// Which battery the trim level names, when it names one at all.
    enum BatterySize { case short, long }

    /// "EXECUTIVE LR" → long, "SR DIAMONDX" / "STAND RANGE" → short.
    static func batterySize(trim: String?) -> BatterySize? {
        guard let trim = queryName(from: trim) else { return nil }
        let words = Set(trim.split { " -./+".contains($0) }.map(String.init))
        if !words.isDisjoint(with: ["LR", "LONG", "EXTENDED"]) { return .long }
        if !words.isDisjoint(with: ["SR", "STD", "STND", "STAND", "STANDARD"]) { return .short }
        return nil
    }

    /// The range of one specific car out of its model's rows.
    ///
    /// 1. Gross weight, the version's fingerprint: the Dutch register's
    ///    maximum mass equals the registry's `mishkal_kolel` to the kilogram,
    ///    and differs between batteries and between 4X2 and 4X4.
    /// 2. Motor power.
    /// 3. If what is left still spans clearly different ranges, the battery
    ///    size named in the trim level.
    /// 4. If that says nothing either, both ends are returned, not a guess.
    ///
    /// Differences under 10% are wheel sizes, not versions: the
    /// most-registered value stands for them.
    static func resolve(rows: [Row], horsepower: Int?, grossWeightKg: Int?, trim: String?,
                        kind: Kind) -> (km: Int, maxKm: Int?)? {
        var left = plausible(rows, kind)
        let sameWeight = matchingWeight(left, grossWeightKg)
        if !sameWeight.isEmpty { left = sameWeight }
        let samePower = matchingPower(left, horsepower: horsepower, kind: kind)
        if !samePower.isEmpty { left = samePower }

        guard let common = mode(left), var ends = spread(left) else { return nil }
        if isWide(ends), kind == .battery, let size = batterySize(trim: trim) {
            // Split at the widest gap between neighbouring ranges.
            let values = Set(left.map(\.zr)).filter { (ends.low...ends.high).contains($0) }.sorted()
            let gap = zip(values, values.dropFirst()).max { $0.1 - $0.0 < $1.1 - $1.0 }
            if let gap {
                left = left.filter { size == .long ? $0.zr >= gap.1 : $0.zr <= gap.0 }
                ends = spread(left) ?? ends
            }
        }
        if isWide(ends) { return (Int(ends.low.rounded()), Int(ends.high.rounded())) }
        return (mode(left) ?? common, nil)
    }

    /// Rows of exactly this gross weight (2 kg covers rounding). Close is not
    /// enough: versions of one model can differ by under 10 kg.
    private static func matchingWeight(_ rows: [Row], _ grossWeightKg: Int?) -> [Row] {
        guard let kg = grossWeightKg, kg > 0 else { return [] }
        return rows.filter { row in row.kg.map { abs($0 - Double(kg)) <= 2 } ?? false }
    }

    /// The range 10% and 90% of the way through the registrations, so a few
    /// typos or rare versions don't stretch it.
    private static func spread(_ rows: [Row]) -> (low: Double, high: Double)? {
        let sorted = rows.sorted { $0.zr < $1.zr }
        let total = Double(sorted.reduce(0) { $0 + $1.n })
        func value(at share: Double) -> Double? {
            var running = 0.0
            return sorted.first { running += Double($0.n); return running >= total * share }?.zr
        }
        guard total > 0, let low = value(at: 0.1), let high = value(at: 0.9) else { return nil }
        return (low, high)
    }

    private static func isWide(_ ends: (low: Double, high: Double)) -> Bool {
        ends.high - ends.low >= max(8, ends.high * 0.10)
    }

    // MARK: - Bundled table

    /// Range from the bundled table. Each spelling of the name
    /// (`nameCandidates`) is tried first as the table model's whole name,
    /// then as whole words inside a longer one ("SEAL U" in "BYD SEAL U
    /// DM-I"), so a model's own entry beats its longer-named siblings. Per
    /// attempt: the production year, then the following year (registrations
    /// of a model year often peak the year after), then the two before it
    /// (a model sold on here after Europe moved on); years past the table's
    /// newest clamp to it, like the live tables do. Within a year WLTP is
    /// preferred, but a same-year figure of an older standard beats a WLTP
    /// one from another year, which may be a different battery.
    ///
    /// The name with the trim level appended goes first: the hand-researched
    /// entries are keyed that way where one motor comes with two batteries
    /// ("GEOMETRY C 460PRO" / "GEOMETRY C 480PRO"), and it also finds a
    /// register entry that spells the trim out ("ENYAQ 80").
    ///
    /// Before that search, the same one runs for rows of the car's exact
    /// gross weight only (see `resolve`): a weight match under any spelling
    /// or year names the version, a name match alone does not. Weight and
    /// power together come first: two batteries can share a weight, and one
    /// of them may be missing from the car's own year.
    static func lookup(in table: ElectricRangeTable, name: String, trim: String? = nil,
                       kind: Kind, year: Int, horsepower: Int?, grossWeightKg: Int? = nil) -> Value? {
        guard let oldest = table.years.first, let newest = table.years.last else { return nil }
        var years: [Int] = []
        for candidate in [year, year + 1, year - 1, year - 2] where candidate >= oldest {
            let tableYear = min(candidate, newest)
            if !years.contains(tableYear) { years.append(tableYear) }
        }

        func search(_ candidates: [String], byWeight: Bool, byPower: Bool = false) -> Value? {
            for candidate in candidates {
                for exact in [true, false] {
                    for tableYear in years {
                        for standard in Standard.allCases {
                            var rows = table.rows(name: candidate, exact: exact, kind: kind,
                                                  standard: standard, year: tableYear)
                            if byWeight {
                                rows = matchingWeight(rows, grossWeightKg)
                            }
                            if byPower {
                                rows = matchingPower(rows, horsepower: horsepower, kind: kind)
                            }
                            if let found = resolve(rows: rows, horsepower: horsepower,
                                                   grossWeightKg: grossWeightKg, trim: trim, kind: kind) {
                                return Value(km: found.km, standard: standard, maxKm: found.maxKm)
                            }
                        }
                    }
                }
            }
            return nil
        }

        let candidates = nameCandidates(name)
        if let trimName = queryName(from: trim) {
            let withTrim = compact(name + trimName)
            if !candidates.contains(withTrim), let value = search([withTrim], byWeight: false) {
                return value
            }
        }
        return search(candidates, byWeight: true, byPower: true)
            ?? search(candidates, byWeight: true)
            ?? search(candidates, byWeight: false)
    }

    // MARK: - Fetch

    /// The range for the vehicle, or nil (row hidden) when the vehicle
    /// isn't chargeable or no source has a match. The bundled table answers
    /// first (instant, offline); the live DiscoData query (WLTP era only)
    /// covers models missing from it.
    static func fetch(vehicle: Vehicle, spec: VehicleSpec?, session: URLSession) async -> Value? {
        guard let kind = kind(vehicle: vehicle, spec: spec),
              let name = queryName(from: vehicle.kinuy_mishari),
              let year = vehicle.shnat_yitzur else { return nil }
        let weight = vehicle.mishkal_kolel.flatMap { $0 > 0 ? $0 : nil } ?? spec?.grossWeightKg

        if let table = ElectricRangeTable.bundled,
           let value = lookup(in: table, name: name,
                              trim: vehicle.ramat_gimur,
                              kind: kind, year: year, horsepower: spec?.koah_sus,
                              grossWeightKg: weight) {
            return value
        }

        var triedTables: Set<String> = []
        for candidateYear in [year, year + 1] {
            guard let table = tableName(forYear: candidateYear),
                  triedTables.insert(table).inserted || needsYearFilter(candidateYear) else { continue }
            let url = queryURL(table: table, name: name, kind: kind,
                               year: needsYearFilter(candidateYear) ? candidateYear : nil)
            guard let rows = try? await fetchRows(url: url, session: session) else { continue }
            if let found = resolve(rows: rows, horsepower: spec?.koah_sus, grossWeightKg: weight,
                                   trim: vehicle.ramat_gimur, kind: kind) {
                return Value(km: found.km, standard: .wltp, maxKm: found.maxKm)
            }
        }
        return nil
    }

    private static func fetchRows(url: URL, session: URLSession) async throws -> [Row] {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Response.self, from: data).results ?? []
    }
}

/// The bundled range table (`Resources/ElectricRanges.json`), generated by
/// `scripts/build_electric_ranges.py` from the EEA registration data and/or
/// the UK VCA's yearly car fuel data guides (official WLTP figures per
/// variant, Open Government Licence; fills what the EEA lacks). Shape:
/// `models[name]["B"|"P"]["2024"] = [[ep_kw|null, range_km, count, gross_kg?]]`,
/// names normalized like `ElectricRange.queryName`; count is registrations
/// for register groups and listed variants for VCA groups. "B"/"P" are
/// WLTP figures; another standard's are keyed "B:NEDC", "P:EPA", ….
struct ElectricRangeTable: Decodable {
    /// [oldest, newest] registration year covered.
    let years: [Int]

    private typealias Cells = [String: [String: [[Double?]]]]
    private struct Entry {
        /// The model name's words, each compacted (`ElectricRange.compact`).
        let words: [String]
        let cells: Cells
    }
    private let entries: [Entry]

    var isEmpty: Bool { entries.isEmpty }

    private enum CodingKeys: String, CodingKey { case years, models }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        years = try container.decode([Int].self, forKey: .years)
        let models = try container.decode([String: Cells].self, forKey: .models)
        entries = models.map { name, cells in
            Entry(words: name.split(separator: " ")
                    .map { ElectricRange.compact(String($0)) }
                    .filter { !$0.isEmpty },
                  cells: cells)
        }
    }

    /// Loaded once on first use; nil when the resource is missing or
    /// unreadable (the live query then covers everything).
    static let bundled: ElectricRangeTable? = {
        guard let url = Bundle.main.url(forResource: "ElectricRanges", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ElectricRangeTable.self, from: data)
    }()

    /// Rows of every model matching `name`, a compacted spelling from
    /// `ElectricRange.nameCandidates`. `exact`: the model's whole name;
    /// otherwise a run of whole words inside it. Whole words, never a bare
    /// substring: "TANG" must not find "MUSTANG", but "IONIQ5" finds
    /// "IONIQ 5 N" because the words are compared with the spaces removed.
    func rows(name: String, exact: Bool, kind: ElectricRange.Kind,
              standard: ElectricRange.Standard = .wltp, year: Int) -> [ElectricRange.Row] {
        var kindKey = kind == .battery ? "B" : "P"
        if standard != .wltp { kindKey += ":" + standard.rawValue }
        let yearKey = String(year)
        var rows: [ElectricRange.Row] = []
        for entry in entries {
            guard let cells = entry.cells[kindKey]?[yearKey],
                  exact ? entry.words.joined() == name : Self.containsRun(entry.words, name) else { continue }
            for cell in cells where cell.count >= 3 {
                guard let zr = cell[1], let n = cell[2] else { continue }
                rows.append(.init(ep: cell[0], zr: zr, n: Int(n), kg: cell.count > 3 ? cell[3] : nil))
            }
        }
        return rows
    }

    /// True when some run of consecutive words, shorter than the whole
    /// name, spells `name` once joined.
    private static func containsRun(_ words: [String], _ name: String) -> Bool {
        for start in words.indices {
            var joined = ""
            for end in start..<words.count {
                joined += words[end]
                if joined.count > name.count { break }
                if joined == name { return !(start == 0 && end == words.count - 1) }
            }
        }
        return false
    }
}
