import Foundation
import PocketCore
import XCTest
@testable import Pocket

/// An account that can keep more than one currency, or one that can't yet.
final class CurrencyAccount: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var supported = true
    nonisolated(unsafe) static var currency: String?
    nonisolated(unsafe) static var txs: [[String: Any]] = []
    nonisolated(unsafe) static var offline = false
    nonisolated(unsafe) static var calls: [(fn: String, args: [String: Any])] = []

    static func reset() {
        supported = true; currency = nil; offline = false; calls = []
        txs = [["id": UUID().uuidString, "amount": 1000.0, "label": "Starting balance", "occurred_on": "2026-10-11",
                "created_at": "2026-10-11T10:00:00+00:00", "category": "start"]]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard !Self.offline else { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        var data = Data()
        if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let n = stream.read(&buffer, maxLength: 4096), n > 0 { data.append(buffer, count: n) }
        } else { data = request.httpBody ?? Data() }
        let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let fn = request.url!.lastPathComponent
        Self.calls.append((fn, args))
        var body: Any = NSNull()
        switch fn {
        case "pocket_state":
            var state: [String: Any] = ["transactions": Self.txs, "recurring": [Any](), "presets": [Any](), "subscription_tracking": true]
            if Self.supported { state["currencies"] = true; state["currency"] = Self.currency ?? NSNull(); state["past_currencies"] = [Any]() }
            body = state
        case "pocket_currency": body = Self.currency ?? NSNull()
        case "pocket_currency_switch": Self.currency = args["p_to"] as? String
        case "pocket_add":
            let row: [String: Any] = ["id": UUID().uuidString, "amount": args["p_amount"]!, "label": args["p_label"]!, "occurred_on": args["p_on"]!,
                                      "charged_amount": args["p_charged_amount"] ?? NSNull(), "charged_currency": args["p_charged_currency"] ?? NSNull()]
            Self.txs.insert(row, at: 0)
            body = row
        default: break
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body, options: .fragmentsAllowed))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class CurrencyFlowTests: XCTestCase {
    private var directory: URL!

    private func makeStore(connected: Bool = false, eur: Double? = 0.9) throws -> Store {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-currency-\(UUID())")
        let suite = "pocket-currency-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock { [directory] in
            try? FileManager.default.removeItem(at: directory!)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        CurrencyAccount.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CurrencyAccount.self]
        return Store(directory: directory, defaults: defaults, servicesEnabled: false, session: URLSession(configuration: config),
                     keyStore: .memory(connected ? "currency-key" : nil), rateLoader: {
            guard let eur else { throw URLError(.notConnectedToInternet) }
            return ExchangeRates(base: "USD", rates: ["USD": 1, "EUR": eur, "JPY": 160], fetched: .now)
        })
    }

    private func dollars(_ store: Store) {
        XCTAssertTrue(store.start(currency: "USD", cents: 100_000, openAtLogin: false))
        store.addEntry(cents: -2_000, label: "Lunch", day: store.today.adding(days: -40), category: "food")
        store.addRule(Rule(cents: -1_000, label: "Netflix", cadence: .monthly, anchor: store.today.adding(days: 5), category: "subscriptions", subscription: true))
    }

    func testMovingToEuros() throws {
        let store = try makeStore()
        dollars(store)
        XCTAssertNil(store.switchCurrency(to: "EUR", rate: 0.9, balance: 87_000))
        XCTAssertEqual(store.ledger.currency, "EUR")
        XCTAssertEqual(store.balance, 87_000, "What the bank says")
        XCTAssertEqual(store.ledger.rules[0].charged?.cents, -1_000)
        XCTAssertFalse(store.canRenameCurrency)
        XCTAssertFalse(store.setCurrency("GBP"), "Two currencies can't be renamed")

        let lunch = try XCTUnwrap(store.ledger.entries.first { $0.label == "Lunch" })
        XCTAssertEqual(store.string(lunch.cents, lunch.charged), Money(currency: "USD").string(-2_000, signed: true))
        let history = HistorySnapshot(ledger: store.ledger, query: EntryQuery())
        XCTAssertEqual(history.money(on: lunch.day).currency, "USD")
        XCTAssertEqual(history.netByDay[lunch.day], -2_000)
        XCTAssertEqual(history.counted(lunch), -2_000, "In the currency of its day, like the balance beside it")
        XCTAssertTrue(history.net.estimated)
        let only = HistorySnapshot(ledger: store.ledger, query: EntryQuery(text: "lunch"))
        XCTAssertEqual([only.net.currency, "\(only.net.cents)", "\(only.net.estimated)"], ["USD", "-2000", "false"])

        // A copy from before the switch is kept.
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Backups").path)
        XCTAssertTrue(kept.contains { $0.hasPrefix("ledger-before-USD-to-EUR") })
        XCTAssertLessThanOrEqual(store.backups.count, 1, "It isn't mistaken for a daily backup")
    }

    func testRenamingAWrongCurrencyKeepsTheNumbers() throws {
        let store = try makeStore()
        dollars(store)
        XCTAssertTrue(store.setCurrency("CAD"))
        XCTAssertEqual([store.ledger.currency, "\(store.balance)"], ["CAD", "98000"])
        XCTAssertNil(store.ledger.entries[0].charged)
    }

    func testTooLargeAnAmountChangesNothing() throws {
        let store = try makeStore()
        XCTAssertTrue(store.start(currency: "USD", cents: 90_000_000_000, openAtLogin: false))
        XCTAssertNotNil(store.switchCurrency(to: "JPY", rate: 160))
        XCTAssertEqual(store.ledger.currency, "USD")
    }

    func testAPaymentInAnotherCurrency() async throws {
        let store = try makeStore()
        XCTAssertTrue(store.start(currency: "EUR", cents: 100_000, openAtLogin: false))
        await store.refreshRates()
        let form = EditorState()
        form.store = store
        form.pick(currency: "USD")
        form.amount = "10"
        form.label = "Domain"
        XCTAssertEqual(form.counted, "9.00")
        XCTAssertTrue(form.save())
        var entry = try XCTUnwrap(store.ledger.entries.last)
        XCTAssertEqual(entry.cents, -900)
        XCTAssertEqual(entry.charged, Charge(currency: "USD", cents: -1_000))
        XCTAssertNil(form.currency, "The next one is in euros again")

        // The bank charged something else.
        form.load(entry)
        XCTAssertEqual([form.amount, form.counted, form.shownCurrency], ["10.00", "9.00", "USD"])
        form.count(as: "11.50")
        XCTAssertTrue(form.save())
        entry = try XCTUnwrap(store.ledger.entries.last)
        XCTAssertEqual([entry.cents, entry.charged?.cents], [-1_150, -1_000])

        // It was in euros after all.
        form.load(entry)
        form.pick(currency: "EUR")
        XCTAssertTrue(form.save())
        XCTAssertEqual(store.ledger.entries.last?.cents, -1_000)
        XCTAssertNil(store.ledger.entries.last?.charged)
    }

    func testSubscriptionKeepsItsCurrencyThroughEditsAndFollowsTheRate() async throws {
        let store = try makeStore(eur: 0.95)
        dollars(store)
        XCTAssertNil(store.switchCurrency(to: "EUR", rate: 0.9))
        let id = store.ledger.rules[0].id
        XCTAssertTrue(store.setCategory("apps", ofRule: id))
        XCTAssertEqual(store.ledger.rules[0].charged?.cents, -1_000)
        await store.refreshRates()
        XCTAssertEqual(store.ledger.rules[0].cents, -950)

        let form = EditorState()
        form.store = store
        form.startSubscription(store.ledger.rules[0])
        form.count(as: "9.70")
        XCTAssertTrue(form.save())
        XCTAssertEqual(store.ledger.rules[0].charged, Charge(currency: "USD", cents: -1_000, fixed: true))
        await store.refreshRates()
        XCTAssertEqual(store.ledger.rules[0].cents, -970, "What someone typed stays")
    }

    func testWithoutARateItAsksForTheAmount() async throws {
        let store = try makeStore(eur: nil)
        XCTAssertTrue(store.start(currency: "EUR", cents: 100_000, openAtLogin: false))
        let form = EditorState()
        form.store = store
        form.pick(currency: "USD")
        form.amount = "10"
        form.label = "Domain"
        XCTAssertFalse(form.save())
        XCTAssertNotNil(form.error)
        form.count(as: "9.30")
        XCTAssertTrue(form.save())
        XCTAssertEqual(store.ledger.entries.last?.cents, -930)
    }

    func testSwitchSyncs() async throws {
        let store = try makeStore(connected: true)
        await store.syncNow()
        XCTAssertNil(store.switchCurrency(to: "EUR", rate: 0.9, balance: 89_000))
        await store.syncNow()
        while !store.outbox.isEmpty { await store.syncNow(); await Task.yield() }
        let sent = try XCTUnwrap(CurrencyAccount.calls.first { $0.fn == "pocket_currency_switch" }?.args)
        XCTAssertEqual(sent["p_from"] as? String, "USD")
        XCTAssertEqual(sent["p_rate"] as? Double, 0.9)
        XCTAssertEqual(sent["p_adjust"] as? Double, -10)
        XCTAssertEqual(sent["p_decimals"] as? Int, 2)
    }

    func testAnOfflineChangeInTheOldCurrencyNeverReachesTheNewOne() async throws {
        let store = try makeStore(connected: true)
        CurrencyAccount.currency = "USD"
        await store.syncNow()
        CurrencyAccount.offline = true
        store.addEntry(cents: -500, label: "Coffee", day: store.today, category: nil)
        await store.syncNow()
        // Meanwhile the other Mac switched.
        CurrencyAccount.currency = "EUR"
        CurrencyAccount.offline = false
        while store.outbox.first?.needsReview != true { await store.syncNow(); await Task.yield() }
        XCTAssertFalse(CurrencyAccount.calls.contains { $0.fn == "pocket_add" })
        XCTAssertEqual(store.outbox.first?.message?.contains("USD"), true)
        XCTAssertEqual(store.ledger.currency, "EUR", "This Mac follows the account")
    }

    func testAnOlderServerRefusesInsteadOfLosingTheCurrency() async throws {
        let store = try makeStore(connected: true)
        CurrencyAccount.supported = false
        await store.syncNow()
        XCTAssertNotNil(store.switchCurrency(to: "EUR", rate: 0.9))
        XCTAssertNil(store.addEntry(cents: -900, label: "Domain", day: store.today, category: nil, charged: Charge(currency: "EUR", cents: -1_000)))
        XCTAssertEqual(store.ledger.currency, "USD")
        XCTAssertNotNil(store.addEntry(cents: -900, label: "Lunch", day: store.today, category: nil))
        await store.syncNow()
        while !store.outbox.isEmpty { await store.syncNow(); await Task.yield() }
        let add = try XCTUnwrap(CurrencyAccount.calls.first { $0.fn == "pocket_add" }?.args)
        XCTAssertNil(add["p_charged_currency"], "It doesn't know this argument")
        XCTAssertFalse(CurrencyAccount.calls.contains { $0.fn == "pocket_currency" })
    }

    func testReadsTheRateService() throws {
        let json = #"{"result":"success","base_code":"USD","rates":{"USD":1,"EUR":0.93791,"BAD":0}}"#
        let rates = try ExchangeRateSource.parse(Data(json.utf8))
        XCTAssertEqual(rates.rate(from: "USD", to: "EUR"), 0.93791)
        XCTAssertNil(rates.rates["BAD"])
        XCTAssertThrowsError(try ExchangeRateSource.parse(Data(#"{"result":"error","base_code":"USD","rates":{}}"#.utf8)))
    }
}
