import PocketCore
import SwiftUI

struct SubscriptionsView: View {
    @EnvironmentObject var store: Store
    var onEdit: (EditTarget) -> Void
    @State private var period = CostPeriod.month
    /// Crossed off the cost map to preview savings. Never saved, and never changes a schedule.
    @State private var crossedOff: Set<UUID> = []
    @State private var stopping: Rule?
    @State private var editingReminders: RenewalReminderTarget?
    @State private var othersOpen = false
    @State private var stoppedSavings: SavingsWin?
    @State private var sharingSavings: SavingsWin?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let summary = SubscriptionSummary(ledger: store.ledger, today: store.today)
        let suggestions = store.subscriptionSuggestions
        let suggestedRules = Set(suggestions.compactMap { $0.rule?.id })
        let otherRepeating = summary.otherRepeating.filter { !suggestedRules.contains($0.id) }
        // A subscription can be paused or deleted while it's crossed off.
        let without = crossedOff.intersection(summary.active.map(\.id))
        let picked = summary.colors(of: Categories.subscriptionTints.count) { BrandLogo.brand(for: $0.label) }
        // A service Pocket knows keeps its own color, to go with its logo.
        let colors = Dictionary(uniqueKeysWithValues: (summary.active + summary.paused).map { rule in
            (rule.id, BrandLogo.brand(for: rule.label)?.tint ?? Categories.subscriptionTints[picked[rule.id] ?? 0])
        })
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if summary.active.isEmpty {
                    HStack(spacing: 16) { heading; addButton }
                }
                SaveFailureView()
                if let win = stoppedSavings {
                    stoppedSavingsBanner(win)
                }
                if summary.active.isEmpty && summary.paused.isEmpty {
                    SubscriptionsEmptyView(canInclude: !summary.otherRepeating.isEmpty || !suggestions.isEmpty)
                }
                if !suggestions.isEmpty { found(suggestions) }
                if !summary.active.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SubscriptionCostHeader(summary: summary, without: without, period: $period,
                                               onReset: { crossOff(without, false) }, onStopPaying: { stopPaying(without) },
                                               action: { addButton })
                        SubscriptionMap(rules: summary.byCost, total: period == .month ? summary.monthly : summary.annual, period: period, without: without, colors: colors,
                                        onToggle: { crossOff([$0], !without.contains($0)) })
                    }
                    renewals(summary, without: without, colors: colors)
                    SubscriptionYearView(summary: summary, without: without, colors: colors)
                }
                if !summary.paused.isEmpty {
                    let pausedAnnual = summary.paused.reduce(0) { $0 + $1.annualCost }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            SectionTitle(title: "Not paying now", meta: "left out of your totals", inset: 0)
                            Spacer(minLength: 8)
                            Button("Share savings…") {
                                sharingSavings = SavingsWin(annualCents: pausedAnnual, count: summary.paused.count, money: store.money)
                            }
                            .buttonStyle(AccentLinkButtonStyle())
                            .help("Create a privacy-safe savings card to share")
                        }
                        Card { ForEach(summary.paused) { row($0, color: colors[$0.id]) } }
                    }
                }
                reminders
                if !otherRepeating.isEmpty {
                    others(otherRepeating)
                }
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 32).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.bg)
        .tint(Palette.accent)
        .sheet(item: $editingReminders) { target in
            RenewalReminderEditor(target: target, reminders: reminders(for: target))
        }
        .sheet(item: $sharingSavings) { win in
            SavingsCardSheet(win: win)
        }
        .alert("Delete the renewal schedule?", isPresented: Binding(
            get: { stopping != nil }, set: { if !$0 { stopping = nil } }), presenting: stopping) { rule in
            Button("Cancel", role: .cancel) {}
            Button("Delete Schedule", role: .destructive) { store.removeRule(rule.id) }
        } message: { rule in
            Text("Pocket will remove future charges and reminders for \(rule.label). Past payments stay in History.")
        }
    }

    private func reminders(for target: RenewalReminderTarget) -> [RenewalReminder] {
        switch target {
        case .defaults:
            return store.renewalReminders.defaults
        case .subscription(let id):
            let renewal = store.ledger.rules.first { $0.id == id }?.next
            return store.renewalReminders.reminders(for: id).filter { reminder in
                if case .relative = reminder { return true }
                return renewal.flatMap { reminder.date(for: $0) }.map { $0 > Date() } ?? false
            }
        }
    }

    private var heading: some View {
        Text("Subscriptions").font(.display(28, .semibold)).tracking(-0.3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var addButton: some View {
        Button { onEdit(EditTarget(kind: .subscription(nil))) } label: {
            Label("Add Subscription", systemImage: "plus")
        }.buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
            .disabled(store.loadError != nil)
    }

    private func crossOff(_ ids: Set<UUID>, _ on: Bool) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) {
            if on { crossedOff.formUnion(ids) } else { crossedOff.subtract(ids) }
        }
    }

    /// Keeps them in the list, out of the totals and the forecast, so it takes one click to bring them back.
    private func stopPaying(_ ids: Set<UUID>) {
        let targets = store.ledger.rules.filter { ids.contains($0.id) && $0.active }
        var stoppedAnnual: Cents = 0
        var stoppedCount = 0
        withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) {
            for rule in targets where store.setActive(rule.id, false) {
                crossedOff.remove(rule.id)
                stoppedAnnual += rule.annualCost
                stoppedCount += 1
            }
            if stoppedCount > 0 {
                stoppedSavings = SavingsWin(annualCents: stoppedAnnual, count: stoppedCount, money: store.money)
            }
        }
    }

    private func stoppedSavingsBanner(_ win: SavingsWin) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.accent)
            Text(win.hasAmount
                 ? "Stopped paying — that frees up \(store.money.string(win.annualCents))/year."
                 : "Stopped paying — \(win.count == 1 ? "1 subscription" : "\(win.count) subscriptions") out of your totals.")
                .font(.callout.weight(.medium))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Share savings card…") {
                sharingSavings = win
            }
            .buttonStyle(SettingsButtonStyle(tone: .accent))
            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0)) {
                    stoppedSavings = nil
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .buttonStyle(RoundButtonStyle(size: 24))
            .accessibilityLabel("Dismiss savings banner")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Palette.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.accent.opacity(0.22), lineWidth: 1))
        .transition(.opacity)
    }

    /// Repeating payments that could count as subscriptions. Opens like All schedules in Plan.
    private func others(_ rules: [Rule]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0)) { othersOpen.toggle() } } label: {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("Other repeating payments").font(.display(17, .semibold))
                    Text("\(rules.count)").font(.callout).foregroundStyle(Palette.muted).monospacedDigit()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(othersOpen ? 90 : 0))
                    Spacer(minLength: 8)
                }
                .padding(.vertical, 3).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(othersOpen ? "Hide repeating payments" : "Count one of these as a subscription")
            .accessibilityValue(othersOpen ? "Expanded" : "Collapsed")
            if othersOpen {
                Card {
                    ForEach(rules) { rule in
                        HStack(spacing: 4) {
                            MoneyRow(category: rule.category, title: rule.label, note: rule.cadence.name, cents: rule.cents, charged: rule.charged, dimmed: !rule.active)
                            Button("Include") { store.setSubscription(rule.id, true) }
                                .buttonStyle(SettingsButtonStyle(tone: .accent))
                                .help("Show \(rule.label) in Subscriptions without changing its category")
                                .accessibilityLabel("Include \(rule.label) in Subscriptions")
                                .padding(.trailing, 8)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
    }

    /// Payments already filed under Subscriptions, one step away from being tracked.
    private func found(_ suggestions: [SubscriptionSuggestion]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Found in your payments", meta: "not tracked yet", inset: 0)
            Card {
                ForEach(suggestions) { suggestion in
                    HStack(spacing: 8) {
                        SubscriptionBadge(label: suggestion.label, color: BrandLogo.brand(for: suggestion.label)?.tint ?? Palette.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(suggestion.label).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Text(note(suggestion)).font(.callout).foregroundStyle(Palette.muted).lineLimit(1)
                        }
                        .padding(.leading, 4)
                        Spacer(minLength: 8)
                        store.quiet(suggestion.cents, suggestion.charged, size: 15).monospacedDigit()
                        Button {
                            if let rule = suggestion.rule { store.setSubscription(rule.id, true) }
                            else { onEdit(EditTarget(kind: .subscriptionFrom(suggestion))) }
                        } label: {
                            Text(suggestion.rule == nil ? "Add…" : "Include").frame(minWidth: 44)
                        }
                        .buttonStyle(SettingsButtonStyle(tone: .accent))
                        .accessibilityLabel("\(suggestion.rule == nil ? "Add" : "Include") \(suggestion.label) in Subscriptions")
                        .disabled(store.loadError != nil)
                        Button { store.hideSuggestion(suggestion) } label: {
                            Image(systemName: "xmark").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Palette.muted)
                        }
                        .buttonStyle(RoundButtonStyle(size: 24))
                        .help("Hide until you pay for it again")
                        .accessibilityLabel("Hide \(suggestion.label)")
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
            }
        }
    }

    private func note(_ suggestion: SubscriptionSuggestion) -> String {
        let paid = "Paid \(suggestion.lastPaid.localDate.formatted(.dateTime.month(.abbreviated).day()))"
        if let rule = suggestion.rule { return "\(rule.cadence.name) · \(paid)" }
        return suggestion.unmatchedMonths.map { "\(paid) for \($0) months" } ?? paid
    }

    private func renewals(_ summary: SubscriptionSummary, without: Set<UUID>, colors: [UUID: Color]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Renewals", amount: store.money.quietCents(summary.charged(inNext: 30, without: without), size: 12),
                         meta: "in the next 30 days", inset: 0)
            Card {
                ForEach(Array(summary.renewals.enumerated()), id: \.element.id) { index, group in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.period.title(today: store.today)).foregroundStyle(group.period == .overdue ? Palette.negative : Palette.muted)
                        if group.period == .overdue {
                            Button("Review") { store.windowRequest = .waiting }.buttonStyle(AccentLinkButtonStyle())
                                .accessibilityLabel("Review overdue payments")
                        }
                        Spacer(minLength: 8)
                        Text(store.money.string(group.total(without: without))).foregroundStyle(Palette.muted).monospacedDigit()
                    }
                    .font(.callout.weight(.medium))
                    .padding(.leading, 10).padding(.trailing, 41).padding(.top, index > 0 ? 18 : 8).padding(.bottom, 2)
                    .accessibilityElement(children: .contain)
                    ForEach(group.rules) { row($0, color: colors[$0.id], crossedOff: without.contains($0.id)) }
                }
            }
        }
    }

    private func row(_ rule: Rule, color: Color?, crossedOff: Bool = false) -> some View {
        SubscriptionRow(rule: rule, color: color ?? Palette.muted, crossedOff: crossedOff,
                        onCrossOff: { crossOff([rule.id], !crossedOff) },
                        onEdit: { onEdit(EditTarget(kind: .subscription(rule))) },
                        onReminders: { editingReminders = .subscription(rule.id) },
                        onStopPaying: { stopPaying([rule.id]) },
                        onStop: { stopping = rule })
    }

    private var reminders: some View {
        Card {
            HStack(spacing: 12) {
                CategoryIcon(category: nil, cents: -1, symbol: "bell")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remind me before renewals").font(.system(size: 13.5, weight: .medium))
                    if store.subscriptionReminders {
                        Text(store.reminderMessage ?? "\(store.renewalReminders.defaults.count) per renewal by default")
                            .font(.caption).foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if store.subscriptionReminders {
                    Button("Defaults…") { editingReminders = .defaults }
                        .buttonStyle(SettingsButtonStyle())
                        .accessibilityLabel("Change default renewal reminders")
                }
                Toggle("Remind me before renewals", isOn: $store.subscriptionReminders)
                    .labelsHidden()
                    .toggleStyle(.switch).controlSize(.small)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension RenewalGroup.Period {
    func title(today: Day) -> String {
        switch self {
        case .overdue: return "Overdue"
        case .nextSevenDays: return "Next 7 days"
        case .month(let month):
            let date = month.first.localDate
            if month == today.yearMonth { return "Later in \(date.formatted(.dateTime.month(.wide)))" }
            // A year or more away, the name alone would read as the closer one.
            return date.formatted(month < today.yearMonth.adding(12) ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
        }
    }
}

/// When a subscription renews, and what that renewal charges.
struct SubscriptionRow: View {
    @EnvironmentObject private var store: Store
    @State private var showingRenewal = false
    @State private var hovering = false
    let rule: Rule
    let color: Color
    let crossedOff: Bool
    let onCrossOff: () -> Void
    let onEdit: () -> Void
    let onReminders: () -> Void
    let onStopPaying: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button {
                if rule.active { showingRenewal = true } else { onEdit() }
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityHint(rule.active ? "Shows renewal dates" : "Edits this subscription")
            .contextMenu { managementActions }
            .popover(isPresented: $showingRenewal, arrowEdge: .bottom) {
                SubscriptionDetails(rule: rule, color: color, onReminders: { showingRenewal = false; onReminders() },
                                    onEdit: { showingRenewal = false; onEdit() },
                                    onStopPaying: { showingRenewal = false; onStopPaying() })
            }
            if !rule.active {
                Button("Resume") { store.setActive(rule.id, true) }
                    .buttonStyle(SettingsButtonStyle())
                    .help("Count \(rule.label) in your totals again")
                    .accessibilityLabel("Resume \(rule.label)")
            }
            Menu {
                managementActions
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(Palette.muted)
            .accessibilityLabel("Manage \(rule.label)").padding(.trailing, 8)
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(hovering ? 0.05 : 0)))
        .onHover { hovering = $0 }
    }

    private var label: some View {
        // Nil when the date is far enough away to stay quiet.
        let highlight: Color? = rule.next < store.today ? Palette.negative : store.today.days(until: rule.next) <= 7 ? Palette.accent : nil
        return HStack(spacing: 12) {
            if rule.active {
                VStack(spacing: 0) {
                    Text(rule.next.localDate, format: .dateTime.month(.abbreviated))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(highlight ?? Palette.muted)
                    Text(rule.next.localDate, format: .dateTime.day())
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(highlight ?? Color.primary)
                }
                .frame(width: 32)
            }
            SubscriptionBadge(label: rule.label, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(rule.label).font(.system(size: 15, weight: .semibold)).strikethrough(crossedOff).lineLimit(1)
                if rule.active {
                    Text(Self.countdown(to: rule.next, today: store.today)).font(.callout)
                        .foregroundStyle(rule.next < store.today ? Palette.negative : Palette.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                store.quiet(rule.cents, rule.charged, size: 17).monospacedDigit()
                    .strikethrough(crossedOff)
                Text(rule.charged == nil ? rule.cadence.name : "\(rule.cadence.name) · ≈ \(store.money.string(-rule.cents))")
                    .font(.caption).foregroundStyle(Palette.muted).monospacedDigit()
            }
        }
        .opacity(!rule.active || crossedOff ? 0.55 : 1)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var managementActions: some View {
        Button("Edit Subscription…", systemImage: "pencil", action: onEdit)
        if rule.active {
            Button("Renewal Reminders…", systemImage: "bell", action: onReminders)
            Button(crossedOff ? "Put Back in Total" : "See Total Without It", systemImage: crossedOff ? "arrow.uturn.backward" : "strikethrough",
                   action: onCrossOff)
        }
        Divider()
        if rule.active {
            Button("I Stopped Paying", systemImage: "xmark.circle", action: onStopPaying)
        } else {
            Button("Resume", systemImage: "play.circle") { store.setActive(rule.id, true) }
        }
        Divider()
        Button(role: .destructive, action: onStop) {
            Label("Delete Schedule…", systemImage: "trash")
        }
    }

    static let stopPayingHelp = "Takes it out of your totals and forecast. Pocket can't cancel it for you: do that with the service."

    static func countdown(to day: Day, today: Day) -> String {
        let days = today.days(until: day)
        switch days {
        case ..<(-1): return "\(-days) days overdue"
        case -1: return "1 day overdue"
        case 0: return "Today"
        case 1: return "Tomorrow"
        case 2..<60: return "In \(days) days"
        default: return "In \(Int((Double(days) / 30.44).rounded())) months"
        }
    }
}

/// One subscription up close: what it charges next, and what it has cost so far.
struct SubscriptionDetails: View {
    @EnvironmentObject private var store: Store
    let rule: Rule
    let color: Color
    let onReminders: () -> Void
    let onEdit: () -> Void
    let onStopPaying: () -> Void

    var body: some View {
        let later = (1...3).filter { n in rule.remaining.map { n < $0 } ?? true }.map { rule.occurrence(rule.posted + $0) }
        let logged = store.ledger.entries.filter { $0.ruleID == rule.id && $0.cents < 0 }
        return VStack(spacing: 14) {
            PopoverHeader(title: rule.label, note: (rule.next < store.today ? "Overdue since " : "Renews ") + short(rule.next), cents: rule.cents,
                          charged: rule.charged) {
                SubscriptionBadge(label: rule.label, color: color)
            }
            if !later.isEmpty || !logged.isEmpty {
                PopoverRows {
                    ForEach(Array(later.enumerated()), id: \.element) { index, day in
                        if index > 0 { PopoverDivider() }
                        charge(index == 0 ? "Then \(short(day))" : short(day), store.string(rule.cents, rule.charged))
                    }
                    if !logged.isEmpty {
                        if !later.isEmpty { PopoverDivider() }
                        charge("Paid so far, \(logged.count) \(logged.count == 1 ? "time" : "times")", store.money.string(logged.reduce(0) { $0 + $1.cents }, signed: true))
                    }
                }
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button("Reminders…", action: onReminders)
                    Button("Edit…", action: onEdit).accessibilityLabel("Edit subscription")
                }
                Button("I Stopped Paying", action: onStopPaying).help(SubscriptionRow.stopPayingHelp)
            }
            .buttonStyle(WideButtonStyle())
        }
        .foregroundStyle(Palette.ink)
        .padding(16)
        .frame(width: 300)
        .presentationBackground(Palette.surface)
    }

    private func short(_ day: Day) -> String {
        day.localDate.formatted(day.yearMonth.year == store.today.yearMonth.year ? .dateTime.weekday(.abbreviated).month(.abbreviated).day()
                                                                                 : .dateTime.month(.abbreviated).day().year())
    }

    private func charge(_ title: String, _ amount: String) -> some View {
        PopoverRow(title: title) { Text(amount).fontWeight(.medium).monospacedDigit() }
            .accessibilityElement(children: .combine)
    }
}
