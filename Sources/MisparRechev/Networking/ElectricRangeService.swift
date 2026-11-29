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
        let km: Int
        let standard: Standard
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
    }

    struct Response: Decodable {
        let results: [Row]?
    }

    // MARK: - Value selection

    /// Picks the range from the aggregated rows: keeps plausible values,
    /// narrows to the trim whose EU motor power matches the Israeli
    /// horsepower when that helps, then returns the most-registered value
    /// (registration-count weighted mode — outlier typos lose naturally).
    /// A tie goes to the shorter range: VCA-sourced rows count variants, not
    /// registrations, so trims sharing one motor tie often, and the app
    /// would rather understate than promise the long-range battery.
    static func pick(rows: [Row], horsepower: Int?, kind: Kind) -> Int? {
        let plausible: ClosedRange<Double> = kind == .battery ? 80...800 : 15...200
        var candidates = rows.filter { plausible.contains($0.zr) && $0.n > 0 }

        if kind == .battery, let hp = horsepower, hp > 0 {
            let targetKW = Double(hp) * 0.7355
            let tolerance = max(10, targetKW * 0.08)
            let close = candidates.filter { row in
                guard let ep = row.ep else { return false }
                return abs(ep - targetKW) <= tolerance
            }
            if !close.isEmpty { candidates = close }
        }

        guard !candidates.isEmpty else { return nil }
        var weights: [Int: Int] = [:]
        for row in candidates {
            weights[Int(row.zr.rounded()), default: 0] += row.n
        }
        return weights.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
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
    static func lookup(in table: ElectricRangeTable, name: String, trim: String? = nil,
                       kind: Kind, year: Int, horsepower: Int?) -> Value? {
        guard let oldest = table.years.first, let newest = table.years.last else { return nil }
        var years: [Int] = []
        for candidate in [year, year + 1, year - 1, year - 2] where candidate >= oldest {
            let tableYear = min(candidate, newest)
            if !years.contains(tableYear) { years.append(tableYear) }
        }
        var candidates = nameCandidates(name)
        if let trim = queryName(from: trim) {
            let withTrim = compact(name + trim)
            if !candidates.contains(withTrim) { candidates.insert(withTrim, at: 0) }
        }
        for candidate in candidates {
            for exact in [true, false] {
                for tableYear in years {
                    for standard in Standard.allCases {
                        let rows = table.rows(name: candidate, exact: exact, kind: kind,
                                              standard: standard, year: tableYear)
                        if let km = pick(rows: rows, horsepower: horsepower, kind: kind) {
                            return Value(km: km, standard: standard)
                        }
                    }
                }
            }
        }
        return nil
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

        if let table = ElectricRangeTable.bundled,
           let value = lookup(in: table, name: name,
                              trim: vehicle.ramat_gimur,
                              kind: kind, year: year, horsepower: spec?.koah_sus) {
            return value
        }

        var triedTables: Set<String> = []
        for candidateYear in [year, year + 1] {
            guard let table = tableName(forYear: candidateYear),
                  triedTables.insert(table).inserted || needsYearFilter(candidateYear) else { continue }
            let url = queryURL(table: table, name: name, kind: kind,
                               year: needsYearFilter(candidateYear) ? candidateYear : nil)
            guard let rows = try? await fetchRows(url: url, session: session) else { continue }
            if let km = pick(rows: rows, horsepower: spec?.koah_sus, kind: kind) {
                return Value(km: km, standard: .wltp)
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
/// `models[name]["B"|"P"]["2024"] = [[ep_kw|null, range_km, count]]`,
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
            for cell in cells where cell.count == 3 {
                guard let zr = cell[1], let n = cell[2] else { continue }
                rows.append(.init(ep: cell[0], zr: zr, n: Int(n)))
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
