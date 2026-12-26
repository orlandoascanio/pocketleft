import Charts
import PocketCore
import SwiftUI

extension Day {
    /// "Mar 27"
    var short: String { localDate.formatted(.dateTime.month(.abbreviated).day()) }
}

/// The forecast in one card: where the balance ends up, what takes it there, and when.
struct ForecastCard: View {
    @EnvironmentObject private var store: Store
    let projection: Projection
    /// The same forecast with the purchase being tried.
    let trial: Projection?
    /// The payment pointed at in Coming up.
    let highlighted: Day?
    let wide: Bool
    @Binding var withoutOverdueIncome: Bool
    @State private var showSources = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let likely = store.everyday.map(projection.likely) ?? []
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        VStack(alignment: .leading, spacing: 12) {
            layout {
                verdict(likely).frame(maxWidth: .infinity, alignment: .leading)
                breakdown.frame(width: wide ? 384 : nil)
            }
            ForecastChart(projection: projection, trial: trial, likely: likely, money: store.money, highlighted: highlighted)
                .frame(height: 262)
        }
        .panel()
    }

    // MARK: Where it ends up

    private struct Verdict {
        let eyebrow: String
        let headline: Text
        let spoken: String
        var notes: [String] = []
        /// The lowest point, and whether spending more than usual could take it below zero.
        var lowest: (text: String, risky: Bool)?
    }

    /// The chart already shows how far the balance could move, so this only says when it's worth a look.
    private static let risk = "Spending more than usual could take you below zero."

    private func verdict(_ likely: [LikelyRange]) -> some View {
        let v = verdictInfo(likely)
        return VStack(alignment: .leading, spacing: 2) {
            Text(v.eyebrow).font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
            v.headline
                .monospacedDigit().lineLimit(2).minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(projection.endBalance)))
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: projection.endBalance)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(v.notes, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                if let lowest = v.lowest {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if lowest.risky { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Palette.cautionIcon) }
                        Text(lowest.text).foregroundStyle(lowest.risky ? Palette.caution : Palette.muted)
                    }
                    .help(lowest.risky ? Self.risk : "")
                }
            }
            .font(.callout).foregroundStyle(Palette.muted).monospacedDigit()
            .padding(.top, 2)
        }
        .accessibilityElement()
        .accessibilityLabel(([v.eyebrow + " " + v.spoken] + v.notes + (v.lowest.map { [$0.text] + ($0.risky ? [Self.risk] : []) } ?? [])).joined(separator: ". "))
        .accessibilityAddTraits(.isHeader)
    }

    private func verdictInfo(_ likely: [LikelyRange]) -> Verdict {
        let p = projection, money = store.money, runway = p.runway
        let words = runway.text(p.days)
        func amount(_ color: Color, _ quiet: Color) -> Text { money.quietCents(p.endBalance, size: 32, weight: .bold, color: color, quiet: quiet) }
        func date(_ text: String, _ color: Color) -> Text { Text(text).font(.system(size: 30, weight: .bold)).foregroundStyle(color).tracking(-0.6) }
        // Cents would claim to know what nobody can.
        let guess = p.everyday > 0
        let lowest = "Lowest: \(store.forecastAmount(p.lowBalance)) on \(p.lowDay.short)"
        let ending = "\(store.forecastAmount(p.endBalance)) by \(p.end.short)."
        switch runway {
        case .lastsPast:
            let risky = likely.contains { $0.low < 0 }
            let dips = p.lowBalance < p.start && p.lowDay != p.end && p.lowDay != p.today
            let months = withoutOverdueIncome ? nil : store.monthsLeft
            let when = p.end.short + (p.days >= 365 ? ", \(String(p.end.year))" : "")
            return Verdict(eyebrow: guess ? "Likely left on \(when)" : "Left on \(when)",
                           headline: guess ? date(money.whole(p.endBalance), Palette.accent) : amount(Palette.accent, Palette.accentMuted),
                           spoken: guess ? "about \(money.whole(p.endBalance))" : money.string(p.endBalance),
                           notes: months.map { [monthsLeftText($0)] } ?? [], lowest: dips || risky ? (lowest, risky) : nil)
        case .runsOut(let day):
            let when = SubscriptionRow.countdown(to: day, today: p.today)
            // A bill sets the day whatever else is spent. Everyday spending only makes it likely.
            let early = likely.first { $0.low < 0 }.map(\.day).flatMap { $0 < day ? $0 : nil }
            return Verdict(eyebrow: early == nil ? words.lead : "Likely runs out around", headline: date(words.strong, Palette.negative), spoken: words.strong,
                           notes: [early == nil ? when : when + ", maybe sooner"], lowest: (lowest, false))
        case .belowForWholeRange:
            return Verdict(eyebrow: "\(words.lead) \(words.strong)", headline: amount(Palette.negative, Palette.negative),
                           spoken: money.string(p.endBalance), notes: ["On \(p.end.short)"])
        case .backAboveOnce, .backAboveOn:
            return Verdict(eyebrow: words.lead, headline: date(words.strong, Palette.accent), spoken: words.strong,
                           notes: ["Then \(ending)"])
        }
    }

    // MARK: What takes it there

    /// Today's balance, and everything that changes it: green comes in, red goes out. The amounts add up to the one at the end.
    /// The two that are guesses have a switch, and say what they're based on.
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
            if let sources = store.everydaySources {
                VStack(alignment: .leading, spacing: 2) {
                    line("Everyday spending", amount: !store.includeEveryday ? "Not counted" : p.everydayTotal > 0 ? "≈ \(money.whole(-p.everydayTotal))" : money.string(0),
                         color: store.includeEveryday && p.everydayTotal > 0 ? Palette.negative : Palette.muted) {
                        counted("Count everyday spending", isOn: $store.includeEveryday)
                            .help("Turn this off to see the forecast with planned payments only.")
                    }
                    source(weeksText(sources), link: "See your weeks") { showSources = true }
                        .popover(isPresented: $showSources, arrowEdge: .bottom) { EverydaySourcesView().presentationBackground(Palette.surface) }
                }
            } else if store.hasRecordedEntries {
                VStack(alignment: .leading, spacing: 2) {
                    line("Everyday spending", amount: "Not counted yet", color: Palette.muted)
                    Text("Pocket estimates it after two weeks of everyday purchases.").font(.callout).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    /// "Most weeks cost $127 to $239."
    private func weeksText(_ sources: EverydaySources) -> String {
        guard let e = store.everyday else { return "Nothing you're counting has come up lately." }
        return e.knowsRange ? "Most weeks cost \(store.money.whole(e.low)) to \(store.money.whole(e.high))."
            : "About \(store.money.whole(e.weekly)) a week, from \(sources.weeks) weeks."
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

    /// Where a guess comes from, and the way to check it.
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
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: amount)
                .accessibilityHidden(true)
        }
        .monospacedDigit()
        .frame(minHeight: 18)
    }
}

