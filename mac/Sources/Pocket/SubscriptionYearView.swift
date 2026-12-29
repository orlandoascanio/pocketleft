import AppKit
import PocketCore
import SwiftUI

/// What the subscriptions add up to over the next year. Drag to any day to see what you'll have paid by then.
struct SubscriptionYearView: View {
    @EnvironmentObject private var store: Store
    let summary: SubscriptionSummary
    let without: Set<UUID>
    let colors: [UUID: Color]
    /// Where the handle is, from today (0) to a year from now (1). Halfway shows both what's paid and what's to come.
    @State private var position: CGFloat = 0.5
    /// How far the pointer pulled past either end, already softened.
    @State private var pull: CGFloat = 0
    /// From where the pointer took hold of the handle to its center. Nil when it isn't held.
    @State private var grab: CGFloat?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 164
    /// Room for the handle at both ends and for the logos above the line.
    private static let inset: CGFloat = 12
    private static let top: CGFloat = 28
    /// Between the amounts and the line, wide enough for the handle on the first day.
    private static let axisGap: CGFloat = 16

    var body: some View {
        let paid = summary.runningTotal(without: without)
        let whole = summary.runningTotal()
        let index = self.index(paid.count)
        let day = store.today.adding(days: index)
        let ticks = Self.ticks(upTo: whole.last ?? 0)
        let axis = axisWidth(ticks)
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "The year ahead", inset: 0)
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) { total(paid[index], by: day); Spacer(minLength: 0); month(day.yearMonth, .trailing) }
                        VStack(alignment: .leading, spacing: 12) { total(paid[index], by: day); month(day.yearMonth, .leading) }
                    }
                    GeometryReader { proxy in plot(paid, whole: whole, index: index, ticks: ticks, axis: axis, width: proxy.size.width) }
                        .frame(height: Self.height)
                    GeometryReader { proxy in monthLabels(day.yearMonth, days: paid.count, axis: axis, width: proxy.size.width) }
                        .frame(height: 16)
                        .accessibilityHidden(true)
                }
                .padding(10)
            }
        }
    }

    private func index(_ days: Int) -> Int { Int((position * CGFloat(days - 1)).rounded()) }

    private func total(_ cents: Cents, by day: Day) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Paid by \(day.localDate.formatted(.dateTime.month(.wide).day().year()))")
                .font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
            store.money.quietCents(cents, size: 28)
                .contentTransition(.numericText(value: Double(cents)))
        }
        .monospacedDigit().lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }

    /// Everything the chosen month charges.
    private func month(_ month: YearMonth, _ alignment: HorizontalAlignment) -> some View {
        let charges = summary.charges(in: month, without: without)
        let ids = Set(charges.map(\.ruleID))
        let rules = summary.byCost.filter { ids.contains($0.id) }
        let shown = rules.prefix(rules.count > 6 ? 5 : 6)
        let name = month.first.localDate.formatted(.dateTime.month(.wide))
        return VStack(alignment: alignment, spacing: 5) {
            Text(month == store.today.yearMonth ? "Later in \(name)" : "In \(name)")
                .font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
            HStack(spacing: 4) {
                ForEach(shown) { SubscriptionBadge(label: $0.label, color: colors[$0.id] ?? Palette.muted, size: 22) }
                if rules.count > shown.count {
                    Text("+\(rules.count - shown.count)").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                }
                store.money.quietCents(charges.reduce(0) { $0 + $1.cents }, size: 17).padding(.leading, 4)
            }
            .frame(height: 24)
        }
        .monospacedDigit().lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }

    // MARK: The amounts beside the line

    /// Round amounts from zero up to the year's total, five steps at most.
    static func ticks(upTo peak: Cents) -> [Cents] {
        var power = 100
        while true {
            for step in [power, 2 * power, 5 * power] where peak <= 5 * step {
                return Array(stride(from: 0, through: max(0, peak), by: step))
            }
            power *= 10
        }
    }

    private func axisWidth(_ ticks: [Cents]) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption1).pointSize, weight: .regular)
        return ticks.map { ceil((store.money.compact($0) as NSString).size(withAttributes: [.font: font]).width) }.max() ?? 0
    }

    // MARK: The line

    private var marks: [SubscriptionCharge] { summary.occasionalCharges.filter { !without.contains($0.ruleID) } }

    private func plot(_ paid: [Cents], whole: [Cents], index: Int, ticks: [Cents], axis: CGFloat, width: CGFloat) -> some View {
        let left = axis + Self.axisGap
        let area = CGRect(x: left, y: Self.top, width: max(1, width - left - Self.inset), height: Self.height - Self.top - 10)
        // Always scaled to the whole year, so crossing something off visibly lowers the line.
        let peak = CGFloat(max(1, whole.last ?? 1))
        let line = RunningTotalLine(values: Self.climb(paid, peak), area: area)
        let level = line.values[index]
        let x = area.minX + position * area.width + pull
        let handle = CGPoint(x: x, y: area.maxY - level * area.height)
        return ZStack(alignment: .topLeading) {
            ForEach(ticks, id: \.self) { tick in
                let y = area.maxY - CGFloat(tick) / peak * area.height
                if tick > 0 {
                    Rectangle().fill(Color.primary.opacity(0.07)).frame(width: area.width, height: 1).position(x: area.midX, y: y)
                }
                Text(store.money.compact(tick))
                    .font(.caption).monospacedDigit().foregroundStyle(Palette.muted)
                    .fixedSize().frame(width: axis, alignment: .trailing)
                    .position(x: axis / 2, y: y)
            }
            Rectangle().fill(Palette.line).frame(width: area.width, height: 1).position(x: area.midX, y: area.maxY)
            if !without.isEmpty {
                RunningTotalLine(values: Self.climb(whole, peak), area: area)
                    .stroke(Palette.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .transition(.opacity)
            }
            line.stroke(Palette.muted.opacity(0.35), style: Self.stroke)
            ZStack {
                RunningTotalLine(values: line.values, area: area, filled: true)
                    .fill(LinearGradient(colors: [Palette.accent.opacity(0.22), Palette.accent.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                line.stroke(Palette.accent, style: Self.stroke)
            }
            .mask(alignment: .leading) { Rectangle().frame(width: max(0, x)) }
            Rectangle().fill(Palette.accent.opacity(0.35)).frame(width: 1, height: max(0, area.maxY - handle.y))
                .position(x: handle.x, y: (area.maxY + handle.y) / 2)
            ForEach(spacedMarks(area.width, days: paid.count), id: \.charge.id) { mark in
                SubscriptionBadge(label: mark.charge.label, color: colors[mark.charge.ruleID] ?? Palette.muted, size: 22)
                    .position(x: area.minX + mark.x, y: area.maxY - line.values[mark.index] * area.height - 24)
                    .transition(.opacity)
            }
            Circle().fill(.white)
                .overlay(Circle().strokeBorder(Palette.accent, lineWidth: 4))
                .frame(width: 20, height: 20)
                .background { if focused { Circle().stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 4).padding(-3) } }
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .scaleEffect(grab != nil && !reduceMotion ? 1.2 : 1)
                .position(handle)
        }
        .contentShape(Rectangle())
        .gesture(drag(area, days: paid.count))
        .focusable(interactions: .activate).focused($focused).focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            move(by: press.key == .rightArrow ? 1 : -1, days: paid.count)
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel("Day of the year")
        .accessibilityValue("\(store.today.adding(days: index).localDate.formatted(.dateTime.month(.wide).day().year())), \(store.money.string(paid[index])) paid")
        .accessibilityAdjustableAction { direction in move(by: direction == .increment ? 30 : -30, days: paid.count) }
    }

    /// Straight from one charge to the next: with a few charges a month, a step for each one is only noise.
    private static func climb(_ totals: [Cents], _ peak: CGFloat) -> [CGFloat] {
        var values = totals.map { CGFloat($0) / peak }
        var from = 0
        for index in totals.indices.dropFirst() where totals[index] != totals[index - 1] || index == totals.count - 1 {
            for between in from..<index { values[between] = values[from] + (values[index] - values[from]) * CGFloat(between - from) / CGFloat(index - from) }
            from = index
        }
        return values
    }

    private static let stroke = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)

    private func move(by step: Int, days: Int) {
        position = min(1, max(0, CGFloat(index(days) + step) / CGFloat(days - 1)))
    }

    private func drag(_ area: CGRect, days: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if let grab {
                    let before = index(days)
                    follow(value.location.x - grab, in: area)
                    let passed = min(before, index(days))...max(before, index(days))
                    // A click under the finger as the handle passes a yearly renewal.
                    if before != index(days), spacedMarks(area.width, days: days).contains(where: { $0.index != before && passed.contains($0.index) }) {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
                    }
                } else {
                    // Taken by the handle, it stays under the pointer where it was held. Anywhere else, it comes to the pointer.
                    let offset = value.startLocation.x - (area.minX + position * area.width)
                    let held = abs(offset) <= 16 ? offset : 0
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        grab = held
                        follow(value.location.x - held, in: area)
                    }
                }
            }
            .onEnded { _ in
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { grab = nil; pull = 0 }
            }
    }

    /// One to one with the pointer inside the year, and with growing resistance past either end.
    private func follow(_ x: CGFloat, in area: CGRect) {
        let inside = min(area.maxX, max(area.minX, x))
        position = (inside - area.minX) / area.width
        let over = x - inside
        pull = over * 0.55 * Self.inset / (Self.inset + 0.55 * abs(over))
    }

    /// Yearly and quarterly renewals, leaving out one that would cover the logo before it.
    private func spacedMarks(_ width: CGFloat, days: Int) -> [(charge: SubscriptionCharge, index: Int, x: CGFloat)] {
        var result: [(charge: SubscriptionCharge, index: Int, x: CGFloat)] = []
        for charge in marks {
            let index = store.today.days(until: charge.day)
            guard index < days else { continue }
            let x = CGFloat(index) / CGFloat(days - 1) * width
            if let last = result.last, x - last.x < 26 { continue }
            result.append((charge, index, x))
        }
        return result
    }

    private func monthLabels(_ selected: YearMonth, days: Int, axis: CGFloat, width: CGFloat) -> some View {
        let left = axis + Self.axisGap
        let inner = max(1, width - left - Self.inset)
        let step = inner / 12 < 34 ? 2 : 1
        return ForEach(Array(stride(from: 0, through: 12, by: step)), id: \.self) { offset in
            let month = store.today.yearMonth.adding(offset)
            let from = max(0, store.today.days(until: month.first)), to = min(days - 1, store.today.days(until: month.last))
            // The first and last month can be cut short: too narrow for a name.
            if to - from >= 20 {
                Text(month.first.localDate.formatted(.dateTime.month(.abbreviated)))
                    .font(.caption.weight(month == selected ? .semibold : .regular))
                    .foregroundStyle(month == selected ? Color.primary : Palette.muted)
                    .fixedSize()
                    .position(x: left + CGFloat(from + to) / 2 / CGFloat(days - 1) * inner, y: 8)
            }
        }
    }
}

