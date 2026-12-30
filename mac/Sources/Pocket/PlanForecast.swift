import Charts
import PocketCore
import SwiftUI

extension Day {
    /// "Mar 27"
    var short: String { localDate.formatted(.dateTime.month(.abbreviated).day()) }
}

extension Projection {
    /// The day the money runs out when nothing is planned to come in. The chart stops there: past it,
    /// every balance would only say that nobody has added their income yet.
    var outOfMoney: Day? { moneyIn == 0 && lateIncome.isEmpty ? hitZero : nil }
}

/// "You can spend about $76 a week", and how that compares with a usual week.
struct SpendingWords: Equatable {
    /// nil when the balance is below zero at some point whatever gets spent, so there's no amount to give.
    var room: String?
    var usual: String?
    /// The usual week costs more than there is.
    var over = false

    /// `by`: the day money comes in, when that's what the projection runs up to.
    init(_ projection: Projection, usual: EverydaySpending?, money: Money, by: Day? = nil) {
        guard let allowance = projection.allowance else {
            // An amount someone can't pay for isn't one to compare with, but the date above leaves it out.
            if projection.hitZero != nil, let usual {
                self.usual = "That's before the \(money.whole(usual.weekly)) a week you usually spend."
                over = true
            }
            return
        }
        // Under a week away, "a week" would promise money there isn't.
        let short = allowance.days < 7
        let cents = short ? allowance.total : allowance.weekly
        let typical = usual.map { short ? $0.perDay * allowance.days : $0.weekly }
        // Rounded down: it's a limit.
        let whole = cents / 100 * 100
        let until = (allowance.until == projection.end ? by : allowance.until).map { " until \($0.short)" } ?? ""
        if whole > 0 {
            room = "You can spend about \(money.whole(whole))\(short ? "" : " a week")\(until)."
        } else {
            room = "There's nothing left for anything else\(until)."
        }
        guard let typical else { return }
        over = typical > cents
        let amount = "about \(money.whole(typical))\(short ? " in that time" : over || whole == 0 ? " a week" : "")"
        self.usual = over && whole > 0 ? "You usually spend more: \(amount)." : "You usually spend \(amount)."
    }
}

