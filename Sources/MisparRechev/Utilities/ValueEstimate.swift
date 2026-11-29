import Foundation

/// The in-app used-car value estimate: the importer's list price, depreciated
/// by age, then nudged by what the open data says about this particular car
/// (mileage, number of owners, how it was used).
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
    /// Estimated price in a private sale.
    let value: Int

    /// All reductions together never take off more than this.
    static let maxReductionPercent = 40
    /// Nil without an unambiguous list price, or for a car off the road. A
    /// car registered this month already gets one: it stops being "new" the
    /// day it is registered (the curve starts at 92% of the list price).
    static func estimate(_ result: LookupResult, now: Date = .now) -> ValueEstimate? {
        let vehicle = result.vehicle
        guard !vehicle.isDeregistered,
              result.prices.count == 1,
              let newPrice = result.prices.first?.mehir, newPrice > 0,
              let age = BuyingVerdict.vehicleAgeYears(result, now: now),
              age >= 0 else { return nil }

        let base = Double(newPrice) * PriceEstimator.depreciationFactor(ageYears: age)
        let adjustments = [
            mileageAdjustment(result, now: now),
            ownersAdjustment(result, ageYears: age),
            pastUseAdjustment(result)
        ].compactMap { $0 }

        let total = max(-maxReductionPercent, adjustments.reduce(0) { $0 + $1.percent })
        return ValueEstimate(
            base: PriceEstimator.roundedTo500(base),
            adjustments: adjustments,
            totalPercent: total,
            value: PriceEstimator.roundedTo500(base * (1 + Double(total) / 100)))
    }

    // MARK: - Rules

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
