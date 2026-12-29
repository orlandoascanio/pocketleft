import CoreGraphics
import Foundation

/// The period a subscription's price is spread over, so weekly and yearly plans compare.
public enum CostPeriod: String, CaseIterable, Identifiable, Sendable {
    case month, year
    public var id: String { rawValue }
}

extension Rule {
    /// What the coming year costs at today's price, as a positive amount. One that ends sooner costs only the payments left.
    public var annualCost: Cents {
        let payments = cadence.perMonth * 12
        return Int((Double(-cents) * min(payments, remaining.map(Double.init) ?? payments)).rounded())
    }

    /// A month's share while it's still being paid, not a twelfth of the year: 6 payments of $50 are $50 a month.
    /// Not rounded, so totals don't add up rounding errors.
    fileprivate var monthlyShare: Double { min(Double(-cents) * cadence.perMonth, Double(annualCost)) }

    public func cost(per period: CostPeriod) -> Cents {
        switch period {
        case .month: Int(monthlyShare.rounded())
        case .year: annualCost
        }
    }
}

/// One scheduled charge.
public struct SubscriptionCharge: Identifiable, Equatable, Sendable {
    public let id: String
    public let ruleID: UUID
    public let label: String
    public let category: String?
    public let day: Day
    /// Positive.
    public let cents: Cents
}

/// Subscriptions whose next renewal falls in the same stretch of time.
public struct RenewalGroup: Identifiable, Equatable, Sendable {
    public enum Period: Hashable, Sendable {
        case overdue, nextSevenDays, month(YearMonth)

        public init(_ day: Day, today: Day) {
            self = day < today ? .overdue : day <= today.adding(days: 7) ? .nextSevenDays : .month(day.yearMonth)
        }
    }
    public let period: Period
    public let rules: [Rule]
    public var id: Period { period }

    /// What these renewals charge, without the ones left out.
    public func total(without ids: Set<UUID> = []) -> Cents {
        rules.reduce(0) { ids.contains($1.id) ? $0 : $0 - $1.cents }
    }
}

/// A view over existing schedules: subscriptions never create a second payment.
public struct SubscriptionSummary {
    /// The next renewal first.
    public let active: [Rule]
    public let paused: [Rule]
    public let otherRepeating: [Rule]
    /// Every charge from today until the end of the same month next year.
    public let charges: [SubscriptionCharge]
    public let annual: Cents
    public var monthly: Cents { monthly(without: []) }
    public var overdue: [Rule] { active.filter { $0.next < today } }
    /// The priciest first.
    public var byCost: [Rule] {
        active.sorted { ($1.annualCost, $0.label) < ($0.annualCost, $1.label) }
    }
    private let today: Day

    public init(ledger: Ledger, today: Day) {
        self.today = today
        let live = ledger.liveRules
        active = live.filter { $0.isSubscription && $0.active }
        paused = live.filter { $0.isSubscription && !$0.active }
        otherRepeating = live.filter { $0.cents < 0 && !$0.isOnce && !$0.isSubscription }
        annual = active.reduce(0) { $0 + $1.annualCost }

        let ids = Set(active.map(\.id))
        charges = ledger.upcoming(today: today, days: today.days(until: today.yearMonth.adding(12).last))
            .filter { ids.contains($0.ruleID) && $0.day >= today }
            .map { SubscriptionCharge(id: $0.id, ruleID: $0.ruleID, label: $0.label, category: $0.category, day: $0.day, cents: -$0.cents) }
    }

    /// The year's cost with some subscriptions left out.
    public func annual(without ids: Set<UUID>) -> Cents {
        active.reduce(0) { ids.contains($1.id) ? $0 : $0 + $1.annualCost }
    }

    /// A month's cost with some subscriptions left out.
    public func monthly(without ids: Set<UUID>) -> Cents {
        Int(active.reduce(0) { ids.contains($1.id) ? $0 : $0 + $1.monthlyShare }.rounded())
    }

    /// What will have been paid by the end of each of the next 365 days, today first.
    public func runningTotal(without ids: Set<UUID> = []) -> [Cents] {
        var totals = Array(repeating: 0, count: 365)
        for charge in charges where !ids.contains(charge.ruleID) {
            let index = today.days(until: charge.day)
            if index < totals.count { totals[index] += charge.cents }
        }
        for index in totals.indices.dropFirst() { totals[index] += totals[index - 1] }
        return totals
    }

    public func charges(in month: YearMonth, without ids: Set<UUID> = []) -> [SubscriptionCharge] {
        charges.filter { month.contains($0.day) && !ids.contains($0.ruleID) }
    }

    /// Yearly and quarterly charges: the ones easy to forget.
    public var occasionalCharges: [SubscriptionCharge] {
        let ids = Set(active.filter { $0.cadence.perMonth < 1 }.map(\.id))
        return charges.filter { ids.contains($0.ruleID) }
    }

    /// Every charge in the coming days, including each weekly one.
    public func charged(inNext days: Int, without ids: Set<UUID> = []) -> Cents {
        let end = today.adding(days: days)
        return charges.reduce(0) { $1.day > end || ids.contains($1.ruleID) ? $0 : $0 + $1.cents }
    }

