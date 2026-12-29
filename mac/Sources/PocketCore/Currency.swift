import Foundation

// One ledger, more than one currency. `cents` is always in the ledger's own currency, so every total and forecast can add
// it up. What was paid or billed in another currency also keeps that amount, in `charged`.

/// The amount in the currency it was really paid or billed in.
public struct Charge: Codable, Equatable, Sendable {
    public var currency: String
    /// The same sign as the `cents` it goes with.
    public var cents: Cents
    /// Someone typed what a repeating payment converts to, so a new exchange rate doesn't replace it.
    public var fixed: Bool?

    public init(currency: String, cents: Cents, fixed: Bool? = nil) {
        self.currency = currency
        self.cents = cents
        self.fixed = fixed
    }

    /// For an entry, where the converted amount is already final.
    var logged: Charge { Charge(currency: currency, cents: cents) }
}

/// A currency the ledger used before the current one.
public struct PastCurrency: Codable, Equatable, Sendable {
    public var currency: String
    /// The day of the switch, which already counts in the next currency.
    public var until: Day
    /// What one unit became in the next currency.
    public var rate: Double

    public init(currency: String, until: Day, rate: Double) {
        self.currency = currency
        self.until = until
        self.rate = rate
    }
}

/// What one unit of `base` is worth in every other currency.
public struct ExchangeRates: Codable, Equatable, Sendable {
    public var base: String
    public var rates: [String: Double]
    public var fetched: Date

    public init(base: String, rates: [String: Double], fetched: Date) {
        self.base = base
        self.rates = rates
        self.fetched = fetched
    }

    public func rate(from: String, to: String) -> Double? {
        if from == to { return 1 }
        guard let a = from == base ? 1 : rates[from], let b = to == base ? 1 : rates[to], a > 0, b > 0 else { return nil }
        let rate = b / a
        return rate.isFinite && rate > 0 ? rate : nil
    }
}

public enum Exchange {
    /// Whole cents, or whole units for a currency without them (yen). Never rounds something down to nothing.
    public static func convert(_ cents: Cents, rate: Double, to currency: String) -> Cents {
        guard cents != 0 else { return 0 }
        let step = decimals(currency) == 0 ? 100.0 : 1
        let value = (Double(cents) * rate / step).rounded() * step
        guard abs(value) < 1e15 else { return cents < 0 ? -1_000_000_000_000_000 : 1_000_000_000_000_000 }
        return value == 0 ? Int(step) * cents.signum() : Int(value)
    }

    /// Decimals kept when converting: 0 for yen, 2 for the rest.
    public static func decimals(_ currency: String) -> Int {
        Money(currency: currency).usesDecimals ? 2 : 0
    }

    /// An exchange rate someone typed: "0.92", "0,92" or "4,100.50".
    public static func parseRate(_ text: String, locale: Locale = .current) -> Double? {
        var s = text.filter { !$0.isWhitespace }
        let dots = s.filter { $0 == "." }.count, commas = s.filter { $0 == "," }.count
        if dots > 0 && commas > 0 {
            let decimal: Character = s.lastIndex(of: ".")! > s.lastIndex(of: ",")! ? "." : ","
            s.removeAll { ($0 == "." || $0 == ",") && $0 != decimal }
        } else if dots + commas > 1 {
            s.removeAll { $0 == "." || $0 == "," }
        } else if let mark = s.first(where: { $0 == "." || $0 == "," }), String(mark) == locale.groupingSeparator,
                  String(mark) != locale.decimalSeparator, s.split(separator: mark, omittingEmptySubsequences: false).last?.count == 3,
                  s.first != "0", s.first != mark {
            s.removeAll { $0 == mark }
        }
        s = s.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, s.allSatisfy({ $0 == "." || ("0"..."9").contains($0) }), let rate = Double(s), rate.isFinite, rate > 0 else { return nil }
        return rate
    }

    /// Six meaningful digits, without grouping: "0.93791", "4100.5", "0.000243".
    public static func string(rate: Double, locale: Locale = .current) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.usesSignificantDigits = true
        f.maximumSignificantDigits = 6
        return f.string(from: rate as NSNumber) ?? String(rate)
    }
}

extension Ledger {
    /// The currencies before this one, oldest first.
    public var pastCurrencies: [PastCurrency] { past ?? [] }

