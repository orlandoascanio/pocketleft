import AppKit
import PocketCore
import SwiftUI

struct InsightsView: View {
    struct CategorySelection: Equatable {
        let category: String
        let income: Bool
    }

    @EnvironmentObject var store: Store
    var onEdit: (EditTarget) -> Void
    var onContextDraftChange: ((EntryDraft?) -> Void)?
    @State private var allTime = false
    @State private var month: YearMonth
    @State private var searchQuery = EntryQuery()
    @State private var selectedCategory: CategorySelection?
    @State private var choosingMonth = false
    @State private var choosingDetailMonth = false
    @State private var pickerYear = Day.today.year
    @State private var detailScrolled = false
    @State private var detailHeaderBottomY: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(
        month: YearMonth = Day.today.yearMonth,
        onEdit: @escaping (EditTarget) -> Void,
        onContextDraftChange: ((EntryDraft?) -> Void)? = nil
    ) {
        self.onEdit = onEdit
        self.onContextDraftChange = onContextDraftChange
        _month = State(initialValue: month)
    }

    private var detailTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(
            active: HorizontalSlideModifier(offsetX: 44, opacity: 0),
            identity: HorizontalSlideModifier(offsetX: 0, opacity: 1)
        )
    }

    private var overviewTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(
            active: HorizontalSlideModifier(offsetX: -24, opacity: 0),
            identity: HorizontalSlideModifier(offsetX: 0, opacity: 1)
        )
    }

    var body: some View {
        let last = store.today.yearMonth
        let first = min(store.firstMonth, last)
        let selected = min(max(month, first), last)
        let monthToDate = !allTime && selected == last
        let period = allTime ? nil : selected.first...(monthToDate ? store.today : selected.last)
        // A month from before a change of currency is shown in the one used then.
        let ledger = allTime ? store.ledger : store.ledger.expressed(asOf: selected == last ? store.today : selected.last)
        let summaryData = ledger.summary(in: period)
        let estimated = store.ledger.crossesCurrencies(period)

        ZStack {
            if let selection = selectedCategory {
                categoryDetail(
                    selection: selection,
                    money: Money(currency: ledger.currency),
                    summary: summaryData,
                    first: first,
                    last: last,
                    selected: selected,
                    monthToDate: monthToDate,
                    period: period
                )
                .transition(detailTransition)
                .zIndex(1)
            } else {
                summaryView(ledger: ledger, estimated: estimated, summary: summaryData, first: first, last: last, selected: selected, monthToDate: monthToDate, period: period)
                    .transition(overviewTransition)
                    .zIndex(0)
            }
        }
        .clipped()
        .environment(\.insightsMoney, Money(currency: ledger.currency))
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 1), value: selectedCategory)
        .onChange(of: selectedCategory) { _, newValue in
            detailScrolled = false
            choosingDetailMonth = false
            notifyContextDraft(newValue)
        }
        .onDisappear {
            notifyContextDraft(nil)
        }
    }

    private func notifyContextDraft(_ selection: CategorySelection?) {
        guard let selection else {
            onContextDraftChange?(nil)
            return
        }
        let category = selection.category == Categories.uncategorized ? nil : selection.category
        onContextDraftChange?(EntryDraft(spent: !selection.income, amount: "", label: "", category: category))
    }

    // MARK: - Overview

    private func summaryView(
        ledger: Ledger,
        estimated: Bool,
        summary s: Summary,
        first: YearMonth,
        last: YearMonth,
        selected: YearMonth,
        monthToDate: Bool,
        period: ClosedRange<Day>?
    ) -> some View {
        let previousSummary: (name: String, shortName: String, spent: Cents, estimated: Bool)? = {
            guard !allTime, let previous = store.ledger.previousSpendingPeriod(for: selected, today: store.today) else { return nil }
            // Compared in this month's currency.
            let prev = ledger.summary(in: previous)
            let date = previous.lowerBound.localDate
            return (
                name: date.formatted(.dateTime.month(.wide)),
                shortName: date.formatted(.dateTime.month(.abbreviated)),
                spent: prev.spent,
                estimated: store.ledger.crossesCurrencies(previous.lowerBound...selected.last)
            )
        }()
        let periodLabel = allTime
            ? "all time"
            : selected.first.localDate.formatted(.dateTime.month(.wide).year())
        let hasActivity = s.spent > 0 || s.income > 0

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar(first: first, last: last, selected: selected, monthToDate: monthToDate)

                if store.saveError != nil { SaveFailureView() }

                CashFlowCard(
                    summary: s,
                    monthToDate: monthToDate,
                    allTime: allTime,
                    periodLabel: periodLabel,
                    previous: previousSummary
                )

                if estimated && hasActivity {
                    Label("Some of this was paid before you switched to \(ledger.currency). It's converted here, so totals are approximate.",
                          systemImage: "arrow.left.arrow.right")
                        .font(.callout).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }

                if hasActivity {
                    CategoryBreakdownSection(
                        title: "Where it went",
                        rows: s.byCategory,
                        total: s.spent,
                        totalCount: s.spendingCount,
                        income: false,
                        emptyMessage: allTime ? "No spending recorded yet." : "No spending in \(periodLabel).",
                        onSelect: { openCategory($0, income: false) }
                    )

                    CategoryBreakdownSection(
                        title: "Where it came from",
                        rows: s.incomeByCategory,
                        total: s.income,
                        totalCount: s.incomeCount,
                        income: true,
                        emptyMessage: allTime ? "No money in recorded yet." : "No money in recorded for \(periodLabel).",
                        onSelect: { openCategory($0, income: true) }
                    )
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 32).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private func openCategory(_ category: String, income: Bool) {
        searchQuery = EntryQuery()
        selectedCategory = CategorySelection(category: category, income: income)
    }

    private func closeCategory() {
        selectedCategory = nil
    }

    // MARK: - Header & Period Switch

    private func headerBar(first: YearMonth, last: YearMonth, selected: YearMonth, monthToDate: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                periodTitle(first: first, last: last, selected: selected, monthToDate: monthToDate)
                Spacer(minLength: 12)
                InsightsPeriodSwitch(allTime: $allTime)
            }
            VStack(alignment: .leading, spacing: 12) {
                periodTitle(first: first, last: last, selected: selected, monthToDate: monthToDate)
                InsightsPeriodSwitch(allTime: $allTime)
            }
        }
    }

    @ViewBuilder
    private func periodTitle(first: YearMonth, last: YearMonth, selected: YearMonth, monthToDate: Bool) -> some View {
        if allTime {
            VStack(alignment: .leading, spacing: 2) {
                Text("All time")
                    .font(.display(26, .bold))
                    .tracking(-0.5)
                    .accessibilityAddTraits(.isHeader)
                Text("Since \(first.first.localDate.formatted(.dateTime.month(.wide).year()))")
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
            }
        } else {
            HStack(spacing: 4) {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        month = selected.adding(-1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .disabled(selected <= first)
                .accessibilityLabel("Previous month")
                .padding(.leading, -8)

                Button {
                    pickerYear = selected.year
                    choosingMonth = true
                } label: {
                    HStack(spacing: 7) {
                        Text(selected.first.localDate.formatted(.dateTime.month(.wide).year()))
                            .font(.display(26, .bold))
                            .tracking(-0.5)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                    }
                    .padding(.horizontal, 4)
                }
                .help("Jump to a month")
                .accessibilityHint("Opens a month picker")
                .popover(isPresented: $choosingMonth, arrowEdge: .bottom) {
                    monthPicker(first: first, last: last, selected: selected, dismiss: { choosingMonth = false })
                }

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        month = selected.adding(1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .disabled(selected >= last)
                .accessibilityLabel("Next month")

                if monthToDate {
                    Text("So far")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Palette.chip, in: Capsule())
                        .padding(.leading, 6)
                        .help("Showing entries from the start of the month through today")
                }
            }
            .buttonStyle(CategoryNavigationButtonStyle())
        }
    }

    private func monthPicker(first: YearMonth, last: YearMonth, selected: YearMonth, dismiss: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            HStack {
                Button { pickerYear -= 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(pickerYear <= first.year)
                    .accessibilityLabel("Previous year")
                Spacer()
                Text(String(pickerYear)).font(.headline).monospacedDigit()
                Spacer()
                Button { pickerYear += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(pickerYear >= last.year)
                    .accessibilityLabel("Next year")
            }
            .buttonStyle(CategoryNavigationButtonStyle())

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 6) {
                ForEach(1...12, id: \.self) { number in
                    let choice = YearMonth(year: pickerYear, month: number)
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                            month = choice
                        }
                        dismiss()
                    } label: {
                        Text(choice.first.localDate.formatted(.dateTime.month(.abbreviated)))
                            .font(.callout.weight(choice == selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CategoryNavigationButtonStyle(selected: choice == selected))
                    .disabled(choice < first || choice > last)
                    .accessibilityLabel(choice.first.localDate.formatted(.dateTime.month(.wide).year()))
                    .accessibilityAddTraits(choice == selected ? .isSelected : [])
                }
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    // MARK: - Category Drill-Down

    private func categoryDetail(
        selection: CategorySelection,
        money: Money,
        summary s: Summary,
        first: YearMonth,
        last: YearMonth,
        selected: YearMonth,
        monthToDate: Bool,
        period: ClosedRange<Day>?
    ) -> some View {
        let income = selection.income
        let categoryKey = selection.category
        let needsReview = categoryKey == Categories.uncategorized
        let row = (income ? s.incomeByCategory : s.byCategory).first { $0.category == categoryKey }
        let totalPool = income ? s.income : s.spent
        let cents = row?.cents ?? 0
        let count = row?.count ?? 0
        let share = totalPool > 0 ? Int((Double(cents) / Double(totalPool) * 100).rounded()) : 0
        let periodLabel = allTime
            ? "all time"
            : selected.first.localDate.formatted(.dateTime.month(.wide).year())
        let title: String = {
            if needsReview { return income ? "Uncategorized money in" : "Uncategorized spending" }
            return Categories.name(categoryKey)
        }()
        let noun = income ? (count == 1 ? "payment" : "payments") : (count == 1 ? "purchase" : "purchases")
        let scope = EntryQuery(
            kind: income ? .income : .spending,
            category: categoryKey,
            from: period?.lowerBound,
            to: period?.upperBound
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if store.saveError != nil { SaveFailureView() }

                HStack(alignment: .center, spacing: 14) {
                    CategoryIcon(category: categoryKey, cents: income ? 1 : -1, size: 42, symbol: needsReview ? "tag" : nil)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.display(20, .semibold))
                            .lineLimit(1)
                        if count > 0 {
                            Text(needsReview
                                 ? "\(count) \(noun) · Click any entry below to give it a category"
                                 : "\(count) \(noun) · \(share)% of \(income ? "money in" : "spending")")
                                .font(.callout)
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if needsReview {
                            Text("All caught up — no entries left here.")
                                .font(.callout)
                                .foregroundStyle(Palette.accent)
                        } else {
                            Text("No \(income ? "money in" : "purchases") in \(periodLabel).")
                                .font(.callout)
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    if cents > 0 {
                        money.quietCents(
                            cents,
                            size: 24,
                            weight: .bold,
                            color: income ? Palette.accent : Color.primary,
                            quiet: income ? Palette.accentMuted : Palette.muted,
                            signed: income
                        )
                        .monospacedDigit()
                        .fixedSize()
                        .contentTransition(.numericText(value: Double(cents)))
                        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: cents)
                    }
                }
                .panel()

                HistoryView(query: $searchQuery, scope: scope, onEdit: onEdit)
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 32)
            .padding(.top, 10)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                Color.clear
                    .frame(height: 0)
                    .onGeometryChange(for: Bool.self) { proxy in
                        detailHeaderBottomY > 0 && proxy.frame(in: .named("categoryDetailRoot")).minY < detailHeaderBottomY - 4
                    } action: { scrolled in
                        if detailScrolled != scrolled { detailScrolled = scrolled }
                    }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            detailHeaderBar(first: first, last: last, selected: selected, monthToDate: monthToDate)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named("categoryDetailRoot")).maxY
                } action: { maxY in
                    if abs(detailHeaderBottomY - maxY) > 0.5 { detailHeaderBottomY = maxY }
                }
        }
        .coordinateSpace(name: "categoryDetailRoot")
    }

    private func detailHeaderBar(first: YearMonth, last: YearMonth, selected: YearMonth, monthToDate: Bool) -> some View {
        HStack(spacing: 12) {
            Button(action: closeCategory) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityHidden(true)
                    Text("Back to Categories")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .buttonStyle(CategoryNavigationButtonStyle())
            .keyboardShortcut("[", modifiers: .command)
            .padding(.leading, -8)

            Spacer(minLength: 8)

            detailPeriodControl(first: first, last: last, selected: selected, monthToDate: monthToDate)
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 32)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background {
            ZStack(alignment: .bottom) {
                if detailScrolled {
                    if reduceTransparency {
                        Palette.bg
                    } else {
                        Rectangle().fill(.ultraThinMaterial)
                        Palette.bg.opacity(0.72)
                    }
                    Rectangle()
                        .fill(Palette.line.opacity(0.7))
                        .frame(height: 1)
                } else {
                    Palette.bg
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: detailScrolled)
        }
        .overlay(alignment: .bottom) {
            if detailScrolled && !reduceTransparency {
                LinearGradient(
                    colors: [Palette.bg.opacity(0.32), Palette.bg.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 8)
                .offset(y: 8)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func detailPeriodControl(first: YearMonth, last: YearMonth, selected: YearMonth, monthToDate: Bool) -> some View {
        if allTime {
            Text("All time")
                .font(.callout.weight(.medium))
                .foregroundStyle(Palette.muted)
        } else {
            HStack(spacing: 2) {
                if monthToDate {
                    Text("So far")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Palette.chip, in: Capsule())
                        .padding(.trailing, 4)
                        .help("Showing entries from the start of the month through today")
                }

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        month = selected.adding(-1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .disabled(selected <= first)
                .accessibilityLabel("Previous month")

                Button {
                    pickerYear = selected.year
                    choosingDetailMonth = true
                } label: {
                    HStack(spacing: 5) {
                        Text(selected.first.localDate.formatted(.dateTime.month(.wide).year()))
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .help("Jump to a month")
                .accessibilityHint("Opens a month picker")
                .popover(isPresented: $choosingDetailMonth, arrowEdge: .bottom) {
                    monthPicker(first: first, last: last, selected: selected, dismiss: { choosingDetailMonth = false })
                }

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        month = selected.adding(1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .disabled(selected >= last)
                .accessibilityLabel("Next month")
                .padding(.trailing, -8)
            }
            .buttonStyle(CategoryNavigationButtonStyle())
        }
    }
}

private struct HorizontalSlideModifier: ViewModifier {
    let offsetX: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content
            .offset(x: offsetX)
            .opacity(opacity)
    }
}

// MARK: - Cash Flow Card

/// Answers "Did I come out ahead or behind, and how do money in and money out compare?" in one glance.
private struct CashFlowCard: View {
    @Environment(\.insightsMoney) private var money
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let summary: Summary
    let monthToDate: Bool
    let allTime: Bool
    let periodLabel: String
    let previous: (name: String, shortName: String, spent: Cents, estimated: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if summary.spent == 0 && summary.income == 0 {
                emptyState
            } else {
                headlineRow
                Rectangle().fill(Palette.line.opacity(0.75)).frame(height: 1)
                flowBars
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line))
    }

    private var emptyState: some View {
        HStack(spacing: 14) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.muted)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.chip))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(allTime ? "No activity yet" : "Nothing recorded in \(periodLabel)")
                    .font(.display(17, .semibold))
                Text("Add spending or money in to see where your money goes and where it comes from.")
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 6)
    }

    private var headlineRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                verdictBlock
                Spacer(minLength: 12)
                if let previous { comparisonChip(previous) }
            }
            VStack(alignment: .leading, spacing: 10) {
                verdictBlock
                if let previous { comparisonChip(previous) }
            }
        }
    }

    private var verdictBlock: some View {
        let info = verdictInfo
        return VStack(alignment: .leading, spacing: 2) {
            Text(info.eyebrow)
                .font(.callout.weight(.medium))
                .foregroundStyle(Palette.muted)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                info.amountText
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText(value: Double(info.numericValue)))
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: info.numericValue)
            }
            info.explanation
                .font(.callout)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1)
        }
        .accessibilityElement(children: .combine)
    }

    private struct VerdictInfo {
        let eyebrow: String
        let amountText: Text
        let numericValue: Int
        let explanation: Text
    }

    private var verdictInfo: VerdictInfo {
        if summary.income > 0 && summary.spent > 0 {
            if summary.net > 0 {
                let keptPct = Int((Double(summary.net) / Double(summary.income) * 100).rounded())
                let explanation = keptPct > 0
                    ? "You kept \(keptPct)% of what came in"
                    : "You stayed under what came in"
                return VerdictInfo(
                    eyebrow: "Left over",
                    amountText: money.quietCents(
                        summary.net,
                        size: 32,
                        weight: .bold,
                        color: Palette.accent,
                        quiet: Palette.accentMuted,
                        signed: true
                    ),
                    numericValue: summary.net,
                    explanation: Text(explanation)
                )
            } else if summary.net == 0 {
                return VerdictInfo(
                    eyebrow: "Broke even",
                    amountText: money.quietCents(0, size: 32, weight: .bold, color: Color.primary, quiet: Palette.muted),
                    numericValue: 0,
                    explanation: Text("You spent the exact amount that came in")
                )
            } else {
                let explanation: Text = {
                    if let top = summary.byCategory.first, summary.spent > 0 {
                        let pct = Int((Double(top.cents) / Double(summary.spent) * 100).rounded())
                        let name = Categories.name(top.category)
                        let tint: Color = top.category == Categories.uncategorized || top.category == "other"
                            ? Color.primary
                            : Categories.tint(top.category, cents: -1)
                        return Text("Biggest spend: \(Text(name).fontWeight(.semibold).foregroundStyle(tint)) (\(pct)% of spending)")
                    }
                    return Text("Money out exceeded what came in")
                }()
                return VerdictInfo(
                    eyebrow: "Spent more than came in",
                    amountText: money.quietCents(
                        summary.net,
                        size: 32,
                        weight: .bold,
                        color: Palette.negative,
                        quiet: Palette.negative
                    ),
                    numericValue: summary.net,
                    explanation: explanation
                )
            }
        } else if summary.spent > 0 {
            return VerdictInfo(
                eyebrow: monthToDate ? "Spent so far" : "Total spent",
                amountText: money.quietCents(summary.spent, size: 32, weight: .bold, color: Color.primary, quiet: Palette.muted),
                numericValue: summary.spent,
                explanation: Text(allTime ? "No money in recorded yet" : "No money in recorded for this period yet")
            )
        } else {
            return VerdictInfo(
                eyebrow: monthToDate ? "Money in so far" : "Total money in",
                amountText: money.quietCents(
                    summary.income,
                    size: 32,
                    weight: .bold,
                    color: Palette.accent,
                    quiet: Palette.accentMuted,
                    signed: true
                ),
                numericValue: summary.income,
                explanation: Text(allTime ? "Nothing spent yet" : "Nothing spent in this period yet")
            )
        }
    }

    private func comparisonChip(_ prev: (name: String, shortName: String, spent: Cents, estimated: Bool)) -> some View {
        let diff = summary.spent - prev.spent
        let less = diff < 0
        let same = diff == 0
        let label = same
            ? "Same spending as \(prev.shortName)"
            : "\(prev.estimated ? "≈ " : "")\(money.string(abs(diff))) \(diff > 0 ? "more" : "less") than \(prev.shortName)"
        let icon = same ? "equal" : diff > 0 ? "arrow.up.right" : "arrow.down.right"
        let fg: Color = less ? Palette.accent : Palette.muted
        let bg: Color = less ? Palette.accent.opacity(0.10) : Color.primary.opacity(0.055)

        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .accessibilityHidden(true)
            Text(label)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Capsule().fill(bg))
        .fixedSize()
        .help("\(prev.name) spending: \(prev.estimated ? "about " : "")\(money.string(prev.spent))")
        .accessibilityLabel(same ? "Same spending as \(prev.name)" : "\(money.string(abs(diff))) \(diff > 0 ? "more" : "less") spent than \(prev.name), which was \(money.string(prev.spent))")
    }

    private var flowBars: some View {
        let scale = Double(max(summary.income, summary.spent, 1))
        let inRatio = summary.income > 0 ? Double(summary.income) / scale : 0
        let outRatio = summary.spent > 0 ? Double(summary.spent) / scale : 0
        let overflowSplit: Double? = (summary.income > 0 && summary.spent > summary.income)
            ? Double(summary.income) / Double(summary.spent)
            : nil

        return VStack(alignment: .leading, spacing: 11) {
            flowRow(
                title: "Money in",
                symbol: "arrow.down.left",
                count: summary.incomeCount,
                noun: summary.incomeCount == 1 ? "payment" : "payments",
                amountText: summary.income > 0 ? money.string(summary.income, signed: true) : money.string(0),
                amountColor: summary.income > 0 ? Palette.accent : Palette.muted,
                badgeTint: Palette.accent,
                badgeBackground: Palette.accent.opacity(0.13),
                ratio: inRatio,
                barColor: Palette.accent,
                overflowSplit: nil
            )

            flowRow(
                title: "Money out",
                symbol: "arrow.up.right",
                count: summary.spendingCount,
                noun: summary.spendingCount == 1 ? "purchase" : "purchases",
                amountText: money.string(summary.spent),
                amountColor: summary.spent > 0 ? Color.primary : Palette.muted,
                badgeTint: Color.primary,
                badgeBackground: Color.primary.opacity(0.08),
                ratio: outRatio,
                barColor: Color.primary.opacity(0.76),
                overflowSplit: overflowSplit
            )
        }
    }

    private func flowRow(
        title: String,
        symbol: String,
        count: Int,
        noun: String,
        amountText: String,
        amountColor: Color,
        badgeTint: Color,
        badgeBackground: Color,
        ratio: Double,
        barColor: Color,
        overflowSplit: Double?
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(badgeTint)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(badgeBackground))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(count > 0 ? "\(count) \(noun)" : "None")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 8)
                Text(amountText)
                    .font(.system(size: 14.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(amountColor)
            }

            GeometryReader { geo in
                let filled = ratio > 0 ? max(8, geo.size.width * ratio) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.06))
                    if let split = overflowSplit, filled > 0 {
                        let coveredWidth = max(4, filled * split)
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(barColor)
                                .frame(width: coveredWidth)
                            Rectangle()
                                .fill(Palette.surface)
                                .frame(width: 2)
                            Rectangle()
                                .fill(Palette.negative)
                                .frame(width: max(4, filled - coveredWidth - 2))
                        }
                        .frame(width: filled, alignment: .leading)
                        .clipShape(Capsule())
                    } else if filled > 0 {
                        Capsule()
                            .fill(barColor)
                            .frame(width: filled)
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: ratio)
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(amountText), \(count > 0 ? "\(count) \(noun)" : "none")")
    }
}

