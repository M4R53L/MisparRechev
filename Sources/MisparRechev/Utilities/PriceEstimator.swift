import Foundation

/// Rough current-value estimation from a new-car list price. Deliberately
/// crude: average depreciation curves, not a professional valuation, and
/// always presented in the UI with a disclaimer.
enum PriceEstimator {
    /// How the car is powered. It is the strongest open-data signal of how
    /// fast a car loses value, so each has its own curve.
    enum Powertrain {
        case petrol, hybrid, plugInHybrid, electric

        /// Share of the list price left after the first year, the yearly loss
        /// in years two and three, and the yearly loss after that. Our own
        /// round numbers, set to land inside the spread of used prices the
        /// Israeli press reported in 2025-2026; not a guide's table. The
        /// later petrol rate was fitted to 42 asking prices of 2008-2019 cars
        /// (December 2026, 5% taken off for haggling). 9-10% a year, a common
        /// rule of thumb, left ten-year-old cars 45% too expensive. There were
        /// no old electric or plug-in cars to fit: theirs is an assumption.
        fileprivate var curve: (firstYear: Double, early: Double, late: Double) {
            switch self {
            case .petrol:       return (0.88, 0.065, 0.13)
            case .hybrid:       return (0.83, 0.06, 0.13)
            case .plugInHybrid: return (0.84, 0.09, 0.14)
            case .electric:     return (0.80, 0.11, 0.14)
            }
        }
    }

    static func powertrain(vehicle: Vehicle, spec: VehicleSpec?) -> Powertrain {
        switch ElectricRange.kind(vehicle: vehicle, spec: spec) {
        case .battery: return .electric
        case .plugInHybrid: return .plugInHybrid
        case nil: break
        }
        let hybrid = spec?.technologiat_hanaa_nm?.contains("היבריד") == true
            || vehicle.sug_delek_nm?.contains("חשמל/") == true
        return hybrid ? .hybrid : .petrol
    }

    /// Share of the new price left after `ageYears` on the road. A car loses
    /// 7% the day it is registered, slides to the first-year figure, then
    /// loses a fixed share a year. Floored at 5%; fractional ages welcome.
    static func depreciationFactor(ageYears: Double, powertrain: Powertrain) -> Double {
        let age = max(0, ageYears)
        let curve = powertrain.curve
        let factor: Double
        if age < 1 {
            factor = 0.93 - (0.93 - curve.firstYear) * age
        } else {
            factor = curve.firstYear
                * pow(1 - curve.early, min(age, 3) - 1)
                * pow(1 - curve.late, max(0, age - 3))
        }
        return max(factor, 0.05)
    }

    /// "82,000–98,000 ₪", isolated left-to-right so the low figure stays
    /// first inside Hebrew text.
    static func formattedRange(_ range: ClosedRange<Int>) -> String {
        let low = formatted(range.lowerBound).replacingOccurrences(of: " ₪", with: "")
        return "\u{2066}\(low)–\(formatted(range.upperBound))\u{2069}"
    }

    static func roundedTo500(_ value: Double) -> Int {
        Int((value / 500).rounded() * 500)
    }

    /// "375,900 ₪" — decimal-grouped shekel amount for display and share text.
    static func formatted(_ shekels: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "he_IL")
        let number = formatter.string(from: NSNumber(value: shekels)) ?? String(shekels)
        return "\(number) ₪"
    }
}
