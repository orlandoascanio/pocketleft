import XCTest
@testable import PocketCore

final class CurrencyTests: XCTestCase {
    private let june = Day(year: 2027, month: 6, day: 15)

    /// $1,000 to start, a coffee, and Netflix billed in dollars.
    private func dollars() -> Ledger {
        var l = Ledger(currency: "USD", presets: [Preset(label: "Coffee", cents: 500, sign: -1, category: "food")])
        l.add(Entry(cents: 100_000, label: "Starting balance", day: Day(year: 2027, month: 4, day: 1), category: Categories.start))
        l.add(Entry(cents: -2_000, label: "Lunch", day: Day(year: 2027, month: 4, day: 10), category: "food"))
        l.add(Entry(cents: -333, label: "Snack", day: Day(year: 2027, month: 5, day: 10), category: "food"))
        l.rules.append(Rule(cents: -1_000, label: "Netflix", cadence: .monthly, anchor: Day(year: 2027, month: 6, day: 20),
                            category: "subscriptions", subscription: true))
        return l
    }

    func testSwitchKeepsWhatWasPaidAndConvertsTheBalance() throws {
        var l = dollars()
        l.switchCurrency(to: "EUR", rate: 0.9, day: june)
        XCTAssertEqual(l.currency, "EUR")
        XCTAssertEqual(l.balance, 87_900) // 976.67 × 0.9 = 879.003
        XCTAssertEqual(l.entries.count, 3, "Rounding never adds a line")
        XCTAssertEqual(l.entries.map(\.charged), [100_000, -2_000, -333].map { Charge(currency: "USD", cents: $0) })
        XCTAssertEqual(l.rules[0].cents, -900)
        XCTAssertEqual(l.rules[0].charged, Charge(currency: "USD", cents: -1_000))
        XCTAssertEqual(l.presets[0].cents, 450)
        XCTAssertNoThrow(try l.validate())
        // The file keeps everything.
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(l)), l)
    }

    func testBankFeeIsOneLineThatIsNotSpending() {
        var l = dollars()
        l.switchCurrency(to: "EUR", rate: 0.9, adjustment: -1_500, day: june)
        XCTAssertEqual(l.balance, 86_400)
        let line = l.entries.last!
        XCTAssertEqual([line.cents, line.day.month], [-1_500, 6])
        XCTAssertNil(line.charged)
        XCTAssertEqual(l.summary(june.yearMonth).spent, 0)
    }

    func testPastMonthsStayInDollars() {
        var l = dollars()
        l.switchCurrency(to: "EUR", rate: 0.9, day: june)
        l.add(Entry(cents: -900, label: "Metro", day: Day(year: 2027, month: 6, day: 16), category: "transport"))
        let april = l.expressed(asOf: Day(year: 2027, month: 4, day: 30))
        XCTAssertEqual(april.currency, "USD")
        XCTAssertEqual(april.spent(in: YearMonth(year: 2027, month: 4)), 2_000)
        XCTAssertEqual(april.entries.last?.cents, -1_000, "Euros count in dollars when looking from back then")
        XCTAssertEqual(l.expressed(asOf: june).currency, "EUR")
        XCTAssertEqual(l.currency(on: Day(year: 2027, month: 6, day: 14)), "USD")
        XCTAssertEqual(l.currency(on: june), "EUR")
        let d = { (m: Int, n: Int) in Day(year: 2027, month: m, day: n) }
        XCTAssertFalse(l.crossesCurrencies(d(4, 1)...d(4, 30)))
        XCTAssertTrue(l.crossesCurrencies(d(6, 1)...d(6, 30)))
        XCTAssertFalse(l.crossesCurrencies(d(7, 1)...d(7, 31)))
        XCTAssertTrue(l.crossesCurrencies(nil))
        XCTAssertFalse(dollars().crossesCurrencies(nil))
    }

    func testSwitchingBackRestoresTheOriginalAmounts() {
        var l = dollars()
        l.switchCurrency(to: "EUR", rate: 0.9, day: june)
        l.add(Entry(cents: -900, label: "Metro", day: Day(year: 2027, month: 6, day: 16)))
        l.switchCurrency(to: "USD", rate: 1.2, day: Day(year: 2028, month: 6, day: 15))
        XCTAssertEqual(l.currency, "USD")
        XCTAssertEqual(l.entries.prefix(3).map(\.cents), [100_000, -2_000, -333])
        XCTAssertEqual(l.entries.prefix(3).compactMap(\.charged), [])
        XCTAssertEqual(l.entries[3].charged, Charge(currency: "EUR", cents: -900))
        XCTAssertEqual(l.rules[0].cents, -1_000)
        XCTAssertNil(l.rules[0].charged)
        XCTAssertEqual(l.balance, 104_400, "The euros you have, at that day's rate") // (879.00 − 9.00) × 1.2
        // Three stretches of time, each in its own currency.
        XCTAssertEqual(l.expressed(asOf: Day(year: 2027, month: 4, day: 30)).entries[1].cents, -2_000)
        XCTAssertEqual(l.expressed(asOf: Day(year: 2027, month: 7, day: 1)).currency, "EUR")
        XCTAssertEqual(l.expressed(asOf: Day(year: 2027, month: 7, day: 1)).entries[3].cents, -900)
    }

    func testForeignSubscriptionIsLoggedInBothCurrencies() {
        var l = dollars()
        l.switchCurrency(to: "EUR", rate: 0.9, day: june)
        let changed = l.apply(ExchangeRates(base: "USD", rates: ["USD": 1, "EUR": 0.95], fetched: .now))
        XCTAssertEqual(changed.map(\.cents), [-950])
        XCTAssertEqual(l.upcoming(today: june, days: 10).first?.charged?.cents, -1_000)
        XCTAssertEqual(l.postDue(today: Day(year: 2027, month: 6, day: 20)).first?.charged, Charge(currency: "USD", cents: -1_000))
        let settled = l.settle(l.rules[0].id, cents: -970, on: Day(year: 2027, month: 7, day: 1), today: Day(year: 2027, month: 7, day: 1))
        XCTAssertEqual(settled?.cents, -970)
        XCTAssertEqual(settled?.charged?.cents, -1_000)
        // A conversion someone typed stays.
        l.rules[0].charged?.fixed = true
        XCTAssertEqual(l.apply(ExchangeRates(base: "USD", rates: ["EUR": 0.5], fetched: .now)), [])
    }

    func testYenHasNoFractions() {
        var l = dollars()
        l.switchCurrency(to: "JPY", rate: 162.79, day: june)
        XCTAssertTrue(l.entries.allSatisfy { $0.cents % 100 == 0 })
        XCTAssertEqual(l.balance, Exchange.convert(97_667, rate: 162.79, to: "JPY"))
        XCTAssertEqual(Exchange.convert(-1, rate: 0.0001, to: "USD"), -1, "Never becomes nothing")
    }

    func testOldFilesOpenAndBadOnesDoNot() throws {
        let old = #"{"version":1,"currency":"USD","entries":[],"rules":[],"presets":[]}"#
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: Data(old.utf8)).pastCurrencies, [])
        for bad in [Charge(currency: "XQQ", cents: -5), Charge(currency: "USD", cents: 5)] {
            XCTAssertThrowsError(try Ledger(currency: "EUR", entries: [Entry(cents: -5, label: "x", day: june, charged: bad)]).validate())
        }
        XCTAssertThrowsError(try Ledger(currency: "EUR", pastCurrencies: [PastCurrency(currency: "USD", until: june, rate: 0)]).validate())
    }

    func testRates() {
        let rates = ExchangeRates(base: "USD", rates: ["EUR": 0.8, "GBP": 0.4], fetched: .now)
        XCTAssertEqual(rates.rate(from: "EUR", to: "GBP")!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(rates.rate(from: "EUR", to: "USD")!, 1.25, accuracy: 1e-9)
        XCTAssertNil(rates.rate(from: "USD", to: "COP"))
        let us = Locale(identifier: "en_US"), es = Locale(identifier: "es_ES")
        XCTAssertEqual(Exchange.parseRate("0.93791", locale: us), 0.93791)
        XCTAssertEqual(Exchange.parseRate("0,937", locale: us), 0.937)
        XCTAssertEqual(Exchange.parseRate("4,100", locale: us), 4100)
        XCTAssertEqual(Exchange.parseRate("4.100,5", locale: es), 4100.5)
        XCTAssertEqual(Exchange.parseRate("4.100", locale: es), 4100)
        XCTAssertNil(Exchange.parseRate("0", locale: us))
        XCTAssertNil(Exchange.parseRate("abc", locale: us))
        XCTAssertEqual(Exchange.string(rate: 0.000243117, locale: us), "0.000243117")
        XCTAssertEqual(Exchange.string(rate: 4100.5, locale: es), "4100,5")
    }

    func testSpreadsheetListsWhatWasPaidAndWhatItCountsAs() {
        var l = dollars()
        XCTAssertFalse(CSV.entries(l.entries, currency: "USD").contains("Amount in"))
        l.switchCurrency(to: "EUR", rate: 0.9, day: june)
        let csv = CSV.entries(l.entries, currency: "EUR")
        XCTAssertTrue(csv.contains("Scheduled,Amount in EUR\r\n"))
        XCTAssertTrue(csv.contains("Lunch,Food & drinks,-20.00,USD,Spent,No,-18.00") || csv.contains(",-20.00,USD,Spent,No,-18.00"))
        XCTAssertEqual(l.search(EntryQuery(text: "20.00")).map(\.label), ["Lunch"])
    }
}