/// The forecast in one card: where planned payments leave the balance, what that is a week, and when.
/// Nothing in it is a guess. What usually gets spent is only there to compare with, and spending counts once someone says how much.
struct ForecastCard: View {
    @EnvironmentObject private var store: Store
    let projection: Projection
    /// The same forecast without the weekly spending.
    var planned: Projection? = nil
    /// The day money comes in, when nobody knows how much. The forecast stops there.
    var moneyIn: Day? = nil
    /// What the chart draws, when it isn't the same days: the range chosen, whatever the date above.
    var chart: Projection? = nil
    /// The planned payments past `moneyIn`, for the chart.
    var later: Projection? = nil
    /// The weekly amounts to choose from, or nil when there's nothing left to spend.
    var pace: WeeklyPace? = nil
    var weekly: Cents = 0
    /// While the amount is dragged, everything follows it without catching up.
    var moving = false
    var onPace: (Cents, Bool) -> Void = { _, _ in }
    /// The same forecast with the purchase being tried.
    let trial: Projection?
    /// The payment pointed at in Coming up.
    let highlighted: Day?
    let wide: Bool
    @Binding var withoutOverdueIncome: Bool
    var onAddIncome: () -> Void = {}
    @State private var showSources = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                VStack(alignment: .leading, spacing: 10) {
                    // Room for every line it can have, so the slider stays under the pointer.
                    verdict.frame(minHeight: pace == nil ? nil : projection.moneyIn > 0 ? 96 : 80, alignment: .top)
                    if pace == nil { spending }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                breakdown.frame(width: wide ? 340 : nil)
            }
            if let pace {
                PacePlanner(pace: pace, weekly: weekly, words: SpendingWords(planned ?? projection, usual: store.everyday, money: store.money, by: moneyIn),
                            wide: wide, onChange: onPace)
                    .padding(.top, 6)
            }
            ForecastChart(projection: chart ?? projection, planned: weekly > 0 ? planned.map { store.ledger.project(today: $0.today, days: (chart ?? $0).days, includeOverdueIncome: !withoutOverdueIncome) } : nil,
                          later: later, moneyIn: moneyIn, trial: trial, money: store.money,
                          rules: Dictionary(store.liveRules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                          highlighted: highlighted, moving: moving)
                .frame(height: 262)
                .padding(.top, pace == nil ? 0 : -10)
        }
        .panel()
    }

    // MARK: Where it ends up

    private struct Verdict {
        let eyebrow: String
        let headline: Text
        let spoken: String
        var notes: [String] = []
    }

    private var verdict: some View {
        let v = verdictInfo
        return VStack(alignment: .leading, spacing: 2) {
            Text(v.eyebrow).font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
            v.headline
                .monospacedDigit().lineLimit(2).minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(projection.endBalance)))
                .animation(reduceMotion || moving ? nil : .spring(response: 0.35, dampingFraction: 1), value: projection.endBalance)
            ForEach(v.notes, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                .font(.callout).foregroundStyle(Palette.muted).monospacedDigit()
        }
        .accessibilityElement()
        .accessibilityLabel(([v.eyebrow + " " + v.spoken] + v.notes).joined(separator: ". "))
        .accessibilityAddTraits(.isHeader)
    }

    private var verdictInfo: Verdict {
        let p = projection, money = store.money, runway = p.runway
        let words = runway.text(p.days)
        func amount(_ color: Color, _ quiet: Color) -> Text { money.quietCents(p.endBalance, size: 32, weight: .bold, color: color, quiet: quiet) }
        func date(_ text: String, _ color: Color) -> Text { Text(text).font(.system(size: 30, weight: .bold)).foregroundStyle(color).tracking(-0.6) }
        let lowest = "Lowest: \(money.string(p.lowBalance)) on \(p.lowDay.short)"
        let after = [p.moneyOut > 0 ? "planned payments" : nil, weekly > 0 ? "\(money.whole(weekly)) a week" : nil].compactMap { $0 }
        switch runway {
        case .lastsPast:
            let dips = p.lowBalance < min(p.start, p.endBalance) && p.lowDay != p.today
            let when = p.end.short + (p.days >= 365 ? ", \(String(p.end.year))" : "")
            return Verdict(eyebrow: moneyIn.map { "Left on \($0.short), before money comes in" } ?? "Left on \(when)", headline: amount(Palette.accent, Palette.accentMuted), spoken: money.string(p.endBalance),
                           notes: [after.isEmpty ? nil : "After \(after.joined(separator: " and "))", dips ? lowest : nil].compactMap { $0 })
        case .runsOut(let day):
            return Verdict(eyebrow: words.lead, headline: date(words.strong, Palette.negative), spoken: words.strong,
                           notes: [SubscriptionRow.countdown(to: day, today: p.today)] + (p.outOfMoney == nil ? [lowest] : []))
        case .belowForWholeRange:
            return Verdict(eyebrow: moneyIn.map { "Below zero until \($0.short), when money comes in" } ?? "\(words.lead) \(words.strong)", headline: amount(Palette.negative, Palette.negative),
                           spoken: money.string(p.endBalance), notes: ["On \(p.end.short)"])
        case .backAboveOnce, .backAboveOn:
            return Verdict(eyebrow: words.lead, headline: date(words.strong, Palette.accent), spoken: words.strong,
                           notes: ["Then \(money.string(p.endBalance)) by \(p.end.short)."])
        }
    }

    // MARK: What there is to spend

    /// What someone can do with the forecast: how much is free each week, next to what they usually spend.
    @ViewBuilder private var spending: some View {
        let words = SpendingWords(projection, usual: store.everyday, money: store.money, by: moneyIn)
        VStack(alignment: .leading, spacing: 3) {
            if let room = words.room {
                Text(room).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
            }
            if let usual = words.usual {
                // The link goes on the same line when there's room.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) { compared(usual, over: words.over).fixedSize(); weeksLink }
                    VStack(alignment: .leading, spacing: 3) { compared(usual, over: words.over); weeksLink }
                }
            } else if store.everydaySources != nil {
                weeksLink
            } else if store.hasRecordedEntries {
                Text("After two weeks of purchases, you'll see what you usually spend here.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            if projection.outOfMoney != nil, moneyIn == nil {
                Text("No income is planned, so your balance can only go down.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }
            // Two ways out of it: an income with its amount, or only the day.
            HStack(spacing: 8) {
                if projection.outOfMoney != nil, moneyIn == nil {
                    Button("Add Income…", action: onAddIncome).buttonStyle(WellButtonStyle()).fixedSize().disabled(store.loadError != nil)
                }
                MoneyDateButton()
            }
            .padding(.top, 6)
        }
        .monospacedDigit()
    }

    private func compared(_ usual: String, over: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if over { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Palette.cautionIcon).accessibilityHidden(true) }
            Text(usual).foregroundStyle(over ? Palette.caution : Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private var weeksLink: some View {
        Button("See your weeks") { showSources = true }.buttonStyle(AccentLinkButtonStyle()).fixedSize()
            .popover(isPresented: $showSources, arrowEdge: .bottom) { EverydaySourcesView().presentationBackground(Palette.surface) }
    }

    // MARK: What takes it there

    /// Today's balance, and everything planned that changes it: green comes in, red goes out. The amounts add up to the one at the end.
    /// Late income might not come, so it has a switch.
    private var breakdown: some View {
        let p = projection, money = store.money
        // Late income has its own line, so it isn't counted twice.
        let late = p.lateIncome, planned = p.moneyIn - (withoutOverdueIncome ? 0 : p.overdueIncome)
        let into = p.steps.filter { $0.occurrence.cents > 0 }.count - (withoutOverdueIncome ? 0 : late.count)
        let out = p.steps.filter { $0.occurrence.cents < 0 }.count
        return VStack(alignment: .leading, spacing: 9) {
            line("Today's balance", amount: money.string(p.start), color: p.start < 0 ? Palette.negative : .primary)
            if into > 0 {
                line("Planned income", count: into, amount: money.string(planned, signed: true), color: Palette.accent)
            }
            if !late.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    line("Late income", amount: withoutOverdueIncome ? "Not counted" : money.string(p.overdueIncome, signed: true),
                         color: withoutOverdueIncome ? Palette.muted : Palette.accent) {
                        counted("Count late income", isOn: Binding(get: { !withoutOverdueIncome }, set: { withoutOverdueIncome = !$0 }))
                            .help("Turn this off to see the forecast without it.")
                    }
                    source(lateText(late), link: late.count == 1 ? "Did it arrive?" : "Did they arrive?") { store.windowRequest = .waiting }
                }
            }
            if out > 0 {
                line("Planned payments", count: out, amount: money.string(-p.moneyOut), color: Palette.negative)
            } else {
                line("Planned payments", amount: money.string(0), color: Palette.muted)
            }
            // There from the start, so choosing an amount doesn't push the slider down.
            if pace != nil {
                line("Everyday spending", amount: money.string(-p.everydayTotal), color: p.everyday > 0 ? Palette.negative : Palette.muted)
            }
        }
    }

    /// "Freelance client was due Dec 23." Late is anything due before today, however far ahead the forecast looks.
    private func lateText(_ late: [Occurrence]) -> String {
        let oldest = late[0].day.short + (late[0].day.year == projection.today.year ? "" : ", \(String(late[0].day.year))")
        guard late.count > 1 else { return "\(late[0].label) was due \(oldest)." }
        return Set(late.map(\.label)).count == 1 ? "\(late.count) payments from \(late[0].label), since \(oldest)."
            : "\(late.count) payments, the oldest due \(oldest)."
    }

    private func counted(_ label: String, isOn: Binding<Bool>) -> some View {
        Toggle(label, isOn: isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
    }

    /// Why something might not happen, and the way to check it.
    private func source(_ text: String, link: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(text).font(.callout).foregroundStyle(Palette.muted).lineLimit(2)
            Button(link, action: action).buttonStyle(AccentLinkButtonStyle()).fixedSize()
        }
        .monospacedDigit()
    }

    private func line(_ title: String, count: Int? = nil, amount: String, color: Color, @ViewBuilder control: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(title).fixedSize()
                if let count {
                    Text("\(count)").font(.caption.weight(.semibold)).foregroundStyle(color)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(color.opacity(0.12), in: Capsule())
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title + (count.map { ", \($0) \($0 == 1 ? "payment" : "payments")" } ?? ""))
            .accessibilityValue(amount)
            control()
            Spacer(minLength: 8)
            Text(amount).fontWeight(.semibold).foregroundStyle(color).fixedSize()
                .contentTransition(.numericText())
                .animation(reduceMotion || moving ? nil : .spring(response: 0.35, dampingFraction: 1), value: amount)
                .accessibilityHidden(true)
        }
        .monospacedDigit()
        .frame(minHeight: 18)
    }
}

