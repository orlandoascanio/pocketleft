import Foundation

// The money logic. Every function is pure over `Ledger`, so it's easy to test.

extension Ledger {
    public var balance: Cents { entries.reduce(0) { $0 + $1.cents } }

    /// Newest first (by day, then by when it was entered).
    public var sortedEntries: [Entry] {
        entries.sorted { ($0.day, $0.created) > ($1.day, $1.created) }
    }

    /// The month of the oldest entry (where Insights starts).
    private var firstDay: Day? { entries.lazy.map(\.day).min() }
    public var firstMonth: YearMonth { firstDay?.yearMonth ?? Day.today.yearMonth }

    // MARK: entries

    public mutating func add(_ e: Entry) { entries.append(e) }

    public mutating func update(_ e: Entry) {
        guard let i = entries.firstIndex(where: { $0.id == e.id }) else { return }
        entries[i] = e
    }

    public mutating func removeEntry(_ id: UUID) { entries.removeAll { $0.id == id } }

    // MARK: repeating money

    /// Logs every automatic payment that is due on or before `today`. Returns what it logged.
    @discardableResult
    public mutating func postDue(today: Day) -> [Entry] {
        var logged: [Entry] = []
        for i in rules.indices where rules[i].active && rules[i].auto {
            var guardCount = 0
            while !rules[i].finished, rules[i].next <= today, guardCount < 400 {
                let r = rules[i]
                let e = Entry(cents: r.cents, label: r.label, day: r.next, category: r.category, ruleID: r.id)
                entries.append(e)
                logged.append(e)
                rules[i].posted += 1
                guardCount += 1
            }
        }
        return logged
    }

    public mutating func addRule(_ r: Rule, today: Day) {
        rules.append(r)
        postDue(today: today)
    }

