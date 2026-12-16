import XCTest
@testable import MisparRechev

/// The depreciation curves and the price formatting.
final class PriceEstimatorTests: XCTestCase {

    private func left(_ age: Double, _ powertrain: PriceEstimator.Powertrain) -> Double {
        PriceEstimator.depreciationFactor(ageYears: age, powertrain: powertrain)
    }

    func testCurveIsContinuousAndFalling() {
        for powertrain in [PriceEstimator.Powertrain.petrol, .hybrid, .plugInHybrid, .electric] {
            XCTAssertEqual(left(0, powertrain), 0.93, accuracy: 0.0001)
            for age in [1.0, 3.0] {
                XCTAssertEqual(left(age - 0.0001, powertrain), left(age, powertrain), accuracy: 0.001)
            }
            let values = stride(from: 0.0, through: 20, by: 0.5).map { left($0, powertrain) }
            XCTAssertEqual(values, values.sorted(by: >))
            XCTAssertEqual(left(60, powertrain), 0.05, accuracy: 0.0001)
        }
    }

    func testElectricCarsLoseValueFastest() {
        XCTAssertGreaterThan(left(3, .petrol), left(3, .hybrid))
        XCTAssertGreaterThan(left(3, .hybrid), left(3, .plugInHybrid))
        XCTAssertGreaterThan(left(3, .plugInHybrid), left(3, .electric))
        XCTAssertEqual(left(3, .petrol), 0.77, accuracy: 0.01)
        XCTAssertEqual(left(3, .electric), 0.63, accuracy: 0.01)
    }

    /// Asking prices of 2014-2016 cars sit at 20-30% of the list price.
    func testTenYearOldCarKeepsAboutAQuarter() {
        XCTAssertEqual(left(10, .petrol), 0.29, accuracy: 0.01)
        XCTAssertEqual(left(12, .petrol), 0.22, accuracy: 0.01)
    }

    func testPowertrainDetection() throws {
        func car(_ fuel: String, _ tech: String) throws -> PriceEstimator.Powertrain {
            PriceEstimator.powertrain(
                vehicle: try JSONDecoder().decode(Vehicle.self, from: Data(
                    "{\"mispar_rechev\":1,\"sug_delek_nm\":\"\(fuel)\"}".utf8)),
                spec: try JSONDecoder().decode(VehicleSpec.self, from: Data(
                    "{\"technologiat_hanaa_nm\":\"\(tech)\"}".utf8)))
        }
        XCTAssertEqual(try car("בנזין", "הנעה רגילה"), .petrol)
        XCTAssertEqual(try car("בנזין", "היברידי רגיל"), .hybrid)
        XCTAssertEqual(try car("חשמל/בנזין", "PLUG IN"), .plugInHybrid)
        XCTAssertEqual(try car("חשמל", "רכב חשמלי"), .electric)
    }

    func testFormattedRangeKeepsLowFigureFirst() {
        XCTAssertEqual(PriceEstimator.formattedRange(82_000...98_000),
                       "\u{2066}82,000–98,000 ₪\u{2069}")
    }

    func testFormattedGroupsThousands() {
        XCTAssertEqual(PriceEstimator.formatted(375_900), "375,900 ₪")
        XCTAssertEqual(PriceEstimator.formatted(500), "500 ₪")
    }
}