/// The purchases behind "You usually spend". Unticking a category leaves it out everywhere that's used.
struct EverydaySourcesView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Everyday spending").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Purchases you logged that aren't planned payments.")
                    .font(.callout).foregroundStyle(Palette.muted)
            }
            if let sources = store.everydaySources {
                weeks(sources)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Untick what you don't want counted").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    ForEach(sources.shares) { row($0) }
                }
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 340)
    }

    /// Every week as it went, because an average alone reads as a rule.
    @ViewBuilder private func weeks(_ sources: EverydaySources) -> some View {
        let money = store.money
        if let e = store.everyday {
            let top = max(e.history.max() ?? 0, 1)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(e.history.indices, id: \.self) { i in
                        let cents = e.history[i]
                        VStack(spacing: 3) {
                            Text(money.compact(cents)).font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.muted)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Palette.accent.opacity(!e.knowsRange || (e.low...e.high).contains(cents) ? 0.75 : 0.3))
                                .frame(height: max(2, 56 * CGFloat(cents) / CGFloat(top)))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 74, alignment: .bottom)
                .accessibilityElement()
                .accessibilityLabel("Your last \(e.weeks) weeks, oldest first: " + e.history.map(money.whole).joined(separator: ", "))
                HStack {
                    Text("\(e.weeks) weeks ago")
                    Spacer(minLength: 8)
                    Text("Last week")
                }
                .font(.caption).foregroundStyle(Palette.muted)
                Text("You usually spend about \(money.whole(e.weekly)) a week."
                     + (e.knowsRange && e.history.contains { !(e.low...e.high).contains($0) } ? " Pale weeks were unusual, so they count for less." : ""))
                    .font(.callout).foregroundStyle(Palette.muted).padding(.top, 4)
            }
        } else {
            Text("Nothing here is counted.").font(.callout).foregroundStyle(Palette.muted)
        }
    }

    private func row(_ share: EverydaySources.Share) -> some View {
        let id = share.category == Categories.uncategorized ? nil : share.category
        let on = !store.everydayExcluded.contains(share.category)
        return Toggle(isOn: Binding(get: { on }, set: { if $0 { store.everydayExcluded.remove(share.category) } else { store.everydayExcluded.insert(share.category) } })) {
            HStack(spacing: 8) {
                CategoryIcon(category: id, cents: -1, size: 24)
                Text(Categories.name(id)).lineLimit(1)
                Text("\(share.count) \(share.count == 1 ? "purchase" : "purchases")").font(.callout).foregroundStyle(Palette.muted).fixedSize()
                Spacer(minLength: 8)
                Text(store.money.string(share.cents)).foregroundStyle(on ? Color.primary : Palette.muted).fixedSize()
            }
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
    }
}

