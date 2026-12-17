import XCTest
@testable import MisparRechev

final class BuyingVerdictTests: XCTestCase {

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private func records<T: Decodable>(_ type: T.Type, _ name: String) throws -> [T] {
        try XCTUnwrap(JSONDecoder().decode(DataGovResponse<T>.self, from: fixture(name)).result?.records)
    }

    /// 2026-11-22, a date at which the MX-5 fixture's test (2027-05-24) is valid.
    private let now = Date(timeIntervalSince1970: 1_795_392_000)

    private func mx5(mileage: VehicleHistory? = nil, ownership: [OwnershipRecord] = [],
                     recalls: [RecallRecord] = []) throws -> LookupResult {
        LookupResult(vehicle: try XCTUnwrap(records(Vehicle.self, "primary_5970065").first),
                     spec: try records(VehicleSpec.self, "specs_5970065").first,
                     mileage: mileage, ownership: ownership, recalls: recalls, prices: [])
    }

    func testCleanCarHasNoFlagsAndSaysSo() throws {
        let verdict = BuyingVerdict.assess(try mx5(), now: now)
        XCTAssertEqual(verdict.worst, .good)
        XCTAssertNil(verdict.shortSummary)
        XCTAssertEqual(verdict.headline, "לא מצאנו נורות אדומות במאגר")
        XCTAssertTrue(verdict.goods.contains { $0.title == "אין ריקולים פתוחים" })
        XCTAssertTrue(verdict.goods.contains { $0.title == "הטסט בתוקף" })
    }

    func testOpenRecallIsAWarningAndSortsFirst() throws {
        let recall = try XCTUnwrap(records(RecallRecord.self, "recall_5569379").first)
        let verdict = BuyingVerdict.assess(try mx5(recalls: [recall]), now: now)
        XCTAssertEqual(verdict.worst, .warning)
        XCTAssertEqual(verdict.findings.first?.title, "יש ריקול שלא טופל")
        XCTAssertEqual(verdict.shortSummary, "אזהרה אחת")
    }

    func testExpiredAndExpiringTest() throws {
        let result = try mx5()
        let afterExpiry = try XCTUnwrap(PlateDates.parse("2027-06-10"))
        XCTAssertTrue(BuyingVerdict.assess(result, now: afterExpiry).warnings
            .contains { $0.title == "אין טסט בתוקף" })
        let monthBefore = try XCTUnwrap(PlateDates.parse("2027-04-24"))
        XCTAssertTrue(BuyingVerdict.assess(result, now: monthBefore).attentions
            .contains { $0.title.hasPrefix("הטסט נגמר בעוד") })
    }

    func testReportedChangesFromHistoryFixture() throws {
        // The history fixture reports a structural change and a tyre change.
        let history = try XCTUnwrap(records(VehicleHistory.self, "history_5970065").first)
        let verdict = BuyingVerdict.assess(try mx5(mileage: history), now: now)
        XCTAssertTrue(verdict.warnings.contains { $0.title == "נרשם שינוי במבנה הרכב" })
        XCTAssertTrue(verdict.attentions.contains { $0.title == "נרשם שינוי במידת הצמיגים" })
    }

    func testMileagePerYearUsesFirstRegistrationToLastTest() throws {
        // MX-5: on the road 2008-05, last test 2026-05-24 → 18 years.
        let history = VehicleHistory(mispar_rechev: 5970065, mispar_manoa: nil,
                                     kilometer_test_aharon: 540_000, shinui_mivne_ind: 0,
                                     gapam_ind: 0, shnui_zeva_ind: 0, shinui_zmig_ind: 0,
                                     rishum_rishon_dt: nil, mkoriut_nm: nil)
        let result = try mx5(mileage: history)
        let perYear = try XCTUnwrap(BuyingVerdict.kmPerYear(result, now: now))
        XCTAssertEqual(Double(perYear), 30_000, accuracy: 300)
        XCTAssertTrue(BuyingVerdict.assess(result, now: now).attentions
            .contains { $0.title == "הרבה קילומטרים לגיל הרכב" })
    }

