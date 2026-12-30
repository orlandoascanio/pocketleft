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
            let trial = home.ledger.withPlannedPurchase(idea, label: "Boots").project(today: home.today, days: 91)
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
        short.range = 365
        try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(short), size: NSSize(width: 824, height: 1_000), path: path + "/short-year.png")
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

    /// Plan shows only what's planned, whatever the runway in Overview counts.
    func testPlanLeavesEverydaySpendingOut() throws {
        let store = try subscriptionsOnly()
        for range in [30, 91] {
            store.range = range
            XCTAssertGreaterThan(store.runwayEveryday, 0)
            let p = store.projection()
            XCTAssertEqual(p.everyday, 0)
            XCTAssertEqual(p.endBalance, store.balance - p.moneyOut)
        }
        // The runway looks 91 days ahead, and Plan's forecast for the same days isn't it.
        XCTAssertEqual(store.runway, store.ledger.project(today: store.today, days: 91, everyday: store.runwayEveryday).runway)
    }

    /// The weekly amount, against a usual week, for each way the money can go.
    func testWhatThereIsToSpend() throws {
        let today = try XCTUnwrap(Day(iso: "2026-12-29")), money = Money(currency: "USD")
        let usual = EverydaySpending(weekly: 3_600, low: 0, high: 7_300, history: [0, 3_600, 7_300, 3_600, 3_500])
        func words(_ cents: Cents, days: Int = 30, usual: EverydaySpending? = usual, _ rules: [(Cents, Int)] = []) -> SpendingWords {
            var l = Ledger(currency: "USD")
            l.entries = [Entry(cents: cents, label: "Start", day: today, category: Categories.start)]
            l.rules = rules.map { Rule(cents: $0.0, label: "Bill", cadence: .monthly, anchor: today.adding(days: $0.1), total: 1) }
            return SpendingWords(l.project(today: today, days: days), usual: usual, money: money)
        }
        let plenty = words(36_927, [(-4_099, 24)])
        XCTAssertEqual(plenty.room, "You can spend about $76 a week.")
        XCTAssertEqual(plenty.usual, "You usually spend about $36.")
        XCTAssertFalse(plenty.over)
        let little = words(12_000)
        XCTAssertEqual(little.room, "You can spend about $28 a week.")
        XCTAssertEqual(little.usual, "You usually spend more: about $36 a week.")
        XCTAssertTrue(little.over)
        XCTAssertEqual(words(30_000, [(-25_000, 14), (200_000, 15)]).room, "You can spend about $23 a week until \(today.adding(days: 15).short).", "Up to the day the money arrives")
        let soon = words(30_000, [(-29_000, 3), (200_000, 4)])
        XCTAssertEqual(soon.room, "You can spend about $10 until \(today.adding(days: 4).short).")
        XCTAssertEqual(soon.usual, "You usually spend more: about $21 in that time.")
        let none = words(4_099, [(-4_099, 24)])
        XCTAssertEqual(none.room, "There's nothing left for anything else.")
        XCTAssertEqual(none.usual, "You usually spend about $36 a week.")
        XCTAssertTrue(none.over)
        let out = words(4_000, [(-4_099, 24)])
        XCTAssertNil(out.room)
        XCTAssertEqual(out.usual, "That's before the $36 a week you usually spend.")
        XCTAssertNil(words(36_927, usual: nil).usual)
        XCTAssertNil(words(-500).usual, "Nothing to compare when it starts below zero")
    }

    /// The chart stops where the money does, but only when no income is planned.
    func testTheForecastStopsWhenNothingComesIn() throws {
        let store = try subscriptionsOnly(cents: 45_000)
        store.range = 365
        let p = store.projection()
        XCTAssertNotNil(p.hitZero)
        XCTAssertEqual(p.outOfMoney, p.hitZero)
        XCTAssertTrue(store.addRule(Rule(cents: 100, label: "Interest", cadence: .monthly, anchor: store.today.adding(days: 8))))
        XCTAssertNotNil(store.projection().hitZero)
        XCTAssertNil(store.projection().outOfMoney)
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
        XCTAssertEqual(until.left, store.balance - bills)
        XCTAssertEqual(until.left - until.usual, projection.lowBalance)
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
        let stores = try [900_000, 217_000, 160_000, 207_000].map { try household(cents: $0) }
        let empty = try makeStore()
        XCTAssertTrue(empty.start(currency: "USD", cents: 50_000, openAtLogin: false))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let cards = VStack(spacing: 14) {
                HStack(spacing: 14) { PaydayCard().environmentObject(stores[0]); PaydayCard().environmentObject(stores[1]) }.fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) { PaydayCard().environmentObject(stores[2]); PaydayCard().environmentObject(stores[3]); MoneyDateButton().environmentObject(empty) }.fixedSize(horizontal: false, vertical: true)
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
                    ForecastChart(projection: p, money: store.money,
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
            ("late", { store.paydayDate = "late off" }),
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

    /// Dragging the weekly amount: at rest, at the usual amount, at the limit and past it.
    func testRenderWeeklySpending() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let few = try makeStore(), home = try household(cents: 260_000)
        XCTAssertTrue(few.start(currency: "USD", cents: 36_927, openAtLogin: false))
        for (week, cents) in zip(1...10, [2_300, 3_800, 4_500, 4_100, 6_000, 3_600, 3_500, 2_400, 3_700, 5_100]) {
            XCTAssertNotNil(few.addEntry(cents: -cents, label: "Groceries", day: few.today.adding(days: -7 * week), category: "food"))
        }
        XCTAssertNotNil(few.addEntry(cents: 39_000, label: "Gift", day: few.today.adding(days: -60), category: "gift"))
        XCTAssertNotNil(few.addEntry(cents: -1_240, label: "Lunch", day: few.today, category: "food"))
        XCTAssertTrue(few.addRule(Rule(cents: -99, label: "iCloud", cadence: .monthly, anchor: few.today.adding(days: 24), category: "subscriptions")))
        XCTAssertTrue(few.addRule(Rule(cents: -2_000, label: "ChatGPT Plus", cadence: .monthly, anchor: few.today.adding(days: 26), category: "subscriptions")))
        for (name, store, range) in [("few", few, 30), ("home", home, 91)] {
            store.range = range
            let pace = try XCTUnwrap(WeeklyPace(store.projection(), usual: store.everyday?.weekly, chosen: 0))
            for (label, amount) in [("rest", 0), ("usual", try XCTUnwrap(pace.usual)), ("limit", pace.limit), ("over", pace.limit * 13 / 10)] {
                store.weeklySpend = amount
                NSApp.appearance = NSAppearance(named: .aqua)
                try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store), size: NSSize(width: 824, height: 1_120), path: path + "/pace-\(name)-\(label).png")
            }
            store.weeklySpend = try XCTUnwrap(pace.usual)
            try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store), size: NSSize(width: 500, height: 1_120), path: path + "/pace-\(name)-narrow.png")
            NSApp.appearance = NSAppearance(named: .darkAqua)
            try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store), size: NSSize(width: 824, height: 1_120), path: path + "/pace-\(name)-dark.png")
        }
        NSApp.appearance = NSAppearance(named: .aqua)
    }

    /// The limit is a weekly amount that really lasts, and the first one past it doesn't.
    func testTheWeeklyLimitIsWhatThereIs() throws {
        let store = try subscriptionsOnly(cents: 200_000)
        for range in [30, 91, 182, 365] {
            store.range = range
            let planned = store.projection()
            let pace = try XCTUnwrap(WeeklyPace(planned, usual: store.everyday?.weekly, chosen: 0))
            func left(_ weekly: Cents) -> Projection { store.ledger.project(today: store.today, days: range, everyday: WeeklyPace.perDay(weekly)) }
            XCTAssertGreaterThanOrEqual(left(pace.limit).lowBalance, 0)
            XCTAssertNil(left(pace.limit).hitZero)
            XCTAssertNotNil(left(pace.limit + 200).hitZero)
            XCTAssertGreaterThan(pace.top, pace.limit)
            XCTAssertLessThanOrEqual(pace.top / pace.step, 201)
            XCTAssertEqual(planned.endBalance - left(pace.limit).endBalance, left(pace.limit).everydayTotal, "The lines in the card add up")
        }
    }

    func testTheWeeklyAmountStopsAtWhatMatters() throws {
        let today = try XCTUnwrap(Day(iso: "2026-12-29"))
        var ledger = Ledger(currency: "USD")
        ledger.entries = [Entry(cents: 36_927, label: "Start", day: today, category: Categories.start)]
        let pace = try XCTUnwrap(WeeklyPace(ledger.project(today: today, days: 30), usual: 3_905, chosen: 0))
        XCTAssertEqual(pace.limit, 8_600)
        XCTAssertEqual(pace.usual, 3_900)
        XCTAssertEqual(pace.step, 100)
        XCTAssertEqual(pace.amount(at: 0), 0)
        XCTAssertEqual(pace.amount(at: 1), pace.top)
        XCTAssertEqual(pace.amount(at: pace.fraction(8_600) + 0.01), 8_600)
        XCTAssertEqual(pace.amount(at: pace.fraction(5_500)), 5_500)
        XCTAssertEqual(pace.moved(0, by: -1), 0)
        XCTAssertEqual(pace.moved(3_900, by: 1), 4_000)
        XCTAssertEqual(pace.moved(pace.top, by: 1), pace.top)
        XCTAssertEqual(WeeklyPace(ledger.project(today: today, days: 30), usual: nil, chosen: 50_000)?.top, 50_000, "An amount chosen before still fits")
        ledger.rules = [Rule(cents: -40_000, label: "Rent", cadence: .monthly, anchor: today.adding(days: 3))]
        XCTAssertNil(WeeklyPace(ledger.project(today: today, days: 30), usual: 3_905, chosen: 0), "Nothing to choose when the bills already take it all")
    }

    /// A date without a planned income: the money only has to last until then, and everything in Plan stops there.
    func testTheMoneyOnlyHasToLastUntilTheDate() throws {
        // The groceries it comes with leave $155.
        let store = try subscriptionsOnly(cents: 55_500)
        store.range = 91
        XCTAssertNil(store.moneyDate)
        let far = try XCTUnwrap(store.projection().hitZero)
        XCTAssertNil(WeeklyPace(store.projection(), usual: nil, chosen: 0), "The bills of three months leave nothing")
        let date = store.today.adding(days: 21)
        store.paydayDate = date.iso
        XCTAssertEqual(store.moneyDate, date)
        let planned = store.ledger.project(today: store.today, days: 20), money = store.money
        let pace = try XCTUnwrap(WeeklyPace(planned, usual: nil, chosen: 0))
        XCTAssertEqual(pace.limit, 5_400, "All of it, over 20 days")
        XCTAssertEqual(SpendingWords(planned, usual: nil, money: money, by: date).room, "You can spend about $54 a week until \(date.short).")
        // A purchase before the date answers to the same money, and later bills are for the money that's coming.
        let idea = PurchaseIdea(cents: 15_000, day: store.today)
        func ask(_ through: Day?, _ idea: PurchaseIdea) -> PurchaseVerdict {
            store.ledger.purchaseVerdict(idea, today: store.today, days: 91, everyday: 0, payday: date, through: through)
        }
        XCTAssertEqual(ask(planned.end, idea), .yes(.untilPayday(500)))
        XCTAssertNotEqual(ask(nil, idea), .yes(.untilPayday(500)))
        XCTAssertEqual(ask(planned.end, PurchaseIdea(cents: 20_000, day: store.today)), .notEnough(have: 15_500, on: store.today))
        XCTAssertEqual(store.ledger.checkPurchase(idea, today: store.today, days: 91, everyday: 0, through: planned.end).after.endBalance, 500)
        XCTAssertGreaterThan(far, date)
        // Planned income on the day has an amount, so the forecast goes on past it.
        XCTAssertTrue(store.addRule(Rule(cents: 50_000, label: "Client", cadence: .monthly, anchor: date, total: 1)))
        XCTAssertNil(store.moneyDate)
        XCTAssertEqual(store.payday, date)
        store.paydayDate = store.today.iso
        XCTAssertNil(store.moneyDate, "Once the day comes, it's over")
    }

    /// The page with a date: at rest, spending, past the limit, on a short range, narrow and dark.
    func testRenderMoneyDate() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_PLAN_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let store = try subscriptionsOnly(cents: 76_628), broke = try subscriptionsOnly(cents: 41_500), below = try subscriptionsOnly(cents: 35_000)
        XCTAssertTrue(store.addRule(Rule(cents: -5_300, label: "Shoes", cadence: .monthly, anchor: store.today.adding(days: 31), category: "shopping")))
        XCTAssertTrue(store.addRule(Rule(cents: -1_200, label: "Spotify", cadence: .monthly, anchor: store.today.adding(days: 9), category: "subscriptions")))
        func shot(_ name: String, _ store: Store, width: CGFloat = 824, dark: Bool = false) throws {
            NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try capture(PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store), size: NSSize(width: width, height: 1_200), path: path + "/date-\(name).png")
        }
        store.range = 91
        try shot("none", store)
        try shot("none-narrow", store, width: 500)
        for (days, name) in [(17, "17"), (4, "4"), (45, "45")] {
            store.paydayDate = store.today.adding(days: days).iso
            store.weeklySpend = 0
            try shot("\(name)-rest", store)
            store.weeklySpend = 9_000
            try shot("\(name)-spend", store)
            store.weeklySpend = 30_000
            try shot("\(name)-over", store)
        }
        store.weeklySpend = 9_000
        store.paydayDate = store.today.adding(days: 17).iso
        try shot("dark", store, dark: true)
        try shot("narrow", store, width: 500)
        store.range = 30
        store.paydayDate = store.today.adding(days: 45).iso
        store.weeklySpend = 2_000
        try shot("past-range", store)
        broke.paydayDate = broke.today.adding(days: 35).iso
        try shot("broke", broke)
        below.paydayDate = below.today.adding(days: 17).iso
        try shot("below", below)
        NSApp.appearance = NSAppearance(named: .aqua)
        store.paydayDate = store.today.adding(days: 17).iso
        let editor = PaydayEditor().background(Palette.surface).padding(20).background(Palette.bg).environmentObject(store)
        try capture(editor, size: NSSize(width: 360, height: 260), path: path + "/date-editor.png")
    }

    /// Chosen once, it's there next time, and what was spent this week counts against it.
    func testTheWeeklyAmountIsKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-pace-\(UUID())"), suite = "pocket-pace-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory); UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = Store(directory: directory, defaults: defaults, servicesEnabled: false)
        XCTAssertTrue(store.start(currency: "USD", cents: 100_000, openAtLogin: false))
        XCTAssertEqual(store.weeklySpend, 0)
        store.weeklySpend = 5_500
        XCTAssertNotNil(store.addEntry(cents: -1_200, label: "Lunch", day: store.today, category: "food"))
        XCTAssertNotNil(store.addEntry(cents: -9_900, label: "Shoes", day: store.today.adding(days: -7), category: "shopping"))
        XCTAssertEqual(store.everydayThisWeek, 1_200)
        XCTAssertEqual(store.projection().everyday, 0, "Only Plan counts it")
        XCTAssertEqual(Store(directory: directory, defaults: defaults, servicesEnabled: false).weeklySpend, 5_500)
        XCTAssertNil(store.switchCurrency(to: "EUR", rate: 0.9))
        XCTAssertEqual(store.weeklySpend, 4_900, "Converted, in whole units")
    }

    /// A real drag across the whole page: the amount follows, nothing is saved until it ends, and the slider stays where it is.
    func testDraggingTheWeeklyAmount() throws {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        let store = try household(cents: 260_000)
        store.range = 91
        let size = NSSize(width: 824, height: 900)
        let host = NSHostingView(rootView: PlanView(onEdit: { _ in }).background(Palette.bg).environmentObject(store))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.contentView = nil; window.close() }
        let settle = { (seconds: Double) in RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        settle(0.4)
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: size.height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        let pace = try XCTUnwrap(WeeklyPace(store.projection(), usual: store.everyday?.weekly, chosen: 0))
        let row = try XCTUnwrap(stride(from: 200.0, to: 400, by: 6).first { y in
            try mouse(.leftMouseDown, 300, y); settle(0.02); try mouse(.leftMouseUp, 300, y); settle(0.05)
            return store.weeklySpend > 0
        }, "A click on the track sets the amount")
        let clicked = store.weeklySpend
        settle(0.5)
        try mouse(.leftMouseDown, 300, row)
        settle(0.02)
        var slowest = 0.0
        for x in stride(from: 304.0, through: 700, by: 4) {
            let start = ProcessInfo.processInfo.systemUptime
            try mouse(.leftMouseDragged, x, row)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            slowest = max(slowest, ProcessInfo.processInfo.systemUptime - start)
            settle(0.001)
        }
        print("slowest drag step: \(Int(slowest * 1_000)) ms")
        XCTAssertEqual(store.weeklySpend, clicked, "Saved only at the end")
        try mouse(.leftMouseUp, 700, row)
        settle(0.5)
        XCTAssertGreaterThan(store.weeklySpend, pace.limit, "Past the limit is allowed: the forecast shows what happens")
        // Still in the same place, so it can be dragged back to nothing.
        try mouse(.leftMouseDown, 700, row)
        settle(0.02)
        for x in stride(from: 690.0, through: 40, by: -10) { try mouse(.leftMouseDragged, x, row); settle(0.001) }
        try mouse(.leftMouseUp, 40, row)
        settle(0.1)
        XCTAssertEqual(store.weeklySpend, 0)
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