/// The projected balance: flat until a payment lands, or going down with what's spent each week.
struct ForecastChart: View {
    let projection: Projection
    /// Planned payments alone, when `projection` has weekly spending too.
    var planned: Projection? = nil
    /// Planned payments over the whole range, when `projection` stops the day before `moneyIn`. What's past it is drawn faded,
    /// because it leaves out money nobody knows the amount of.
    var later: Projection? = nil
    var moneyIn: Day? = nil
    var trial: Projection? = nil
    let money: Money
    /// Whose logos go on the line.
    var rules: [UUID: Rule] = [:]
    var highlighted: Day? = nil
    var moving = false
    @State private var selected: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Sample: Identifiable {
        /// The day, and which side of its payments. By position instead, a day added or removed would turn every later one into its neighbor.
        let id: String
        let date: Date
        let value: Double
    }

    private struct Dot: Identifiable {
        let id: String
        let date: Date
        let balance: Cents
        var faded = false
    }

    /// The days the axis covers.
    private var span: Projection { later ?? projection }

    /// Every payment on the line, up to where it stops, with what was spent before `moneyIn` taken off the later ones.
    private var points: [Projection.Point] { projection.points + laterPoints }

    private var laterPoints: [Projection.Point] {
        guard let later, projection.hitZero == nil, projection.endBalance >= 0 else { return [] }
        var out: [Projection.Point] = []
        for var point in later.points where point.day > projection.end {
            point.before -= projection.everydayTotal
            point.balance -= projection.everydayTotal
            out.append(point)
            // Without the money coming in, there's nothing past this to show.
            if point.balance < 0 { break }
        }
        return out
    }