// MARK: - Breakdown Section (Stacked Bar + Category Rows)

private struct CategoryBreakdownSection: View {
    @Environment(\.insightsMoney) private var money
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let rows: [CategoryTotal]
    let total: Cents
    let totalCount: Int
    let income: Bool
    let emptyMessage: String
    var onSelect: (String) -> Void

    @State private var highlightedCategory: String?
    @FocusState private var focusedCategory: String?

    private var noun: String {
        income ? (totalCount == 1 ? "payment" : "payments") : (totalCount == 1 ? "purchase" : "purchases")
    }

    /// Distinct shades for income categories so the stacked bar stays in Pocket's green "money in" family
    /// while keeping every slice visually separable.
    private func barColor(for row: CategoryTotal, index: Int) -> Color {
        guard income else {
            return Categories.tint(row.category, cents: -1)
        }
        if row.category == Categories.uncategorized {
            return Palette.accentMuted
        }
        let opacities: [Double] = [1.0, 0.72, 0.50, 0.34]
        return Palette.accent.opacity(opacities[min(index, opacities.count - 1)])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader

            if rows.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: income ? "arrow.down.left" : "arrow.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.chip))
                        .accessibilityHidden(true)
                    Text(emptyMessage)
                        .font(.callout)
                        .foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 14).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
            } else {
                Card {
                    if rows.count > 1 && total > 0 {
                        CategoryStackedBar(
                            rows: rows,
                            total: total,
                            colorForRow: barColor(for:index:),
                            highlighted: $highlightedCategory,
                            onSelect: onSelect
                        )
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .padding(.bottom, 10)
                    }

                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, c in
                        let share = total > 0 ? Double(c.cents) / Double(total) : 0
                        Button {
                            onSelect(c.category)
                        } label: {
                            CategoryBreakdownRow(
                                total: c,
                                share: share,
                                income: income,
                                barTint: barColor(for: c, index: index),
                                showsBar: rows.count > 1,
                                highlighted: highlightedCategory == c.category,
                                dimmed: highlightedCategory != nil && highlightedCategory != c.category
                            )
                        }
                        .buttonStyle(CategoryRowButtonStyle())
                        .onHover { hovering in
                            withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1)) {
                                if hovering {
                                    highlightedCategory = c.category
                                } else if highlightedCategory == c.category {
                                    highlightedCategory = nil
                                }
                            }
                        }
                        .focusable()
                        .focusEffectDisabled()
                        .focused($focusedCategory, equals: c.category)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Palette.accent, lineWidth: focusedCategory == c.category ? 2 : 0)
                                .allowsHitTesting(false)
                        }
                        .help(c.category == Categories.uncategorized ? "Review uncategorized entries" : "See \(Categories.name(c.category)) entries in History")
                    }
                }
            }
        }
    }

    private var sectionHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.display(17, .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if total > 0 {
                money.quietCents(
                    total,
                    size: 14,
                    weight: .semibold,
                    color: income ? Palette.accent : Color.primary,
                    quiet: income ? Palette.accentMuted : Palette.muted,
                    signed: income,
                    smallCents: false
                )
                .monospacedDigit()
                Text("· \(totalCount) \(noun)")
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Interactive proportional stacked bar. Hovering a segment cross-highlights its row below; clicking opens it.
private struct CategoryStackedBar: View {
    @Environment(\.insightsMoney) private var money
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rows: [CategoryTotal]
    let total: Cents
    let colorForRow: (CategoryTotal, Int) -> Color
    @Binding var highlighted: String?
    var onSelect: (String) -> Void

    private static let gap: CGFloat = 2.5
    private static let minSegment: CGFloat = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let widths = segmentWidths(available: geo.size.width)
                HStack(spacing: Self.gap) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        let isHighlighted = highlighted == row.category
                        let isDimmed = highlighted != nil && !isHighlighted
                        let color = colorForRow(row, index)
                        let pct = total > 0 ? Int((Double(row.cents) / Double(total) * 100).rounded()) : 0
                        Button {
                            onSelect(row.category)
                        } label: {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(color)
                                .opacity(isDimmed ? 0.28 : 1)
                                .frame(width: widths[index], height: isHighlighted ? 12 : 10)
                                .frame(height: 12)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1)) {
                                if hovering {
                                    highlighted = row.category
                                } else if highlighted == row.category {
                                    highlighted = nil
                                }
                            }
                        }
                        .help("\(Categories.name(row.category)) · \(pct)% (\(money.string(row.cents)))")
                        .accessibilityLabel("\(Categories.name(row.category)), \(pct)%, \(money.string(row.cents))")
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: rows.map(\.cents))
            }
            .frame(height: 12)
        }
    }

    private func segmentWidths(available: CGFloat) -> [CGFloat] {
        guard !rows.isEmpty, available > 0 else { return [] }
        let usable = max(0, available - Self.gap * CGFloat(max(0, rows.count - 1)))
        guard usable > 0, total > 0 else { return Array(repeating: 0, count: rows.count) }

        let raw = rows.map { usable * CGFloat($0.cents) / CGFloat(total) }
        var adjusted = raw.map { max(Self.minSegment, $0) }
        let sum = adjusted.reduce(0, +)
        if sum > usable {
            let excess = sum - usable
            let shrinkable = adjusted.map { max(0, $0 - Self.minSegment) }
            let shrinkPool = shrinkable.reduce(0, +)
            if shrinkPool > 0 {
                for i in adjusted.indices {
                    adjusted[i] -= excess * (shrinkable[i] / shrinkPool)
                }
            } else {
                let even = usable / CGFloat(rows.count)
                adjusted = Array(repeating: even, count: rows.count)
            }
        }
        return adjusted
    }
}