    /// Edit a rule. Changing how often or the next date restarts the schedule from `next`;
    /// `left` counts the payments still to come, including the next one (nil = no end).
    public mutating func updateRule(_ id: UUID, cents: Cents, label: String, cadence: Cadence, next: Day,
                                    left: Int?, category: String?, auto: Bool, today: Day, subscription: Bool? = nil, once: Bool? = nil) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        if cadence != rules[i].cadence || next != rules[i].next {
            rules[i].anchor = next
            rules[i].posted = 0
            rules[i].cadence = cadence
            rules[i].total = left
        } else {
            rules[i].total = left.map { rules[i].posted + $0 }
        }
        rules[i].cents = cents
        rules[i].label = label
        rules[i].category = category
        rules[i].auto = auto
        if let subscription { rules[i].subscription = subscription }
        if let once { rules[i].once = once }
        postDue(today: today)
    }

    /// Stops a rule. Payments already logged stay in history.
    public mutating func removeRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        for i in entries.indices where entries[i].ruleID == id { entries[i].ruleID = nil }
    }

    /// "Got it": log the next payment now with the real amount and date (early, late, or different).
    @discardableResult
    public mutating func settle(_ id: UUID, cents: Cents? = nil, on day: Day, today: Day) -> Entry? {
        guard let i = rules.firstIndex(where: { $0.id == id }), !rules[i].finished else { return nil }
        let r = rules[i]
        let e = Entry(cents: cents ?? r.cents, label: r.label, day: day, category: r.category, ruleID: r.id)
        entries.append(e)
        rules[i].posted += 1
        postDue(today: today)
        return e
    }

    /// "Skip this one": the next payment won't happen.
    public mutating func skip(_ id: UUID) {
        guard let i = rules.firstIndex(where: { $0.id == id }), !rules[i].finished else { return }
        rules[i].posted += 1
    }

    /// Pause or resume. Resuming doesn't back-log what was missed while paused.
    public mutating func setActive(_ id: UUID, _ active: Bool, today: Day) {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return }
        if active && !rules[i].active {
            var guardCount = 0
            while !rules[i].finished, rules[i].next < today, guardCount < 400 {
                rules[i].posted += 1
                guardCount += 1
            }
        }
        rules[i].active = active
        postDue(today: today)
    }

    /// Rules still going (finished ones drop out), active first, soonest first.
    public var liveRules: [Rule] {
        rules.filter { !$0.finished }.sorted { ($0.active ? 0 : 1, $0.next, $0.label) < ($1.active ? 0 : 1, $1.next, $1.label) }
    }

    /// Every active payment from now until `today + days`, including overdue ones still waiting.
    public func upcoming(today: Day, days: Int) -> [Occurrence] {
        let horizon = today.adding(days: days)
        var out: [Occurrence] = []
        for r in rules where r.active && !r.finished {
            for g in 0..<400 {
                if let t = r.total, r.posted + g >= t { break }
                let d = r.occurrence(r.posted + g)
                if d > horizon { break }
                out.append(Occurrence(ruleID: r.id, label: r.label, cents: r.cents, category: r.category,
                                      day: d, overdue: d <= today, isNext: g == 0))
            }
        }
        return out.sorted { ($0.day, $0.label) < ($1.day, $1.label) }
    }

    /// Money that was due but hasn't been confirmed (the next one per rule).
    public func waiting(today: Day) -> [Occurrence] {
        var out: [Occurrence] = []
        for r in rules where r.active && !r.finished {
            let d = r.next
            if d <= today {
                out.append(Occurrence(ruleID: r.id, label: r.label, cents: r.cents, category: r.category,
                                      day: d, overdue: true, isNext: true))
            }
        }
        return out.sorted { ($0.day, $0.label) < ($1.day, $1.label) }
    }

    // MARK: forecast

    /// What you usually spend on things nobody scheduled (food, shopping, games…), so the forecast isn't only bills.
    /// It's the median of the last full weeks (up to `maxWeeks`, ending yesterday), so one big purchase doesn't
    /// skew it. Needs two full weeks since the first entry; nil until then, or when nothing unscheduled was spent.
    public func everydaySpending(today: Day, maxWeeks: Int = 12) -> EverydaySpending? {
        guard let first = firstDay else { return nil }
        let weeks = min(maxWeeks, first.days(until: today) / 7)
        guard weeks >= 2 else { return nil }
        let start = today.adding(days: -7 * weeks)
        let todayEpoch = today.epochDay
        var totals = Array(repeating: 0, count: weeks)
        for e in entries where e.cents < 0 && e.ruleID == nil && e.category != Categories.start && e.day >= start && e.day < today {
            totals[(todayEpoch - e.day.epochDay - 1) / 7] -= e.cents
        }
        totals.sort()
        let mid = totals.count / 2
        let median = totals.count % 2 == 1 ? totals[mid] : (totals[mid - 1] + totals[mid]) / 2
        guard median > 0 else { return nil }
        return EverydaySpending(weekly: median, weeks: weeks)
    }

    /// The balance from today to `today + days`: scheduled payments land on their day, and `everyday` (cents a day)
    /// goes out every day after today.
    public func project(today: Day, days: Int, everyday: Cents = 0, includeOverdueIncome: Bool = true) -> Projection {
        project(today: today, days: days, everyday: everyday, includeOverdueIncome: includeOverdueIncome, beforePayday: false)
    }

    private func project(today: Day, days: Int, everyday: Cents, includeOverdueIncome: Bool, beforePayday: Bool) -> Projection {
        let end = today.adding(days: days)
        let unconfirmedIncome = Set(rules.lazy.filter { !$0.auto && $0.cents > 0 }.map(\.id))
        var overdueIncome: Cents = 0
        var events: [Occurrence] = []
        for var occurrence in upcoming(today: today, days: days) {
            if unconfirmedIncome.contains(occurrence.ruleID) {
                if occurrence.day < today {
                    overdueIncome += occurrence.cents
                    if !includeOverdueIncome { continue }
                }
                if beforePayday { continue }
            }
            if occurrence.overdue { occurrence.day = today }
            events.append(occurrence)
        }
        events.sort {
            if beforePayday && $0.day == $1.day && ($0.cents < 0) != ($1.cents < 0) { return $0.cents < 0 }
            return ($0.day, $0.label) < ($1.day, $1.label)
        }
        let start = balance
        // An extra purchase today still has to leave room for today's usual spending.
        let spentToday = beforePayday ? entries.lazy
            .filter { $0.day == today && $0.cents < 0 && $0.ruleID == nil && $0.category != Categories.start }
            .reduce(0) { $0 - $1.cents } : 0
        var bal = beforePayday ? start - max(0, everyday - spentToday) : start
        var spentThrough = today
        var points = [Projection.Point(day: today, before: start, balance: bal, events: [])]
        var steps: [Projection.Step] = []
        var hitZero: Day? = start >= 0 && bal < 0 ? today : nil
        var backAbove: Occurrence?
        var low = (day: today, balance: bal)
        // Everyday spending up to `day`, noting the day it first takes the balance below zero.
        func spend(through day: Day) {
            guard day > spentThrough else { return }
            if everyday > 0 {
                let after = bal - everyday * spentThrough.days(until: day)
                if bal >= 0 && after < 0 && hitZero == nil { hitZero = spentThrough.adding(days: bal / everyday + 1) }
                bal = after
                if bal < low.balance { low = (day, bal) }
            }
            spentThrough = day
        }
        for e in events {
            spend(through: e.day)
            let before = bal
            bal += e.cents
            steps.append(.init(occurrence: e, after: bal))
            if points.count > 1, points[points.count - 1].day == e.day {
                points[points.count - 1].balance = bal
                points[points.count - 1].events.append(e)
            } else {
                points.append(.init(day: e.day, before: before, balance: bal, events: [e]))
            }
            if before >= 0 && bal < 0 && hitZero == nil { hitZero = e.day }
            if before < 0 && bal >= 0 && backAbove == nil { backAbove = e }
            if bal < low.balance { low = (e.day, bal) }
        }
        spend(through: end)
        return Projection(today: today, end: end, days: days, everyday: everyday, start: start, endBalance: bal, points: points,
                          steps: steps, overdueIncome: overdueIncome, hitZero: hitZero, backAbove: backAbove, lowDay: low.day, lowBalance: low.balance)
    }

    public func projectBeforePayday(today: Day, payday: Day, everyday: Cents) -> Projection? {
        guard payday > today else { return nil }
        return project(today: today, days: today.days(until: payday) - 1, everyday: everyday,
                       includeOverdueIncome: false, beforePayday: true)
    }

    /// Roughly how many months the balance lasts at the usual pace: `everyday` spending plus repeating money
    /// averaged per month. nil when nothing is left, or when money isn't going down at that pace.
    public func monthsLeft(everyday: Cents) -> Double? {
        Ledger.monthsLeft(balance: balance, everyday: everyday,
                          repeating: rules.filter { $0.active && !$0.finished && !$0.isOnce }.map { ($0.cents, $0.cadence) })
    }

    public static func monthsLeft(balance: Cents, everyday: Cents, repeating: [(Cents, Cadence)]) -> Double? {
        guard balance > 0 else { return nil }
        let monthly = Double(everyday) * 365.25 / 12 - repeating.reduce(0) { $0 + Double($1.0) * $1.1.perMonth }
        guard monthly > 0 else { return nil }
        return Double(balance) / monthly
    }

    // MARK: insights

    /// Spending and money in for a month (or all time when nil). The starting balance isn't income.
    public func summary(_ month: YearMonth?) -> Summary {
        summary(in: month.map { $0.first...$0.last })
    }

    public func summary(in range: ClosedRange<Day>?) -> Summary {
        struct Bucket {
            var cents: Cents = 0
            var count: Int = 0
            /// Keyed by folded label -> (display label with largest single/total contribution, total cents, count).
            var labels: [String: (display: String, cents: Cents, count: Int)] = [:]
        }
        var spent: Cents = 0
        var income: Cents = 0
        var out: [String: Bucket] = [:]
        var into: [String: Bucket] = [:]
        for e in entries where e.category != Categories.start && (range?.contains(e.day) ?? true) {
            let c = Categories.key(e.category)
            let amount = abs(e.cents)
            let trimmed = e.label.trimmingCharacters(in: .whitespacesAndNewlines)
            func record(into map: inout [String: Bucket]) {
                var bucket = map[c] ?? Bucket()
                bucket.cents += amount
                bucket.count += 1
                if !trimmed.isEmpty {
                    let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                    var existing = bucket.labels[key] ?? (display: trimmed, cents: 0, count: 0)
                    existing.cents += amount
                    existing.count += 1
                    bucket.labels[key] = existing
                }
                map[c] = bucket
            }
            if e.cents > 0 {
                income += e.cents
                record(into: &into)
            } else {
                spent -= e.cents
                record(into: &out)
            }
        }
        func rows(_ by: [String: Bucket]) -> [CategoryTotal] {
            by.map { category, bucket in
                let examples = bucket.labels.values
                    .sorted {
                        if $0.cents != $1.cents { return $0.cents > $1.cents }
                        if $0.count != $1.count { return $0.count > $1.count }
                        return $0.display.localizedCaseInsensitiveCompare($1.display) == .orderedAscending
                    }
                    .prefix(3)
                    .map(\.display)
                return CategoryTotal(category: category, cents: bucket.cents, count: bucket.count,
                                     examples: Array(examples), distinctLabels: bucket.labels.count)
            }
            .sorted { ($0.cents, $1.category) > ($1.cents, $0.category) }
        }
        return Summary(spent: spent, income: income, byCategory: rows(out), incomeByCategory: rows(into))
    }

    /// Compare completed months when the ledger covers the full previous month.
    public func previousSpendingPeriod(for month: YearMonth, today: Day) -> ClosedRange<Day>? {
        guard month < today.yearMonth, let firstDay, month > firstDay.yearMonth else { return nil }
        let previous = month.adding(-1)
        guard firstDay <= previous.first else { return nil }
        return previous.first...previous.last
    }

    /// Total spending in a single month without building category breakdowns.
    public func spent(in month: YearMonth) -> Cents {
        var total: Cents = 0
        for e in entries where e.cents < 0 && e.category != Categories.start && month.contains(e.day) {
            total -= e.cents
        }
        return total
    }

    /// The category most often used with labels starting like `prefix` (so "valo" picks Games).
    public func guessCategory(for prefix: String, income: Bool) -> String? {
        let q = prefix.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 3 else { return nil }
        let allowed = income ? Categories.incomeIDs : Categories.spendingIDs
        for p in presets {
            if let c = p.category, allowed.contains(c), p.label.lowercased().hasPrefix(q) { return c }
        }
        var best: Entry?
        for e in entries {
            guard let c = e.category, allowed.contains(c) else { continue }
            if let b = best, (e.day, e.created) <= (b.day, b.created) { continue }
            if e.label.lowercased().hasPrefix(q) { best = e }
        }
        return best?.category
    }
}