    /// Where the line stops: the end of the range, or the day the money does.
    private var last: Day {
        guard later != nil, projection.hitZero == nil, projection.endBalance >= 0 else { return projection.outOfMoney ?? projection.end }
        return laterPoints.last.flatMap { $0.balance < 0 ? $0.day : nil } ?? span.end
    }

    private func balance(on day: Day) -> Cents {
        guard let later, day > projection.end else { return projection.balance(on: day) }
        return later.balance(on: day) - projection.everydayTotal
    }

    private var laterSamples: [Sample] {
        guard later != nil, last > projection.end else { return [] }
        func sample(_ day: Day, _ side: String, _ cents: Cents, _ offset: TimeInterval = 0) -> Sample {
            Sample(id: day.iso + side + "later", date: day.localDate.addingTimeInterval(offset), value: Double(max(0, cents)) / 100)
        }
        return [sample(projection.end, "=", projection.endBalance)]
            + laterPoints.flatMap { [sample($0.day, "-", $0.before, -60), sample($0.day, "+", $0.balance)] }
            + [sample(last, "=", balance(on: last))]
    }

    /// Two samples a day, before and after its payments. Today and the last day always have both, so counting something or not only moves the line.
    private static func samples(_ p: Projection) -> [Sample] {
        var out: [Sample] = []
        out.reserveCapacity(p.points.count * 2 + 2)
        func add(_ day: Day, _ side: String, _ cents: Cents, _ offset: TimeInterval = 0) {
            out.append(Sample(id: day.iso + side, date: day.localDate.addingTimeInterval(offset), value: Double(cents) / 100))
        }
        add(p.today, "-", p.start)
        add(p.today, "+", p.points.last { $0.day == p.today }?.balance ?? p.start)
        let last = p.outOfMoney ?? p.end
        for point in p.points where point.day > p.today && point.day <= last {
            add(point.day, "-", point.before, -60)
            add(point.day, "+", point.balance)
        }
        add(last, "=", final(p))
        return out
    }

    /// The last balance on the line. Money spent little by little runs out at zero, and only a payment can take it below.
    private static func final(_ p: Projection) -> Cents {
        let last = p.outOfMoney ?? p.end, balance = p.balance(on: last)
        guard p.everyday > 0, p.outOfMoney != nil, !p.steps.contains(where: { $0.occurrence.day == last }) else { return balance }
        return max(0, balance)
    }

    /// The payments with their logo on the line: the biggest first, each with room around it. Income already shows as a step up.
    private func badges(_ width: CGFloat) -> [(rule: Rule, point: Projection.Point, x: CGFloat)] {
        let p = span, last = last
        var out: [(rule: Rule, point: Projection.Point, x: CGFloat)] = []
        guard hasBadges else { return out }
        let found = points.dropFirst().filter { $0.day <= last }.compactMap { point in
            point.events.filter { $0.cents < 0 }.min { $0.cents < $1.cents }.flatMap { event in rules[event.ruleID].map { (rule: $0, point: point, cents: -event.cents) } }
        }
        for item in found.sorted(by: { ($1.cents, $0.point.day) < ($0.cents, $1.point.day) }) {
            let x = min(max(12, width * CGFloat(p.today.days(until: item.point.day)) / CGFloat(max(1, p.days))), width - 12)
            if out.allSatisfy({ abs($0.x - x) >= 30 }) { out.append((item.rule, item.point, x)) }
        }
        return out
    }