/// The purchases behind the everyday estimate. Unticking a category leaves it out everywhere the estimate is used.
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
                Text(e.knowsRange
                     ? "The forecast expects about \(money.whole(e.weekly)) a week. The shaded area on the chart is for weeks that go differently. Pale weeks were unusual, so they count for less."
                     : "The forecast expects about \(money.whole(e.weekly)) a week. After five weeks it also shows how far off that could be.")
                    .font(.callout).foregroundStyle(Palette.muted).padding(.top, 4)
            }
        } else {
            Text("Nothing here is counted in the forecast.").font(.callout).foregroundStyle(Palette.muted)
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

/// The projected balance: it jumps when a payment lands, and slopes down with everyday spending.
struct ForecastChart: View {
    let projection: Projection
    var trial: Projection? = nil
    /// Where the balance is likely to be, drawn around the line.
    var likely: [LikelyRange] = []
    let money: Money
    var highlighted: Day? = nil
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
        for point in p.points where point.day > p.today {
            add(point.day, "-", point.before, -60)
            add(point.day, "+", point.balance)
        }
        add(p.end, "=", p.endBalance)
        return out
    }

    /// The days on the line. While they stay the same the line can move; with other days it's another line, which fades in.
    /// So does one that starts or stops going below zero, because its red part wouldn't show until the move ended.
    private var shape: String {
        projection.points.map(\.day).filter { $0 > projection.today }.map(\.iso).joined() + projection.today.iso + projection.end.iso
            + (projection.lowBalance < 0 ? "below" : "") + (likely.contains { $0.low < 0 } ? "maybe" : "")
    }

    /// The day pointed at here or in Coming up. Close to a payment, it lands on it.
    private var focus: Day? {
        guard let selected else { return highlighted }
        let day = min(max(Day(selected), projection.today), projection.end)
        let reach = projection.days / 90
        let near = projection.points.dropFirst().min { abs($0.day.days(until: day)) < abs($1.day.days(until: day)) }
        return near.flatMap { abs($0.day.days(until: day)) <= reach ? $0.day : nil } ?? day
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            legend.frame(maxHeight: .infinity, alignment: .top)
            chart.padding(.top, Self.strip).id(shape).transition(.opacity.animation(.easeOut(duration: 0.18)))
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: projection.endBalance)
        .accessibilityElement(children: .contain)
    }

    /// Kept clear above the plot for what's pointed at, so it never covers the line it describes.
    private static let strip: CGFloat = 50

    /// What the shapes mean, where the pointed-at day goes once there is one.
    private var legend: some View {
        HStack(spacing: 14) {
            if likely.contains(where: { $0.low < $0.high }) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(Palette.accent.opacity(0.24)).frame(width: 16, height: 10)
                        .overlay { Capsule().fill(Palette.accent).frame(height: 2) }
                    Text("Your balance, and where it's likely to be")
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
        let line = Self.samples(p), dashed = trial.map(Self.samples)
        let values = (line + (dashed ?? [])).map(\.value) + likely.flatMap { [Double($0.low) / 100, Double($0.high) / 100] }
        // Never a floor above zero: how close the line gets to it is the point.
        let bottom = min(0, values.min() ?? 0), top = max(0, values.max() ?? 0)
        let height = max(top - bottom, 1)
        let domain = (bottom < 0 ? bottom - height * 0.08 : 0)...(top + height * 0.06)
        let zero = domain.upperBound / (domain.upperBound - domain.lowerBound)
        // Past this many, dots hide the line instead of marking it.
        let dots = p.points.count <= 40 ? p.points.dropFirst().map { Dot(id: $0.day.iso, date: $0.day.localDate, balance: $0.balance) } : []
        let focus = focus
        return Chart {
            ForEach(line) { s in
                AreaMark(x: .value("Day", s.date), y: .value("Balance", s.value), stacking: .unstacked)
                    .foregroundStyle(split(zero, Palette.accent.opacity(0.11), Palette.negative.opacity(0.13)))
            }
            .alignsMarkStylesWithPlotArea()
            ForEach(likely) { r in
                AreaMark(x: .value("Day", r.day.localDate.addingTimeInterval(r.afterPayments ? 0 : -60)),
                         yStart: .value("At least", Double(r.low) / 100), yEnd: .value("At most", Double(r.high) / 100),
                         series: .value("Forecast", "Likely"))
                    .foregroundStyle(split(zero, Palette.accent.opacity(0.18), Palette.negative.opacity(0.2)))
            }
            .alignsMarkStylesWithPlotArea()
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.secondary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1))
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
                    .foregroundStyle(dot.balance < 0 ? Palette.negative : Palette.accent)
                    .symbolSize(26)
            }
            if let focus {
                focusMarks(focus)
            } else {
                // The headline has the last balance, and the axis its date, so the dot needs no label.
                dot(p.end, p.endBalance)
                if p.lowBalance < p.start, p.lowDay != p.end {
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
        .chartXScale(domain: p.today.localDate...p.end.localDate)
        .chartYScale(domain: domain)
        .chartXSelection(value: $selected)
        .chartOverlay { proxy in
            GeometryReader { geometry in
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
        .accessibilityLabel("Projected balance until \(p.end.localDate.formatted(date: .abbreviated, time: .omitted)), ending at \(money.string(p.endBalance))")
    }

    /// Both ends of the range, and the start of each month: the same months Coming up is grouped by. Weeks when it's only one month.
    private var ticks: [Date] {
        let p = projection
        let between = p.days > 31
            ? stride(from: 1, through: 12, by: p.days > 200 ? 2 : 1).map { p.today.yearMonth.adding($0).first }
            : stride(from: 7, to: p.days, by: 7).map { p.today.adding(days: $0) }
        return ([p.today] + between.filter { $0 > p.today && $0 < p.end } + [p.end]).map(\.localDate)
    }

    /// One color above zero and another below, wherever the line crosses.
    private func split(_ zero: Double, _ above: Color, _ below: Color) -> LinearGradient {
        LinearGradient(stops: [.init(color: above, location: zero), .init(color: below, location: zero)], startPoint: .top, endPoint: .bottom)
    }

    private func dot(_ day: Day, _ balance: Cents) -> some ChartContent {
        PointMark(x: .value("Day", day.localDate), y: .value("Balance", Double(balance) / 100))
            .foregroundStyle(balance < 0 ? Palette.negative : Palette.accent)
            .symbolSize(64)
    }

    @ChartContentBuilder
    private func focusMarks(_ day: Day) -> some ChartContent {
        let balance = projection.balance(on: day)
        RuleMark(x: .value("Selected", day.localDate))
            .foregroundStyle(Color.secondary.opacity(0.5))
            .lineStyle(StrokeStyle(lineWidth: 1))
        dot(day, balance)
    }

    /// The day pointed at: its balance, then everything behind it in one line.
    private func readout(_ day: Day) -> some View {
        let p = projection, balance = p.balance(on: day)
        // Today has two points, and its payments are on the second.
        let events = p.points.last { $0.day == day }?.events ?? []
        let range = likely.last { $0.day <= day && $0.afterPayments }.map { (under: $0.high - p.balance(on: $0.day), over: p.balance(on: $0.day) - $0.low) }
        var notes = events.prefix(2).map { "\($0.label) \(money.string($0.cents, signed: true))" }
        if events.count > 2 { notes.append("\(events.count - 2) more") }
        if let trial, trial.balance(on: day) != balance {
            notes.append("\(p.everyday > 0 ? money.whole(trial.balance(on: day)) : money.string(trial.balance(on: day))) with the purchase")
        }
        if let range, range.under + range.over > 0 { notes.append("likely \(money.whole(balance - range.over)) to \(money.whole(balance + range.under))") }
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(p.everyday > 0 && day > p.today ? "About \(money.whole(balance))" : money.string(balance)).font(.headline)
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
