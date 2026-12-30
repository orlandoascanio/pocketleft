import Foundation

// "What if I spend $200 on Wednesday?": compare the forecast with and without it.
// Nothing here changes the ledger; saving the purchase as a planned expense is a separate, explicit step.

/// An amount and the day it would go out.
public struct PurchaseIdea: Equatable, Sendable {
    public var cents: Cents
    public var day: Day
    public var label: String?

    public init(cents: Cents, day: Day, label: String? = nil) {
        self.cents = cents
        self.day = day
        self.label = label
    }
}

/// The forecast with and without a purchase someone is considering.
public struct PurchaseCheck: Sendable {
    public var idea: PurchaseIdea
    public var before: Projection
    public var after: Projection
    /// Set when a payday is chosen and the purchase lands before it.
    public var paydayBefore: Projection?
    public var paydayAfter: Projection?

    /// The new lowest point is lower than it would have been, or the purchase creates one.
    public var lowersLowPoint: Bool { after.lowBalance < before.lowBalance }
    /// The purchase is what takes the balance below zero in this range.
    public var causesShortfall: Bool { before.hitZero == nil && after.hitZero != nil && before.start >= 0 }
}

extension Ledger {
    /// A copy with the purchase as a one-time planned expense, the same shape "Save as Planned Expense" adds.
    public func withPlannedPurchase(_ idea: PurchaseIdea, label: String) -> Ledger {
        var copy = self
        copy.rules.append(Rule(cents: -idea.cents, label: label, cadence: .monthly, anchor: idea.day, total: 1, auto: true))
        return copy
    }

    /// Compares the forecast over `days` (stretched to cover two weeks past the purchase) and, when a payday is
    /// chosen after the purchase, what's available until payday. `through` stops it on that day instead.
    public func checkPurchase(_ idea: PurchaseIdea, today: Day, days: Int, everyday: Cents,
                              payday: Day? = nil, paydayEveryday: Cents = 0, paydayExcluding: Set<String> = [], includeOverdueIncome: Bool = true, through: Day? = nil) -> PurchaseCheck {
        let span = through.map { max(1, today.days(until: $0)) } ?? max(days, today.days(until: idea.day) + 14)
        let trial = withPlannedPurchase(idea, label: idea.label ?? "Purchase")
        var check = PurchaseCheck(idea: idea,
                                  before: project(today: today, days: span, everyday: everyday, includeOverdueIncome: includeOverdueIncome),
                                  after: trial.project(today: today, days: span, everyday: everyday, includeOverdueIncome: includeOverdueIncome))
        if let payday, idea.day < payday {
            check.paydayBefore = projectBeforePayday(today: today, payday: payday, everyday: paydayEveryday, excluding: paydayExcluding)
            check.paydayAfter = trial.projectBeforePayday(today: today, payday: payday, everyday: paydayEveryday, excluding: paydayExcluding)
        }
        return check
    }
}

/// Whether a purchase is affordable, and what decides it. It's about what the purchase changes: a shortfall that comes
/// before it, or that's coming just the same without it, isn't held against it.
public enum PurchaseVerdict: Equatable, Sendable {
    public enum Note: Equatable, Sendable {
        /// What would be left until payday, after the bills.
        case untilPayday(Cents)
        case shortBefore(Day)
        case shortAnyway(Day)
    }
    case yes(Note?)
    /// It takes a good part of what's there at the lowest point, and a more expensive week than usual could do the rest.
    case tight(lowest: Cents, on: Day)
    /// The bills are covered, but not the usual everyday spending until payday.
    case spendLess(left: Cents, usual: Cents)
    /// The same, further out than the next payday.
    case spendLessBy(Day, insteadOf: Day?)
    /// It counts on income that hasn't been confirmed.
    case needsIncome(Cents)
    case missesBill(short: Cents, on: Day, bill: String)
    case notEnough(have: Cents, on: Day)
    /// The bills aren't covered with or without it.
    case alreadyShort(Day)
}

extension Projection {
    /// The lowest balance from `day` on, and when it comes.
    public func lowest(from day: Day) -> (day: Day, balance: Cents) {
        days(from: day).reduce((day, balance(on: day))) { $1.balance < $0.1 ? $1 : $0 }
    }

    /// The first day from `day` on that ends or passes below zero.
    public func firstBelowZero(from day: Day) -> (day: Day, balance: Cents)? {
        days(from: day).first { $0.balance < 0 }
    }

