import Charts
import PocketCore
import SwiftUI

struct PlanView: View {
    @EnvironmentObject var store: Store
    var onEdit: (EditTarget) -> Void
    @State private var previewWithoutOverdueIncome = false
    @State private var showAll = false
    @State private var pendingStop: Rule?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = store.projection(includeOverdueIncome: !previewWithoutOverdueIncome)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(p)
                if p.overdueIncome > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(previewWithoutOverdueIncome
                             ? "This preview leaves out \(store.money.string(p.overdueIncome)) in overdue income."
                             : "This forecast counts \(store.money.string(p.overdueIncome)) in overdue income as arriving today.")
                        Toggle("Preview without overdue income", isOn: $previewWithoutOverdueIncome)
                            .toggleStyle(.checkbox)
                    }
                    .font(.callout)
                }
                SaveFailureView()
                PaydayCard()
                TryPurchaseCard()
                Card {
                    ForecastChart(projection: p, money: store.money)
                        .frame(height: 240)
                        .padding(14)
                    everyday
                }
                comingUp(p)
                repeating
            }
            .frame(maxWidth: 760)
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

    private func header(_ p: Projection) -> some View {
        let t = p.runway.text(store.range)
        let d = { (day: Day) in day.localDate.formatted(.dateTime.month(.abbreviated).day()) }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) { forecastSummary(p, text: t, date: d); rangePicker }
            VStack(alignment: .leading, spacing: 14) { forecastSummary(p, text: t, date: d); rangePicker }
        }
    }

    private func forecastSummary(_ p: Projection, text t: (lead: String, strong: String), date d: (Day) -> String) -> some View {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(t.lead) \(t.strong)")
                    .font(.display(26, .semibold)).tracking(-0.3)
                    .foregroundStyle(p.runway.warn ? Palette.negative : Color.primary)
                Text("On \(d(p.end)): \(store.money.string(p.endBalance))"
                     + (p.lowBalance < p.start ? " · lowest \(store.money.string(p.lowBalance)) on \(d(p.lowDay))" : ""))
                    .foregroundStyle(.secondary).monospacedDigit()
                if !previewWithoutOverdueIncome, let months = store.monthsLeft {
                    Text(monthsLeftText(months)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Whether the forecast also counts what's usually spent day to day, and how much that is.
    @ViewBuilder
    private var everyday: some View {
        if let e = store.everyday {
            Divider().padding(.horizontal, 8)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Count everyday spending")
                    Text("≈ \(store.money.string(e.perDay)) a day, from a typical week of your last \(e.weeks) weeks. Scheduled payments are counted separately.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("Count everyday spending", isOn: $store.includeEveryday)
                    .toggleStyle(.switch).labelsHidden()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        } else if store.hasRecordedEntries {
            Divider().padding(.horizontal, 8)
            Text("Your forecast uses scheduled payments. After at least two weeks with everyday purchases, Pocket can estimate your usual daily spending.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private var rangePicker: some View {
            Picker("Range", selection: $store.range) {
                Text("1M").tag(30)
                Text("3M").tag(91)
                Text("6M").tag(182)
                Text("1Y").tag(365)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
    }

    @ViewBuilder
    private func comingUp(_ p: Projection) -> some View {
        let steps = p.steps.filter { !$0.occurrence.overdue }
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(title: "Coming up", meta: "Next \(rangeName(store.range))")
                Card {
                    ForEach(showAll ? steps : Array(steps.prefix(10))) { s in
                        let o = s.occurrence
                        HStack {
                            MoneyRow(category: o.category, title: o.label,
                                     note: o.day.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                                     cents: o.cents, rightNote: "then \(store.money.string(s.after))", rightNegative: s.after < 0)
                            if o.isNext { NextActions(occurrence: o) }
                        }
                    }
                    if steps.count > 10 {
                        Button(showAll ? "Show less" : "Show all \(steps.count)") { withAnimation(reduceMotion ? nil : .snappy) { showAll.toggle() } }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(10)
                    }
                }
            }
        }
    }

    private var repeating: some View {
        let rules = store.liveRules
        var outM = 0.0, inM = 0.0
        for r in rules where r.active && !r.isOnce {
            let m = Double(abs(r.cents)) * r.cadence.perMonth
            if r.cents < 0 { outM += m } else { inM += m }
        }
        var parts: [String] = []
        if outM > 0 { parts.append("\(store.money.whole(Int(outM))) out") }
        if inM > 0 { parts.append("\(store.money.whole(Int(inM))) in") }

        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Repeating & expected", meta: parts.isEmpty ? nil : "≈ " + parts.joined(separator: " · ") + " a month")
            if rules.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nothing planned yet. Add your bills, subscriptions and paychecks with a repeat schedule, or money you expect on a later date.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Plan a Payment…") { onEdit(EditTarget(kind: .new(nil))) }
                }
                .padding(.vertical, 12)
            } else {
                Card {
                    ForEach(rules) { r in
                        let when = r.isOnce
                            ? "One time · \(r.next.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
                            : "\(r.cadence.name) · next \(r.next.localDate.formatted(.dateTime.month(.abbreviated).day()))"
                                + (r.remaining.map { $0 == 1 ? " · last one" : " · \($0) left" } ?? "")
                        HStack(spacing: 2) {
                            Button { onEdit(EditTarget(kind: .rule(r))) } label: {
                                MoneyRow(category: r.category, symbol: r.isOnce ? "clock" : (r.category == nil ? "repeat" : nil), title: r.label,
                                     tag: !r.active ? "paused" : !r.auto ? "you confirm" : nil,
                                     note: when, cents: r.cents,
                                     rightNote: r.isOnce ? "expected" : "per \(r.cadence.unit)", dimmed: !r.active)
                            }
                                .buttonStyle(.plain)
                                .help("Edit \(r.label)")
                                .accessibilityHint("Open to edit this scheduled payment")
                                .contextMenu { actions(r) }
                            Menu { actions(r) } label: {
                                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                            }
                            .menuStyle(.button).buttonStyle(RoundButtonStyle(size: 28)).menuIndicator(.hidden).fixedSize()
                            .help("Skip, pause or stop \(r.label)")
                            .accessibilityLabel("Actions for \(r.label)")
                        }
                    }
                }
            }
        }
    }
}

extension Store {
    private var paydayLimit: Day { today.adding(days: 365) }
    /// The payday Plan estimates against: the one chosen, or the next scheduled income.
    var payday: Day? {
        if let chosen = Day(iso: paydayDate), chosen > today, chosen <= paydayLimit { return chosen }
        return suggestedPayday
    }
}

private struct PaydayCard: View {
    @EnvironmentObject var store: Store
    @State private var cushionText = ""

    private var maxPayday: Day { store.today.adding(days: 365) }
    private var suggestedPayday: Day? { store.suggestedPayday }
    private var payday: Day? { store.payday }
    private var cushion: Cents? {
        let text = cushionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains("-") && !text.contains("−") else { return nil }
        return text.isEmpty ? 0 : Money.parse(text, allowZero: true)
    }

    var body: some View {
        if store.loadError == nil {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Available until payday").font(.headline)
                    if let payday {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { inputs(payday) }
                            VStack(alignment: .leading, spacing: 8) { inputs(payday) }
                        }
                        if let cushion, let projection = store.ledger.projectBeforePayday(
                            today: store.today, payday: payday, everyday: store.everyday?.perDay ?? 0
                        ) {
                            let extra = projection.lowBalance - cushion
                            Text(extra < 0 ? "\(store.money.string(-extra)) short of your cushion" : "\(store.money.string(extra)) available to spend today")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(extra < 0 ? Palette.negative : Color.primary)
                            Text("Lowest projected balance before payday is \(store.money.string(projection.lowBalance)) on \(projection.lowDay.localDate.formatted(.dateTime.month(.abbreviated).day())).")
                                .font(.callout).foregroundStyle(.secondary)
                            Text((projection.everyday > 0 ? "Includes \(store.money.string(projection.everyday)) per day of usual spending. " :
                                  "Usual spending is unavailable until there’s enough history. ") + "Income awaiting confirmation is excluded.")
                                .font(.callout).foregroundStyle(.secondary)
                        } else {
                            Text("Enter a cushion of zero or more.").font(.callout).foregroundStyle(Palette.negative)
                        }
                    } else {
                        Text("Choose your next payday to see what you can spend before then.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Set Payday…") { store.paydayDate = store.today.adding(days: 7).iso }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { cushionText = Money.edit(store.paydayCushion) }
            .onChange(of: cushionText) { if let cushion { store.paydayCushion = cushion } }
        }
    }

    @ViewBuilder private func inputs(_ payday: Day) -> some View {
        DatePicker("Payday", selection: Binding(get: { payday.localDate }, set: { store.paydayDate = Day($0).iso }),
                   in: store.today.adding(days: 1).localDate...maxPayday.localDate, displayedComponents: .date)
        HStack(spacing: 6) {
            Text("Keep at least \(store.money.symbol)")
            TextField("Cushion", text: $cushionText).frame(width: 95).amountInput($cushionText)
        }
        if !store.paydayDate.isEmpty, suggestedPayday != nil {
            Button("Use Next Scheduled Income") { store.paydayDate = "" }.buttonStyle(.link)
        }
    }
}

/// "$200 on Wednesday": how a purchase would move the low point, saved only if the person goes ahead.
struct TryPurchaseCard: View {
    @EnvironmentObject var store: Store
    @State private var text: String
    @State private var name = ""
    @State private var confirmation: String?
    @State private var error: String?

    init(text: String = "") { _text = State(initialValue: text) }

    private static let dayFirst: Bool = {
        let pattern = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d"
        return (pattern.firstIndex(of: "d") ?? pattern.endIndex) < (pattern.firstIndex(of: "M") ?? pattern.endIndex)
    }()

    private var parsed: Result<PurchaseIdea, PurchaseParseError>? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : PurchaseParser.parse(t, today: store.today, dayFirst: Self.dayFirst)
    }

    var body: some View {
        if store.loadError == nil {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Try a purchase").font(.headline)
                    TextField("Purchase to try", text: $text, prompt: Text("$200 on Wednesday"))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .onChange(of: text) { confirmation = nil; error = nil }
                        .help("Type an amount and a day, like “45 tomorrow” or “1,200 on Dec 3 for a laptop”.")
                    switch parsed {
                    case nil:
                        Text(confirmation ?? "See how an amount on a given day changes your lowest balance. Nothing is saved unless you choose to.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    case .failure(let failure):
                        Text(message(failure)).font(.callout).foregroundStyle(.secondary)
                    case .success(let idea):
                        result(idea)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func message(_ failure: PurchaseParseError) -> String {
        switch failure {
        case .noAmount: "Start with an amount, like “200 on Wednesday”."
        case .unknownDay(let words): "Pocket didn’t recognize “\(words)” as a day. Try “tomorrow”, “Friday” or “Dec 3”."
        case .pastDay: "Choose today or a later day."
        case .tooFar: "Choose a day within the next year."
        }
    }

    private func short(_ day: Day) -> String { day.localDate.formatted(.dateTime.month(.abbreviated).day()) }

    @ViewBuilder private func result(_ idea: PurchaseIdea) -> some View {
        let money = store.money
        let check = store.ledger.checkPurchase(idea, today: store.today, days: store.range, everyday: store.forecastEveryday,
                                               payday: store.payday, paydayEveryday: store.everyday?.perDay ?? 0)
        let when = idea.day == store.today ? "today" : idea.day.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        VStack(alignment: .leading, spacing: 6) {
            Text("\(money.string(idea.cents)) \(idea.day == store.today ? "" : "on ")\(when)")
                .font(.title3.weight(.semibold)).monospacedDigit()
            Group {
                if let shortfall = check.after.hitZero, check.causesShortfall {
                    Text("Your balance would go below zero on \(short(shortfall)), down to \(money.string(check.after.lowBalance))"
                         + (check.after.lowDay == shortfall ? "." : " on \(short(check.after.lowDay))."))
                } else if check.lowersLowPoint {
                    Text("Lowest balance would be \(money.string(check.after.lowBalance)) on \(short(check.after.lowDay)), instead of \(money.string(check.before.lowBalance)).")
                } else {
                    Text("Your lowest balance stays \(money.string(check.before.lowBalance)) on \(short(check.before.lowDay)).")
                }
            }
            .foregroundStyle(check.after.lowBalance < 0 ? Palette.negative : Color.secondary)
            .monospacedDigit()
            if let before = check.paydayBefore, let after = check.paydayAfter, let payday = store.payday {
                let cushion = store.paydayCushion
                let left = after.lowBalance - cushion
                Text(left < 0
                     ? "Before payday on \(short(payday)), you’d be \(money.string(-left)) short of your cushion."
                     : "Available until payday on \(short(payday)) goes from \(money.string(max(0, before.lowBalance - cushion))) to \(money.string(left)).")
                    .foregroundStyle(left < 0 ? Palette.negative : Color.secondary)
                    .monospacedDigit()
            }
            Text("Based on scheduled payments\(store.forecastEveryday > 0 ? " and usual everyday spending" : ""). Nothing has been saved.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        HStack(spacing: 8) {
            TextField("Name", text: $name, prompt: Text(idea.label ?? "What is it?"))
                .textFieldStyle(.roundedBorder).frame(width: 180)
            Button(idea.day == store.today ? "Add to Today’s Spending" : "Save as Planned Expense") { save(idea) }
        }
        if let error { Text(error).font(.callout).foregroundStyle(Palette.negative) }
    }

    private func save(_ idea: PurchaseIdea) {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let label = typed.isEmpty ? idea.label : typed else { error = "Name the purchase first."; return }
        guard store.planPurchase(idea, label: label) else { error = "Couldn't save. Try again."; return }
        confirmation = idea.day == store.today
            ? "Added “\(label)” to today’s spending."
            : "Planned “\(label)” for \(short(idea.day)). It’s in Coming up, and you can edit or remove it there."
        name = ""
        text = ""
    }
}

extension PlanView {
    /// Edit, skip the next one, pause or stop: the same actions in the ⋯ menu and on right-click.
    @ViewBuilder
    func actions(_ r: Rule) -> some View {
        Button("Edit…") { onEdit(EditTarget(kind: .rule(r))) }
        if !r.isOnce {
            Button("Skip \(r.next.localDate.formatted(.dateTime.month(.abbreviated).day()))") {
                store.skip(r.nextOccurrence(today: store.today))
            }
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

/// "Got it" (with the real amount and date) and "Skip" for the next payment of a rule.
struct NextActions: View {
    @EnvironmentObject var store: Store
    let occurrence: Occurrence
    @State private var open = false
    @State private var amount = ""
    @State private var date = Date()
    @State private var error: String?

    var body: some View {
        Button(occurrence.cents > 0 ? "Got it…" : "Paid…") { open = true }
            .controlSize(.small)
            .popover(isPresented: $open, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(occurrence.label).font(.headline)
                    Text("Log it now with the real amount and date, or skip this one.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        TextField("Amount", text: $amount).textFieldStyle(.roundedBorder).frame(width: 100).amountInput($amount)
                        DatePicker("Actual payment date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                    }
                    HStack {
                        Button("Skip this one") { if store.skip(occurrence) { open = false } else { error = "Couldn't save. Try again." } }
                        Spacer()
                        Button(occurrence.cents > 0 ? "Got it" : "Paid") {
                            guard let c = Money.parse(amount) else { error = "Enter the actual amount, like 9.99."; return }
                            guard store.settle(occurrence, cents: occurrence.cents < 0 ? -c : c, on: Day(date)) else { error = "Couldn't save. Try again."; return }
                            open = false
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    }
                    if let error { Text(error).font(.caption).foregroundStyle(Palette.negative) }
                }
                .padding(16)
                .frame(width: 300)
                .onAppear { amount = Money.edit(occurrence.cents); date = Date(); error = nil }
            }
    }
}

/// The projected balance: it jumps when a payment lands, and slopes down with everyday spending.
struct ForecastChart: View {
    let projection: Projection
    let money: Money
    @State private var selected: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Sample: Identifiable {
        let index: Int
        let date: Date
        let value: Double
        var id: Int { index }
    }

    private struct PlottedPoint: Identifiable {
        let point: Projection.Point
        let date: Date
        var id: String { point.id }
    }

    private struct ChartData {
        let todayDate: Date
        let endDate: Date
        let plotted: [PlottedPoint]
        let samples: [Sample]
    }

    /// Precomputes local calendar dates once per render so scrubbing doesn't convert dates repeatedly.
    private var chartData: ChartData {
        let todayDate = projection.today.localDate
        let endDate = projection.end.localDate
        var plotted: [PlottedPoint] = []
        plotted.reserveCapacity(projection.points.count)
        var samples: [Sample] = []
        samples.reserveCapacity(projection.points.count * 2 + 1)
        for (i, p) in projection.points.enumerated() {
            let date = p.day == projection.today ? todayDate : p.day.localDate
            plotted.append(PlottedPoint(point: p, date: date))
            if i > 0 { samples.append(Sample(index: samples.count, date: date.addingTimeInterval(-60), value: Double(p.before) / 100)) }
            samples.append(Sample(index: samples.count, date: date, value: Double(p.balance) / 100))
        }
        samples.append(Sample(index: samples.count, date: endDate, value: Double(projection.endBalance) / 100))
        return ChartData(todayDate: todayDate, endDate: endDate, plotted: plotted, samples: samples)
    }

    private func selectedPoint(in plotted: [PlottedPoint]) -> PlottedPoint? {
        guard let selected else { return nil }
        return plotted.last { $0.date <= selected } ?? plotted.first
    }

    var body: some View {
        let data = chartData
        Chart {
            ForEach(data.samples) { s in
                AreaMark(x: .value("Day", s.date), y: .value("Balance", s.value), stacking: .unstacked)
                    .foregroundStyle(Palette.accent.opacity(0.1))
                LineMark(x: .value("Day", s.date), y: .value("Balance", s.value))
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ForEach(data.plotted.dropFirst()) { item in
                PointMark(x: .value("Day", item.date), y: .value("Balance", Double(item.point.balance) / 100))
                    .foregroundStyle(item.point.balance < 0 ? Palette.negative : Palette.accent)
                    .symbolSize(36)
            }
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.secondary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1))
            if let item = selectedPoint(in: data.plotted) {
                let p = item.point
                RuleMark(x: .value("Selected", item.date))
                    .foregroundStyle(Color.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(money.string(p.balance)).font(.headline).monospacedDigit()
                                .foregroundStyle(p.balance < 0 ? Palette.negative : Color.primary)
                            Text(p.day == projection.today ? "Today" : item.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(p.events) { e in
                                Text("\(e.label) \(money.string(e.cents, signed: true))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.line))
                    }
            }
        }
        .chartXScale(domain: data.todayDate...data.endDate)
        .chartXSelection(value: $selected)
        .chartYAxis {
            AxisMarks(position: .leading) { v in
                AxisGridLine().foregroundStyle(Palette.line)
                AxisValueLabel(anchor: .trailing) { if let d = v.as(Double.self) { Text(money.compact(Int(d * 100))) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .top)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.5), value: projection.days)
        .accessibilityLabel("Projected balance until \(data.endDate.formatted(date: .abbreviated, time: .omitted)), ending at \(money.string(projection.endBalance))")
    }
}
