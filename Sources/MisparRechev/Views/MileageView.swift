import SwiftUI

/// Last reported mileage.
struct MileageView: View {
    let history: VehicleHistory

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if let km = history.mileageKm {
                InfoRow(label: "קילומטראז׳", value: km,
                        systemImage: "speedometer", monospaced: true)
            } else {
                InfoRow(label: "קילומטראז׳", value: "קילומטראז׳ לא מדווח")
            }
        }
    }
}

#Preview {
    MileageView(history: .preview)
        .padding()
        .background(Theme.Colors.background)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "he_IL"))
}