    func testFleetOwnershipAndManyOwners() throws {
        func record(_ date: Int, _ type: String) -> OwnershipRecord {
            OwnershipRecord(mispar_rechev: 5970065, baalut_dt: date, baalut: type)
        }
        let verdict = BuyingVerdict.assess(
            try mx5(ownership: [record(201701, "ליסינג"), record(202001, "סוחר"),
                                record(202002, "פרטי"), record(202301, "פרטי")]), now: now)
        XCTAssertTrue(verdict.attentions.contains { $0.title == "הרכב היה רשום כליסינג" })
        // 4 records but the dealer is not a hand → 3 owners, shown green.
        XCTAssertFalse(verdict.attentions.contains { $0.title.hasSuffix("ידיים מאז 2017") })
        XCTAssertTrue(verdict.goods.contains { $0.title == "3 ידיים מאז 2017" })
        let many = BuyingVerdict.assess(
            try mx5(ownership: [record(201701, "ליסינג"), record(201901, "פרטי"),
                                record(202101, "פרטי"), record(202301, "סוחר"),
                                record(202401, "פרטי")]), now: now)
        XCTAssertTrue(many.attentions.contains { $0.title == "4 ידיים מאז 2017" })
        // A dealer in between is normal and is not flagged by itself.
        let dealerOnly = BuyingVerdict.assess(
            try mx5(ownership: [record(201701, "פרטי"), record(202001, "סוחר"),
                                record(202002, "פרטי")]), now: now)
        XCTAssertFalse(dealerOnly.attentions.contains { $0.title.hasPrefix("הרכב היה רשום כ") })
    }

    func testOwnerCountGetsItsOwnRowEvenWhenGood() throws {
        func record(_ date: Int, _ type: String) -> OwnershipRecord {
            OwnershipRecord(mispar_rechev: 5970065, baalut_dt: date, baalut: type)
        }
        let verdict = BuyingVerdict.assess(
            try mx5(ownership: [record(201701, "פרטי"), record(202001, "סוחר"),
                                record(202002, "פרטי")]), now: now)
        let row = try XCTUnwrap(verdict.rows.first { $0.title == "2 ידיים מאז 2017" })
        XCTAssertEqual(row.severity, .good)
        XCTAssertTrue(row.detail.contains("סוחר"))
        XCTAssertFalse(verdict.foldedGoods.contains { $0.title == "2 ידיים מאז 2017" })
        XCTAssertTrue(verdict.foldedGoods.contains { $0.title == "הטסט בתוקף" })
    }

    func testHandsTitle() {
        XCTAssertEqual(BuyingVerdict.handsTitle(1, complete: true), "יד ראשונה")
        XCTAssertEqual(BuyingVerdict.handsTitle(3, complete: true), "יד שלישית")
        XCTAssertEqual(BuyingVerdict.handsTitle(7, complete: true), "יד 7")
        XCTAssertEqual(BuyingVerdict.handsTitle(1, complete: false), "יד אחת מאז 2017")
        XCTAssertEqual(BuyingVerdict.handsTitle(2, complete: false), "2 ידיים מאז 2017")
    }

    func testDealerPeriodsAreNotCountedAsHands() {
        // Real timeline of 64986301: החכר, פרטי, 3× סוחר, פרטי → 3 hands.
        let ownership = [(201910, "החכר"), (202002, "פרטי"), (202501, "סוחר"),
                         (202501, "סוחר"), (202502, "סוחר"), (202505, "פרטי")]
            .map { OwnershipRecord(mispar_rechev: 64986301, baalut_dt: $0.0, baalut: $0.1) }
        XCTAssertEqual(ownership.ownerCount, 3)
    }

