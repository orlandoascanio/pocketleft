import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

/// Opt-in native renders of the Plan tab: POCKET_PLAN_SNAPSHOTS=/some/dir swift test --filter PlanRenderTests
@MainActor
final class PlanRenderTests: XCTestCase {
    private func makeStore() throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-plan-\(UUID())")
        let suite = "pocket-plan-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return Store(directory: directory, defaults: defaults, servicesEnabled: false)
    }

    /// Three subscriptions, a small balance and no income: money that only goes down.
    private func subscriptionsOnly(cents: Cents = 65_000) throws -> Store {
        let store = try makeStore()
        XCTAssertTrue(store.start(currency: "USD", cents: cents, openAtLogin: false))
        for (week, cents) in zip(1...10, [2_300, 800, 1_500, 4_100, 6_000, 9_600, 500, 400, 700, 14_100]) {
            XCTAssertNotNil(store.addEntry(cents: -cents, label: "Groceries", day: store.today.adding(days: -7 * week), category: "food"))
        }
        for (label, price, days) in [("Vercel", 2_000, 28), ("ChatGPT Plus", 2_000, 29), ("Google AI Pro", 1_999, 42)] {
            XCTAssertTrue(store.addRule(Rule(cents: -price, label: label, cadence: .monthly, anchor: store.today.adding(days: days),
                                             category: label == "Google AI Pro" ? nil : "subscriptions")))
        }
        return store
    }

    /// Paychecks, rent, an overdue client and a paused gym.
    private func household(cents: Cents = 160_000) throws -> Store {
        let store = try subscriptionsOnly(cents: cents)
        XCTAssertTrue(store.addRule(Rule(cents: 210_000, label: "Paycheck", cadence: .biweekly, anchor: store.today.adding(days: 8), category: "pay")))
        XCTAssertTrue(store.addRule(Rule(cents: -165_000, label: "Rent", cadence: .monthly, anchor: store.today.adding(days: 5), category: "bills")))
        XCTAssertTrue(store.addRule(Rule(cents: 45_000, label: "Freelance client", cadence: .monthly, anchor: store.today.adding(days: -2), auto: false, category: "pay")))
        XCTAssertTrue(store.addRule(Rule(cents: -3_500, label: "Gym", cadence: .monthly, anchor: store.today.adding(days: 3), active: false, category: "fun")))
        store.paydayCushion = 10_000
        return store
    }

    func testRenderPlan() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let down = try subscriptionsOnly(), short = try subscriptionsOnly(cents: 45_000), home = try household(), empty = try makeStore()
        XCTAssertTrue(empty.start(currency: "USD", cents: 50_000, openAtLogin: false))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let p = home.projection(), rent = try XCTUnwrap(p.steps.first { $0.occurrence.label == "Rent" })
            let idea = PurchaseIdea(cents: 30_000, day: home.today.adding(days: 3))
            let trial = home.ledger.withPlannedPurchase(idea, label: "Boots").project(today: home.today, days: 91, everyday: home.forecastEveryday)
            let states = VStack(spacing: 14) {
                ForecastCard(projection: p, trial: trial, highlighted: nil, wide: true, withoutOverdueIncome: .constant(false))
                ForecastCard(projection: p, trial: trial, highlighted: rent.occurrence.day, wide: true, withoutOverdueIncome: .constant(false))
                HStack(alignment: .top, spacing: 14) { PaydayCard(); TryPurchaseCard(price: "300", day: home.today.adding(days: 3)) }.fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 14) {
                    PaymentDetails(occurrence: rent.occurrence, onEdit: {}).background(Palette.surface)
                    PaydayEditor().background(Palette.surface)
                    EverydaySourcesView().background(Palette.surface)
                }
            }
            try capture(states.frame(width: 1_020).padding(32).background(Palette.bg).environmentObject(home), size: NSSize(width: 1_084, height: 1_600), path: path + "/states-\(name).png")
            for (label, store) in [("down", down), ("short", short), ("home", home), ("empty", empty)] {
                try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store), size: NSSize(width: 824, height: 1_500), path: path + "/\(label)-\(name).png")
            }
            try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(home), size: NSSize(width: 580, height: 1_500), path: path + "/narrow-\(name).png")
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        home.range = 365
        try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(home), size: NSSize(width: 824, height: 1_500), path: path + "/home-year.png")
        down.range = 30
        try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(down), size: NSSize(width: 824, height: 1_000), path: path + "/down-month.png")
    }

    /// Every answer the purchase card gives.
    func testRenderPurchaseAnswers() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let rich = try household(cents: 900_000), late = try household(cents: 185_000), poor = try household(cents: 100_000)
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let soon = rich.today.adding(days: 3)
            let cards = HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    TryPurchaseCard().environmentObject(rich)
                    TryPurchaseCard(price: "1.2.3").environmentObject(rich)
                    TryPurchaseCard(price: "300", day: soon).environmentObject(rich)
                }
                VStack(spacing: 14) {
                    TryPurchaseCard(price: "7000", day: soon).environmentObject(rich)
                    TryPurchaseCard(price: "300", day: soon).environmentObject(late)
                    TryPurchaseCard(price: "45").environmentObject(poor)
                }
                VStack(spacing: 14) {
                    TryPurchaseCard(price: "9000", day: soon).environmentObject(rich)
                    TryPurchaseCard(price: "300", day: rich.today.adding(days: 200)).environmentObject(rich)
                }
            }
            try capture(cards.fixedSize(horizontal: false, vertical: true).frame(width: 1_100).padding(20).background(Palette.bg),
                        size: NSSize(width: 1_140, height: 900), path: path + "/afford-\(name).png")
        }
    }

    /// The amount and the lines under it have to add up, and "usually" is what decides if it lasts.
    func testMoneyUntilPaydayIsTheBalanceWithoutTheBills() throws {
        let store = try household()
        let payday = try XCTUnwrap(store.payday)
        XCTAssertEqual(payday, store.today.adding(days: 8))
        let perDay = try XCTUnwrap(store.everyday?.perDay)
        let projection = try XCTUnwrap(store.ledger.projectBeforePayday(today: store.today, payday: payday, everyday: perDay))
        let bills = store.ledger.upcoming(today: store.today, days: 7).filter { $0.cents < 0 }.reduce(0) { $0 - $1.cents }
        let until = store.untilPayday(projection)
        XCTAssertEqual(until.left, store.balance - bills - 10_000)
        XCTAssertEqual(until.left - until.usual, projection.lowBalance - 10_000)
        XCTAssertGreaterThan(until.usual, 0)
    }

    /// "Payday" was read as the day to pay things, so the card says what's coming.
    func testTheCardNamesTheIncomeItIsWaitingFor() throws {
        let store = try household()
        let payday = try XCTUnwrap(store.payday)
        XCTAssertEqual(store.income(on: payday)?.label, "Paycheck")
        XCTAssertEqual(store.paydayName(payday), "your next paycheck")
        let quiet = payday.adding(days: 1)
        XCTAssertNil(store.income(on: quiet))
        XCTAssertEqual(store.paydayName(quiet), quiet.short, "A date someone picked is only a date")
        XCTAssertTrue(store.addRule(Rule(cents: 5_000, label: "Client", cadence: .monthly, anchor: store.today.adding(days: 2), total: 1, auto: false)))
        let sooner = try XCTUnwrap(store.payday)
        XCTAssertEqual(sooner, store.today.adding(days: 2))
        XCTAssertEqual(store.paydayName(sooner), "your next income")
        XCTAssertEqual(store.paydayName(payday), payday.short, "It isn't the next one anymore")
    }

    /// Every way the money can stand before payday.
    func testRenderPayday() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let stores = try [900_000, 217_000, 160_000, 210_000].map { try household(cents: $0) }
        stores[0].paydayCushion = 0
        let empty = try makeStore()
        XCTAssertTrue(empty.start(currency: "USD", cents: 50_000, openAtLogin: false))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let cards = VStack(spacing: 14) {
                HStack(spacing: 14) { PaydayCard().environmentObject(stores[0]); PaydayCard().environmentObject(stores[1]) }.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) { PaydayCard().environmentObject(stores[2]); PaydayCard().environmentObject(stores[3]); PaydayCard().environmentObject(empty) }.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) { TryPurchaseCard(price: "10").environmentObject(stores[1]); PaydayEditor().environmentObject(stores[1]).background(Palette.surface) }
                    .fixedSize(horizontal: false, vertical: true)
            }
            try capture(cards.frame(width: 1_050).padding(20).background(Palette.bg), size: NSSize(width: 1_090, height: 760), path: path + "/payday-\(name).png")
        }
    }

    /// Typing a price answers right away, and letters never get in.
    func testTypingAPriceShowsTheAnswer() throws {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        let store = try household(cents: 900_000)
        var tried: PurchaseIdea?
        let host = NSHostingView(rootView: TryPurchaseCard { tried = $0 }.environmentObject(store).padding(20).background(Palette.bg))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 330), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.contentView = nil; window.close() }
        let settle = { RunLoop.main.run(until: Date().addingTimeInterval(0.5)) }
        settle()
        func fields(_ view: NSView) -> [NSTextField] { (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields) }
        let price = try XCTUnwrap(fields(host).first { $0.accessibilityLabel() == "Price" })
        XCTAssertTrue(window.makeFirstResponder(price))
        let editor = try XCTUnwrap(price.currentEditor() as? NSTextView)
        let before = fields(host).count
        editor.insertText("asdasd", replacementRange: editor.selectedRange())
        settle()
        XCTAssertEqual(price.stringValue, "")
        XCTAssertNil(tried)
        editor.insertText("300", replacementRange: editor.selectedRange())
        settle()
        XCTAssertEqual(tried, PurchaseIdea(cents: 30_000, day: store.today))
        XCTAssertGreaterThan(fields(host).count, before, "The answer, with a field to name it, is showing")
        XCTAssertNotNil(price.currentEditor(), "Showing the answer doesn't take the cursor away")
        if let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] {
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path + "/typing.png"))
        }
        editor.selectAll(nil)
        editor.insertText("", replacementRange: editor.selectedRange())
        settle()
        XCTAssertNil(tried)
        // The answer fades out.
        let deadline = Date().addingTimeInterval(5)
        while fields(host).count != before, Date() < deadline { settle() }
        XCTAssertEqual(fields(host).count, before)
    }

    /// The day pointed at, along the chart and at both edges, never over the line.
    func testRenderPointedAtDays() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let store = try household()
        store.range = 30
        let p = store.projection()
        for (width, wide) in [(760.0, true), (516.0, false)] {
            let cards = VStack(spacing: 14) {
                ForEach([nil, 0, 5, 8, 21, 22, 30], id: \.self) { days in
                    ForecastChart(projection: p, likely: store.everyday.map(p.likely) ?? [], money: store.money,
                                  highlighted: days.map { store.today.adding(days: $0) }).frame(height: 262).panel()
                }
            }
            try capture(cards.frame(width: width).padding(20).background(Palette.bg).environmentObject(store),
                        size: NSSize(width: width + 40, height: 2_260), path: path + "/pointed-\(wide ? "wide" : "narrow").png")
        }
    }

    /// Frames of the chart while something changes: POCKET_PLAN_SNAPSHOTS=/some/dir, like the renders above.
    func testRenderForecastChanges() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let store = try household()
        store.range = 30
        let size = NSSize(width: 824, height: 460)
        let host = NSHostingView(rootView: ChangingForecast().frame(width: 760).padding(32).background(Palette.bg).environmentObject(store))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let changes: [(String, () -> Void)] = [
            ("late", { store.paydayDate = "late off" }), ("everyday", { store.includeEveryday = false }),
            ("3m", { store.range = 91 }), ("1y", { store.range = 365 }), ("1m", { store.range = 30 }),
        ]
        for (name, change) in changes {
            change()
            for frame in 0..<8 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path + "/change-\(name)-\(frame).png"))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        }
        window.contentView = nil
        window.close()
    }

    /// The card with late income left out once `paydayDate` is set, so the test can change it from outside.
    private struct ChangingForecast: View {
        @EnvironmentObject var store: Store
        var body: some View {
            let without = !store.paydayDate.isEmpty
            ForecastCard(projection: store.projection(includeOverdueIncome: !without), trial: nil, highlighted: nil, wide: true,
                         withoutOverdueIncome: .constant(without))
        }
    }

    private func capture<V: View>(_ view: V, size: NSSize, path: String) throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        window.orderFront(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        window.contentView = nil
        window.close()
    }
}