private struct CategoryBreakdownRow: View {
    @Environment(\.insightsMoney) private var money
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let total: CategoryTotal
    let share: Double
    let income: Bool
    let barTint: Color
    let showsBar: Bool
    let highlighted: Bool
    let dimmed: Bool

    var body: some View {
        let sign: Cents = income ? 1 : -1
        let noun = income ? (total.count == 1 ? "payment" : "payments") : (total.count == 1 ? "purchase" : "purchases")
        let percent = Int((share * 100).rounded())
        let countText = "\(total.count) \(noun)"
        let name = Categories.name(total.category)
        let amount = money.string(total.cents, signed: income)
        let needsReview = total.category == Categories.uncategorized
        let subtitle = subtitleText(countText: countText)

        HStack(spacing: 12) {
            CategoryIcon(category: total.category, cents: sign, size: 36, symbol: needsReview ? "tag" : nil)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    if showsBar {
                        Text("\(percent)%")
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 8)
                    if needsReview {
                        Text("Review")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Palette.accent.opacity(0.11)))
                            .fixedSize()
                    }
                    Text(amount)
                        .font(.system(size: 14.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(income ? Palette.accent : Color.primary)
                        .fixedSize()
                }

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if showsBar {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.06))
                            Capsule()
                                .fill(barTint)
                                .frame(width: share > 0 ? max(5, geo.size.width * share) : 0)
                        }
                        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: share)
                    }
                    .frame(height: 4.5)
                    .padding(.top, 1)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.muted.opacity(highlighted ? 0.95 : 0.55))
                .offset(x: highlighted && !reduceMotion ? 2 : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 1), value: highlighted)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        // Outer Card is cornerRadius 14 with padding 6 -> inner radius 8 is exact concentric geometry.
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(highlighted ? Color.primary.opacity(0.05) : .clear)
        )
        .opacity(dimmed ? 0.62 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(amount)\(showsBar ? ", \(percent)% of \(income ? "money in" : "spending")" : ""), \(subtitle)")
        .accessibilityHint(needsReview ? "Review uncategorized entries" : "Open category history")
    }

    private func subtitleText(countText: String) -> String {
        guard !total.examples.isEmpty else { return countText }
        let extra = max(0, total.distinctLabels - total.examples.count)
        let joined = total.examples.joined(separator: ", ") + (extra > 0 ? " +\(extra) more" : "")
        return "\(countText) · \(joined)"
    }
}