    func testFleetCarIsMeasuredAgainstFleetMileage() throws {
        // MX-5 over 18 years: 27,000 km/yr. High for a private car (flag
        // above 25,000). Leased from 2017 (~9 of 18 years) → benchmark
        // 21,500 to 25,000, flag above 31,250 → 27,000 is fine.
        let history = VehicleHistory(mispar_rechev: 5970065, mispar_manoa: nil,
                                     kilometer_test_aharon: 486_000, shinui_mivne_ind: 0,
                                     gapam_ind: 0, shnui_zeva_ind: 0, shinui_zmig_ind: 0,
                                     rishum_rishon_dt: nil, mkoriut_nm: nil)
        let privateCar = BuyingVerdict.assess(try mx5(mileage: history), now: now)
        XCTAssertTrue(privateCar.attentions.contains { $0.title == "הרבה קילומטרים לגיל הרכב" })
        let leased = BuyingVerdict.assess(
            try mx5(mileage: history,
                    ownership: [OwnershipRecord(mispar_rechev: 5970065, baalut_dt: 201701,
                                                baalut: "ליסינג")]), now: now)
        // Not flagged, but 8% over the range top: worded like the estimate.
        XCTAssertTrue(leased.goods.contains { $0.title == "קצת יותר קילומטרים מהרגיל" })
        XCTAssertFalse(leased.attentions.contains { $0.title == "הרבה קילומטרים לגיל הרכב" })
    }

    func testExpectedMileageIsWeightedByFleetTime() throws {
        // MX-5: on the road 2008-05, last test 2026-05 → ~18 years.
        func record(_ date: Int, _ type: String) -> OwnershipRecord {
            OwnershipRecord(mispar_rechev: 5970065, baalut_dt: date, baalut: type)
        }
        let none = try XCTUnwrap(BuyingVerdict.expectedKmPerYear(try mx5(), now: now))
        XCTAssertEqual(none.range, 18_000...20_000)
        XCTAssertEqual(none.fleetYears, 0)

        // Leased for ~9 of 18 years (2017-05 → 2026-05) → halfway between.
        let half = try XCTUnwrap(BuyingVerdict.expectedKmPerYear(
            try mx5(ownership: [record(201705, "ליסינג")]), now: now))
        XCTAssertEqual(half.fleetYears, 9, accuracy: 0.1)
        XCTAssertEqual(half.range, 21_500...25_000)

        // Leasing 2017-05 → 2020-05, then dealer and private: ~3 fleet years.
        let partial = try XCTUnwrap(BuyingVerdict.expectedKmPerYear(
            try mx5(ownership: [record(201705, "ליסינג"), record(202005, "סוחר"),
                                record(202006, "פרטי")]), now: now))
        XCTAssertEqual(partial.fleetYears, 3, accuracy: 0.1)
        XCTAssertEqual(partial.range, 19_000...21_500)
    }

    func testDeregisteredCarLeadsWithThat() throws {
        let vehicle = try XCTUnwrap(records(Vehicle.self, "deregistered_1442562").first)
        let verdict = BuyingVerdict.assess(
            LookupResult(vehicle: vehicle, spec: nil, mileage: nil, ownership: [],
                         recalls: [], prices: []), now: now)
        XCTAssertEqual(verdict.findings.first?.title, "הרכב ירד מהכביש")
    }
}

final class FuelConsumptionTests: XCTestCase {

