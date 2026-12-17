import SwiftUI
import VisionKit

/// Lot mode: at a dealer or a car market, scan one plate after another
/// without leaving the camera. Each car joins a shortlist and fills in with
/// its make, model and verdict; pick two to compare, or open any full report.
struct LotModeView: View {
    @Bindable var viewModel: SearchViewModel
    @Environment(\.dismiss) private var dismiss

    private enum RowState: Equatable {
        case loading
        case loaded(LookupResult)
        case failed(VehicleError)
    }

    private struct ComparePair: Identifiable {
        let a: Int
        let b: Int
        var id: String { "\(a)-\(b)" }
    }

    @State private var rows: [Int: RowState] = [:]
    @State private var selection: [Int] = []
    @State private var comparePair: ComparePair?
    @State private var manualPlate = ""
    @State private var notice: String?
    @State private var isCameraUnavailable = false
    @State private var isConfirmingClear = false

    private var canScan: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
            && !isCameraUnavailable
    }

    private var manualPlateValue: Int? {
        (6...8).contains(manualPlate.count) ? Int(manualPlate) : nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if canScan { camera }
                list
            }
            .background(Theme.Colors.background.ignoresSafeArea())
            .navigationTitle("סריקה במגרש")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button("ניקוי", role: .destructive) { isConfirmingClear = true }
                        .disabled(viewModel.lot.entries.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) { compareBar }
            .confirmationDialog("למחוק את כל הרשימה?", isPresented: $isConfirmingClear,
                                titleVisibility: .visible) {
                Button("מחיקת הרשימה", role: .destructive) {
                    viewModel.clearLot()
                    rows = [:]
                    selection = []
                }
                Button("ביטול", role: .cancel) {}
            }
            .sheet(item: $comparePair) { pair in
                CompareView(plateA: pair.a, plateB: pair.b,
                            initialA: loadedResult(pair.a))
            }
            .task {
                for entry in viewModel.lot.entries where rows[entry.plate] == nil {
                    load(entry.plate)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "he_IL"))
    }

    // MARK: - Camera

    private var camera: some View {
        DataScannerRepresentable(
            onPlateFound: { digits in
                if let plate = Int(digits) { add(plate) }
            },
            onCandidate: { _ in },
            onUnavailable: { isCameraUnavailable = true },
            continuous: true
        )
        .overlay { PlateViewfinderOverlay() }
        .overlay(alignment: .bottom) {
            Text(verbatim: notice ?? "כוונו ללוחית. כל רכב שסרקתם נכנס לרשימה.")
                .font(Theme.Typography.captionBold)
                .foregroundStyle(.white)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .background(Capsule().fill(.black.opacity(0.6)))
                .padding(.bottom, Theme.Spacing.s)
                .animation(.easeOut(duration: 0.2), value: notice)
        }
        .frame(height: 230)
        .clipped()
    }

    // MARK: - List

    private var list: some View {
        List {
            Section {
                HStack(spacing: Theme.Spacing.m) {
                    TextField("או הקלידו מספר רכב", text: $manualPlate)
                        .keyboardType(.numberPad)
                        .onChange(of: manualPlate) { _, value in
                            let digits = String(value.filter(\.isNumber).prefix(8))
                            if digits != value { manualPlate = digits }
                        }
                    Button("הוספה") {
                        if let plate = manualPlateValue {
                            add(plate)
                            manualPlate = ""
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(manualPlateValue == nil)
                }
            }

            if viewModel.lot.entries.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text("עוד אין רכבים ברשימה")
                            .font(Theme.Typography.headline)
                        Text(canScan
                             ? "סרקו לוחית או הקלידו מספר. כל רכב ייכנס לכאן עם סיכום קצר, ותוכלו להשוות בין שניים."
                             : "הקלידו מספר רכב. כל רכב ייכנס לכאן עם סיכום קצר, ותוכלו להשוות בין שניים.")
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .padding(.vertical, Theme.Spacing.xs)
                }
            } else {
                Section {
                    ForEach(viewModel.lot.entries) { entry in
                        row(entry.plate)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    remove(entry.plate)
                                } label: { Label("הסרה", systemImage: "trash") }
                            }
                    }
                } header: {
                    Text("\(viewModel.lot.entries.count) רכבים ברשימה")
                } footer: {
                    Text("לחצו על רכב לדוח המלא. סמנו שניים כדי להשוות.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder
    private func row(_ plate: Int) -> some View {
        let state = rows[plate] ?? .loading
        HStack(spacing: Theme.Spacing.m) {
            Button {
                toggle(plate)
            } label: {
                Image(systemName: selection.contains(plate) ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title3))
                    .foregroundStyle(selection.contains(plate)
                                     ? Theme.Colors.primary : Theme.Colors.textTertiary)
            }
            .buttonStyle(.plain)
            .disabled(loadedResult(plate) == nil)
            .accessibilityLabel(selection.contains(plate) ? "הסרה מההשוואה" : "בחירה להשוואה")

            Button {
                open(plate)
            } label: {
                HStack(spacing: Theme.Spacing.m) {
                    switch state {
                    case .loading:
                        ProgressView().frame(width: 40, height: 40)
                        Text("טוען…")
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    case .failed(let error):
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(Theme.Colors.neutral)
                            .frame(width: 40, height: 40)
                        Text(verbatim: failureText(error))
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    case .loaded(let result):
                        BrandLogo(brand: result.vehicle.brand,
                                  fallbackName: result.vehicle.manufacturer, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: Theme.Spacing.s) {
                                Text(verbatim: result.vehicle.reportTitle)
                                    .font(Theme.Typography.bodyBold)
                                    .foregroundStyle(Theme.Colors.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: Theme.Spacing.xs)
                                PlateView(number: String(plate), size: .compact)
                            }
                            TrimBadge(trim: result.vehicle.trimLevel, compact: true)
                            verdictLine(result)
                        }
                    }
                    if loadedResult(plate) == nil {
                        Spacer(minLength: Theme.Spacing.s)
                        PlateView(number: String(plate), size: .compact)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(loadedResult(plate) == nil)
        }
        .padding(.vertical, 2)
    }

    private func verdictLine(_ result: LookupResult) -> some View {
        let verdict = BuyingVerdict.assess(result)
        let year = result.vehicle.year
        let value = ValueEstimate.estimate(result).map { PriceEstimator.formattedRange($0.range) }
        let text = [year, value, verdict.shortSummary ?? "בלי נורות אדומות"].compactMap { $0 }
            .joined(separator: ", ")
        return HStack(spacing: 4) {
            Image(systemName: verdict.worst.systemImage)
                .font(.system(.caption, weight: .semibold))
                .foregroundStyle(verdict.worst.color)
            Text(verbatim: text)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Compare bar

    @ViewBuilder
    private var compareBar: some View {
        if selection.count == 2 {
            Button {
                comparePair = ComparePair(a: selection[0], b: selection[1])
            } label: {
                Label("השוואה בין שני הרכבים", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.s)
            .background(.bar)
        }
    }

    // MARK: - Actions

    private func loadedResult(_ plate: Int) -> LookupResult? {
        if case .loaded(let result) = rows[plate] { return result }
        return nil
    }

    private func add(_ plate: Int) {
        if viewModel.addToLot(plate: plate) {
            show("\(PlateFormat.dashed(plate)) נכנס לרשימה")
            load(plate)
        } else {
            show("\(PlateFormat.dashed(plate)) כבר נמצא ברשימה")
        }
    }

    private func load(_ plate: Int) {
        rows[plate] = .loading
        Task {
            switch await viewModel.lookupForLot(plate: plate) {
            case .success(let result): rows[plate] = .loaded(result)
            case .failure(let error):  rows[plate] = .failed(error)
            }
        }
    }

    private func remove(_ plate: Int) {
        viewModel.removeFromLot(plate: plate)
        rows[plate] = nil
        selection.removeAll { $0 == plate }
    }

    /// Keeps at most two selected; picking a third replaces the older one.
    private func toggle(_ plate: Int) {
        if let index = selection.firstIndex(of: plate) {
            selection.remove(at: index)
        } else {
            if selection.count == 2 { selection.removeFirst() }
            selection.append(plate)
        }
    }

    /// Leaves lot mode and opens the car's full report (instant: the lookup
    /// was stored as a snapshot). The shortlist is kept for coming back.
    private func open(_ plate: Int) {
        dismiss()
        viewModel.searchFromHistory(plate: plate)
    }

    private func show(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(2))
            if notice == text { notice = nil }
        }
    }

    private func failureText(_ error: VehicleError) -> String {
        switch error {
        case .notFound:     return "לא מצאנו במאגר"
        case .network:      return "אין אינטרנט"
        default:            return "לא הצלחנו לטעון"
        }
    }
}

#Preview {
    LotModeView(viewModel: SearchViewModel())
}