    /// The lowest each day gets.
    private func days(from day: Day) -> [(day: Day, balance: Cents)] {
        guard day <= end else { return [] }
        let landing = Dictionary(grouping: steps, by: \.occurrence.day)
        return (0...day.days(until: end)).map { n in
            let d = day.adding(days: n)
            return (d, min(balance(on: d), landing[d]?.map(\.after).min() ?? .max))
        }
    }
}

extension Ledger {
    /// `days`, `everyday` and `includeOverdueIncome` are what the forecast shows; `spending` is what's usually spent, counted there or not.
    /// `through`: the last day to look at, when money no one knows the amount of comes in after it.
    public func purchaseVerdict(_ idea: PurchaseIdea, today: Day, days: Int, everyday: Cents, spending: EverydaySpending? = nil,
                                payday: Day? = nil, excluding: Set<String> = [],
                                includeOverdueIncome: Bool = true, through: Day? = nil) -> PurchaseVerdict {
        let span = through.map { max(1, today.days(until: $0)) } ?? max(days, today.days(until: idea.day) + 14), day = idea.day
        let trial = withPlannedPurchase(idea, label: idea.label ?? "Purchase")
        func forecast(_ ledger: Ledger, _ everyday: Cents, late: Bool = includeOverdueIncome) -> Projection {
            ledger.project(today: today, days: span, everyday: everyday, includeOverdueIncome: late)
        }
        /// Moving a shortfall by less than this doesn't change much.
        let week = 7
        var anyway: Day?

        // The bills alone. These are amounts and dates someone entered, so this is the only thing that says no.
        let bills = forecast(self, 0), billsAfter = forecast(trial, 0)
        if let short = billsAfter.firstBelowZero(from: day) {
            let already = bills.firstBelowZero(from: day)
            if let already, day.days(until: already.day) <= 31 { return .alreadyShort(already.day) }
            if let already, short.day.days(until: already.day) <= week {
                anyway = already.day
            } else {
                let planned = Set(rules.map(\.id))
                let bill = billsAfter.steps.first { $0.occurrence.day == short.day && $0.occurrence.cents < 0 && planned.contains($0.occurrence.ruleID) }
                guard let bill else { return .notEnough(have: bills.balance(on: day), on: day) }
                return .missesBill(short: -short.balance, on: short.day, bill: bill.occurrence.label)
            }
        }
        if anyway == nil, includeOverdueIncome, billsAfter.overdueIncome > 0,
           forecast(trial, 0, late: false).firstBelowZero(from: day) != nil {
            return .needsIncome(billsAfter.overdueIncome)
        }

        // Until payday, against what's usually spent.
        var note: PurchaseVerdict.Note?
        let perDay = spending?.perDay ?? 0
        if let payday, day < payday,
           let before = projectBeforePayday(today: today, payday: payday, everyday: perDay, excluding: excluding),
           let after = trial.projectBeforePayday(today: today, payday: payday, everyday: perDay, excluding: excluding),
           after.lowBalance < before.lowBalance {
            let usual = after.toLowest.everyday, left = after.lowBalance + usual
            if left < 0 {
                let unconfirmed = Set(rules.lazy.filter { !$0.auto && $0.cents > 0 }.map(\.id))
                return .needsIncome(upcoming(today: today, days: today.days(until: payday) - 1)
                    .filter { unconfirmed.contains($0.ruleID) }.reduce(0) { $0 + $1.cents })
            }
            if left < usual { return .spendLess(left: left, usual: usual) }
            note = .untilPayday(left)
        }

        // Further out, at the usual pace.
        let pace = forecast(self, everyday), paceAfter = forecast(trial, everyday)
        if everyday > 0, anyway == nil, let short = paceAfter.firstBelowZero(from: day) {
            let already = pace.firstBelowZero(from: day)
            guard let already, short.day.days(until: already.day) <= week else { return .spendLessBy(short.day, insteadOf: already?.day) }
            anyway = already.day
        }
        if let anyway { return .yes(.shortAnyway(anyway)) }

        // A small purchase isn't what makes it tight.
        let room = pace.lowest(from: day).balance
        if let spending, idea.cents * 4 >= room, paceAfter.likely(spending).contains(where: { $0.day >= day && $0.low < 0 }) {
            let lowest = paceAfter.lowest(from: day)
            return .tight(lowest: lowest.balance, on: lowest.day)
        }
        if day > today, let short = pace.firstBelowZero(from: today), short.day < day { return .yes(.shortBefore(short.day)) }
        return .yes(note)
    }
}