    private func records<T: Decodable>(_ type: T.Type, _ name: String) throws -> [T] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try XCTUnwrap(JSONDecoder().decode(DataGovResponse<T>.self,
                                                  from: Data(contentsOf: url)).result?.records)
    }

    func testPetrolFromNEDCFigure() throws {
        // MX-5 2008: 181 g/km petrol → 181 / 23.2 = 7.8 L/100km.
        let vehicle = try XCTUnwrap(records(Vehicle.self, "primary_5970065").first)
        let spec = try XCTUnwrap(records(VehicleSpec.self, "specs_5970065").first)
        let fuel = try XCTUnwrap(FuelConsumption.estimate(vehicle: vehicle, spec: spec))
        XCTAssertEqual(fuel.combined, 7.8, accuracy: 0.05)
        XCTAssertFalse(fuel.isWLTP)
        XCTAssertEqual(FuelConsumption.display(fuel.combined),
                       "12.8 ק״מ לליטר (7.8 ליטר ל־100 ק״מ)")
    }

    func testPlugInHybridIsNotEstimated() throws {
        // C300e: its 36 g/km WLTP figure assumes a charged battery.
        let vehicle = try XCTUnwrap(records(Vehicle.self, "primary_77720101").first)
        let spec = try XCTUnwrap(records(VehicleSpec.self, "specs_77720101").first)
        XCTAssertNil(FuelConsumption.estimate(vehicle: vehicle, spec: spec))
    }

    func testNoSpecNoEstimate() throws {
        let vehicle = try XCTUnwrap(records(Vehicle.self, "primary_5970065").first)
        XCTAssertNil(FuelConsumption.estimate(vehicle: vehicle, spec: nil))
    }
}

final class DisabledPermitAndLotTests: XCTestCase {

    func testDecodesSpacedUppercaseFields() throws {
        let json = #"{"success":true,"result":{"records":[{"_id":130,"MISPAR RECHEV":1005937,"TAARICH HAFAKAT TAG":20260924,"SUG TAV":2}]}}"#
        let permit = try XCTUnwrap(JSONDecoder().decode(
            DataGovResponse<DisabledPermit>.self, from: Data(json.utf8)).result?.records?.first)
        XCTAssertEqual(permit.plate, 1005937)
        XCTAssertEqual(permit.issuedOnString, "2026-09-24")
        XCTAssertEqual(PlateDates.displayDate(permit.issuedOnString), "24 בספטמבר 2026")
    }

    func testPermitURLFiltersOnSpacedField() throws {
        let url = DataGovEndpoint.disabledPermitSearchURL(plate: 1005937)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "filters" }?.value, #"{"MISPAR RECHEV":"1005937"}"#)
        XCTAssertEqual(items.first { $0.name == "resource_id" }?.value,
                       DataGovEndpoint.disabledPermitResourceID)
    }

    func testSnapshotsWithoutPermitStillDecode() throws {
        // A LookupResult stored before the permit field existed.
        let old = #"{"vehicle":{"mispar_rechev":5970065},"ownership":[],"recalls":[],"prices":[]}"#
        let result = try JSONDecoder().decode(LookupResult.self, from: Data(old.utf8))
        XCTAssertNil(result.disabledPermit)
    }

    func testLotStoreAddsToTopWithoutDuplicates() {
        var lot = LotStore().adding(plate: 1).adding(plate: 2).adding(plate: 1)
        XCTAssertEqual(lot.entries.map(\.plate), [2, 1])
        lot = lot.removing(plate: 2)
        XCTAssertEqual(lot.entries.map(\.plate), [1])
        XCTAssertTrue(lot.clearing().entries.isEmpty)
    }

    func testLotStoreIsCapped() {
        var lot = LotStore()
        for plate in 1...(LotStore.maxEntries + 5) { lot = lot.adding(plate: plate) }
        XCTAssertEqual(lot.entries.count, LotStore.maxEntries)
        XCTAssertEqual(lot.entries.first?.plate, LotStore.maxEntries + 5)
    }
}

extension BuyingVerdictTests {
    func testUsualOwnerCountGrowsWithAge() {
        XCTAssertEqual(BuyingVerdict.usualOwnerCount(ageYears: 2), 1)
        XCTAssertEqual(BuyingVerdict.usualOwnerCount(ageYears: 4), 2)
        XCTAssertEqual(BuyingVerdict.usualOwnerCount(ageYears: 18.5), 5)
        XCTAssertEqual(BuyingVerdict.usualOwnerCount(ageYears: nil), 1)
    }
}