/// The running total, day by day.
private struct RunningTotalLine: Shape {
    /// From 0 to 1, one per day.
    var values: [CGFloat]
    let area: CGRect
    var filled = false

    var animatableData: AnimatableValues {
        get { AnimatableValues(values: values) }
        set { values = newValue.values }
    }

    func path(in _: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        func point(_ index: Int, _ value: CGFloat) -> CGPoint {
            CGPoint(x: area.minX + CGFloat(index) / CGFloat(values.count - 1) * area.width, y: area.maxY - value * area.height)
        }
        path.move(to: point(0, filled ? 0 : values[0]))
        if filled { path.addLine(to: point(0, values[0])) }
        for index in values.indices.dropFirst() { path.addLine(to: point(index, values[index])) }
        if filled {
            path.addLine(to: point(values.count - 1, 0))
            path.closeSubpath()
        }
        return path
    }
}

private struct AnimatableValues: VectorArithmetic {
    var values: [CGFloat]
    static var zero: AnimatableValues { AnimatableValues(values: []) }

    private static func combine(_ a: Self, _ b: Self, _ apply: (CGFloat, CGFloat) -> CGFloat) -> Self {
        Self(values: (0..<max(a.values.count, b.values.count)).map { index in
            apply(index < a.values.count ? a.values[index] : 0, index < b.values.count ? b.values[index] : 0)
        })
    }
    static func + (a: Self, b: Self) -> Self { combine(a, b, +) }
    static func - (a: Self, b: Self) -> Self { combine(a, b, -) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + Double($1 * $1) } }
}
