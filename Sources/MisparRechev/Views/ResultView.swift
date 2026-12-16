import SwiftUI
import UIKit

/// Main result screen shown after a successful lookup.
struct ResultView: View {
    @Bindable var viewModel: SearchViewModel
    let vehicle: Vehicle
    let spec: VehicleSpec?
    let mileage: VehicleHistory?
    let ownership: [OwnershipRecord]
    let recalls: [RecallRecord]
    let prices: [NewCarPrice]
    let electricRangeKm: Int?
    var electricRangeStandard: ElectricRange.Standard? = nil
    var electricRangeMaxKm: Int? = nil
    var currentPrice: NewCarPrice? = nil
    let freshness: DataFreshness
    var disabledPermit: DisabledPermit? = nil

    @State private var isShowingCompare = false
    @State private var pdfURL: URL?

    /// User-entered current value for this plate (nil → automatic estimate).
    /// Loaded from / saved to `PriceOverrideStore`.
    @State private var manualPrice: Int?

    /// The report below the key facts is split into three short tabs
    /// instead of one long scroll.
    private enum ReportTab: String {
        case summary = "סיכום"
        case history = "היסטוריה"
        case specs = "מפרט"
    }
    @State private var tab: ReportTab = .summary

    /// Transient "plate copied to clipboard" toast, shown once per result.
    @State private var showsCopiedNotice = false

    /// The full result rebuilt from this view's parts — used by the compare
    /// sheet and the PDF report.
    private var fullResult: LookupResult {
        LookupResult(vehicle: vehicle, spec: spec, mileage: mileage,
                     ownership: ownership, recalls: recalls,
                     prices: prices, electricRangeKm: electricRangeKm,
                     electricRangeStandard: electricRangeStandard,
                     electricRangeMaxKm: electricRangeMaxKm,
                     currentPrice: currentPrice,
                     disabledPermit: disabledPermit)
    }