    /// Over longer ranges the same few logos would only repeat.
    private var hasBadges: Bool { span.days <= 91 && points.count > 1 && !rules.isEmpty }

    /// The days on the line. While they stay the same the line can move; with other days it's another line, which fades in.
    /// So does one that starts or stops going below zero, because its red part wouldn't show until the move ended.
    private var shape: String {
        projection.points.map(\.day).filter { $0 > projection.today }.map(\.iso).joined() + projection.today.iso + projection.end.iso + span.end.iso
            // Dragging the weekly amount crosses zero back and forth, and fading each time would flicker.
            + (projection.everyday > 0 ? "" : (projection.lowBalance < 0 ? "below" : "") + (projection.outOfMoney?.iso ?? ""))
    }

    /// The day pointed at here or in Coming up. Close to a payment, it lands on it.
    private var focus: Day? {
        let last = last
        guard let selected else { return highlighted.flatMap { $0 <= last ? $0 : nil } }
        let day = min(max(Day(selected), projection.today), last)
        let reach = span.days / 90
        let near = points.dropFirst().min { abs($0.day.days(until: day)) < abs($1.day.days(until: day)) }
        return near.flatMap { abs($0.day.days(until: day)) <= reach ? $0.day : nil } ?? day
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            legend.frame(maxHeight: .infinity, alignment: .top)
            chart.padding(.top, Self.strip).id(shape).transition(.opacity.animation(.easeOut(duration: 0.18)))
        }
        .animation(reduceMotion || moving ? nil : .spring(response: 0.35, dampingFraction: 1), value: projection.endBalance)
        .accessibilityElement(children: .contain)
    }

    /// Kept clear above the plot for what's pointed at, so it never covers the line it describes.
    private static let strip: CGFloat = 50

    /// What the shapes mean, where the pointed-at day goes once there is one.
    private var legend: some View {
        HStack(spacing: 14) {
            if planned != nil {
                HStack(spacing: 6) {
                    Line().stroke(Palette.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).frame(width: 18, height: 2)
                    Text("Planned payments only")
                }
            }
            if trial != nil {
                HStack(spacing: 6) {
                    Line().stroke(Color.primary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 4])).frame(width: 18, height: 2)
                    Text("With the purchase")
                }
            }
        }
        .font(.caption).foregroundStyle(Palette.muted).lineLimit(1)
        .frame(height: Self.strip - 8)
        .opacity(focus == nil ? 1 : 0)
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }

    private var chart: some View {
        let p = projection
        let line = Self.samples(p), dashed = trial.map(Self.samples), before = planned.map(Self.samples), faded = laterSamples
        let values = (line + (dashed ?? []) + (before ?? []) + faded).map(\.value)
        // Never a floor above zero: how close the line gets to it is the point.
        let bottom = min(0, values.min() ?? 0), top = max(0, values.max() ?? 0)
        let height = max(top - bottom, 1)
        let domain = (bottom < 0 ? bottom - height * 0.08 : 0)...(top + height * (hasBadges ? 0.2 : 0.06))
        let zero = domain.upperBound / (domain.upperBound - domain.lowerBound)
        // Past this many, dots hide the line instead of marking it.
        let last = p.outOfMoney ?? p.end
        let points = points
        let dots = points.count <= 40 ? points.dropFirst().filter { $0.day <= last || $0.day > p.end }.map {
            Dot(id: $0.day.iso, date: $0.day.localDate, balance: $0.day > p.end ? max(0, $0.balance) : $0.balance, faded: $0.day > p.end)
        } : []
        let focus = focus
        return Chart {
            ForEach(line) { s in
                AreaMark(x: .value("Day", s.date), y: .value("Balance", s.value), stacking: .unstacked)
                    .foregroundStyle(split(zero, Palette.accent.opacity(0.11), Palette.negative.opacity(0.13)))
            }
            .alignsMarkStylesWithPlotArea()
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.secondary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1))
            ForEach(faded) { s in
                LineMark(x: .value("Day", s.date), y: .value("Balance", s.value), series: .value("Forecast", "After money comes in"))
                    .foregroundStyle(Palette.accent.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let moneyIn, later != nil {
                RuleMark(x: .value("Money in", moneyIn.localDate))
                    .foregroundStyle(Palette.accent.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let before {
                ForEach(before) { s in
                    LineMark(x: .value("Day", s.date), y: .value("Balance", s.value), series: .value("Forecast", "Planned payments only"))
                        .foregroundStyle(Palette.muted.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
            if let dashed {
                ForEach(dashed) { s in
                    LineMark(x: .value("Day", s.date), y: .value("Balance", s.value), series: .value("Forecast", "With the purchase"))
                        .foregroundStyle(split(zero, Color.primary.opacity(0.6), Palette.negative))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [4, 4]))
                }
                .alignsMarkStylesWithPlotArea()
            }
            ForEach(line) { s in
                LineMark(x: .value("Day", s.date), y: .value("Balance", s.value), series: .value("Forecast", "Now"))
                    .foregroundStyle(split(zero, Palette.accent, Palette.negative))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .alignsMarkStylesWithPlotArea()
            ForEach(dots) { dot in
                PointMark(x: .value("Day", dot.date), y: .value("Balance", Double(dot.balance) / 100))
                    .foregroundStyle((dot.balance < 0 ? Palette.negative : Palette.accent).opacity(dot.faded ? 0.4 : 1))
                    .symbolSize(26)
            }
            if let focus {
                focusMarks(focus)
            } else {
                // The headline has the last balance, and the axis its date, so the dot needs no label.
                dot(last, Self.final(p), empty: p.outOfMoney != nil)
                if p.lowBalance < min(p.start, p.balance(on: last)), p.lowDay < last {
                    // The line rises on both sides of its lowest point, so the label only fits under it.
                    if Double(p.lowBalance) / 100 - domain.lowerBound > height * 0.2 {
                        dot(p.lowDay, p.lowBalance).annotation(position: .bottom, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            Text("Lowest \(money.string(p.lowBalance))").font(.caption.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(p.lowBalance < 0 ? Palette.negative : Color.primary)
                        }
                    } else {
                        dot(p.lowDay, p.lowBalance)
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: p.today.localDate...span.end.localDate)
        .chartYScale(domain: domain)
        .chartXSelection(value: $selected)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plot = proxy.plotFrame.map({ geometry[$0] }) {
                    ForEach(badges(plot.width), id: \.point.id) { badge in
                        if let y = proxy.position(forY: Double(max(badge.point.before, badge.point.balance)) / 100) {
                            RuleIcon(rule: badge.rule, size: 22)
                                .background(RoundedRectangle(cornerRadius: 22 * 0.28, style: .continuous).fill(Palette.surface))
                                .opacity(badge.point.day > p.end ? 0.5 : 1)
                                .position(x: plot.minX + badge.x, y: plot.minY + y - 19)
                        }
                    }
                }
                if let moneyIn, later != nil, let frame = proxy.plotFrame, let x = proxy.position(forX: moneyIn.localDate) {
                    // Above the plot, so it never lands on a logo.
                    let plot = geometry[frame], right = x < plot.width - 80
                    Text("Money in").font(.caption.weight(.semibold)).foregroundStyle(Palette.accent).fixedSize()
                        .frame(width: 70, alignment: right ? .leading : .trailing)
                        .position(x: plot.minX + x + (right ? 34 : -34), y: plot.minY - 8)
                }
                if let focus, let frame = proxy.plotFrame, let x = proxy.position(forX: focus.localDate) {
                    Centered(x: geometry[frame].minX + x) { readout(focus) }.offset(y: -Self.strip)
                }
            }
            .allowsHitTesting(false)
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.primary.opacity(0.07))
                AxisValueLabel(anchor: .trailing) {
                    if let d = v.as(Double.self) { Text(money.compact(Int(d * 100))).foregroundStyle(Palette.muted) }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: ticks) { v in
                if let date = v.as(Date.self) {
                    let p = span
                    if Day(date) == p.today {
                        AxisValueLabel(anchor: .topLeading) { Text("Today").foregroundStyle(Palette.muted) }
                    } else if Day(date) == p.end {
                        AxisValueLabel(anchor: .topTrailing) { Text(p.end.short).foregroundStyle(Palette.muted) }
                    } else {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.primary.opacity(0.07))
                        // Too close to an end, its name would run into the one there.
                        if p.today.days(until: Day(date)) * 9 > p.days, Day(date).days(until: p.end) * 8 > p.days {
                            AxisValueLabel(anchor: .top) {
                                Text(date, format: p.days > 31 ? .dateTime.month(.abbreviated) : .dateTime.month(.abbreviated).day())
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityLabel("Projected balance until \(last.localDate.formatted(date: .abbreviated, time: .omitted)), ending at \(money.string(p.balance(on: last)))")
    }

    /// Both ends of the range, and the start of each month: the same months Coming up is grouped by. Weeks when it's only one month.
    private var ticks: [Date] {
        let p = span
        let between = p.days > 31
            ? stride(from: 1, through: 12, by: p.days > 200 ? 2 : 1).map { p.today.yearMonth.adding($0).first }
            : stride(from: 7, to: p.days, by: 7).map { p.today.adding(days: $0) }
        return ([p.today] + between.filter { $0 > p.today && $0 < p.end } + [p.end]).map(\.localDate)
    }

    /// One color above zero and another below, wherever the line crosses.
    private func split(_ zero: Double, _ above: Color, _ below: Color) -> LinearGradient {
        LinearGradient(stops: [.init(color: above, location: zero), .init(color: below, location: zero)], startPoint: .top, endPoint: .bottom)
    }

    private func dot(_ day: Day, _ balance: Cents, empty: Bool = false) -> some ChartContent {
        PointMark(x: .value("Day", day.localDate), y: .value("Balance", Double(balance) / 100))
            .foregroundStyle(empty || balance < 0 ? Palette.negative : Palette.accent)
            .symbolSize(64)
    }

    @ChartContentBuilder
    private func focusMarks(_ day: Day) -> some ChartContent {
        let balance = day > projection.end ? max(0, balance(on: day)) : projection.balance(on: day)
        RuleMark(x: .value("Selected", day.localDate))
            .foregroundStyle(Color.secondary.opacity(0.5))
            .lineStyle(StrokeStyle(lineWidth: 1))
        dot(day, balance)
    }

    /// The day pointed at: its balance, then everything behind it in one line.
    private func readout(_ day: Day) -> some View {
        let p = projection, balance = balance(on: day), after = day > p.end && later != nil
        // Today has two points, and its payments are on the second.
        let events = points.last { $0.day == day }?.events ?? []
        var notes = events.prefix(2).map { "\($0.label) \(money.string($0.cents, signed: true))" }
        if events.count > 2 { notes.append("\(events.count - 2) more") }
        if after { notes.append("without the money coming in") }
        if let trial, !after, trial.balance(on: day) != balance {
            notes.append("\(money.string(trial.balance(on: day))) with the purchase")
        }
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(money.string(balance)).font(.headline)
                    .foregroundStyle(balance < 0 ? Palette.negative : Color.primary)
                Text(day == p.today ? "Today" : day.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.callout).foregroundStyle(Palette.muted)
            }
            if !notes.isEmpty {
                Text(notes.joined(separator: " · ").capitalizedFirst).font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .monospacedDigit().lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: Self.strip - 4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
        // Down to the plot, where the day's line starts.
        .padding(.bottom, 4)
    }

    /// Centers its content on `x`, or as near as fits.
    private struct Centered: Layout {
        let x: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            CGSize(width: proposal.width ?? 0, height: subviews.first?.sizeThatFits(proposal).height ?? 0)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            guard let view = subviews.first else { return }
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            view.place(at: CGPoint(x: bounds.minX + min(max(0, x - size.width / 2), max(0, bounds.width - size.width)), y: bounds.minY),
                       proposal: ProposedViewSize(size))
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
