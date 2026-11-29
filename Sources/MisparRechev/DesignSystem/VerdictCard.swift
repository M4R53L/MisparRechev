import SwiftUI

extension BuyingVerdict.Severity {
    var color: Color {
        switch self {
        case .warning:   return Theme.Colors.danger
        case .attention: return Theme.Colors.warning
        case .good:      return Theme.Colors.success
        }
    }

    var systemImage: String {
        switch self {
        case .warning:   return "exclamationmark.octagon.fill"
        case .attention: return "questionmark.circle.fill"
        case .good:      return "checkmark.circle.fill"
        }
    }
}

/// "סיכום לקונה": the verdict headline, each thing to clarify with what to do
/// about it, the things that look fine on one line, and what the data cannot see.
struct VerdictCard: View {
    let verdict: BuyingVerdict

    var body: some View {
        InfoCard(title: "סיכום לקונה", systemImage: "checklist") {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: verdict.worst.systemImage)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(verdict.worst.color)
                    .accessibilityHidden(true)
                Text(verdict.headline)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(verdict.rows) { finding in
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    Image(systemName: finding.severity.systemImage)
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(finding.severity.color)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.title)
                            .font(Theme.Typography.bodyBold)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if !finding.detail.isEmpty {
                            Text(finding.detail)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }

            if !verdict.foldedGoods.isEmpty {
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    Image(systemName: BuyingVerdict.Severity.good.systemImage)
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(Theme.Colors.success)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    Text(verbatim: verdict.foldedGoods.map(\.title).joined(separator: ", "))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(BuyingVerdict.limits)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    ScrollView {
        VerdictCard(verdict: BuyingVerdict.assess(
            LookupResult(vehicle: .preview, spec: .preview, mileage: .preview,
                         ownership: [], recalls: [.preview], prices: [])))
            .padding()
    }
    .background(Theme.Colors.background)
    .environment(\.layoutDirection, .rightToLeft)
}
