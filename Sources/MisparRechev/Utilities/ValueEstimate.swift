import Foundation

/// The in-app used-car value estimate: the importer's list price, depreciated
/// by age and powertrain, then nudged by what the open data says about this
/// particular car (the model's price today, the make, mileage, number of
/// owners, how it was used).
///
/// Every number here is our own rule of thumb, deliberately simple. It is an
/// estimate, not a price guide, and the UI always says so.
struct ValueEstimate: Equatable {
    struct Adjustment: Identifiable, Equatable {
        let label: String
        /// Whole percent, negative lowers the value.
        let percent: Int
        var id: String { label }

        /// "+2%" / "-7%", wrapped left-to-right so the sign stays in front.
        var percentText: String { "\u{200E}\(percent > 0 ? "+" : "")\(percent)%" }
    }

    /// Value by age alone, before the adjustments.
    let base: Int
    let adjustments: [Adjustment]
    /// Sum of the adjustments after the cap.
    let totalPercent: Int
    /// Estimated price in a private sale: the middle of `range`.
    let value: Int
    /// What the UI shows. Condition, accidents and equipment move a real
    /// price by at least this much, so one exact figure would be false
    /// precision.
    let range: ClosedRange<Int>

    /// All reductions together never take off more than this.
    static let maxReductionPercent = 40
    /// Nil without an unambiguous list price, or for a car off the road. A
    /// car registered this month already gets one: it stops being "new" the
    /// day it is registered (the curve starts at 93% of the list price).
    static func estimate(_ result: LookupResult, now: Date = .now) -> ValueEstimate? {
        let vehicle = result.vehicle
        guard !vehicle.isDeregistered,
              result.prices.count == 1,
              let newPrice = result.prices.first?.mehir, newPrice > 0,
              let age = BuyingVerdict.vehicleAgeYears(result, now: now),
              age >= 0 else { return nil }

        let base = Double(newPrice) * PriceEstimator.depreciationFactor(
            ageYears: age,
            powertrain: PriceEstimator.powertrain(vehicle: vehicle, spec: result.spec))
        let adjustments = [
            priceTodayAdjustment(result),
            makeAdjustment(result, ageYears: age),
            mileageAdjustment(result, now: now),
            ownersAdjustment(result, ageYears: age),
            pastUseAdjustment(result)
        ].compactMap { $0 }

        let total = max(-maxReductionPercent, adjustments.reduce(0) { $0 + $1.percent })
        let value = base * (1 + Double(total) / 100)
        let margin = marginShare(ageYears: age)
        return ValueEstimate(
            base: PriceEstimator.roundedTo500(base),
            adjustments: adjustments,
            totalPercent: total,
            value: PriceEstimator.roundedTo500(value),
            range: PriceEstimator.roundedTo500(value * (1 - margin))
                ... PriceEstimator.roundedTo500(value * (1 + margin)))
    }

    /// Half the width of `range`: 10% for a new car, two points more for every
    /// year on the road, at most 30% (old cars differ most in condition).
    static func marginShare(ageYears: Double) -> Double {
        min(0.30, 0.10 + 0.02 * max(0, ageYears))
    }

    // MARK: - Rules

    /// What the same model costs new today against this car's own list price.
    /// A buyer weighs a used car against a new one, so a cut counts in full
    /// (at most 25%); a rise only by half (at most 10%), since used prices
    /// trail it.
    static func priceTodayAdjustment(_ result: LookupResult) -> Adjustment? {
        guard let then = result.prices.first?.mehir, then > 0,
              let now = result.currentPrice?.mehir, now > 0 else { return nil }
        let change = (Double(now) / Double(then) - 1) * 100
        if change < 0 {
            let percent = max(-25, Int(change.rounded()))
            return percent < 0 ? Adjustment(label: "הדגם נמכר היום כחדש בפחות", percent: percent) : nil
        }
        let percent = min(10, Int((change / 2).rounded()))
        return percent > 0 ? Adjustment(label: "הדגם נמכר היום כחדש ביותר", percent: percent) : nil
    }