public struct Projection: Sendable {
    public struct Point: Identifiable, Sendable {
        public var day: Day
        /// Just before this day's payments land (after everyday spending).
        public var before: Cents
        public var balance: Cents
        public var events: [Occurrence]
        public var id: String { day.iso + "\(events.count)" }
    }

    public struct Step: Identifiable, Sendable {
        public var occurrence: Occurrence
        public var after: Cents
        public var id: String { occurrence.id }
    }

    public var today: Day
    public var end: Day
    public var days: Int
    /// Everyday spending counted in, in cents a day (0 = scheduled payments only).
    public var everyday: Cents
    public var start: Cents
    public var endBalance: Cents
    public var points: [Point]
    public var steps: [Step]
    /// Unconfirmed income due strictly before today, even when excluded from the preview.
    public var overdueIncome: Cents
    public var hitZero: Day?
    public var backAbove: Occurrence?
    public var lowDay: Day
    public var lowBalance: Cents

    public enum Runway: Equatable, Sendable {
        case backAboveOnce(String)
        case backAboveOn(Day)
        case belowForWholeRange
        case runsOut(Day)
        case lastsPast(Day)

        public var warn: Bool {
            switch self {
            case .belowForWholeRange, .runsOut: true
            default: false
            }
        }
    }

    public var runway: Runway {
        if start < 0 {
            if let b = backAbove { return b.overdue ? .backAboveOnce(b.label) : .backAboveOn(b.day) }
            return .belowForWholeRange
        }
        if let hitZero { return .runsOut(hitZero) }
        return .lastsPast(end)
    }
}

