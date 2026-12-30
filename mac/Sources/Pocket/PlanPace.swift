import AppKit
import PocketCore
import SwiftUI

extension Store {
    /// Everyday purchases since the week started, the way "You usually spend" counts them.
    var everydayThisWeek: Cents {
        let into = (today.weekday - Calendar.current.firstWeekday + 7) % 7
        return ledger.everydaySpent(from: today.adding(days: -into), through: today, excluding: everydayExcluded)
    }
}

/// The amounts someone can plan to spend each week, and the two worth stopping at: what they usually spend, and the most there is.
struct WeeklyPace: Equatable {
    /// The most that can go out each week without any day dropping below zero.
    let limit: Cents
    /// The day that sets the limit, when it isn't the last one.
    let until: Day?
    /// A weekly rate over a few days comes to more money than there is, so the limit is only marked, without its amount.
    let short: Bool
    let usual: Cents?
    /// Where the track ends. Past the limit, so it shows what going over it does.
    let top: Cents
    let step: Cents

    /// nil when planned payments alone leave nothing to spend: there's no amount to choose.
    init?(_ planned: Projection, usual: Cents?, chosen: Cents) {
        guard let allowance = planned.allowance, allowance.weekly >= 100 else { return nil }
        limit = allowance.weekly / 100 * 100
        until = allowance.until == planned.end ? nil : allowance.until
        short = allowance.days < 7
        self.usual = usual.map { max(100, Int((Double($0) / 100).rounded()) * 100) }
        let reach = max(limit * 27 / 20, (self.usual ?? 0) * 6 / 5, chosen)
        // 1, 2, 5, 10, 20... whichever gives the track 200 stops at most.
        var power = 100
        while reach > 1_000 * power { power *= 10 }
        let step = [1, 2, 5].map { $0 * power }.first { reach <= 200 * $0 } ?? power * 10
        self.step = step
        top = (reach + step - 1) / step * step
    }

    /// Each day's part of it. Rounded down, so the limit never goes over what there is.
    static func perDay(_ weekly: Cents) -> Cents { weekly / 7 }

    var stops: [Cents] { [0, usual, limit].compactMap { $0 } }

    func fraction(_ cents: Cents) -> Double { min(1, max(0, Double(cents) / Double(top))) }

    /// The amount at a point of the track. Close to a stop, it lands on it.
    func amount(at fraction: Double) -> Cents {
        let raw = Double(top) * min(1, max(0, fraction))
        if let stop = stops.min(by: { abs(Double($0) - raw) < abs(Double($1) - raw) }), abs(Double(stop) - raw) <= Double(top) * 0.012 { return stop }
        return min(top, Int((raw / Double(step)).rounded()) * step)
    }

    /// One arrow key away.
    func moved(_ cents: Cents, by steps: Int) -> Cents {
        let next = (Double(cents) / Double(step) + Double(steps))
        return min(top, max(0, Int(steps > 0 ? next.rounded(.down) : next.rounded(.up)) * step))
    }
}

/// What to spend each week, set by dragging. The forecast around it follows, and it's kept for next time.
struct PacePlanner: View {
    @EnvironmentObject private var store: Store
    let pace: WeeklyPace
    let weekly: Cents
    /// Without any spending, for what there is.
    let words: SpendingWords
    var wide = true
    /// The amount, and whether it's still moving.
    var onChange: (Cents, Bool) -> Void
    @State private var showSources = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var over: Bool { weekly > pace.limit }
    /// Nothing chosen yet, and a usual week costs more than there is.
    private var warns: Bool { weekly == 0 && words.over && words.usual != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    if wide { MoneyDateButton() }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(detail).font(.callout).foregroundStyle(over ? Palette.negative : warns ? Palette.caution : Palette.muted).lineLimit(1).minimumScaleFactor(0.8)
                    if store.everydaySources != nil {
                        Button("See your weeks") { showSources = true }.buttonStyle(AccentLinkButtonStyle()).fixedSize()
                            .popover(isPresented: $showSources, arrowEdge: .bottom) { EverydaySourcesView().presentationBackground(Palette.surface) }
                    }
                }
                // Under the words when there's no room beside them, whatever they say, so the slider doesn't move.
                if !wide { MoneyDateButton().padding(.top, 5) }
            }
            PaceTrack(pace: pace, weekly: weekly, money: store.money, onChange: onChange)
        }
        .monospacedDigit()
    }

    private var title: Text {
        weekly > 0 ? Text("Spending \(store.money.whole(weekly)) a week") : Text(words.room ?? "")
    }

    /// One line whatever the amount, so nothing under it moves during a drag.
    private var detail: String {
        guard weekly > 0 else { return warns ? words.usual ?? "" : "Drag to choose an amount and see where it leaves you." }
        let money = store.money
        if over { return "That's more than you have." }
        var parts: [String] = []
        if let usual = pace.usual {
            let gap = weekly - usual
            parts.append(abs(gap) < 100 ? "What you usually spend" : "\(money.whole(abs(gap))) \(gap > 0 ? "more" : "less") than usual")
        }
        let spent = store.everydayThisWeek, left = weekly - spent
        if spent > 0 {
            parts.append(left >= 0 ? "\(money.string(left)) left this week" : "\(money.string(-left)) over this week")
        }
        return parts.isEmpty ? "On top of your planned payments" : parts.joined(separator: " · ")
    }
}

/// When money comes in next, beside what there is to spend until then.
struct MoneyDateButton: View {
    @EnvironmentObject private var store: Store
    @State private var editing = false

