import Foundation
import PocketCore
import XCTest
@testable import Pocket

/// Opt-in: two Macs and an empty server with Pocket's real SQL loaded. The server converts on its own, so this checks that
/// it lands on the same cents as the app. POCKET_TEST_SERVER=http://127.0.0.1:54399 swift test --filter CurrencyServerTests
@MainActor
final class CurrencyServerTests: XCTestCase {
    private func makeStore() throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-server-\(UUID())")
        let suite = "pocket-server-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return Store(directory: directory, defaults: defaults, servicesEnabled: false, keyStore: .memory(),
                     rateLoader: { ExchangeRates(base: "USD", rates: ["EUR": 0.95, "GBP": 0.8], fetched: .now) })
    }

    private func settle(_ store: Store) async {
        for _ in 0..<200 {
            await store.syncNow()
            if store.outbox.allSatisfy(\.needsReview), case .ok = store.syncState { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(store.outbox, [])
    }

    private func rows(_ ledger: Ledger) -> [String] {
        ledger.entries.map { "\($0.label) \($0.day) \($0.cents) \($0.charged?.currency ?? "-") \($0.charged?.cents ?? 0)" }.sorted()
    }

    func testBothSidesConvertAlike() async throws {
        guard let address = ProcessInfo.processInfo.environment["POCKET_TEST_SERVER"].flatMap(URL.init(string:)) else {
            throw XCTSkip("Needs a server")
        }
        let server = Server(url: address, apiKey: "sb_publishable_local_testing")
        let a = try makeStore()
        XCTAssertTrue(a.start(currency: "USD", cents: 123_457, openAtLogin: false))
        for i in 1...40 { a.addEntry(cents: -(i * 137 + 11), label: "Thing \(i)", day: a.today.adding(days: -i), category: "food") }
        a.addRule(Rule(cents: -1_549, label: "Netflix", cadence: .monthly, anchor: a.today.adding(days: 3), category: "subscriptions", subscription: true))
        a.savePreset(Preset(label: "Coffee", cents: 450, sign: -1, category: "food"))
        a.addEntry(cents: -1_250, label: "London", day: a.today, category: "food", charged: Charge(currency: "GBP", cents: -1_000))
        try await a.setUp(server)
        await settle(a)
        XCTAssertEqual(a.journal.currencies, true)

        // What this Mac works out offline is what the server works out for everyone else.
        let bank = Exchange.convert(a.balance, rate: 0.93791, to: "EUR") - 1_234
        XCTAssertNil(a.switchCurrency(to: "EUR", rate: 0.93791, balance: bank))
        let mine = a.ledger
        await settle(a)
        XCTAssertEqual(a.balance, bank)
        XCTAssertEqual(rows(a.ledger), rows(mine))
        XCTAssertEqual(a.ledger.pastCurrencies, mine.pastCurrencies)
        XCTAssertEqual(a.ledger.rules.map(\.charged), mine.rules.map(\.charged))
        XCTAssertEqual(a.ledger.presets.map(\.cents), mine.presets.map(\.cents))

        // A new rate, a payment with the bank's amount, then edits.
        await a.refreshRates()
        await settle(a)
        XCTAssertEqual(a.ledger.rules[0].cents, Exchange.convert(-1_549, rate: 0.95, to: "EUR"))
        XCTAssertTrue(a.settle(a.ledger.rules[0].nextOccurrence(today: a.today), cents: -1_480, on: a.today))
        await settle(a)
        var paid = try XCTUnwrap(a.ledger.entries.first { $0.label == "Netflix" })
        XCTAssertEqual([paid.cents, paid.charged?.cents], [-1_480, -1_549])
        paid.charged = nil
        XCTAssertTrue(a.updateEntry(paid))
        let rule = a.ledger.rules[0]
        let fixed = Charge(currency: "USD", cents: -1_549, fixed: true)
        XCTAssertTrue(a.updateRule(rule.id, cents: -1_500, label: rule.label, cadence: rule.cadence, next: rule.next, left: nil,
                                   category: rule.category, auto: true, charged: fixed))
        await settle(a)
        XCTAssertNil(a.ledger.entries.first { $0.label == "Netflix" }?.charged)
        XCTAssertEqual(a.ledger.rules[0].charged, fixed)

        // Another Mac joins and sees the same, then switches back.
        let code = try await a.pairStart().code
        let b = try makeStore()
        try await b.connect(code: code, server: server)
        XCTAssertEqual(b.ledger.currency, "EUR")
        XCTAssertEqual(rows(b.ledger), rows(a.ledger))
        XCTAssertEqual(b.ledger.pastCurrencies, a.ledger.pastCurrencies)
        XCTAssertNil(b.switchCurrency(to: "USD", rate: 1.1))
        let theirs = b.ledger
        await settle(b)
        await settle(a)
        XCTAssertEqual(rows(b.ledger), rows(theirs))
        XCTAssertEqual(rows(a.ledger), rows(theirs))
        XCTAssertEqual(a.ledger.entries.first { $0.label == "Thing 7" }?.cents, -970, "Exactly what was paid")
    }
}
