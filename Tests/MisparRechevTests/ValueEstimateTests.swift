import XCTest
@testable import MisparRechev

final class ValueEstimateTests: XCTestCase {

    private func records<T: Decodable>(_ type: T.Type, _ name: String) throws -> [T] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(JSONDecoder().decode(DataGovResponse<T>.self, from: data).result?.records)
    }

    /// 2026-11-22. The MX-5 fixture went on the road in 2008-05 (18.5 years)
    /// and was last tested on 2026-05-24 (18 years).
    private let now = Date(timeIntervalSince1970: 1_795_392_000)

    private func price(_ shekels: Int) -> NewCarPrice {
        NewCarPrice(mehir: shekels, shem_yevuan: nil, kinuy_mishari: nil,
                    shnat_yitzur: 2008, tozeret_cd: nil, degem_cd: nil)
    }

    private func history(km: Int) -> VehicleHistory {
        VehicleHistory(mispar_rechev: 5970065, mispar_manoa: nil, kilometer_test_aharon: km,
                       shinui_mivne_ind: 0, gapam_ind: 0, shnui_zeva_ind: 0, shinui_zmig_ind: 0,
                       rishum_rishon_dt: nil, mkoriut_nm: nil)
    }

    private func owner(_ yearMonth: Int, _ type: String) -> OwnershipRecord {
        OwnershipRecord(mispar_rechev: 5970065, baalut_dt: yearMonth, baalut: type)
    }

    private func mx5(km: Int? = nil, ownership: [OwnershipRecord] = [],
                     prices: [NewCarPrice]? = nil) throws -> LookupResult {
        LookupResult(vehicle: try XCTUnwrap(records(Vehicle.self, "primary_5970065").first),
                     spec: try records(VehicleSpec.self, "specs_5970065").first,
                     mileage: km.map(history), ownership: ownership, recalls: [],
                     prices: prices ?? [price(200_000)])
    }

    func testNoListPriceMeansNoEstimate() throws {
        XCTAssertNil(ValueEstimate.estimate(try mx5(prices: []), now: now))
        XCTAssertNil(ValueEstimate.estimate(try mx5(prices: [price(1), price(2)]), now: now))
    }

    func testPlainCarIsAgeDepreciationOnly() throws {
        let estimate = try XCTUnwrap(ValueEstimate.estimate(try mx5(), now: now))
        XCTAssertTrue(estimate.adjustments.isEmpty)
        XCTAssertEqual(estimate.value, estimate.base)
        // 18.5 years, petrol: 0.88 × 0.935² × 0.87^15.5 ≈ 8.9% of 200,000.
        XCTAssertEqual(Double(estimate.base), 17_800, accuracy: 600)
        // An old car gets the widest range: 30% either way.
        XCTAssertEqual(Double(estimate.range.lowerBound), Double(estimate.value) * 0.70, accuracy: 600)
        XCTAssertEqual(Double(estimate.range.upperBound), Double(estimate.value) * 1.30, accuracy: 600)
        XCTAssertEqual(estimate.base % 500, 0)
    }

    func testTypicalMileageDoesNotMoveTheValue() throws {
        // 19,000 km a year for 18 years sits inside the private range.
        XCTAssertNil(ValueEstimate.mileageAdjustment(try mx5(km: 342_000), now: now))
    }

    func testHighMileageLowersAndIsCapped() throws {
        // 30,000 a year against a 20,000 ceiling: 50% over, 1% per 5% → -10%.
        let high = try XCTUnwrap(ValueEstimate.mileageAdjustment(try mx5(km: 540_000), now: now))
        XCTAssertEqual(high.percent, -10)
        let extreme = try XCTUnwrap(ValueEstimate.mileageAdjustment(try mx5(km: 1_500_000), now: now))
        XCTAssertEqual(extreme.percent, -15)
    }

    func testLowMileageRaisesAndIsCapped() throws {
        // 9,000 a year against an 18,000 floor: 50% under, 1% per 7% → +7%.
        let low = try XCTUnwrap(ValueEstimate.mileageAdjustment(try mx5(km: 162_000), now: now))
        XCTAssertEqual(low.percent, 7)
        let tiny = try XCTUnwrap(ValueEstimate.mileageAdjustment(try mx5(km: 18_000), now: now))
        XCTAssertEqual(tiny.percent, 8)
    }

    func testExtraOwnersLowerTheValue() throws {
        // At 18.5 years five owners are usual (1 + 18 / 4). Seven is two extra.
        let seven = (0..<7).map { owner(201_701 + $0 * 100, "פרטי") }
        let result = try mx5(ownership: seven)
        XCTAssertEqual(ValueEstimate.ownersAdjustment(result, ageYears: 18.5)?.percent, -6)
        // The same seven owners on a two-year-old car: six extra, capped.
        XCTAssertEqual(ValueEstimate.ownersAdjustment(result, ageYears: 2)?.percent, -12)
        // Dealers are not owners.
        let withDealer = try mx5(ownership: [owner(201_701, "פרטי"), owner(201_801, "סוחר")])
        XCTAssertNil(ValueEstimate.ownersAdjustment(withDealer, ageYears: 2))
    }

    func testHeaviestPastUseWins() throws {
        let taxi = try mx5(ownership: [owner(201_701, "ליסינג"), owner(201_901, "מונית")])
        XCTAssertEqual(ValueEstimate.pastUseAdjustment(taxi)?.percent, -30)
        let rental = try mx5(ownership: [owner(201_701, "השכרה"), owner(201_901, "פרטי")])
        XCTAssertEqual(ValueEstimate.pastUseAdjustment(rental)?.percent, -8)
        let leasing = try mx5(ownership: [owner(201_701, "החכר"), owner(201_901, "פרטי")])
        XCTAssertEqual(ValueEstimate.pastUseAdjustment(leasing)?.percent, -5)
        XCTAssertNil(ValueEstimate.pastUseAdjustment(try mx5(ownership: [owner(201_701, "פרטי")])))
    }

    func testAdjustmentsCombineAndReductionIsCapped() throws {
        // Taxi (-30) plus extreme mileage (-15) would be -45; the cap is -40.
        let result = try mx5(km: 1_500_000, ownership: [owner(201_701, "מונית")])
        let estimate = try XCTUnwrap(ValueEstimate.estimate(result, now: now))
        XCTAssertEqual(estimate.totalPercent, -40)
        XCTAssertLessThan(estimate.value, estimate.base)
        XCTAssertEqual(Double(estimate.value), Double(estimate.base) * 0.6, accuracy: 500)
    }

    /// A price cut on the new model counts in full, a rise by half.
    func testPriceOfTheSameModelToday() throws {
        func percent(today: Int?) throws -> Int? {
            var result = try mx5()
            result.currentPrice = today.map(price)
            return ValueEstimate.priceTodayAdjustment(result)?.percent
        }
        XCTAssertNil(try percent(today: nil))
        XCTAssertNil(try percent(today: 200_000))
        XCTAssertEqual(try percent(today: 180_000), -10)
        XCTAssertEqual(try percent(today: 100_000), -25)
        XCTAssertEqual(try percent(today: 216_000), 4)
        XCTAssertEqual(try percent(today: 400_000), 10)
    }

    func testCurrentPriceIsALaterYearStillOnSale() {
        func record(_ year: Int, _ shekels: Int) -> NewCarPrice {
            NewCarPrice(mehir: shekels, shem_yevuan: nil, kinuy_mishari: nil,
                        shnat_yitzur: year, tozeret_cd: nil, degem_cd: nil)
        }
        let records = [record(2022, 156_500), record(2024, 168_500), record(2025, 169_990)]
        XCTAssertEqual(NewCarPrice.current(in: records, afterYear: 2022, now: now)?.mehir, 169_990)
        XCTAssertNil(NewCarPrice.current(in: records, afterYear: 2025, now: now))
        // Off sale since 2024: no price "today".
        XCTAssertNil(NewCarPrice.current(in: Array(records.prefix(2)), afterYear: 2022, now: now))
    }

    func testMakeAdjustment() throws {
        func percent(_ maker: String, _ fuel: String, _ age: Double) throws -> Int? {
            let vehicle = try JSONDecoder().decode(Vehicle.self, from: Data(
                "{\"mispar_rechev\":1,\"tozeret_nm\":\"\(maker)\",\"sug_delek_nm\":\"\(fuel)\"}".utf8))
            return ValueEstimate.makeAdjustment(
                LookupResult(vehicle: vehicle, spec: nil, mileage: nil, ownership: [],
                             recalls: [], prices: []), ageYears: age)?.percent
        }
        XCTAssertEqual(try percent("טויוטה טורקיה", "בנזין", 3), 3)
        XCTAssertEqual(try percent("טויוטה טורקיה", "בנזין", 12), 5)
        XCTAssertNil(try percent("טויוטה יפן", "חשמל", 3))
        XCTAssertEqual(try percent("די אס צרפת", "בנזין", 3), -9)
        XCTAssertEqual(try percent("פיג'ו צרפת", "חשמל", 3), -9)
        XCTAssertNil(try percent("פיג'ו צרפת", "בנזין", 3))
        XCTAssertNil(try percent("קיה ד. קוריאה", "בנזין", 3))
    }
}