// MARK: - Quiet Period Switch & Button Styles

/// Month or All time. Matches Subscriptions' quiet PeriodSwitch so the numbers stay the loudest thing on screen.
private struct InsightsPeriodSwitch: View {
    @Binding var allTime: Bool
    @FocusState private var focused: Bool
    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let thumb = RoundedRectangle(cornerRadius: 7, style: .continuous)
        HStack(spacing: 0) {
            option("Month", false)
            option("All time", true)
        }
        .background(alignment: allTime ? .trailing : .leading) {
            thumb
                .fill(colorScheme == .dark ? Color.white.opacity(0.18) : .white)
                .shadow(color: .black.opacity(0.11), radius: 1, y: 1)
                .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
                .frame(width: width / 2)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { choose($0.location.x >= width / 2) })
        .padding(2)
        // Concentric: inner thumb cornerRadius 7 + padding 2 = outer 9.
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 9, style: .continuous))
        .focusable(interactions: .activate).focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { choose($0.key == .rightArrow); return .handled }
        .onKeyPress(.space) { choose(!allTime); return .handled }
        .fixedSize()
        .accessibilityRepresentation {
            Picker("Period", selection: $allTime) {
                Text("Month").tag(false)
                Text("All time").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    private func option(_ title: String, _ value: Bool) -> some View {
        Text(title)
            .font(.system(size: 13, weight: allTime == value ? .semibold : .medium))
            .foregroundStyle(allTime == value ? Color.primary : Palette.muted)
            .frame(width: 74, height: 26)
    }

    private func choose(_ value: Bool) {
        guard value != allTime else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
            allTime = value
        }
    }
}