    /// Whether anything here was paid, billed or counted in another currency.
    public var usesOtherCurrencies: Bool {
        !pastCurrencies.isEmpty || entries.contains { $0.charged != nil } || rules.contains { $0.charged != nil }
    }

    /// The currency the ledger used on a day.
    public func currency(on day: Day) -> String {
        past?.first { day < $0.until }?.currency ?? currency
    }

    /// Whether a stretch of time has days on both sides of a switch. nil = all time.
    public func crossesCurrencies(_ range: ClosedRange<Day>?) -> Bool {
        guard let past, !past.isEmpty else { return false }
        guard let range else { return true }
        return past.contains { range.lowerBound < $0.until && range.upperBound >= $0.until }
    }

    /// Every entry counted in the currency the ledger used on `day`, for looking back at that time.
    public func expressed(asOf day: Day) -> Ledger {
        guard let past, let index = past.firstIndex(where: { day < $0.until }) else { return self }
        let target = past[index].currency
        let rate = past[index...].reduce(1) { $0 * $1.rate }
        var copy = self
        copy.currency = target
        copy.past = Array(past[..<index])
        copy.rules = []
        copy.presets = []
        for i in copy.entries.indices {
            if let charged = copy.entries[i].charged, charged.currency == target {
                copy.entries[i].cents = charged.cents
                copy.entries[i].charged = nil
            } else if currency != target {
                copy.entries[i].cents = Exchange.convert(copy.entries[i].cents, rate: 1 / rate, to: target)
            }
        }
        return copy
    }

    /// Moves the ledger to another currency from `day` on. What's recorded keeps the amount it was paid in, repeating payments
    /// keep the one they're billed in, and quick-add buttons are converted.
    /// `adjustment` is how far the real balance is from the converted one, like a bank's fee.
    public mutating func switchCurrency(to target: String, rate: Double, adjustment: Cents = 0, day: Day) {
        guard target != currency, rate > 0, rate.isFinite else { return }
        let from = currency
        let expected = Exchange.convert(balance, rate: rate, to: target) + adjustment
        func convert(_ cents: Cents, _ charged: Charge?) -> (Cents, Charge?) {
            if let charged, charged.currency == target { return (charged.cents, nil) }
            return (Exchange.convert(cents, rate: rate, to: target), charged?.logged ?? Charge(currency: from, cents: cents))
        }
        for i in entries.indices { (entries[i].cents, entries[i].charged) = convert(entries[i].cents, entries[i].charged) }
        for i in rules.indices { (rules[i].cents, rules[i].charged) = convert(rules[i].cents, rules[i].charged) }
        for i in presets.indices { presets[i].cents = presets[i].cents.map { Exchange.convert($0, rate: rate, to: target) } }
        past = pastCurrencies + [PastCurrency(currency: from, until: day, rate: rate)]
        currency = target
        // Entries round one by one, so they can miss the converted balance by a few cents. The largest estimate absorbs that.
        let step = Exchange.decimals(target) == 0 ? 100 : 1
        let rounding = expected - adjustment - balance
        if rounding != 0, abs(rounding) <= entries.count * step,
           let i = entries.indices.filter({ entries[$0].charged != nil && abs(entries[$0].cents) > abs(rounding) }).max(by: { abs(entries[$0].cents) < abs(entries[$1].cents) }) {
            entries[i].cents += rounding
        }
        // Anything else, like the bank's fee, is a line of its own that isn't spending or income.
        let difference = expected - balance
        if difference != 0 {
            add(Entry(cents: difference, label: "Currency switch, \(from) to \(target)", day: day, category: Categories.start))
        }
    }

    /// Converts repeating payments billed in another currency again. Returns the ones that changed.
    public mutating func apply(_ rates: ExchangeRates) -> [Rule] {
        var changed: [Rule] = []
        for i in rules.indices {
            guard let charged = rules[i].charged, charged.fixed != true, !rules[i].finished,
                  let rate = rates.rate(from: charged.currency, to: currency) else { continue }
            let cents = Exchange.convert(charged.cents, rate: rate, to: currency)
            guard cents != rules[i].cents else { continue }
            rules[i].cents = cents
            changed.append(rules[i])
        }
        return changed
    }
}