    /// A color index for every subscription, so each one can be told apart. The name picks it, which keeps it the same
    /// on every device; when that's taken, the next free one. Colors repeat only once all of them are in use.
    /// A subscription with a logo has its own color, so it gets none here, and the one it looks like is left alone.
    public func colors(of count: Int, brand: (Rule) -> Brand? = { _ in nil }) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        let rules = (active + paused).map { ($0, brand($0)) }
        var used = Set(rules.compactMap { $0.1?.lookalike }.filter { (0..<count).contains($0) })
        if used.count == count { used = [] }
        for (rule, brand) in rules.sorted(by: { $0.0.id.uuidString < $1.0.id.uuidString }) where brand == nil {
            var index = rule.label.lowercased().unicodeScalars.reduce(0) { $0 + Int($1.value) } % count
            while used.contains(index) { index = (index + 1) % count }
            result[rule.id] = index
            used.insert(index)
            if used.count == count { used = [] }
        }
        return result
    }

    /// Each subscription once, by when it renews next.
    public var renewals: [RenewalGroup] {
        var groups: [RenewalGroup] = []
        for rule in active {
            let period = RenewalGroup.Period(rule.next, today: today)
            if let last = groups.last, last.period == period {
                groups[groups.count - 1] = RenewalGroup(period: period, rules: last.rules + [rule])
            } else {
                groups.append(RenewalGroup(period: period, rules: [rule]))
            }
        }
        return groups
    }
}

/// A squarified treemap (Bruls, Huizing and van Wijk): areas match the weights, and tiles stay close to square.
public enum Treemap {
    /// `weights` must be positive; largest first gives the best shapes. Returns one rectangle per weight.
    public static func layout(_ weights: [Double], in size: CGSize) -> [CGRect] {
        let total = weights.reduce(0, +)
        guard total > 0, size.width > 0, size.height > 0 else { return weights.map { _ in .zero } }
        let scale = Double(size.width * size.height) / total
        let areas = weights.map { $0 * scale }
        var free = CGRect(origin: .zero, size: size)
        var out: [CGRect] = []
        var start = 0
        while start < areas.count {
            let side = Double(min(free.width, free.height))
            guard side > 0 else { out += areas[start...].map { _ in .zero }; break }
            func worst(_ row: ArraySlice<Double>) -> Double {
                let sum = row.reduce(0, +)
                return max(side * side * row.max()! / (sum * sum), sum * sum / (side * side * row.min()!))
            }
            var end = start + 1
            while end < areas.count, worst(areas[start...end]) <= worst(areas[start..<end]) { end += 1 }
            let row = areas[start..<end]
            let thickness = CGFloat(row.reduce(0, +) / side)
            // Fill across the short side, then keep going in what's left.
            let vertical = free.width >= free.height
            var offset: CGFloat = 0
            for area in row {
                let length = CGFloat(area) / thickness
                out.append(vertical ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness))
                offset += length
            }
            if vertical {
                free.origin.x += thickness
                free.size.width = max(0, free.width - thickness)
            } else {
                free.origin.y += thickness
                free.size.height = max(0, free.height - thickness)
            }
            start = end
        }
        return out
    }
    /// The map that best keeps the real proportions without getting tall, with every tile passing `fits`.
    /// Small weights are raised, then large ones lowered, so a cheaper tile is never bigger than a pricier one.
    public static func readable(_ weights: [Double], width: CGFloat, first: CGFloat,
                                fits: (Int, CGSize) -> Bool) -> (frames: [CGRect], height: CGFloat) {
        guard let largest = weights.max() else { return ([], first) }
        let average = weights.reduce(0, +) / Double(weights.count)
        var last: (frames: [CGRect], height: CGFloat) = ([], first)
        var best: (frames: [CGRect], height: CGFloat, score: CGFloat)?

        func fitting(_ height: CGFloat) -> (frames: [CGRect], step: Int)? {
            for step in 0...20 {
                let floor = average * min(1, Double(step) / 10)
                let cap = largest - (largest - average) * max(0, Double(step - 10)) / 10
                let adjusted = weights.map { min(cap, max($0, floor)) }
                // Text is wider than it's tall, so tiles may need to be too.
                for stretch: CGFloat in [1, 1.5, 2, 2.6] {
                    let frames = layout(adjusted, in: CGSize(width: width, height: height * stretch)).map {
                        CGRect(x: $0.minX, y: $0.minY / stretch, width: $0.width, height: $0.height / stretch)
                    }
                    last = (frames, height)
                    if frames.indices.allSatisfy({ fits($0, frames[$0].size) }) { return (frames, step) }
                }
            }
            return nil
        }

        var height = first
        while height <= 4000, height < best?.score ?? .infinity {
            if let found = fitting(height) {
                let score = height * (1 + CGFloat(found.step) * 0.04 + CGFloat(max(0, found.step - 10)) * 0.03)
                if score < best?.score ?? .infinity { best = (found.frames, height, score) }
            }
            height += 30
        }
        return best.map { ($0.frames, $0.height) } ?? last
    }
}