    var body: some View {
        Button { editing = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.muted)
                Text(store.payday.map { "Money in \($0.short)" } ?? "When does money come in?").lineLimit(1)
                if store.payday != nil { Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.muted) }
            }
        }
        .buttonStyle(WellButtonStyle())
        .fixedSize()
        .disabled(store.loadError != nil)
        .help(store.payday == nil ? "Set the day, and your money only has to last until then" : "Change the day money comes in")
        .accessibilityLabel(store.payday.map { "Money comes in \($0.localDate.formatted(date: .long, time: .omitted)). Change the date" } ?? "Set when money comes in")
        .popover(isPresented: $editing, arrowEdge: .bottom) { PaydayEditor().presentationBackground(Palette.surface) }
    }
}

/// Zero to a bit past what there is, with the part nobody can afford in red.
private struct PaceTrack: View {
    let pace: WeeklyPace
    let weekly: Cents
    let money: Money
    var onChange: (Cents, Bool) -> Void
    /// From where the pointer took hold of the handle to its center. Nil when it isn't held.
    @State private var grab: CGFloat?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let handle: CGFloat = 20
    private static let bar: CGFloat = 8
    private var over: Bool { weekly > pace.limit }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { proxy in track(proxy.size.width) }.frame(height: 24)
            PaceLabels(fractions: labels.map { pace.fraction($0.cents) }, inset: Self.handle / 2) {
                ForEach(labels, id: \.text) { Text($0.text).font(.caption.weight(.medium)).foregroundStyle(Palette.muted).fixedSize() }
            }
            .accessibilityHidden(true)
        }
    }

    /// In the order they come on the track.
    private var labels: [(cents: Cents, text: String)] {
        let limit = (pace.limit, pace.short ? "Limit\(pace.until.map { " until \($0.short)" } ?? "")" : "Limit \(money.whole(pace.limit))")
        guard let usual = pace.usual else { return [limit] }
        return [(usual, "Usual \(money.whole(usual))"), limit].sorted { $0.0 < $1.0 }
    }

    private func track(_ width: CGFloat) -> some View {
        let inner = max(1, width - Self.handle)
        func x(_ cents: Cents) -> CGFloat { Self.handle / 2 + inner * pace.fraction(cents) }
        let end = x(weekly), limit = x(pace.limit), middle: CGFloat = 12
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.08))
                Rectangle().fill(Palette.negative.opacity(0.2)).padding(.leading, limit)
                Rectangle().fill(Palette.negative).frame(width: max(0, end))
                Rectangle().fill(Palette.accent).frame(width: max(0, min(end, limit)))
            }
            .frame(width: width, height: Self.bar).clipShape(Capsule())
            .position(x: width / 2, y: middle)
            ForEach(pace.stops.dropFirst(), id: \.self) { stop in
                Capsule().fill(Palette.surface).frame(width: 2, height: Self.bar).position(x: x(stop), y: middle)
                Capsule().fill(Palette.muted.opacity(0.55)).frame(width: 2, height: 5).position(x: x(stop), y: middle + Self.bar / 2 + 4.5)
            }
            Circle().fill(.white)
                .overlay(Circle().strokeBorder(over ? Palette.negative : Palette.accent, lineWidth: 4))
                .frame(width: Self.handle, height: Self.handle)
                .background { if focused { Circle().stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 4).padding(-3) } }
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .scaleEffect(grab != nil && !reduceMotion ? 1.2 : 1)
                .position(x: end, y: middle)
        }
        .contentShape(Rectangle())
        .gesture(drag(x: end, inner: inner))
        .focusable(interactions: .activate).focused($focused).focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            onChange(pace.moved(weekly, by: press.key == .rightArrow ? 1 : -1), false)
            return .handled
        }
        .accessibilityElement()
        .accessibilityLabel("What you'll spend each week")
        .accessibilityValue(money.whole(weekly) + (over ? ", more than you have" : ""))
        .accessibilityAdjustableAction { onChange(pace.moved(weekly, by: $0 == .increment ? 5 : -5), false) }
    }

    private func drag(x handle: CGFloat, inner: CGFloat) -> some Gesture {
        func amount(_ x: CGFloat) -> Cents { pace.amount(at: (x - Self.handle / 2) / inner) }
        return DragGesture(minimumDistance: 0)
            .onChanged { value in
                if let grab {
                    let next = amount(value.location.x - grab)
                    guard next != weekly else { return }
                    // A click under the finger on what's usual and on the limit.
                    if pace.stops.contains(next) { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted) }
                    onChange(next, true)
                } else {
                    // Taken by the handle, it stays under the pointer where it was held. Anywhere else, it comes to the pointer.
                    let offset = value.startLocation.x - handle
                    let held = abs(offset) <= 14 ? offset : 0
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        grab = held
                        if held == 0 && offset != 0 { onChange(amount(value.location.x), false) }
                    }
                }
            }
            .onEnded { _ in
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { grab = nil }
                onChange(weekly, false)
            }
    }
}

/// Each label centered under its mark, kept inside the track and off the one before it.
private struct PaceLabels: Layout {
    let fractions: [Double]
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        var xs = zip(fractions, widths).map { fraction, width in
            min(max(0, inset + (bounds.width - 2 * inset) * fraction - width / 2), max(0, bounds.width - width))
        }
        // Too close, both give way by half.
        if xs.count == 2, xs[0] + widths[0] + 12 > xs[1] {
            let overlap = xs[0] + widths[0] + 12 - xs[1]
            xs[0] = max(0, xs[0] - overlap / 2)
            xs[1] = xs[0] + widths[0] + 12
        }
        for (subview, x) in zip(subviews, xs) { subview.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified) }
    }
}
