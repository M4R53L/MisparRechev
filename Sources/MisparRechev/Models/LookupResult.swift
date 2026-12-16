import Foundation

/// Everything a successful lookup returns. Only `vehicle` is required — the
/// optional parts degrade to `nil`/empty when their datasets don't cover the
/// plate, and their fetch failures never break the primary result.
///
/// Codable so `SnapshotStore` can persist whole results for offline viewing.
struct LookupResult: Codable, Equatable {
    let vehicle: Vehicle
    let spec: VehicleSpec?
    let mileage: VehicleHistory?
    let ownership: [OwnershipRecord]
    let recalls: [RecallRecord]
    let prices: [NewCarPrice]
    /// Electric range (km) for EVs / plug-in hybrids (see `ElectricRange`).
    /// Defaulted so pre-existing call sites and stored snapshots keep
    /// working.
    var electricRangeKm: Int? = nil
    /// The test cycle `electricRangeKm` was measured on; nil in snapshots
    /// stored before the field existed, which were all WLTP.
    var electricRangeStandard: ElectricRange.Standard? = nil
    /// Upper end of the range when the car's exact version is unknown;
    /// `electricRangeKm` is then the lower end.
    var electricRangeMaxKm: Int? = nil
    /// The same model's latest list price, when it was still sold new after
    /// this car's year. `prices` stays the car's own year.
    var currentPrice: NewCarPrice? = nil
    /// Disabled-parking permit registered to the plate, when there is one.
    /// Defaulted for the same reason as `electricRangeKm`.
    var disabledPermit: DisabledPermit? = nil

    /// "420", or "436–604" when the version is unknown.
    var electricRangeText: String? {
        electricRangeKm.map { ElectricRange.display(km: $0, maxKm: electricRangeMaxKm) }
    }
}
