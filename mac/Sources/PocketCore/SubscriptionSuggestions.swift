import Foundation

/// A payment already recorded that looks like a subscription but isn't in the list yet.
public struct SubscriptionSuggestion: Identifiable, Equatable, Sendable {
    /// Identifies the service, so "ChatGPT · Sep" and "ChatGPT Plus" are one suggestion.
    public let id: String
    public let label: String
    /// Negative, like the payment it comes from.
    public let cents: Cents
    public let category: String?
    public let lastPaid: Day
    /// A schedule that already repeats this payment. It only needs to be included, never added again.
    public let rule: Rule?
    public let cadence: Cadence
    /// Months the last payment covered, when no billing cycle in Pocket matches ("Spotify (2 months)").
    public let unmatchedMonths: Int?
    /// What it was paid in, when that was another currency.
    public var charged: Charge? = nil
    /// The price for one `cadence`. A payment for a period Pocket can't repeat is spread over its months.
    public var centsPerRenewal: Int { perRenewal(cents) }
    /// The same price in the currency it was paid in.
    public var chargedPerRenewal: Charge? { charged.map { Charge(currency: $0.currency, cents: perRenewal($0.cents)) } }

    private func perRenewal(_ cents: Cents) -> Cents {
        guard let months = unmatchedMonths, months > 0 else { return cents }
        return Int((Double(cents) / Double(months)).rounded())
    }

    /// The first renewal after `today`, counted from the last payment so nothing is charged twice.
    public func nextRenewal(cadence: Cadence, today: Day) -> Day {
        let step: (Int) -> Day = { count in
            if let months = unmatchedMonths, cadence == self.cadence { return lastPaid.adding(months: months * count) }
            return cadence.step(from: lastPaid, count)
        }
        var count = 1
        while step(count) <= today { count += 1 }
        return step(count)
    }
}

extension Ledger {
    /// Payments filed under Subscriptions that no subscription covers, the most recent first.
    public func subscriptionSuggestions(today: Day) -> [SubscriptionSuggestion] {
        let repeating = liveRules.filter { $0.cents < 0 && !$0.isOnce }
        // A payment someone took out of Subscriptions stays out, too.
        let settled = Set(repeating.filter { $0.isSubscription || $0.subscription == false }.map { PaymentName($0.label).key })
        let settledIDs = Set(repeating.filter { $0.isSubscription || $0.subscription == false }.map(\.id))
        let open = repeating.filter { !settledIDs.contains($0.id) && $0.active }
        let oldest = today.adding(months: -13)

        let payments = entries.filter {
            $0.cents < 0 && $0.category == "subscriptions" && $0.day <= today && $0.day >= oldest
                && !($0.ruleID.map(settledIDs.contains) ?? false)
        }
        return Dictionary(grouping: payments) { PaymentName($0.label).key }.compactMap { key, group -> SubscriptionSuggestion? in
            guard !settled.contains(key) else { return nil }
            let sorted = group.sorted { ($0.day, $0.created) > ($1.day, $1.created) }
            let last = sorted[0]
            let rule = open.first { rule in group.contains { $0.ruleID == rule.id } } ?? open.first { PaymentName($0.label).key == key }
            let name = PaymentName(last.label)
            let earlier = sorted.first { $0.day < last.day }
            let named = name.months.flatMap(Cadence.init(months:))
            return SubscriptionSuggestion(
                id: key, label: rule?.label ?? name.display, cents: rule?.cents ?? last.cents, category: last.category, lastPaid: last.day, rule: rule,
                cadence: rule?.cadence ?? named ?? (name.months == nil ? earlier.flatMap { Cadence(days: $0.day.days(until: last.day)) } : nil) ?? .monthly,
                unmatchedMonths: rule == nil && named == nil ? name.months : nil,
                charged: rule == nil ? last.charged : rule?.charged)
        }
        .sorted { ($1.lastPaid, $0.label) < ($0.lastPaid, $1.label) }
    }

    /// Precomputed rule lookup so checking many history entries avoids re-parsing every rule each time.
    public struct SubscriptionSuggestionIndex: Sendable {
        private let byRuleID: [UUID: Rule]
        private let byKey: [String: Rule]

        public init(ledger: Ledger) {
            var byRuleID: [UUID: Rule] = [:]
            var byKey: [String: Rule] = [:]
            for rule in ledger.liveRules where rule.cents < 0 && !rule.isOnce {
                byRuleID[rule.id] = rule
                let key = PaymentName(rule.label).key
                if byKey[key] == nil { byKey[key] = rule }
            }
            self.byRuleID = byRuleID
            self.byKey = byKey
        }

        public func suggestion(for entry: Entry) -> SubscriptionSuggestion? {
            guard entry.cents < 0 else { return nil }
            let name = PaymentName(entry.label)
            let rule = entry.ruleID.flatMap { byRuleID[$0] } ?? byKey[name.key]
            guard rule?.isSubscription != true else { return nil }
            let named = name.months.flatMap(Cadence.init(months:))
            return SubscriptionSuggestion(id: name.key, label: rule?.label ?? name.display, cents: rule?.cents ?? entry.cents,
                                          category: entry.category, lastPaid: entry.day, rule: rule,
                                          cadence: rule?.cadence ?? named ?? .monthly,
                                          unmatchedMonths: rule == nil && named == nil ? name.months : nil,
                                          charged: rule == nil ? entry.charged : rule?.charged)
        }
    }

    /// The suggestion for one payment in History, whatever its category. Nil when a subscription already covers it.
    public func subscriptionSuggestion(for entry: Entry, today: Day) -> SubscriptionSuggestion? {
        SubscriptionSuggestionIndex(ledger: self).suggestion(for: entry)
    }
}

/// What a payment's description says beyond the service: "Twinby (3 Months)" is Twinby, paid for 3 months.
struct PaymentName {
    let display: String
    let key: String
    let months: Int?

    init(_ label: String) {
        var text = label
        var months: Int?
        if text.contains(")"),
           let match = text.firstMatch(of: #/(?i)\s*\(\s*(\d{1,2})\s*(months?|mo|years?|yrs?)\s*\)\s*$/#),
           let count = Int(match.1), count > 0 {
            months = match.2.lowercased().hasPrefix("y") ? count * 12 : count
            text.removeSubrange(match.range)
        }
        if text.contains(where: { $0 == "-" || $0 == "·" || $0 == "|" || $0 == "–" || $0 == "—" }),
           let match = text.firstMatch(of: #/(?i)\s+[·|–—\-]\s*(jan(uary)?|feb(ruary)?|mar(ch)?|apr(il)?|may|june?|july?|aug(ust)?|sept?(ember)?|oct(ober)?|nov(ember)?|dec(ember)?)\.?(\s+\d{2,4})?\s*$/#) {
            text.removeSubrange(match.range)
        }
        text = text.trimmingCharacters(in: .whitespaces)
        display = text.isEmpty ? label : text
        self.months = months
        key = Brand.named(display)?.slug ?? Brand.serviceName(display)
    }
}

extension Cadence {
    init?(months: Int) {
        switch months {
        case 1: self = .monthly
        case 3: self = .quarterly
        case 12: self = .yearly
        default: return nil
        }
    }

    /// The billing cycle two payments this far apart suggest.
    init?(days: Int) {
        switch days {
        case 6...8: self = .weekly
        case 13...15: self = .biweekly
        case 26...35: self = .monthly
        case 85...97: self = .quarterly
        case 350...380: self = .yearly
        default: return nil
        }
    }
}
