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
        // 18.5 years: 0.85 × 0.9^17.5 ≈ 13.4% of 200,000.
        XCTAssertEqual(Double(estimate.base), 26_800, accuracy: 600)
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

    func testDepreciationCurveIsContinuousAtOneYear() {
        XCTAssertEqual(PriceEstimator.depreciationFactor(ageYears: 0), 0.92, accuracy: 0.0001)
        XCTAssertEqual(PriceEstimator.depreciationFactor(ageYears: 1), 0.85, accuracy: 0.0001)
        XCTAssertEqual(PriceEstimator.depreciationFactor(ageYears: 0.5), 0.885, accuracy: 0.0001)
        XCTAssertEqual(PriceEstimator.depreciationFactor(ageYears: 60), 0.05, accuracy: 0.0001)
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
        // About 91% of the list price after seven weeks.
        XCTAssertEqual(Double(estimate.value), 359_900 * 0.91, accuracy: 3_000)
    }
}