public struct EverydaySpending: Equatable, Sendable {
    /// A typical week of unscheduled spending.
    public var weekly: Cents
    /// How many full weeks it's based on.
    public var weeks: Int
    public var perDay: Cents { Int((Double(weekly) / 7).rounded()) }
}

public struct CategoryTotal: Identifiable, Equatable, Sendable {
    public var category: String
    public var cents: Cents
    public var count: Int
    /// Up to three top distinct entry labels in this category, biggest total first.
    public var examples: [String]
    /// Total number of distinct entry labels in this category.
    public var distinctLabels: Int
    public var id: String { category }

    public init(category: String, cents: Cents, count: Int, examples: [String] = [], distinctLabels: Int = 0) {
        self.category = category
        self.cents = cents
        self.count = count
        self.examples = examples
        self.distinctLabels = max(distinctLabels, examples.count)
    }
}

public struct Summary: Equatable, Sendable {
    public var spent: Cents
    public var income: Cents
    /// Spending by category, biggest first.
    public var byCategory: [CategoryTotal]
    /// Money in by category, biggest first.
    public var incomeByCategory: [CategoryTotal]
    public var net: Cents { income - spent }
    public var spendingCount: Int { byCategory.reduce(0) { $0 + $1.count } }
    public var incomeCount: Int { incomeByCategory.reduce(0) { $0 + $1.count } }
    public var uncategorizedCount: Int {
        let out = byCategory.first { $0.category == Categories.uncategorized }?.count ?? 0
        let into = incomeByCategory.first { $0.category == Categories.uncategorized }?.count ?? 0
        return out + into
    }
}
