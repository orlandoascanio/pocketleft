import PocketCore
import SwiftUI

/// Will the money last, what's coming, and what's left to spend: in that order.
struct PlanView: View {
    @EnvironmentObject var store: Store
    var onEdit: (EditTarget) -> Void
    @State private var previewWithoutOverdueIncome = false
    @State private var showAll = false
    @State private var showSchedules = false
    @State private var pendingStop: Rule?
    /// The purchase being tried, drawn on the chart as a dashed line.
    @State private var idea: PurchaseIdea?
    /// The day of the payment under the pointer, marked on the chart.
    @State private var highlighted: Day?
    /// The weekly amount while it's being dragged. It's saved when the drag ends.
    @State private var dragged: Cents?
    @State private var width: CGFloat = 760
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1) }

    var body: some View {
        // Until the day money comes in, when there's one without an amount: past it, nobody knows what there is.
        let moneyIn = store.moneyDate, days = moneyIn.map { max(1, store.today.days(until: $0) - 1) } ?? store.range
        let full = store.projection(includeOverdueIncome: !previewWithoutOverdueIncome)
        let planned = moneyIn == nil ? full : project(days)
        let pace = WeeklyPace(planned, usual: store.everyday?.weekly, chosen: store.weeklySpend)
        let weekly = pace == nil ? 0 : dragged ?? store.weeklySpend
        let p = weekly == 0 ? planned : project(days, everyday: WeeklyPace.perDay(weekly))
        // The chart keeps to the range, even with the date past its end.
        let chart = days > store.range ? project(store.range, everyday: p.everyday) : p
        let wide = width >= 640
        let pair = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    header(p)
                    SaveFailureView()
                    ForecastCard(projection: p, planned: planned, moneyIn: moneyIn, chart: chart, later: days < store.range ? full : nil, pace: pace, weekly: weekly, moving: dragged != nil, onPace: { amount, moving in
                        dragged = moving ? amount : nil
                        if !moving, store.weeklySpend != amount { store.weeklySpend = amount }
                    }, trial: trial(chart), highlighted: highlighted, wide: wide,
                                 withoutOverdueIncome: $previewWithoutOverdueIncome) {
                        onEdit(EditTarget(kind: .new(EntryDraft(spent: false, amount: "", label: ""))))
                    }
                    if store.loadError == nil {
                        pair {
                            // Without a planned income, the slider above says it all.
                            if store.payday != nil, moneyIn == nil { PaydayCard() }
                            TryPurchaseCard(everyday: pace == nil ? 0 : WeeklyPace.perDay(store.weeklySpend), includeOverdueIncome: !previewWithoutOverdueIncome,
                                            through: moneyIn == nil ? nil : p.end) { idea = $0 }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if store.liveRules.isEmpty {
                    nothingPlanned
                } else {
                    comingUp(full, left: p, moneyIn: moneyIn)
                    schedules(open: showSchedules || !full.steps.contains { !$0.occurrence.overdue })
                }
            }
            .frame(maxWidth: 760)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 32).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .onChange(of: p.overdueIncome) { _, amount in
            if amount == 0 { previewWithoutOverdueIncome = false }
        }
        .confirmationDialog("Stop “\(pendingStop?.label ?? "")”?", isPresented: Binding(
            get: { pendingStop != nil }, set: { if !$0 { pendingStop = nil } }), presenting: pendingStop) { r in
            Button(r.isOnce ? "Remove" : "Stop Repeating", role: .destructive) { store.removeRule(r.id) }
        } message: { _ in
            Text("Payments already logged stay in your history.")
        }
    }

    private func project(_ days: Int, everyday: Cents = 0) -> Projection {
        store.ledger.project(today: store.today, days: days, everyday: everyday, includeOverdueIncome: !previewWithoutOverdueIncome)
    }

    private func trial(_ p: Projection) -> Projection? {
        guard let idea, idea.day <= p.end else { return nil }
        return store.ledger.withPlannedPurchase(idea, label: idea.label ?? "Purchase")
            .project(today: store.today, days: p.days, everyday: p.everyday, includeOverdueIncome: !previewWithoutOverdueIncome)
    }

    private func header(_ p: Projection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // "Next month" and "Next year" would read as the ones after this.
            Text(store.range <= 31 ? "Next 30 days" : store.range >= 365 ? "Next 12 months" : "Next \(rangeName(store.range))")
                .font(.display(26, .bold)).tracking(-0.5).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            QuietSwitch(label: "How far ahead", options: [("1M", "1 month", 30), ("3M", "3 months", 91), ("6M", "6 months", 182), ("1Y", "1 year", 365)],
                        selection: $store.range)
        }
    }

    // MARK: - Coming up

    private struct PaymentGroup: Identifiable {
        let period: RenewalGroup.Period
        var steps: [Projection.Step]
        var id: RenewalGroup.Period { period }
    }

    private func groups(_ p: Projection) -> [PaymentGroup] {
        var groups: [PaymentGroup] = []
        for step in p.steps where !step.occurrence.overdue {
            let period = RenewalGroup.Period(step.occurrence.day, today: p.today)
            if groups.last?.period == period { groups[groups.count - 1].steps.append(step) }
            else { groups.append(PaymentGroup(period: period, steps: [step])) }
        }
        return groups
    }

    /// `left` has the balances, which stop at `moneyIn`.
    private func comingUp(_ p: Projection, left: Projection, moneyIn: Day?) -> some View {
        let all = groups(p)
        let balances = Dictionary(left.steps.map { ($0.id, $0.after) }, uniquingKeysWith: { first, _ in first })
        let firstAfter = moneyIn.flatMap { day in p.steps.first { !$0.occurrence.overdue && $0.occurrence.day >= day }?.id }
        // Whole months only, so each total matches the payments under it.
        var shown: [PaymentGroup] = []
        for group in all where showAll || shown.reduce(0, { $0 + $1.steps.count }) < 6 { shown.append(group) }
        let count = all.reduce(0) { $0 + $1.steps.count }
        let rules = Dictionary(store.liveRules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let waiting = store.waiting
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Coming up")
            Card {
                if !waiting.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(waiting.count) \(waiting.count == 1 ? "payment" : "payments") waiting for you to confirm")
                        Button("Review") { store.windowRequest = .waiting }.buttonStyle(AccentLinkButtonStyle())
                            .accessibilityLabel("Review payments waiting for you to confirm")
                    }
                    .font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                }
                if all.isEmpty {
                    Text("Nothing planned in the next \(rangeName(store.range)).").foregroundStyle(Palette.muted)
                        .padding(.horizontal, 10).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(shown) { group in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.period.title(today: store.today))
                        Spacer(minLength: 8)
                        Text(totals(group.steps.map(\.occurrence.cents))).monospacedDigit()
                    }
                    .font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    .padding(.leading, 10).padding(.trailing, PlanRow<EmptyView>.amountInset)
                    .padding(.top, group.id == shown.first?.id && waiting.isEmpty ? 8 : 18).padding(.bottom, 2)
                    .accessibilityElement(children: .combine)
                    ForEach(group.steps) { step in
                        if step.id == firstAfter, let moneyIn { arrives(moneyIn) }
                        if let rule = rules[step.occurrence.ruleID] {
                            UpcomingRow(step: step, left: balances[step.id], rule: rule, onHighlight: { on in
                                if on { highlighted = step.occurrence.day } else if highlighted == step.occurrence.day { highlighted = nil }
                            }, onEdit: { edit(rule) }) { actions(rule) }
                        }
                    }
                }
                if all.count > shown.count || showAll && count > 6 {
                    Button(showAll ? "Show less" : "Show all \(count) payments") { withAnimation(spring) { showAll.toggle() } }
                        .buttonStyle(AccentLinkButtonStyle())
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10).padding(.bottom, 8)
                }
            }
        }
    }

    /// Why the payments under it don't say what's left.
    private func arrives(_ day: Day) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(Palette.accent).accessibilityHidden(true)
            Text("Money comes in \(day.short). What's left after that depends on how much.").foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// "$4,200 in · $1,690 out"
    private func totals(_ cents: [Cents]) -> String {
        let into = cents.filter { $0 > 0 }.reduce(0, +), out = -cents.filter { $0 < 0 }.reduce(0, +)
        return [into > 0 ? "\(store.money.string(into)) in" : nil, out > 0 ? "\(store.money.string(out)) out" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var nothingPlanned: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Coming up")
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing planned yet").font(.headline)
                Text("Add bills, subscriptions, paychecks or money you expect, and they'll count in the forecast above.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                Button("Plan a Payment…") { onEdit(EditTarget(kind: .new(nil))) }.padding(.top, 8)
                    .disabled(store.loadError != nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
        }
    }

    // MARK: - Schedules

    /// Each schedule once, including paused ones and those past the range. Closed, because Coming up already shows the rest.
    private func schedules(open: Bool) -> some View {
        let rules = store.liveRules
        var outM = 0.0, inM = 0.0
        for r in rules where r.active && !r.isOnce {
            let m = Double(abs(r.cents)) * r.cadence.perMonth
            if r.cents < 0 { outM += m } else { inM += m }
        }
        let parts = [inM > 0 ? "\(store.money.whole(Int(inM))) in" : nil, outM > 0 ? "\(store.money.whole(Int(outM))) out" : nil].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(spring) { showSchedules = !open } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("All schedules").font(.display(17, .semibold))
                    Text("\(rules.count)").font(.callout).foregroundStyle(Palette.muted)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Spacer(minLength: 8)
                    if !parts.isEmpty {
                        Text("≈ \(parts.joined(separator: " · ")) a month").font(.callout).foregroundStyle(Palette.muted)
                    }
                }
                .monospacedDigit().padding(.horizontal, 4).padding(.vertical, 3).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(open ? "Hide schedules" : "Edit, pause or stop anything that repeats")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                Card {
                    ForEach(rules) { r in
                        PlanRow(rule: r, day: nil, tag: !r.active ? "paused" : !r.auto ? "you confirm" : nil, note: when(r),
                                amountNote: r.isOnce ? "expected" : "per \(r.cadence.unit)", action: { edit(r) }) { actions(r) }
                            .help("Edit \(r.label)")
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func when(_ r: Rule) -> String {
        if r.isOnce { return "One time · \(r.next.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))" }
        return "\(r.cadence.name) · next \(r.next.short)" + (r.remaining.map { left in
            guard left > 1 else { return " · last one" }
            let total = r.charged.map { Charge(currency: $0.currency, cents: abs($0.cents) * left) }
            return " · \(left) left, \(store.string(abs(r.cents) * left, total, signed: false))"
        } ?? "")
    }

    private func edit(_ r: Rule) { onEdit(EditTarget(kind: .rule(r))) }

    /// Edit, skip the next one, pause or stop: the same actions in the ⋯ menu and on right-click.
    @ViewBuilder
    private func actions(_ r: Rule) -> some View {
        Button("Edit…") { edit(r) }
        if !r.isOnce {
            Button("Skip \(r.next.short)") { store.skip(r.nextOccurrence(today: store.today)) }
                .disabled(!r.active)
            Button(r.active ? "Pause" : "Resume") { store.setActive(r.id, !r.active) }
            if r.cents < 0 && !r.isSubscription {
                Button("Show in Subscriptions") { store.setSubscription(r.id, true) }
            }
        }
        Divider()
        Button(r.isOnce ? "Remove…" : "Stop Repeating…", role: .destructive) { pendingStop = r }
    }
}

// MARK: - Rows

/// A payment, or the schedule it comes from. The amounts share one edge whatever else a row has.
private struct PlanRow<Actions: View>: View {
    @EnvironmentObject private var store: Store
    let rule: Rule
    /// Shown as a calendar date ahead of the icon.
    let day: Day?
    var tag: String? = nil
    let note: String
    let amountNote: String
    var amountNoteNegative = false
    let action: () -> Void
    @ViewBuilder var actions: Actions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .contextMenu { actions }
            Menu { actions } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .menuStyle(.button).buttonStyle(RoundButtonStyle(size: 28)).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Actions for \(rule.label)")
            .padding(.trailing, 4)
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(hovering ? 0.05 : 0)))
        .onHover { hovering = $0 }
    }

    private var label: some View {
        let soon = day.map { store.today.days(until: $0) <= 7 } ?? false
        return HStack(spacing: 12) {
            if let day {
                VStack(spacing: 0) {
                    Text(day.localDate, format: .dateTime.month(.abbreviated))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(soon ? Palette.accent : Palette.muted)
                    Text(day.localDate, format: .dateTime.day())
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(soon ? Palette.accent : Color.primary)
                }
                .frame(width: 32)
            }
            RuleIcon(rule: rule)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(rule.label).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let tag {
                        Text(tag).font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Palette.chip, in: Capsule()).fixedSize()
                    }
                }
                Text(note).font(.callout).foregroundStyle(Palette.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(store.string(rule.cents, rule.charged)).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(rule.cents > 0 ? Palette.accent : Color.primary)
                if !amountNote.isEmpty { Text(amountNote).font(.caption).foregroundStyle(amountNoteNegative ? Palette.negative : Palette.muted) }
            }
            .monospacedDigit().fixedSize()
        }
        .opacity(rule.active ? 1 : 0.55)
        .padding(.leading, 10).padding(.trailing, 10).padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension PlanRow where Actions == EmptyView {
    /// From the row's trailing edge to its amount: padding, gap, menu, padding.
    static var amountInset: CGFloat { 10 + 2 + 28 + 4 }
}

/// A payment on its way, with the balance it leaves. Clicking it logs, skips or edits it.
private struct UpcomingRow<Actions: View>: View {
    @EnvironmentObject private var store: Store
    let step: Projection.Step
    /// The balance it leaves, or nil once money has come in that nobody knows the amount of.
    let left: Cents?
    let rule: Rule
    let onHighlight: (Bool) -> Void
    let onEdit: () -> Void
    @ViewBuilder var actions: Actions
    @State private var open = false

    var body: some View {
        let o = step.occurrence
        PlanRow(rule: rule, day: o.day, note: SubscriptionRow.countdown(to: o.day, today: store.today),
                amountNote: left.map { "\(store.money.string($0)) \($0 < 0 ? "after" : "left")" } ?? "",
                amountNoteNegative: (left ?? 0) < 0, action: { open = true }) {
            if o.isNext {
                Button(o.cents > 0 ? "Mark as Received…" : "Mark as Paid…") { open = true }
                Divider()
            }
            actions
        }
        .onHover(perform: onHighlight)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            PaymentDetails(occurrence: o) { open = false; onEdit() }
                .presentationBackground(Palette.surface)
        }
    }
}