extension ValueEstimateTests {
    /// The buyer summary and the estimate must describe the mileage the same way.
    func testVerdictWordingFollowsTheEstimate() throws {
        let now = Date(timeIntervalSince1970: 1_795_392_000)
        func result(km: Int) throws -> LookupResult {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "primary_5970065",
                                                               withExtension: "json"))
            let vehicle = try XCTUnwrap(JSONDecoder().decode(
                DataGovResponse<Vehicle>.self, from: Data(contentsOf: url)).result?.records?.first)
            let history = VehicleHistory(mispar_rechev: 5970065, mispar_manoa: nil,
                                         kilometer_test_aharon: km, shinui_mivne_ind: 0, gapam_ind: 0,
                                         shnui_zeva_ind: 0, shinui_zmig_ind: 0,
                                         rishum_rishon_dt: nil, mkoriut_nm: nil)
            return LookupResult(vehicle: vehicle, spec: nil, mileage: history,
                                ownership: [], recalls: [], prices: [])
        }
        func titles(_ km: Int) throws -> [String] {
            BuyingVerdict.assess(try result(km: km), now: now).goods.map(\.title)
        }
        XCTAssertTrue(try titles(342_000).contains("קילומטראז׳ סביר לגיל הרכב"))      // 19,000 a year
        XCTAssertTrue(try titles(162_000).contains("קילומטראז׳ נמוך מהרגיל לגיל הרכב")) // 9,000 a year
        XCTAssertTrue(try titles(414_000).contains("קילומטראז׳ מעט גבוה מהרגיל"))      // 23,000 a year
    }
}

extension ValueEstimateTests {
    /// Plate 83041504: on the road one month. It used to get no estimate.
    func testCarRegisteredLastMonthStillGetsAnEstimate() throws {
        let vehicle = try JSONDecoder().decode(Vehicle.self, from: Data(
            #"{"mispar_rechev":83041504,"shnat_yitzur":2026,"moed_aliya_lakvish":"2026-10","baalut":"סוחר"}"#.utf8))
        let price = NewCarPrice(mehir: 359_900, shem_yevuan: nil, kinuy_mishari: "C180",
                                shnat_yitzur: 2026, tozeret_cd: 593, degem_cd: 4702)
        let result = LookupResult(vehicle: vehicle, spec: nil, mileage: nil, ownership: [],
                                  recalls: [], prices: [price])
        let now = Date(timeIntervalSince1970: 1_795_392_000) // 2026-11-22
        let estimate = try XCTUnwrap(ValueEstimate.estimate(result, now: now))
        XCTAssertTrue(estimate.adjustments.isEmpty)
        // About 92% of the list price after seven weeks.
        XCTAssertEqual(Double(estimate.value), 359_900 * 0.92, accuracy: 3_000)
    }
}
