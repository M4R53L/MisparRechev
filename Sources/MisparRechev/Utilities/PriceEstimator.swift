import Foundation

/// Rough current-value estimation from a new-car list price. Deliberately
/// crude — an average depreciation curve, not a professional valuation — and
/// always presented in the UI with a disclaimer.
enum PriceEstimator {
    /// −15% for the first year, −10% per additional year, floored at 5% of the
    /// new price, rounded to the nearest ₪500.
    ///
    /// Returns `nil` for current-year (or future-year) cars, where the list
    /// price itself is the better number. `now` is injectable for tests.
    static func estimatedValue(newPrice: Int, productionYear: Int, now: Date = .now) -> Int? {
        guard newPrice > 0 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
        let age = calendar.component(.year, from: now) - productionYear
        guard age > 0 else { return nil }

        return roundedTo500(Double(newPrice) * depreciationFactor(ageYears: Double(age)))
    }

    /// Share of the new price left after `ageYears` on the road: a straight
    /// line from 92% (just registered) to 85% at one year, then −10% per
    /// year, floored at 5%. Fractional ages are welcome.
    static func depreciationFactor(ageYears: Double) -> Double {
        let age = max(0, ageYears)
        let factor = age < 1 ? 0.92 - 0.07 * age : 0.85 * pow(0.90, age - 1)
        return max(factor, 0.05)
    }

    /// "כ־38,000 ₪" with the amount isolated left-to-right, so the shekel
    /// sign stays on the same side as in `formatted` inside RTL text.
    static func approximate(_ shekels: Int) -> String {
        "כ־\u{2066}\(formatted(shekels))\u{2069}"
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
