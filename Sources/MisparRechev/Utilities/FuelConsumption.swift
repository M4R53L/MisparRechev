import Foundation

/// Fuel consumption derived from the manufacturer's CO2 figure.
///
/// No Israeli open dataset publishes consumption, but tailpipe CO2 and fuel
/// burned are tied by chemistry: a litre of petrol yields about 2.32 kg of
/// CO2 and a litre of diesel about 2.64 kg. So L/100 km = CO2 (g/km) divided
/// by 23.2 (petrol) or 26.4 (diesel). It is the type-approval figure, not a
/// measurement of this particular car, and is always labelled as calculated.
///
/// Not computed for electric cars (no tailpipe CO2), plug-in hybrids (their
/// CO2 figure assumes a charged battery and would flatter the result) or LPG.
struct FuelConsumption: Equatable {
    /// Litres per 100 km.
    let combined: Double
    let city: Double?
    let highway: Double?
    /// True when the combined figure comes from the WLTP cycle (newer models);
    /// false for the older NEDC cycle.
    let isWLTP: Bool

    static let petrolGramsPerLitrePer100 = 23.2
    static let dieselGramsPerLitrePer100 = 26.4

    static func estimate(vehicle: Vehicle, spec: VehicleSpec?) -> FuelConsumption? {
        guard let spec, let divisor = divisor(fuel: vehicle.sug_delek_nm, spec: spec) else {
            return nil
        }
        func litres(_ co2: Double?) -> Double? {
            guard let co2, co2 > 0 else { return nil }
            return co2 / divisor
        }
        if let wltp = litres(spec.CO2_WLTP) {
            return FuelConsumption(combined: wltp, city: nil, highway: nil, isWLTP: true)
        }
        guard let nedc = litres(spec.kamut_CO2) else { return nil }
        return FuelConsumption(combined: nedc, city: litres(spec.kamut_CO2_city),
                               highway: litres(spec.kamut_CO2_hway), isWLTP: false)
    }

    private static func divisor(fuel: String?, spec: VehicleSpec) -> Double? {
        guard let fuel = fuel?.trimmingCharacters(in: .whitespacesAndNewlines), !fuel.isEmpty else {
            return nil
        }
        if spec.technologiat_hanaa_nm?.uppercased().contains("PLUG") == true { return nil }
        if fuel.contains("גפ") { return nil }
        if fuel.contains("דיזל") || fuel.contains("סולר") { return dieselGramsPerLitrePer100 }
        if fuel.contains("בנזין") { return petrolGramsPerLitrePer100 }
        return nil
    }

    // MARK: - Display

    /// "14.5 ק״מ לליטר (6.9 ליטר ל־100 ק״מ)".
    static func display(_ litresPer100: Double) -> String {
        let kmPerLitre = 100 / litresPer100
        return "\(format(kmPerLitre)) ק״מ לליטר (\(format(litresPer100)) ליטר ל־100 ק״מ)"
    }

    /// "14.5" — km per litre only, for tight spaces.
    static func kmPerLitre(_ litresPer100: Double) -> String {
        format(100 / litresPer100)
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f", value)
    }
}
