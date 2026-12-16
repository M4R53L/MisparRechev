import XCTest
@testable import MisparRechev

/// Unit tests for the EEA-backed WLTP electric-range logic. All offline
/// except the last test, which hits the live DiscoData endpoint and skips
/// when the network is unavailable.
final class ElectricRangeTests: XCTestCase {

    // MARK: - Helpers

    private func vehicle(_ json: String) throws -> Vehicle {
        try JSONDecoder().decode(Vehicle.self, from: Data(json.utf8))
    }

    private func spec(_ json: String) throws -> VehicleSpec {
        try JSONDecoder().decode(VehicleSpec.self, from: Data(json.utf8))
    }

    private func row(ep: Double?, zr: Double, n: Int) -> ElectricRange.Row {
        .init(ep: ep, zr: zr, n: n)
    }

    // MARK: - Kind detection

    func testKindDetection() throws {
        let petrol = try vehicle(#"{"mispar_rechev":1,"sug_delek_nm":"בנזין"}"#)
        let ev = try vehicle(#"{"mispar_rechev":1,"sug_delek_nm":"חשמל"}"#)

        XCTAssertEqual(
            ElectricRange.kind(vehicle: petrol,
                               spec: try spec(#"{"technologiat_hanaa_nm":"PLUG IN"}"#)),
            .plugInHybrid)
        XCTAssertEqual(
            ElectricRange.kind(vehicle: petrol,
                               spec: try spec(#"{"technologiat_hanaa_nm":"רכב חשמלי"}"#)),
            .battery)
        // Spec-less EV (fallback datasets): classified by fuel type alone.
        XCTAssertEqual(ElectricRange.kind(vehicle: ev, spec: nil), .battery)
        // Regular hybrids and combustion cars have no plug-in range.
        XCTAssertNil(ElectricRange.kind(vehicle: petrol,
                                        spec: try spec(#"{"technologiat_hanaa_nm":"היברידי"}"#)))
        XCTAssertNil(ElectricRange.kind(vehicle: petrol,
                                        spec: try spec(#"{"technologiat_hanaa_nm":"הנעה רגילה"}"#)))
        XCTAssertNil(ElectricRange.kind(vehicle: petrol, spec: nil))
    }

    // MARK: - Query-name sanitization

    func testQueryNameSanitization() {
        XCTAssertEqual(ElectricRange.queryName(from: " model 3 "), "MODEL 3")
        // Quotes and LIKE wildcards are stripped, never escaped.
        XCTAssertEqual(ElectricRange.queryName(from: "ATTO'3%_"), "ATTO3")
        XCTAssertEqual(ElectricRange.queryName(from: "IONIQ  5"), "IONIQ 5")
        XCTAssertNil(ElectricRange.queryName(from: nil))
        XCTAssertNil(ElectricRange.queryName(from: "יונדאי"), "Hebrew-only name has nothing to match")
        XCTAssertNil(ElectricRange.queryName(from: "X"), "too short to match safely")
    }

    // MARK: - Table routing

    func testTableRouting() {
        XCTAssertNil(ElectricRange.tableName(forYear: 2019), "pre-WLTP era has no Zr data")
        XCTAssertEqual(ElectricRange.tableName(forYear: 2021),
                       "[CO2Emission].[latest].[co2cars]")
        XCTAssertEqual(ElectricRange.tableName(forYear: 2022),
                       "[CO2Emission].[latest].[co2cars]")
        XCTAssertEqual(ElectricRange.tableName(forYear: 2023),
                       "[CO2Emission].[latest].[co2cars_2023Fv28]")
        XCTAssertEqual(ElectricRange.tableName(forYear: 2024),
                       "[CO2Emission].[latest].[co2cars_2024Pv29]")
        // Years beyond the newest published table clamp to it.
        XCTAssertEqual(ElectricRange.tableName(forYear: 2027),
                       ElectricRange.tableName(forYear: 2025))
        XCTAssertTrue(ElectricRange.needsYearFilter(2022))
        XCTAssertFalse(ElectricRange.needsYearFilter(2023))
    }

    func testQueryURLComposition() throws {
        let url = ElectricRange.queryURL(table: "[CO2Emission].[latest].[co2cars]",
                                         name: "MODEL 3", kind: .battery, year: 2021)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let sql = try XCTUnwrap(items.first { $0.name == "query" }?.value)
        XCTAssertTrue(sql.contains("UPPER([Cn]) LIKE '%MODEL 3%'"))
        XCTAssertTrue(sql.contains("UPPER([Ft]) = 'ELECTRIC'"))
        XCTAssertTrue(sql.contains("[Year] = 2021"))
        XCTAssertTrue(sql.contains("[Zr] IS NOT NULL"))
        // The EEA firewall 403s a bare `Zr` condition and any ORDER BY.
        XCTAssertFalse(sql.contains(" Zr IS"))
        XCTAssertFalse(sql.contains("ORDER BY"))

        let phevURL = ElectricRange.queryURL(table: "[CO2Emission].[latest].[co2cars_2024Pv29]",
                                             name: "EHS", kind: .plugInHybrid, year: nil)
        let phevItems = try XCTUnwrap(URLComponents(url: phevURL, resolvingAgainstBaseURL: false)?.queryItems)
        let phevSQL = try XCTUnwrap(phevItems.first { $0.name == "query" }?.value)
        XCTAssertTrue(phevSQL.contains("UPPER([Fm]) = 'P'"))
        XCTAssertFalse(phevSQL.contains("[Year]"))
    }

    // MARK: - Value selection

    /// Real aggregation shape for Model 3 / 2021: the horsepower (498 hp ≈
    /// 366 kW) must select the Long Range trim's 614 km, not the globally
    /// most-registered Standard Range value.
    func testPickUsesHorsepowerToSelectTrim() {
        let rows = [
            row(ep: 100, zr: 448, n: 20850),
            row(ep: 239, zr: 448, n: 9446),
            row(ep: 366, zr: 614, n: 6000),
            row(ep: 366, zr: 580, n: 4984),
            row(ep: 377, zr: 567, n: 2690),
            row(ep: 366, zr: 640, n: 456)
        ]
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: 498, kind: .battery), 614)
        // Without horsepower, the most-registered value wins.
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: nil, kind: .battery), 448)
        // Horsepower matching nothing falls back to the global mode.
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: 2000, kind: .battery), 448)
    }

    func testPickAggregatesSameRangeAcrossPowerGroups() {
        let rows = [
            row(ep: 150, zr: 420, n: 300),
            row(ep: 160, zr: 420, n: 300),
            row(ep: 150, zr: 565, n: 400)
        ]
        // 420 km carries 600 registrations combined vs 565's 400.
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: nil, kind: .battery), 420)
    }

    func testPickDropsImplausibleValues() {
        let bev = [
            row(ep: 150, zr: 40, n: 9000), // typo'd outlier
            row(ep: 150, zr: 420, n: 100)
        ]
        XCTAssertEqual(ElectricRange.pick(rows: bev, horsepower: nil, kind: .battery), 420)
        XCTAssertNil(ElectricRange.pick(rows: [row(ep: 150, zr: 40, n: 9000)],
                                        horsepower: nil, kind: .battery))
        XCTAssertNil(ElectricRange.pick(rows: [], horsepower: nil, kind: .battery))
    }

    /// VCA-sourced rows count variants, so trims sharing a motor tie (real
    /// Model Y 2025 shape: 220 kW covers the 500 km and both long-range
    /// batteries). The shorter range wins a tie.
    func testPickTieGoesToShorterRange() {
        let rows = [
            row(ep: 220, zr: 661, n: 1),
            row(ep: 220, zr: 500, n: 1),
            row(ep: 220, zr: 622, n: 1),
            row(ep: 378, zr: 600, n: 1)
        ]
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: 299, kind: .battery), 500)
    }

    /// PHEV: EU engine power never matches the Israeli system horsepower, so
    /// horsepower is ignored and the model-wide mode wins (real MG EHS shape).
    func testPickPHEVIgnoresHorsepower() {
        let rows = [
            row(ep: 119, zr: 54, n: 1961),
            row(ep: 119, zr: 52, n: 923),
            row(ep: 119, zr: 53, n: 22),
            row(ep: 105, zr: 127, n: 18)
        ]
        XCTAssertEqual(ElectricRange.pick(rows: rows, horsepower: 306, kind: .plugInHybrid), 54)
    }

    // MARK: - Bundled table

    private let tableJSON = #"""
    {"version":1,"years":[2021,2024],"models":{
      "MODEL Y":{"B":{"2023":[[220,600,50],[378,514,20]],
                      "2024":[[220,622,40]]}},
      "MODEL Y PERFORMANCE":{"B":{"2023":[[393,514,9]]}},
      "EHS":{"P":{"2024":[[119,52,9],[null,50,2]]}}
    }}
    """#

    func testTableLookup() throws {
        let table = try JSONDecoder().decode(ElectricRangeTable.self, from: Data(tableJSON.utf8))

        // Horsepower picks the trim (299 hp ≈ 220 kW → the 600 km row).
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                            year: 2023, horsepower: 299)?.km, 600)
        // 514 hp ≈ 378 kW: the dual-motor row of the model's own entry.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                            year: 2023, horsepower: 514)?.km, 514)
        // No row for 2022 → tries 2023.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                            year: 2022, horsepower: 299)?.km, 600)
        // Past the newest year → clamps to 2024.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                            year: 2026, horsepower: 299)?.km, 622)
        // Plug-in rows, null power decodes.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "EHS", kind: .plugInHybrid,
                                            year: 2024, horsepower: nil)?.km, 52)
        // Kinds don't cross, pre-WLTP years and unknown models miss.
        XCTAssertNil(ElectricRange.lookup(in: table, name: "EHS", kind: .battery,
                                          year: 2024, horsepower: nil))
        XCTAssertNil(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                          year: 2019, horsepower: 299))
        XCTAssertNil(ElectricRange.lookup(in: table, name: "ATTO 3", kind: .battery,
                                          year: 2024, horsepower: 204))
    }

    func testNameCandidates() {
        XCTAssertEqual(ElectricRange.nameCandidates("MODEL Y"), ["MODELY"])
        XCTAssertEqual(ElectricRange.nameCandidates("JAECOO7 PHEV"), ["JAECOO7PHEV", "JAECOO7"])
        XCTAssertEqual(ElectricRange.nameCandidates("BYD DOLPHIN"), ["BYDDOLPHIN", "DOLPHIN"])
        XCTAssertEqual(ElectricRange.nameCandidates("LEXUS NX450PHEV"),
                       ["LEXUSNX450PHEV", "LEXUSNX450", "NX450"])
        // A maker alone, or a short model code ending in EV, stays whole.
        XCTAssertEqual(ElectricRange.nameCandidates("CUPRA"), ["CUPRA"])
        XCTAssertEqual(ElectricRange.nameCandidates("ZS EV"), ["ZSEV", "ZS"])
        // Trailing trim words drop, down to a model code with a digit.
        XCTAssertEqual(ElectricRange.nameCandidates("EX30 SM"), ["EX30SM", "EX30"])
        XCTAssertEqual(ElectricRange.nameCandidates("ENYAQ IV 80"), ["ENYAQIV80", "ENYAQ80"])
        XCTAssertEqual(ElectricRange.nameCandidates("NIRO PLUS PHEV"), ["NIROPLUSPHEV", "NIROPLUS"])
    }

    /// The registry's spellings against the European registers' names.
    func testTableLookupMatchesNameVariants() throws {
        let json = #"""
        {"version":1,"years":[2024,2025],"models":{
          "IONIQ 5":{"B":{"2024":[[168,507,900]]}},
          "IONIQ 5 N":{"B":{"2024":[[478,448,300]]}},
          "DOLPHIN":{"B":{"2024":[[150,427,500]]}},
          "BYD SEAL U DM-I":{"P":{"2025":[[145,77,800]]}},
          "JAECOO 7 SHS":{"P":{"2025":[[150,90,400]]}},
          "MUSTANG MACH-E":{"B":{"2024":[[198,440,700]]}},
          "SEAL":{"B":{"2024":[[230,570,600]]}},
          "SEAL U":{"B":{"2024":[[160,420,5000]]}}
        }}
        """#
        let table = try JSONDecoder().decode(ElectricRangeTable.self, from: Data(json.utf8))
        func km(_ name: String, _ kind: ElectricRange.Kind, _ year: Int = 2024) -> Int? {
            ElectricRange.lookup(in: table, name: name, kind: kind, year: year, horsepower: nil)?.km
        }
        // Glued spelling; the model's own entry beats the better-selling N.
        XCTAssertEqual(km("IONIQ5", .battery), 507)
        XCTAssertEqual(km("BYD DOLPHIN", .battery), 427)
        XCTAssertEqual(km("SEAL U", .plugInHybrid, 2025), 77)
        XCTAssertEqual(km("JAECOO7 PHEV", .plugInHybrid, 2025), 90)
        // Own entry first: the Seal is not the far more common Seal U.
        XCTAssertEqual(km("SEAL", .battery), 570)
        // A model still sold after its last European year uses that year.
        XCTAssertEqual(km("DOLPHIN", .battery, 2026), 427)
        // Whole words only: BYD's Tang is not inside "MUSTANG".
        XCTAssertNil(km("TANG", .battery))
    }

    /// Pre-WLTP cars: the NEDC figure is found and labelled as such, and a
    /// same-year NEDC figure beats a later year's WLTP one (which may be a
    /// bigger battery under the same name).
    func testTableLookupOlderStandards() throws {
        let json = #"""
        {"version":1,"years":[2014,2025],"models":{
          "A3 SPORTBACK E-TRON":{"P:NEDC":{"2018":[[75,50,900]]}},
          "LEAF":{"B:NEDC":{"2017":[[80,250,700]]},"B":{"2018":[[110,270,900]]}}
        }}
        """#
        let table = try JSONDecoder().decode(ElectricRangeTable.self, from: Data(json.utf8))
        // The registry's abbreviated spelling of the same car.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "A3 SB E-TRON", kind: .plugInHybrid,
                                            year: 2018, horsepower: 204),
                       .init(km: 50, standard: .nedc))
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "A3 SPORTBACK E-TRON", kind: .plugInHybrid,
                                            year: 2018, horsepower: 204),
                       .init(km: 50, standard: .nedc))
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "LEAF", kind: .battery,
                                            year: 2017, horsepower: nil),
                       .init(km: 250, standard: .nedc))
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "LEAF", kind: .battery,
                                            year: 2018, horsepower: nil),
                       .init(km: 270, standard: .wltp))
        XCTAssertEqual(ElectricRange.label(.nedc), "טווח חשמלי (NEDC)")
        XCTAssertEqual(ElectricRange.label(nil), "טווח חשמלי (WLTP)")
    }

    /// One motor, two batteries: the registry's trim level picks the entry.
    func testTableLookupUsesTrim() throws {
        let json = #"""
        {"version":1,"years":[2021,2026],"models":{
          "GEOMETRY C 460PRO":{"B":{"2023":[[150,460,1]]}},
          "GEOMETRY C 360PURE":{"B":{"2023":[[150,359,1]]}},
          "SEALION 5 DESIGN":{"P":{"2026":[[null,89,1]]}},
          "SEALION 5 COMFORT":{"P":{"2026":[[null,63,1]]}}
        }}
        """#
        let table = try JSONDecoder().decode(ElectricRangeTable.self, from: Data(json.utf8))
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "GEOMETRY C", trim: "460PRO",
                                            kind: .battery, year: 2023, horsepower: 204)?.km, 460)
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "SEALION 5", trim: "DESIGN",
                                            kind: .plugInHybrid, year: 2026, horsepower: nil)?.km, 89)
        // An unlisted trim falls back to the model's entries; the shorter
        // range wins the tie.
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "GEOMETRY C", trim: "PRO",
                                            kind: .battery, year: 2023, horsepower: 204)?.km, 359)
        XCTAssertEqual(ElectricRange.lookup(in: table, name: "SEALION 5", trim: nil,
                                            kind: .plugInHybrid, year: 2026, horsepower: nil)?.km, 63)
    }

    /// Real Kia EV3 and XPeng G6 rows: gross weight tells the batteries
    /// apart, then motor power where two versions weigh the same.
    func testTableLookupUsesGrossWeight() throws {
        let json = #"""
        {"version":1,"years":[2021,2026],"models":{
          "EV3":{"B":{"2025":[[150,604,383,2355],[150,583,246,2355],[150,436,439,2270],[150,428,194,2270]]}},
          "G6":{"B":{"2025":[[210,570,456,2553],[190,435,421,2553],[350,550,176,2638]],
                     "2026":[[190,435,90,2553]]}},
          "MODEL 3":{"B":{"2025":[[366,614,696,2232],[377,567,331,2232]]}},
          "TUCSON":{"P":{"2024":[[67,62,500,2175],[67,50,400,2290]]}}
        }}
        """#
        let table = try JSONDecoder().decode(ElectricRangeTable.self, from: Data(json.utf8))
        func find(_ name: String, trim: String? = nil, _ kind: ElectricRange.Kind = .battery,
                  year: Int = 2025, hp: Int?, kg: Int?) -> ElectricRange.Value? {
            ElectricRange.lookup(in: table, name: name, trim: trim, kind: kind, year: year,
                                 horsepower: hp, grossWeightKg: kg)
        }
        // One motor, same name and year: 168 km apart.
        XCTAssertEqual(find("EV3", hp: 204, kg: 2355), .init(km: 604, standard: .wltp))
        XCTAssertEqual(find("EV3", hp: 204, kg: 2270), .init(km: 436, standard: .wltp))
        // The weight matches the version even with no horsepower on record.
        XCTAssertEqual(find("G6", hp: nil, kg: 2638), .init(km: 550, standard: .wltp))
        XCTAssertEqual(find("G6", hp: 286, kg: 2553), .init(km: 570, standard: .wltp))
        XCTAssertEqual(find("G6", hp: 258, kg: 2553), .init(km: 435, standard: .wltp))
        // The long battery is missing from 2026: its 2025 figure, not the
        // short battery's 2026 one.
        XCTAssertEqual(find("G6", year: 2026, hp: 286, kg: 2553), .init(km: 570, standard: .wltp))
        // Long Range and Performance: one weight, 11 kW apart.
        XCTAssertEqual(find("MODEL 3", hp: 498, kg: 2232), .init(km: 614, standard: .wltp))
        XCTAssertEqual(find("MODEL 3", hp: 513, kg: 2232), .init(km: 567, standard: .wltp))
        XCTAssertEqual(find("TUCSON", .plugInHybrid, hp: 265, kg: 2290), .init(km: 50, standard: .wltp))
    }

    /// Nothing identifies the version: both ends, unless the trim names the
    /// battery. Never a silent guess.
    func testUnknownVersionGivesBothEnds() throws {
        let rows = [row(ep: 150, zr: 604, n: 400), row(ep: 150, zr: 436, n: 440),
                    row(ep: 150, zr: 999, n: 1), row(ep: 150, zr: 300, n: 1)]
        func find(_ trim: String?) -> (km: Int, maxKm: Int?)? {
            ElectricRange.resolve(rows: rows, horsepower: 204, grossWeightKg: 1, trim: trim, kind: .battery)
        }
        XCTAssertEqual(find("PREMIUM")?.km, 436)
        XCTAssertEqual(find("PREMIUM")?.maxKm, 604)
        XCTAssertEqual(find("EXECUTIVE LR")?.km, 604)
        XCTAssertNil(find("EXECUTIVE LR")?.maxKm)
        XCTAssertEqual(find("PREMIUM SR")?.km, 436)
        XCTAssertNil(find("PREMIUM SR")?.maxKm)
        // Wheel sizes are not versions: one figure, the common one.
        let wheels = ElectricRange.resolve(rows: [row(ep: 208, zr: 455, n: 647), row(ep: 208, zr: 430, n: 93)],
                                           horsepower: nil, grossWeightKg: nil, trim: nil, kind: .battery)
        XCTAssertEqual(wheels?.km, 455)
        XCTAssertNil(wheels?.maxKm)
        XCTAssertEqual(ElectricRange.display(km: 436, maxKm: 604), "\u{2066}436–604\u{2069}")
        XCTAssertEqual(ElectricRange.display(km: 436, maxKm: nil), "436")
    }

    func testBatterySizeFromTrim() {
        for trim in ["EXECUTIVE LR", "LONG RANGE", "LR-DM", "PREM LR RWD"] {
            XCTAssertEqual(ElectricRange.batterySize(trim: trim), .long, trim)
        }
        for trim in ["SR DIAMONDX", "STAND RANGE", "STD RANGE", "SR PLUS"] {
            XCTAssertEqual(ElectricRange.batterySize(trim: trim), .short, trim)
        }
        // "LR72" is Skywell's short battery: not the word "LR".
        for trim in ["LR72PREMIUM", "PREMIUM", nil] {
            XCTAssertNil(ElectricRange.batterySize(trim: trim))
        }
    }

    func testQueryNameFoldsDiacritics() {
        XCTAssertEqual(ElectricRange.queryName(from: "Citroën ë-C4"), "CITROEN E-C4")
    }

    /// The shipped resource, when present, decodes and has data.
    func testBundledTableDecodes() throws {
        guard Bundle.main.url(forResource: "ElectricRanges", withExtension: "json") != nil else {
            throw XCTSkip("ElectricRanges.json not generated yet (scripts/build_electric_ranges.py)")
        }
        let table = try XCTUnwrap(ElectricRangeTable.bundled, "bundled table failed to decode")
        XCTAssertFalse(table.isEmpty)
        XCTAssertEqual(table.years.count, 2)
        // A mainstream EV and plug-in resolve whichever sources built it.
        XCTAssertNotNil(ElectricRange.lookup(in: table, name: "MODEL Y", kind: .battery,
                                             year: 2025, horsepower: 299))
        XCTAssertNotNil(ElectricRange.lookup(in: table, name: "TUCSON", kind: .plugInHybrid,
                                             year: 2024, horsepower: nil))
    }

    // MARK: - Live (auto-skips offline)

    /// End-to-end against the live EEA DiscoData endpoint: URL building,
    /// response decoding, and trim selection for a 2021 Model 3 Long Range.
    func testLiveDiscoDataModel3() async throws {
        let url = ElectricRange.queryURL(table: "[CO2Emission].[latest].[co2cars]",
                                         name: "MODEL 3", kind: .battery, year: 2021)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(from: url)
        } catch {
            throw XCTSkip("EEA DiscoData unreachable: \(error)")
        }
        // 403 is the gateway's firewall rejecting our SQL: a regression here.
        // Other non-2xx (502 etc.) is an outage on their side.
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 403 {
            XCTFail("EEA firewall rejected the query (HTTP 403): see ElectricRange.queryURL")
            return
        }
        if !(200..<300).contains(status) {
            throw XCTSkip("EEA DiscoData answered HTTP \(status)")
        }
        let rows = try JSONDecoder().decode(ElectricRange.Response.self, from: data).results ?? []
        XCTAssertFalse(rows.isEmpty, "expected aggregated rows for MODEL 3 / 2021")
        let km = try XCTUnwrap(ElectricRange.pick(rows: rows, horsepower: 498, kind: .battery))
        XCTAssertTrue((450...750).contains(km), "implausible WLTP range \(km) km")
        print("✅ LIVE EEA: Model 3 LR 2021 → \(km) km WLTP")
    }
}
