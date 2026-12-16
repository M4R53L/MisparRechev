import SwiftUI

/// The car's trim level as a label that can't be missed beside its name.
/// Always present: when the registry has no trim level for a car it says so,
/// instead of leaving the reader to wonder.
struct TrimBadge: View {
    let trim: String?
    var compact = false

    var body: some View {
        Text(verbatim: text)
            .font(compact ? Theme.Typography.captionBold : Theme.Typography.bodyBold)
            .foregroundStyle(trim == nil ? Theme.Colors.textSecondary : Theme.Colors.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 2 : 4)
            .background(
                Capsule().fill((trim == nil ? Theme.Colors.neutral : Theme.Colors.primary).opacity(0.12))
            )
    }

    private var text: String {
        trim.map { "רמת גימור \($0)" } ?? "רמת גימור: \(Vehicle.trimMissing)"
    }
}

#Preview {
    VStack(alignment: .leading) {
        TrimBadge(trim: "ULT HARMONY")
        TrimBadge(trim: nil)
        TrimBadge(trim: "S", compact: true)
    }
    .padding()
    .environment(\.layoutDirection, .rightToLeft)
}
