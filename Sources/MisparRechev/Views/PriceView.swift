import SwiftUI
import UIKit

/// "מחירון" card: official importer list price for the model as new, a rough
/// current-value estimate (clearly disclaimed) that the user can overwrite with
/// a real valuation, the importer name, and a link out to Levi Yitzhak for an
/// authoritative used-car valuation.
struct PriceView: View {
    let result: LookupResult
    /// Manually entered current value (persisted by the caller). `nil` → show
    /// the automatic estimate.
    @Binding var manualValue: Int?

    @State private var isEditing = false
    @State private var draft = ""

    private var prices: [NewCarPrice] { result.prices }
    private var estimate: ValueEstimate? { ValueEstimate.estimate(result) }

    var body: some View {
        InfoCard(title: "מחירון", systemImage: "shekelsign.circle.fill") {
            if prices.count == 1, let listPrice = prices.first?.mehir, listPrice > 0 {
                priceRow(value: PriceEstimator.formatted(listPrice)) {
                    Text(verbatim: "מחיר מחירון כחדש (\(result.vehicle.year ?? "יבואן"))")
                }
            }
            if let today = result.currentPrice?.mehir {
                InfoRow(label: "אותו דגם כחדש היום",
                        value: PriceEstimator.formatted(today),
                        monospaced: true)
            }
            if let value = displayedText {
                priceRow(value: value) {
                    if manualValue == nil {
                        HStack(spacing: 5) {
                            Text(verbatim: "שווי")
                            estimateTag
                            Text(verbatim: "כיום")
                        }
                    } else {
                        Text(verbatim: "שווי מעודכן (הוזן ידנית)")
                    }
                }
                if manualValue == nil {
                    estimateExplanation
                } else {
                    Text("הוזן ידנית על־פי מחירון חיצוני. מופיע גם בשיתוף ובדוח ה־PDF")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }

            editControls

            if prices.count == 1, let importer = prices.first?.importer {
                InfoRow(label: "יבואן", value: importer)
            }

            if displayedValue != nil {
                negotiationTips
            }

            leviYitzhakLink
                .padding(.top, Theme.Spacing.s)
        }
        .alert("עדכון שווי הרכב", isPresented: $isEditing) {
            TextField("שווי בשקלים", text: $draft)
                .keyboardType(.numberPad)
            Button("שמירה") { commitDraft() }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("הזן את השווי שמצאת במחירון (לוי יצחק). השווי יישמר לרכב זה ויופיע בדוח ה־PDF ובשיתוף.")
        }
        // Pre-select the current value so typing replaces it instead of
        // appending. SwiftUI's alert TextField has no selection API on iOS 17,
        // but it is backed by a UITextField; gated on `isEditing` so no other
        // field in the app is affected.
        .onReceive(NotificationCenter.default.publisher(
            for: UITextField.textDidBeginEditingNotification)) { note in
            guard isEditing, let field = note.object as? UITextField else { return }
            // Selection set synchronously is overwritten when the field places
            // its caret; defer one runloop turn.
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }

    // MARK: - Headline prices

    /// The card's two main figures, louder than its other rows. The value
    /// drops under its label when they don't fit side by side.
    private func priceRow<Label: View>(value: String, @ViewBuilder label: () -> Label) -> some View {
        let label = label()
            .font(Theme.Typography.bodyBold)
            .foregroundStyle(Theme.Colors.textPrimary)
        let figure = Text(verbatim: value)
            .font(Theme.Typography.figure)
            .foregroundStyle(Theme.Colors.textPrimary)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                label.lineLimit(1)
                Spacer(minLength: Theme.Spacing.s)
                figure.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                figure
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// "מוערך" as a solid tag: nobody should take the figure for a quote.
    private var estimateTag: some View {
        Text(verbatim: "מוערך")
            .foregroundStyle(Theme.Colors.textOnPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.Colors.primary))
    }

    // MARK: - Breakdown and tips

    /// "What moved the estimate": the age-only value, then each adjustment.
    private func breakdown(_ estimate: ValueEstimate) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            breakdownLine("לפי גיל וסוג הנעה בלבד", PriceEstimator.formatted(estimate.base))
            ForEach(estimate.adjustments) { adjustment in
                breakdownLine(adjustment.label, adjustment.percentText)
            }
        }
        .padding(Theme.Spacing.m)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                .fill(Theme.Colors.background)
        )
        .accessibilityElement(children: .combine)
    }

    private func breakdownLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(verbatim: label)
            Spacer(minLength: Theme.Spacing.s)
            Text(verbatim: value).monospacedDigit()
        }
        .font(Theme.Typography.caption)
        .foregroundStyle(Theme.Colors.textSecondary)
    }

    /// The estimate's caveat stays visible in one line; what moved the
    /// number and the full disclaimer open on demand.
    private var estimateExplanation: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if let estimate, !estimate.adjustments.isEmpty {
                    breakdown(estimate)
                }
                Text("האומדן מבוסס על גיל הרכב, סוג ההנעה, מחיר הדגם כחדש, הקילומטראז׳ וההיסטוריה שבמאגר. מצב הרכב ותאונות אינם ידועים לנו.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, Theme.Spacing.s)
        } label: {
            Text("אומדן בלבד, אינו תחליף למחירון מקצועי")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.leading)
        }
        .tint(Theme.Colors.primary)
    }

    static let tips = [
        "רכב שעבר תאונה שווה פחות גם אחרי תיקון טוב. בקשו דוח ממכון בדיקה והורידו מהמחיר בהתאם.",
        "מחיר המחירון של היבואן לא כולל אגרת רישוי ראשונה, ורכב חדש מאבד מערכו כבר בחודשים הראשונים."
    ]

    private var negotiationTips: some View {
        DisclosureGroup("טיפים למשא ומתן") {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(Self.tips, id: \.self) { tip in
                    Text(verbatim: tip)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, Theme.Spacing.s)
        }
        .font(Theme.Typography.captionBold)
        .tint(Theme.Colors.primary)
    }

    // MARK: - Editing

    private var editControls: some View {
        HStack(spacing: Theme.Spacing.l) {
            Button {
                draft = displayedValue.map(String.init) ?? ""
                isEditing = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.and.pencil")
                    Text(displayedValue == nil ? "הזנת שווי מהמחירון" : "עריכת השווי")
                }
            }
            .accessibilityLabel("עריכת שווי הרכב")

            if manualValue != nil {
                Button {
                    manualValue = nil
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                        Text("חזרה לאומדן")
                    }
                }
                .accessibilityLabel("איפוס לאומדן האוטומטי")
            }

            Spacer(minLength: 0)
        }
        .font(Theme.Typography.captionBold)
        .foregroundStyle(Theme.Colors.primary)
        .padding(.top, 2)
    }

    /// Digits only — Hebrew keyboards and pasted text may bring separators.
    private func commitDraft() {
        let digits = draft.filter(\.isNumber)
        manualValue = Int(digits).flatMap { $0 > 0 ? $0 : nil }
    }

    // MARK: - Values

    /// The manual value when set, else the automatic estimate.
    private var displayedValue: Int? {
        manualValue ?? estimatedValue
    }

    /// A range for the estimate, one figure for a value typed in by hand.
    private var displayedText: String? {
        manualValue.map(PriceEstimator.formatted)
            ?? estimate.map { PriceEstimator.formattedRange($0.range) }
    }

    private var estimatedValue: Int? { estimate?.value }

    // MARK: - Levi Yitzhak link

    /// The Levi Yitzhak app has no universal links or published URL scheme
    /// (verified), so deep-linking straight into it isn't possible. Its App
    /// Store page is the reliable route: opens in the App Store app, which
    /// shows "פתח" when the app is installed and installs it otherwise.
    private static let leviYitzhakAppURL =
        URL(string: "https://apps.apple.com/il/app/id1478184705")!

    private var leviYitzhakLink: some View {
        Link(destination: Self.leviYitzhakAppURL) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "arrow.up.forward.app")
                Text("בדיקת שווי מדויק במחירון לוי יצחק")
            }
            .font(Theme.Typography.captionBold)
            .foregroundStyle(Theme.Colors.primary)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                    .fill(Theme.Colors.primary.opacity(0.12))
            )
        }
        .accessibilityLabel("פתיחת אפליקציית מחירון לוי יצחק")
    }
}

#Preview {
    @Previewable @State var manualValue: Int? = nil
    PriceView(result: LookupResult(vehicle: .preview, spec: .preview, mileage: .preview,
                                   ownership: [], recalls: [], prices: [.preview]),
              manualValue: $manualValue)
        .padding()
        .background(Theme.Colors.background)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "he_IL"))
}