    var body: some View {
        scrollContent
            .safeAreaInset(edge: .bottom, spacing: 0) { actionDock }
            .navigationTitle(PlateFormat.dashed(vehicle.mispar_rechev))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The plate rides in the bar, so the hero need not repeat it.
                ToolbarItem(placement: .principal) {
                    PlateView(number: String(vehicle.mispar_rechev), size: .compact)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    pinButton
                    ShareLink(item: shareSummary,
                              subject: Text("פרטי רכב"),
                              message: Text("פרטי רכב מספר \(vehicle.mispar_rechev)")) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("שיתוף פרטי הרכב")
                }
            }
            .overlay(alignment: .top) {
                if showsCopiedNotice {
                    copiedNotice
                        .padding(.top, Theme.Spacing.s)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $isShowingCompare) {
                CompareFromResultSheet(
                    currentPlate: vehicle.mispar_rechev,
                    currentResult: fullResult,
                    history: viewModel.history.entries
                )
            }
            .sensoryFeedback(.success, trigger: viewModel.isPinned(vehicle.mispar_rechev)) { _, pinned in pinned }
            .onChange(of: manualPrice) { _, newValue in
                PriceOverrideStore.load()
                    .setting(newValue, for: vehicle.mispar_rechev)
                    .save()
                // Keep the pre-generated report in sync with the edited value.
                pdfURL = try? PDFReportRenderer.render(result: fullResult,
                                                       manualValue: newValue)
            }
            .task(id: vehicle.mispar_rechev) {
                tab = .summary
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    showsCopiedNotice = true
                }
                manualPrice = PriceOverrideStore.load().value(for: vehicle.mispar_rechev)
                // Pre-generate the PDF report so the share button is instant.
                pdfURL = try? PDFReportRenderer.render(result: fullResult,
                                                       manualValue: manualPrice)
                try? await Task.sleep(for: .seconds(2.5))
                withAnimation(.easeOut(duration: Theme.Motion.durationStandard)) {
                    showsCopiedNotice = false
                }
            }
    }

    private var scrollContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.m,
                       pinnedViews: [.sectionHeaders]) {
                hero
                if case .snapshot(let savedAt) = freshness {
                    SnapshotNoticeBanner(savedAt: savedAt)
                }
                if vehicle.isDeregistered {
                    DeregisteredBannerView(bitulDate: vehicle.bitul_dt)
                }
                if !recalls.isEmpty {
                    RecallWarningView(recalls: recalls)
                }
                testStatus
                keyFacts

                Section {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        tabContent
                        footerActions
                    }
                    .padding(.top, Theme.Spacing.xs)
                } header: {
                    tabPicker
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .background(Theme.Colors.background.ignoresSafeArea())
    }

    /// Stays pinned under the navigation bar once the key facts scroll away.
    private var tabPicker: some View {
        ReportTabBar(items: [
            .init(tab: ReportTab.summary, title: ReportTab.summary.rawValue,
                  systemImage: "checklist", fact: summaryFact),
            .init(tab: ReportTab.history, title: ReportTab.history.rawValue,
                  systemImage: "clock.arrow.circlepath", fact: historyFact),
            .init(tab: ReportTab.specs, title: ReportTab.specs.rawValue,
                  systemImage: "list.bullet.rectangle", fact: specsFact)
        ], selection: $tab)
        .padding(.vertical, Theme.Spacing.s)
        .background(Theme.Colors.background)
    }

    private var summaryFact: String {
        let count = BuyingVerdict.assess(fullResult).rows.filter { $0.severity != .good }.count
        switch count {
        case 0:  return "ללא הערות"
        case 1:  return "הערה אחת"
        default: return "\(count) הערות"
        }
    }

    private var historyFact: String {
        switch ownership.ownerCount {
        case 0:  return "רישוי ובדיקות"
        case 1:  return "בעלים אחד"
        default: return "\(ownership.ownerCount) בעלים"
        }
    }

    private var specsFact: String {
        spec?.horsepower.map { "\($0) כ״ס" } ?? "נתוני הדגם"
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .summary:
            VerdictCard(verdict: BuyingVerdict.assess(fullResult))
            if !prices.isEmpty {
                PriceView(result: fullResult, manualValue: $manualPrice)
            }
        case .history:
            ownershipSection
            licensingSection
        case .specs:
            specSection
            safetySection
            identifiersSection
        }
    }

    // MARK: - Copied-to-clipboard notice

    private var copiedNotice: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "doc.on.doc.fill")
                .font(.system(.caption, weight: .semibold))
            Text("המספר הועתק ללוח")
                .font(Theme.Typography.captionBold)
        }
        .foregroundStyle(Theme.Colors.textPrimary)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .background(Capsule().fill(.regularMaterial))
        .cardShadow()
        .accessibilityLabel("מספר הרכב הועתק ללוח")
    }

    // MARK: - Hero

    /// Who the car is: maker badge, make + model, year and trim, and the plate.
    private var hero: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            BrandLogo(brand: vehicle.brand, fallbackName: vehicle.manufacturer, size: 52)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(vehicle.reportTitle)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                TrimBadge(trim: vehicle.trimLevel)

                ForEach([heroSubtitle, heroImportLine].compactMap { $0 }, id: \.self) { line in
                    Text(verbatim: line)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                .fill(Theme.Colors.surface)
        )
        .accessibilityElement(children: .combine)
    }

    /// "יבוא אישי, גרמניה": shown only for vehicles with an import type.
    private var heroImportLine: String? {
        guard let importType = vehicle.importType else { return nil }
        return [importType, vehicle.countryOfManufacture].compactMap { $0 }.joined(separator: ", ")
    }

    /// The year, only when the key facts card is not there to show it.
    private var heroSubtitle: String? { inGrid("שנת ייצור") ? nil : vehicle.year }

    /// Star toggle pinning this vehicle as "הרכב שלי".
    private var pinButton: some View {
        let pinned = viewModel.isPinned(vehicle.mispar_rechev)
        return Button {
            if pinned {
                viewModel.unpinCar()
            } else {
                viewModel.pinCurrentCar()
            }
        } label: {
            Image(systemName: pinned ? "star.fill" : "star")
        }
        .accessibilityLabel(pinned ? "בטל הצמדה כרכב שלי" : "הצמד כרכב שלי")
    }

    // MARK: - Test status

    /// The answer most people open the report for: is the annual test valid,
    /// until when, and how many days are left.
    @ViewBuilder
    private var testStatus: some View {
        if !vehicle.isDeregistered, let raw = vehicle.tokef_dt, let date = SearchViewModel.parse(raw) {
            let status = SearchViewModel.validity(of: raw)
            let days = Calendar.current.dateComponents(
                [.day], from: Calendar.current.startOfDay(for: .now), to: date).day ?? 0
            let color = Self.color(for: status)

            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: status == .expired ? "xmark.seal.fill"
                      : status == .expiringSoon ? "exclamationmark.triangle.fill"
                      : "checkmark.seal.fill")
                    .font(.system(.title, weight: .semibold))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(status == .expired ? "הטסט פג תוקף"
                         : status == .expiringSoon ? "הטסט עומד לפוג" : "הטסט בתוקף")
                        .font(Theme.Typography.headline)
                        .foregroundStyle(Theme.Colors.textPrimary)
                    // verbatim: a localized format would isolate each argument
                    // and break the right-to-left word order.
                    Text(verbatim: (status == .expired ? "פג ב־" : "עד ")
                         + (SearchViewModel.displayDate(raw) ?? raw))
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }

                Spacer(minLength: Theme.Spacing.s)

                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(abs(days))")
                        .font(Theme.Typography.figure)
                        .foregroundStyle(color)
                    Text(days >= 0 ? "ימים נותרו" : "ימים באיחור")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .padding(Theme.Spacing.l)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                    .fill(color.opacity(0.12))
            )
            .accessibilityElement(children: .combine)
        }
    }

    private static func color(for status: ValidityStatus) -> Color {
        switch status {
        case .valid:        return Theme.Colors.success
        case .expiringSoon: return Theme.Colors.warning
        case .expired:      return Theme.Colors.danger
        case .unknown:      return Theme.Colors.neutral
        }
    }

    // MARK: - Key facts

    /// One compact card, so the tabs below it stay on the first screen.
    @ViewBuilder
    private var keyFacts: some View {
        let facts = fullResult.headlineFacts
        if !facts.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m,
                                                         alignment: .topLeading),
                                     count: 3),
                      alignment: .leading, spacing: Theme.Spacing.m) {
                ForEach(facts) { fact in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fact.label)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(fact.value)
                                .font(Theme.Typography.figure)
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            if let unit = fact.unit {
                                Text(unit)
                                    .font(Theme.Typography.caption)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(fact.label): \(fact.value) \(fact.unit ?? "")")
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
                    .fill(Theme.Colors.surface)
            )
        }
    }

    // MARK: - Row sections

    private struct Row: Identifiable {
        let label: String
        let value: String
        var unit: String? = nil
        var numeric = false
        var id: String { label }
    }

    private func row(_ label: String, _ value: String?, unit: String? = nil,
                     numeric: Bool = false) -> Row? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return Row(label: label, value: value, unit: unit, numeric: numeric)
    }

    private func row(_ label: String, _ value: Int?, unit: String? = nil) -> Row? {
        guard let value else { return nil }
        return Row(label: label, value: String(value), unit: unit, numeric: true)
    }

    /// Engine cc / gross weight exist in both the registration record and the
    /// model-spec sheet; the registration value wins, the spec fills gaps.
    private var displacementCC: Int? { vehicle.nefach_manoa ?? spec?.displacementCC }
    private var grossWeightKg: Int? {
        vehicle.mishkal_kolel.flatMap { $0 > 0 ? $0 : nil } ?? spec?.grossWeightKg
    }

    private var fuelConsumption: FuelConsumption? {
        FuelConsumption.estimate(vehicle: vehicle, spec: spec)
    }

    /// Labels of the facts the key facts grid shows. Each fact has one home:
    /// the sections below skip whatever the hero or the grid already says.
    private var gridLabels: Set<String> { Set(fullResult.headlineFacts.map(\.label)) }
    private func inGrid(_ label: String) -> Bool { gridLabels.contains(label) }

    /// Maker, model and trim live in the hero, as do import type and country
    /// when the import line is shown.
    private var carRows: [Row?] {
        let heroShowsImport = vehicle.importType != nil
        return [inGrid("צבע") ? nil : row("צבע", vehicle.tzeva_rechev),
                row("סוג רכב", vehicle.vehicleType),
                row("מרכב", spec?.bodyType),
                row("דלתות", spec?.doors),
                inGrid("מושבים") ? nil : row("מושבים", spec?.seats),
                heroShowsImport ? nil : row("ארץ ייצור", vehicle.countryOfManufacture)]
    }

    private var engineRows: [Row?] {
        // The range row stays even with its tile: it names the test standard.
        [inGrid("דלק") ? nil : row("סוג דלק", vehicle.sug_delek_nm),
         inGrid("הספק") ? nil : row("הספק", spec?.horsepower, unit: "כ״ס"),
         row("נפח מנוע", displacementCC, unit: "סמ״ק"),
         row("צריכת דלק משולבת", fuelConsumption.map { FuelConsumption.kmPerLitre($0.combined) },
             unit: "ק״מ לליטר", numeric: true),
         row("צריכת דלק בעיר", fuelConsumption?.city.map(FuelConsumption.kmPerLitre),
             unit: "ק״מ לליטר", numeric: true),
         row("צריכת דלק בין־עירונית", fuelConsumption?.highway.map(FuelConsumption.kmPerLitre),
             unit: "ק״מ לליטר", numeric: true),
         row(ElectricRange.label(electricRangeStandard), fullResult.electricRangeText,
             unit: "ק״מ", numeric: true),
         inGrid("תיבת הילוכים") ? nil : row("תיבת הילוכים", spec?.gearbox),
         row("הנעה", spec?.driveType),
         row("טכנולוגיית הנעה", spec?.driveTechnology),
         row("דגם מנוע", vehicle.engineModel)]
    }

    private var weightRows: [Row?] {
        [row("משקל כולל", grossWeightKg, unit: "ק״ג"),
         row("משקל עצמי", vehicle.ownWeight.flatMap { $0 > 0 ? $0 : nil }, unit: "ק״ג"),
         row("כושר גרירה עם בלמים", spec?.towingWithBrakesKg, unit: "ק״ג"),
         row("כושר גרירה ללא בלמים", spec?.towingWithoutBrakesKg, unit: "ק״ג")]
    }

    // MARK: - Licensing

    @ViewBuilder
    private var licensingSection: some View {
        let onRoad = vehicle.moed_aliya_lakvish.flatMap { raw -> String? in
            raw.isEmpty ? nil : (SearchViewModel.displayDate(raw) ?? raw)
        }
        let lastTest = vehicle.mivchan_acharon_dt.flatMap { raw -> String? in
            raw.isEmpty ? nil : (SearchViewModel.displayDate(raw) ?? raw)
        }
        let permit: String? = disabledPermit.map { permit in
            guard let issued = SearchViewModel.displayDate(permit.issuedOnString) else { return "יש" }
            return "יש, הונפק ב־\(issued)"
        }
        // The test banner at the top already gives the test's validity.
        let bannerShowsTest = !vehicle.isDeregistered
            && vehicle.tokef_dt.flatMap(SearchViewModel.parse) != nil
        let showsTestRow = vehicle.tokef_dt != nil && !bannerShowsTest
        let hasAny = showsTestRow || vehicle.tokef_rishuy != nil
            || onRoad != nil || lastTest != nil || vehicle.ownershipType != nil
            || permit != nil
        if hasAny {
            InfoCard(title: "רישוי ובדיקות", systemImage: "doc.text.fill") {
                if showsTestRow {
                    rowWithBadge(label: "תוקף טסט", date: vehicle.tokef_dt,
                                 validity: SearchViewModel.validity(of: vehicle.tokef_dt))
                }
                if vehicle.tokef_rishuy != nil {
                    rowWithBadge(label: "תוקף רישיון", date: vehicle.tokef_rishuy,
                                 validity: SearchViewModel.validity(of: vehicle.tokef_rishuy))
                }
                InfoRow(label: "מבחן אחרון", value: lastTest, monospaced: true)
                InfoRow(label: "מועד עלייה לכביש", value: onRoad, monospaced: true)
                InfoRow(label: "סוג בעלות", value: vehicle.ownershipType)
                InfoRow(label: "תו חניה לנכה", value: permit)
            }
        }
    }

    @ViewBuilder
    private func rowWithBadge(label: String, date: String?, validity: ValidityStatus) -> some View {
        HStack {
            Text(label)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            Spacer(minLength: Theme.Spacing.s)
            StatusBadge(dateString: date, status: validity)
        }
    }

    // MARK: - History

    @ViewBuilder
    private var ownershipSection: some View {
        let hasOwnership = !ownership.isEmpty
        let hasChanges = mileage?.changeLabels.isEmpty == false
        // The last-test mileage has a tile in the key facts grid; the engine
        // number sits with the other identifiers.
        let showsMileage = mileage != nil && !inGrid("בטסט האחרון")
        let hasContent = hasOwnership || hasChanges || showsMileage

        if hasContent {
            InfoCard(title: "היסטוריה ובעלות", systemImage: "clock.arrow.circlepath") {
                OwnershipHistoryView(ownership: ownership, vehicle: vehicle, mileage: mileage)
                if let m = mileage, showsMileage {
                    Divider()
                    MileageView(history: m)
                }
            }
        }
    }

    // MARK: - Spec

    /// Two-up label-over-value cells: half the height of full-width rows.
    private func specGrid(_ rows: [Row], columns: Int = 2) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m,
                                                     alignment: .topLeading),
                                 count: columns),
                  alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(rows) { r in
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.label)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(r.value)
                            .font(r.numeric ? Theme.Typography.monoValue : Theme.Typography.bodyBold)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                        if let unit = r.unit {
                            Text(unit)
                                .font(Theme.Typography.caption)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(r.label): \(r.value)\(r.unit.map { " \($0)" } ?? "")")
            }
        }
    }

    /// Body, engine and weights in one card: three groups of cells, a
    /// divider between groups, then the pollution scale.
    @ViewBuilder
    private var specSection: some View {
        let co2 = row("פליטת CO2", spec?.co2Display, unit: "גרם/ק״מ", numeric: true)
        let groups = [carRows, engineRows, weightRows + [co2]]
            .map { $0.compactMap { $0 } }
            .filter { !$0.isEmpty }
        if !groups.isEmpty || vehicle.kvutzat_zihum != nil {
            InfoCard(title: "מפרט טכני", systemImage: "list.bullet.rectangle.fill") {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    if index > 0 { Divider() }
                    // Three cells sit on one line rather than leaving an orphan.
                    specGrid(group, columns: group.count == 3 ? 3 : 2)
                }
                if electricRangeMaxKm != nil {
                    Text("המאגר לא מציין איזו גרסה של הדגם זו, ולכן מוצג הטווח מהגרסה הקצרה עד הארוכה.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if fuelConsumption != nil {
                    Text("צריכת הדלק מחושבת מנתון פליטת ה־CO2 של היצרן. בנסיעה בפועל היא בדרך כלל גבוהה יותר.")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if vehicle.kvutzat_zihum != nil {
                    if !groups.isEmpty { Divider() }
                    PollutionScale(value: vehicle.kvutzat_zihum)
                }
            }
        }
    }

    // MARK: - Safety

    /// Airbags/ABS/ESC, the 0–8 safety-equipment level, and the driver-assist
    /// systems the model ships with. Hidden entirely when the spec sheet is
    /// missing and the registration has no safety level.
    @ViewBuilder
    private var safetySection: some View {
        let level = vehicle.ramat_eivzur_betihuty ?? spec?.safetyEquipmentLevel
        let features = spec?.safetyFeatures ?? []
        if spec != nil || level != nil {
            InfoCard(title: "בטיחות ומערכות סיוע", systemImage: "shield.lefthalf.filled") {
                if level != nil {
                    SafetyEquipmentScale(value: level)
                }
                let basics = [row("כריות אוויר", spec?.airbagCount),
                              row("ABS", spec?.hasABS.map { $0 ? "יש" : "אין" }),
                              row("בקרת יציבות", spec?.hasStabilityControl.map { $0 ? "יש" : "אין" })]
                    .compactMap { $0 }
                if !basics.isEmpty {
                    specGrid(basics, columns: 3)
                }
                if !features.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text("מערכות סיוע מתקדמות")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                        FlowLayout(spacing: 6) {
                            ForEach(features, id: \.self) { feature in
                                FeatureChip(text: feature)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Identifiers

    /// Chassis / engine / model codes. Long-press a row to copy its value.
    @ViewBuilder
    private var identifiersSection: some View {
        let rows = [row("מספר שלדה", vehicle.chassis, numeric: true),
                    row("מספר מנוע", vehicle.engineNumber ?? mileage?.engineNumber, numeric: true),
                    row("קוד דגם", vehicle.degem_nm, numeric: true)].compactMap { $0 }
        if !rows.isEmpty {
            InfoCard(title: "מספרים מזהים", systemImage: "number") {
                ForEach(rows) { r in
                    InfoRow(label: r.label, value: r.value, monospaced: true)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button {
                                UIPasteboard.general.string = r.value
                            } label: {
                                Label("העתקה", systemImage: "doc.on.doc")
                            }
                        }
                }
            }
        }
    }

    // MARK: - Footer actions

    /// The data-source line that closes the scrolling report.
    private var footerActions: some View {
        Text("המידע מגיע ממאגרי משרד התחבורה באתר data.gov.il")
            .font(Theme.Typography.caption)
            .foregroundStyle(Theme.Colors.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    /// The report's actions, docked above the bottom edge so they stay in
    /// reach however far the report is scrolled.
    /// The report's actions, floating over the bottom edge so they stay in
    /// reach however far the report is scrolled. The primary action is a
    /// blank plate (tap it to type another number); compare and PDF sit in
    /// a quiet glass capsule beside it.
    private var actionDock: some View {
        HStack(spacing: Theme.Spacing.s) {
            newSearchPlate
            // Sized first: titles when they fit, icons only at large
            // Dynamic Type; the plate takes whatever is left.
            secondaryActions
                .layoutPriority(1)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.xs)
    }

    /// Height shared by the plate and the capsule so the dock reads as one row.
    private static let dockHeight: CGFloat = 52

    private var newSearchPlate: some View {
        Button {
            viewModel.reset()
        } label: {
            PlateChrome(stripWidth: 22, cornerRadius: Theme.Radius.medium, rim: 2) {
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(.body, weight: .heavy))
                    Text(verbatim: "חיפוש חדש")
                        .font(.system(.headline, design: .rounded, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(Theme.Colors.textOnPlate)
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: Self.dockHeight)
                // PlateChrome lays out left-to-right for the strip; the
                // label itself reads right-to-left.
                .environment(\.layoutDirection, .rightToLeft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .cardShadow()
        }
        // Reserved so the capsule drops its titles before the plate's
        // label truncates.
        .frame(minWidth: 160)
        .buttonStyle(DockPressStyle())
        .accessibilityLabel("התחל חיפוש חדש")
    }

    private var secondaryActions: some View {
        ViewThatFits(in: .horizontal) {
            secondaryCluster(showsTitles: true)
            secondaryCluster(showsTitles: false)
        }
    }

    private func secondaryCluster(showsTitles: Bool) -> some View {
        HStack(spacing: 0) {
            Button {
                isShowingCompare = true
            } label: {
                dockItem("השוואה", systemImage: "arrow.left.arrow.right", showsTitle: showsTitles)
            }
            .buttonStyle(DockPressStyle())
            .accessibilityLabel("השוואה מול רכב אחר")

            Capsule()
                .fill(Theme.Colors.divider)
                .frame(width: 1, height: 22)
                .accessibilityHidden(true)

            // Always present so the dock never shifts; disabled until the
            // PDF has rendered.
            Group {
                if let pdfURL {
                    ShareLink(item: pdfURL,
                              preview: SharePreview("דוח רכב \(vehicle.mispar_rechev)",
                                                    image: Image(systemName: "doc.richtext"))) {
                        dockItem("PDF", systemImage: "doc.richtext", showsTitle: showsTitles)
                    }
                } else {
                    Button {} label: {
                        dockItem("PDF", systemImage: "doc.richtext", showsTitle: showsTitles)
                    }
                    .disabled(true)
                }
            }
            .buttonStyle(DockPressStyle())
            .accessibilityLabel("יצוא דוח PDF ושיתופו")
        }
        .padding(.horizontal, Theme.Spacing.xs)
        .frame(minHeight: Self.dockHeight)
        .fixedSize()
        .dockGlass()
    }

    /// Icon beside a short title, tinted like the rest of the app's links.
    private func dockItem(_ title: String, systemImage: String, showsTitle: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(.callout, weight: .semibold))
            if showsTitle {
                Text(verbatim: title)
                    .font(Theme.Typography.bodyBold)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(Theme.Colors.primary)
        .padding(.horizontal, Theme.Spacing.m)
        .frame(minWidth: 44, minHeight: Self.dockHeight)
        .contentShape(Rectangle())
    }

    // MARK: - Share summary

    private var shareSummary: String {
        var lines: [String] = []
        lines.append("פרטי רכב — מספר רישוי \(vehicle.mispar_rechev)")
        if vehicle.isDeregistered {
            let when = SearchViewModel.displayDate(vehicle.bitul_dt).map { " (\($0))" } ?? ""
            lines.append("סטטוס: ירד מהכביש — ביטול סופי\(when)")
        }
        if let m = vehicle.manufacturer { lines.append("יצרן: \(m)") }
        if let d = vehicle.model        { lines.append("דגם: \(d)") }
        lines.append("רמת גימור: \(vehicle.trimLevel ?? Vehicle.trimMissing)")
        if let y = vehicle.year         { lines.append("שנת ייצור: \(y)") }
        if let c = vehicle.tzeva_rechev { lines.append("צבע: \(c)") }
        if let f = vehicle.sug_delek_nm  { lines.append("סוג דלק: \(f)") }
        if let hp = spec?.horsepower     { lines.append("הספק: \(hp) כ״ס") }
        if let er = fullResult.electricRangeText { lines.append("\(ElectricRange.label(electricRangeStandard)): \(er) ק״מ\(electricRangeMaxKm == nil ? "" : ", לפי גרסה")") }
        if let cc = displacementCC       { lines.append("נפח מנוע: \(cc) סמ״ק") }
        if let fuel = fuelConsumption {
            lines.append("צריכת דלק משולבת (מחושבת): \(FuelConsumption.display(fuel.combined))")
        }
        if let g = spec?.gearbox         { lines.append("תיבת הילוכים: \(g)") }
        if let d = spec?.driveType       { lines.append("הנעה: \(d)") }
        if let b = spec?.bodyType        { lines.append("מרכב: \(b)") }
        if let a = spec?.airbagCount     { lines.append("כריות אוויר: \(a)") }
        if let k = vehicle.kvutzat_zihum { lines.append("קבוצת זיהום: \(k)") }
        if let co2 = spec?.co2Display    { lines.append("פליטת CO2: \(co2) גרם/ק״מ") }
        if let level = vehicle.ramat_eivzur_betihuty ?? spec?.safetyEquipmentLevel {
            lines.append("רמת אבזור בטיחותי: \(level) מתוך 8")
        }
        if let b = vehicle.ownershipType { lines.append("סוג בעלות: \(b)") }
        if let v = vehicle.chassis       { lines.append("מספר שלדה: \(v)") }
        if let t = vehicle.vehicleType   { lines.append("סוג רכב: \(t)") }
        if let c = vehicle.countryOfManufacture { lines.append("ארץ ייצור: \(c)") }
        if let i = vehicle.importType     { lines.append("יבוא: \(i)") }
        if let em = vehicle.engineModel  { lines.append("דגם מנוע: \(em)") }
        if let en = vehicle.engineNumber { lines.append("מספר מנוע: \(en)") }
        if let t = SearchViewModel.displayDate(vehicle.tokef_dt) {
            lines.append("תוקף טסט: \(t)")
        }
        if let r = SearchViewModel.displayDate(vehicle.tokef_rishuy) {
            lines.append("תוקף רישיון: \(r)")
        }
        if disabledPermit != nil { lines.append("תו חניה לנכה: יש") }
        let verdict = BuyingVerdict.assess(fullResult)
        for finding in verdict.rows {
            lines.append(finding.severity == .good ? "בעלות: \(finding.title)"
                                                   : "לבירור: \(finding.title)")
        }
        if !ownership.isEmpty {
            lines.append("היסטוריית בעלות:")
            for rec in ownership {
                let start = SearchViewModel.displayMonthYear(rec.baalut_dt) ?? "—"
                lines.append("  - \(rec.ownerType ?? "—") מ\(start)")
            }
        }
        if let m = mileage {
            if let km = m.mileageKm        { lines.append("קילומטראז׳: \(km)") }
            if let src = m.ownershipSource { lines.append("מקור בעלות: \(src)") }
            if !m.changeLabels.isEmpty     { lines.append("שינויים: \(m.changeLabels.joined(separator: ", "))") }
        }
        for recall in recalls {
            let what = [recall.category, recall.details].compactMap { $0 }.joined(separator: " — ")
            lines.append("ריקול פתוח: \(what.isEmpty ? "פרטים אצל היבואן" : what)")
        }
        if let manual = manualPrice {
            lines.append("שווי מעודכן: \(PriceEstimator.formatted(manual)) (הוזן ידנית)")
        } else if let estimate = ValueEstimate.estimate(fullResult) {
            lines.append("שווי מוערך כיום: \(PriceEstimator.formattedRange(estimate.range)) (אומדן בלבד)")
            for adjustment in estimate.adjustments {
                lines.append("  - \(adjustment.label): \(adjustment.percentText)")
            }
        }
        lines.append("— מקור: data.gov.il")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Snapshot notice (offline / stale data)

/// Compact warning strip shown when the report comes from a stored snapshot
/// rather than a live fetch.
private struct SnapshotNoticeBanner: View {
    let savedAt: Date

    private var formatted: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "he_IL")
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: savedAt)
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 14, weight: .semibold))
            Text("מוצג מידע שמור מ־\(formatted)")
                .font(Theme.Typography.captionBold)
        }
        .foregroundStyle(Theme.Colors.warning)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, Theme.Spacing.s)
        .padding(.horizontal, Theme.Spacing.m)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                .fill(Theme.Colors.warning.opacity(0.12))
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Feature chip (safety-assist systems present on the model)

private struct FeatureChip: View {
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.Colors.success)
            Text(text)
                .font(Theme.Typography.captionBold)
        }
        .foregroundStyle(Theme.Colors.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.Colors.background))
        .accessibilityLabel("מערכת סיוע: \(text)")
    }
}

#Preview {
    ResultView(
        viewModel: SearchViewModel(),
        vehicle: .preview,
        spec: .preview,
        mileage: .preview,
        ownership: [
            .init(mispar_rechev: 5970065, baalut_dt: 200806, baalut: "פרטי"),
            .init(mispar_rechev: 5970065, baalut_dt: 201905, baalut: "סוחר"),
            .init(mispar_rechev: 5970065, baalut_dt: 201906, baalut: "פרטי")
        ],
        recalls: [.preview],
        prices: [.preview],
        electricRangeKm: nil,
        freshness: .live
    )
    .environment(\.layoutDirection, .rightToLeft)
    .environment(\.locale, Locale(identifier: "he_IL"))
}