    /// Makes that clearly hold or lose value faster than their powertrain's
    /// average: 1% a year of age up, at most 5%, or 3% down, at most 12%. Short on purpose:
    /// only makes several Israeli publications agreed on in 2025-2026.
    static func makeAdjustment(_ result: LookupResult, ageYears: Double) -> Adjustment? {
        guard let slug = result.vehicle.brand?.slug else { return nil }
        let electric = PriceEstimator.powertrain(vehicle: result.vehicle, spec: result.spec) == .electric
        if ["toyota", "suzuki"].contains(slug), !electric {
            let percent = min(5, Int(ageYears.rounded()))
            return percent > 0 ? Adjustment(label: "ביקוש גבוה למותג ביד שנייה", percent: percent) : nil
        }
        if ["ds", "dongfeng"].contains(slug)
            || (electric && ["peugeot", "citroen", "opel"].contains(slug)) {
            let percent = min(12, Int((ageYears * 3).rounded()))
            return percent > 0 ? Adjustment(label: "ביקוש נמוך למותג ביד שנייה", percent: -percent) : nil
        }
        return nil
    }

    /// Mileage against what is typical for this car's own history (private
    /// or fleet years, diesel or not, see `BuyingVerdict.expectedKmPerYear`). 1% off for every 5% above the typical
    /// range, at most 15%. 1% on for every 7% below it, at most 8%.
    static func mileageAdjustment(_ result: LookupResult, now: Date = .now) -> Adjustment? {
        guard let perYear = BuyingVerdict.kmPerYear(result, now: now),
              let expected = BuyingVerdict.expectedKmPerYear(result, now: now) else { return nil }
        let lower = Double(expected.range.lowerBound)
        let upper = Double(expected.range.upperBound)
        let km = Double(perYear)
        if km > upper {
            let percent = min(15, Int(((km - upper) / upper * 100 / 5).rounded()))
            return percent > 0 ? Adjustment(label: "קילומטראז׳ גבוה מהרגיל", percent: -percent) : nil
        }
        if km < lower {
            let percent = min(8, Int(((lower - km) / lower * 100 / 7).rounded()))
            return percent > 0 ? Adjustment(label: "קילומטראז׳ נמוך מהרגיל", percent: percent) : nil
        }
        return nil
    }

    /// 3% off for every owner beyond what is usual at this age, at most 12%.
    /// 2% on for a car of four years or more still with its first private
    /// owner (only when the registry's timeline covers its whole life).
    static func ownersAdjustment(_ result: LookupResult, ageYears: Double) -> Adjustment? {
        let owners = result.ownership.filter { !$0.isDealer }
        guard !owners.isEmpty else { return nil }
        let extra = owners.count - BuyingVerdict.usualOwnerCount(ageYears: ageYears)
        if extra > 0 {
            return Adjustment(label: "מספר ידיים גבוה לגיל הרכב", percent: -min(12, extra * 3))
        }
        let complete = (BuyingVerdict.firstRegistrationYear(result) ?? 0) >= 2017
        if owners.count == 1, complete, ageYears >= 4, owners.first?.ownerType == "פרטי" {
            return Adjustment(label: "יד ראשונה פרטית", percent: 2)
        }
        return nil
    }

    /// How the car was used, past or present. Only the heaviest use counts.
    static func pastUseAdjustment(_ result: LookupResult) -> Adjustment? {
        let types = result.ownership.compactMap(\.ownerType)
            + [result.vehicle.ownershipType].compactMap { $0 }
        func any(_ words: String...) -> Bool {
            types.contains { type in words.contains { type.contains($0) } }
        }
        if any("מונית") { return Adjustment(label: "שימש כמונית", percent: -30) }
        if types.contains(where: BuyingVerdict.isDrivingSchool) {
            return Adjustment(label: "שימש ללימוד נהיגה", percent: -20)
        }
        if any("השכרה") { return Adjustment(label: "היה רכב השכרה", percent: -8) }
        if any("ליסינג", "החכר", "חברה", "ממשלתי") {
            return Adjustment(label: "היה רכב ליסינג או חברה", percent: -5)
        }
        return nil
    }
}
