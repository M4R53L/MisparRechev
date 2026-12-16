import SwiftUI

/// The report's three parts as large buttons: an icon, a name, and a short
/// fact that says what waits behind each. The selected one is solid blue, so
/// the row reads as navigation and not as one more grey card.
struct ReportTabBar<Tab: Hashable>: View {
    struct Item {
        let tab: Tab
        let title: String
        let systemImage: String
        let fact: String
    }

    let items: [Item]
    @Binding var selection: Tab

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            ForEach(items, id: \.tab) { button($0) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("חלקי הדוח")
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func button(_ item: Item) -> some View {
        let isSelected = item.tab == selection
        return Button {
            withAnimation(.easeOut(duration: Theme.Motion.durationStandard)) { selection = item.tab }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: item.systemImage)
                        .font(.system(.footnote, weight: .bold))
                    Text(verbatim: item.title)
                        .font(Theme.Typography.headline)
                }
                Text(verbatim: item.fact)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(isSelected ? Theme.Colors.textOnPrimary : Theme.Colors.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isSelected ? Theme.Colors.textOnPrimary : Theme.Colors.primary)
            .padding(.horizontal, Theme.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                    .fill(isSelected ? Theme.Colors.primary : Theme.Colors.surface)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.fact)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
