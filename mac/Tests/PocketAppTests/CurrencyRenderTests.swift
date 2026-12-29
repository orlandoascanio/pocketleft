import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

/// Opt-in native renders after a move from dollars to euros: POCKET_CURRENCY_SNAPSHOTS=/some/dir swift test --filter CurrencyRenderTests
@MainActor
final class CurrencyRenderTests: XCTestCase {
    // Two tests, so light and dark can render in separate processes at the same time.
    func testRenderLight() async throws { try await render("light", .aqua) }
    func testRenderDark() async throws { try await render("dark", .darkAqua) }

    private func render(_ name: String, _ appearance: NSAppearance.Name) async throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_CURRENCY_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: appearance)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-currency-render-\(UUID())")
        let suite = "pocket-currency-render-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let store = Store(directory: directory, defaults: defaults, servicesEnabled: false,
                          rateLoader: { ExchangeRates(base: "USD", rates: ["EUR": 0.93791], fetched: .now) })
        func shot<V: View>(_ view: V, _ file: String, size: NSSize? = nil) async throws {
            try await capture(view.environmentObject(store), size: size, path: "\(path)/\(file)-\(name).png")
        }

        XCTAssertTrue(store.start(currency: "USD", cents: 348_500, openAtLogin: false))
        let past = store.today.yearMonth.adding(-1)
        let day = { (n: Int) in Day(year: past.year, month: past.month, day: n) }
        store.addEntry(cents: 210_000, label: "Paycheck", day: day(3), category: "pay")
        for (cents, label, n, category) in [(-6_138, "Groceries", 5, "food"), (-1_250, "Cinema", 9, "fun"), (-4_500, "Shoes", 18, "shopping")] {
            store.addEntry(cents: cents, label: label, day: day(n), category: category)
        }
        store.addEntry(cents: -2_350, label: "Airport taxi", day: store.today.adding(days: -1), category: "transport")
        store.addRule(Rule(cents: -1_549, label: "Netflix", cadence: .monthly, anchor: store.today, category: "subscriptions", subscription: true))
        store.addRule(Rule(cents: -2_000, label: "ChatGPT", cadence: .monthly, anchor: store.today.adding(days: 6), category: "subscriptions", subscription: true))
        store.addRule(Rule(cents: 45_000, label: "Freelance client", cadence: .monthly, anchor: store.today, auto: false, category: "pay"))
        await store.refreshRates()
        try await shot(CurrencySwitchSheet(target: "EUR"), "switch")
        XCTAssertNil(store.switchCurrency(to: "EUR", rate: 0.93791))
        store.addEntry(cents: -340, label: "Café", day: store.today, category: "food")
        store.addRule(Rule(cents: -1_199, label: "Spotify", cadence: .monthly, anchor: store.today.adding(days: 9), category: "subscriptions", subscription: true))

        try await shot(CurrencySwitchSheet(target: "USD"), "switch-back")
        let netflix = try XCTUnwrap(store.ledger.rules.first { $0.label == "Netflix" })
        try await shot(EditSheet(target: EditTarget(kind: .subscription(netflix))), "subscription")
        try await shot(EditSheet(target: EditTarget(kind: .entry(try XCTUnwrap(store.ledger.entries.first { $0.label == "Airport taxi" })))), "entry")
        let new = EditorState()
        new.store = store
        new.pick(currency: "GBP")
        new.amount = "25"
        new.label = "Book"
        try await shot(EntryEditor(state: new).frame(width: 440).fixedSize(horizontal: false, vertical: true), "entry-no-rate")
        try await shot(SubscriptionDetails(rule: netflix, color: .red, onReminders: {}, onEdit: {}, onStopPaying: {}).background(Palette.surface), "subscription-details")
        if let due = store.waiting.first {
            try await shot(WaitingCard(occurrence: due, initiallyExpanded: true).padding(16).frame(width: 560).background(Palette.bg), "waiting")
        }
        let screen = NSSize(width: 820, height: 900)
        try await shot(ScrollView { HistoryView(query: .constant(EntryQuery())) { _ in }.padding(24) }.background(Palette.bg), "history", size: screen)
        try await shot(InsightsView { _ in }.background(Palette.bg), "insights-now", size: screen)
        try await shot(InsightsView(month: past) { _ in }.background(Palette.bg), "insights-past", size: screen)
        try await shot(SubscriptionsView { _ in }.background(Palette.bg), "subscriptions", size: screen)
        try await shot(PlanView { _ in }.background(Palette.bg), "plan", size: NSSize(width: 820, height: 1300))
        try await shot(SettingsView().background(Palette.bg), "settings", size: NSSize(width: 820, height: 520))
    }

    private func capture<V: View>(_ view: V, size: NSSize?, path: String) async throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? NSSize(width: 480, height: 400)), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        window.orderFront(nil)
        for _ in 0..<4 {
            window.setContentSize(size ?? host.fittingSize)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(90))
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        window.contentView = nil
        window.close()
    }
}