private struct CategoryNavigationButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        Control(configuration: configuration, selected: selected)
    }

    private struct Control: View {
        let configuration: Configuration
        let selected: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(selected ? Palette.accent : Color.primary.opacity(isEnabled ? 1 : 0.3))
                .padding(.horizontal, 8)
                .frame(minWidth: 30, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(backgroundColor)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .scaleEffect(configuration.isPressed && isEnabled && !reduceMotion ? 0.96 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }

        private var backgroundColor: Color {
            guard isEnabled else { return .clear }
            if selected { return Palette.accent.opacity(configuration.isPressed ? 0.18 : 0.12) }
            if configuration.isPressed { return Color.primary.opacity(0.11) }
            return hovering ? Color.primary.opacity(0.06) : .clear
        }
    }
}

private struct CategoryRowButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.992 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
    }
}

private extension Money {
    /// Convenience wrapper over `quietCents` that optionally prepends a quiet `+` for positive money-in figures.
    func quietCents(
        _ cents: Cents,
        size: CGFloat,
        weight: Font.Weight = .semibold,
        color: Color? = nil,
        quiet: Color = Palette.muted,
        signed: Bool,
        smallCents: Bool? = nil
    ) -> Text {
        let base = quietCents(cents, size: size, weight: weight, color: color, quiet: quiet, smallCents: smallCents)
        guard signed && cents > 0 else { return base }
        let useSmall = smallCents ?? (size >= 20)
        let smallFont = Font.system(size: useSmall ? (size * 0.58).rounded() : size, weight: weight)
        return Text("\(Text("+").font(smallFont).foregroundStyle(quiet))\(base)")
    }
}

private extension EnvironmentValues {
    /// The currency of the period on screen, which isn't always today's.
    @Entry var insightsMoney = Money(currency: "USD")
}
