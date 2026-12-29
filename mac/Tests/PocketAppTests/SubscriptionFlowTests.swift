import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

@MainActor
final class SubscriptionFlowTests: XCTestCase {
    private func store() throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-subscription-\(UUID())")
        let suite = "pocket-subscription-tests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return Store(directory: directory, defaults: defaults, servicesEnabled: false)
    }

    func testIncludingExistingPaymentNeverDuplicatesItOrChangesItsCategory() throws {
        let store = try store()
        let rule = Rule(cents: -999, label: "Cloud", cadence: .monthly, anchor: Day.today.adding(days: 2), category: "apps")
        XCTAssertTrue(store.addRule(rule))
        let balance = store.balance
        XCTAssertTrue(store.setSubscription(rule.id, true))
        XCTAssertEqual(store.ledger.rules.count, 1)
        XCTAssertEqual(store.balance, balance)
        XCTAssertTrue(store.ledger.rules[0].isSubscription)
        XCTAssertEqual(store.ledger.rules[0].category, "apps")
        XCTAssertTrue(store.setSubscription(rule.id, false))
        XCTAssertEqual(store.ledger.rules.count, 1)
        XCTAssertFalse(store.ledger.rules[0].isSubscription)
        XCTAssertEqual(store.ledger.rules[0].category, "apps")
    }

    func testAddingFromAPastPaymentKeepsTheBalanceAndClearsTheSuggestion() throws {
        let store = try store()
        let paid = store.today.adding(days: -10)
        XCTAssertNotNil(store.addEntry(cents: -699, label: "Spotify", day: paid, category: "subscriptions"))
        let suggestion = try XCTUnwrap(store.subscriptionSuggestions.first)
        let state = EditorState(); state.store = store
        state.startSubscription(from: suggestion, today: store.today)
        XCTAssertEqual(state.day, paid.adding(months: 1))
        state.frequency = .yearly
        XCTAssertEqual(state.day, paid.adding(years: 1), "The renewal follows the billing cycle")
        XCTAssertTrue(state.subscriptionChargesOnSave.isEmpty)
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.balance, -699)
        XCTAssertEqual(store.ledger.entries.count, 1)
        XCTAssertTrue(try XCTUnwrap(store.ledger.rules.first).isSubscription)
        XCTAssertTrue(store.subscriptionSuggestions.isEmpty)
    }

    func testHiddenSuggestionReturnsWithANewerPayment() throws {
        let store = try store()
        XCTAssertNotNil(store.addEntry(cents: -1100, label: "Radio", day: store.today.adding(days: -40), category: "subscriptions"))
        store.hideSuggestion(try XCTUnwrap(store.subscriptionSuggestions.first))
        XCTAssertTrue(store.subscriptionSuggestions.isEmpty)
        XCTAssertNotNil(store.addEntry(cents: -1100, label: "Radio", day: store.today.adding(days: -9), category: "subscriptions"))
        XCTAssertEqual(store.subscriptionSuggestions.map(\.label), ["Radio"])
    }

    func testNewSubscriptionUsesExistingEditorAndRoundTripsOnDisk() throws {
        let store = try store()
        let state = EditorState(); state.store = store
        state.startSubscription()
        state.label = "Cloud"
        state.category = "apps"
        state.amount = "+9.99"
        state.times = "1"
        state.date = Day.today.adding(days: 2).localDate
        XCTAssertTrue(state.subscriptionChargesOnSave.isEmpty)
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.ledger.rules.count, 1)
        XCTAssertEqual(store.ledger.entries.count, 0)
        let rule = try XCTUnwrap(store.ledger.rules.first)
        XCTAssertTrue(rule.isSubscription)
        XCTAssertFalse(rule.isOnce)
        XCTAssertTrue(rule.auto)
        XCTAssertEqual(rule.cents, -999)
        XCTAssertEqual(rule.remaining, 1)
        XCTAssertEqual(rule.category, "apps")
        let reopened = Store(directory: store.fileURL.deletingLastPathComponent(), servicesEnabled: false)
        XCTAssertTrue(try XCTUnwrap(reopened.ledger.rules.first).isSubscription)
        state.startSubscription(rule)
        state.amount = "12.99"
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.ledger.rules.count, 1)
        XCTAssertTrue(store.ledger.rules[0].isSubscription)
        XCTAssertEqual(store.ledger.rules[0].category, "apps")

        var ledger = store.ledger
        XCTAssertTrue(ledger.postDue(today: rule.next.adding(days: -1)).isEmpty)
        XCTAssertEqual(ledger.postDue(today: rule.next).map(\.cents), [-1299])
        XCTAssertTrue(ledger.postDue(today: rule.next).isEmpty)
        XCTAssertEqual(ledger.sortedEntries.map(\.ruleID), [rule.id])
    }

    func testSubscriptionHistoryPreviewMatchesImmediatePostingOnAddAndEdit() throws {
        let store = try store()
        let state = EditorState()
        state.store = store
        state.startSubscription()
        state.label = "Cloud"
        state.amount = "9.99"
        state.date = store.today.localDate
        XCTAssertEqual(state.subscriptionChargesOnSave.map(\.day), [store.today])
        XCTAssertEqual(state.subscriptionChargesOnSave.map(\.cents), [-999])
        XCTAssertTrue(store.ledger.entries.isEmpty)
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.ledger.entries.map(\.cents), [-999])

        let rule = try XCTUnwrap(store.ledger.rules.first)
        state.startSubscription(rule)
        state.frequency = .weekly
        state.date = store.today.adding(days: -14).localDate
        state.times = "2"
        let preview = state.subscriptionChargesOnSave
        XCTAssertEqual(preview.map(\.day), [store.today.adding(days: -14), store.today.adding(days: -7)])
        XCTAssertTrue(state.save())
        let posted = store.ledger.entries.dropFirst()
        XCTAssertEqual(posted.map(\.day), preview.map(\.day))
        XCTAssertEqual(posted.map(\.cents), preview.map(\.cents))
    }

    func testEditingAnExistingManualSubscriptionLeavesItsDueChargeWaiting() throws {
        let store = try store()
        let rule = Rule(cents: -999, label: "Cloud", cadence: .monthly, anchor: store.today,
                        auto: false, subscription: true)
        XCTAssertTrue(store.addRule(rule))
        let state = EditorState()
        state.store = store
        state.startSubscription(rule)
        state.label = "Cloud Plus"
        XCTAssertTrue(state.subscriptionChargesOnSave.isEmpty)
        XCTAssertTrue(state.save())
        XCTAssertFalse(try XCTUnwrap(store.ledger.rules.first).auto)
        XCTAssertTrue(store.ledger.entries.isEmpty)
        XCTAssertEqual(store.waiting.map(\.label), ["Cloud Plus"])
    }

    func testPausedSubscriptionsLeaveTotalsAndForecastAndCanResume() throws {
        let store = try store()
        let rule = Rule(cents: -999, label: "Cloud", cadence: .monthly, anchor: Day.today.adding(days: 2), subscription: true)
        XCTAssertTrue(store.addRule(rule))
        XCTAssertTrue(store.setActive(rule.id, false))
        let summary = SubscriptionSummary(ledger: store.ledger, today: store.today)
        XCTAssertEqual(summary.monthly, 0)
        XCTAssertEqual(summary.paused.count, 1)
        XCTAssertTrue(store.projection().steps.isEmpty)
        XCTAssertTrue(store.setActive(rule.id, true))
        XCTAssertEqual(SubscriptionSummary(ledger: store.ledger, today: store.today).monthly, 999)
    }

    func testFailedMembershipWriteLeavesSavedPaymentUnchanged() throws {
        let store = try store()
        let rule = Rule(cents: -999, label: "Cloud", cadence: .monthly, anchor: Day.today.adding(days: 2), category: "apps")
        XCTAssertTrue(store.addRule(rule))
        let backup = store.fileURL.appendingPathExtension("saved")
        try FileManager.default.moveItem(at: store.fileURL, to: backup)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(store.setSubscription(rule.id, true))
        XCTAssertFalse(store.ledger.rules[0].isSubscription)
        XCTAssertNotNil(store.saveError)
    }

    func testRenewalCountdownCountsCalendarDaysAndUpdatesAsTheDateApproaches() throws {
        let november18 = try XCTUnwrap(Day(iso: "2026-11-18"))
        let renewal = try XCTUnwrap(Day(iso: "2026-11-24"))
        func countdown(_ today: Day) -> String { SubscriptionRow.countdown(to: renewal, today: today) }
        XCTAssertEqual(countdown(november18), "In 6 days")
        XCTAssertEqual(countdown(renewal.adding(days: -1)), "Tomorrow")
        XCTAssertEqual(countdown(renewal), "Today")
        XCTAssertEqual(countdown(renewal.adding(days: 1)), "1 day overdue")
        XCTAssertEqual(countdown(renewal.adding(days: 5)), "5 days overdue")
        XCTAssertEqual(countdown(renewal.adding(days: -59)), "In 59 days")
        XCTAssertEqual(countdown(renewal.adding(days: -60)), "In 2 months")
        XCTAssertEqual(countdown(renewal.adding(days: -365)), "In 12 months")
    }

    func testRenderSubscriptions() throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_SUBSCRIPTIONS_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let store = try store()
        XCTAssertTrue(store.start(currency: "USD", cents: 240000, openAtLogin: false))
        let fixtures: [(String, Int, Cadence, Int, String, Bool)] = [
            ("Netflix", 1549, .monthly, 2, "subscriptions", true),
            ("iCloud+", 299, .monthly, 4, "apps", true),
            ("Spotify", 1199, .monthly, 8, "fun", true),
            ("Adobe Creative Cloud", 5999, .monthly, 13, "apps", true),
            ("Domain renewal", 1800, .yearly, 22, "apps", true),
            ("Gym", 3500, .monthly, 3, "fun", false),
        ]
        for (label, cents, cadence, days, category, active) in fixtures {
            XCTAssertTrue(store.addRule(Rule(cents: -cents, label: label, cadence: cadence, anchor: store.today.adding(days: days),
                                            active: active, category: category, subscription: true)))
        }
        XCTAssertTrue(store.addRule(Rule(cents: -85000, label: "Rent", cadence: .monthly, anchor: store.today.adding(days: 5), category: "bills")))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(store), size: NSSize(width: 800, height: 1080), path: path + "/subscriptions-\(name).png")
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(store), size: NSSize(width: 800, height: 1180), path: path + "/subscriptions-year-crossed-\(name).png") { host in
                try chooseYear(host)
                try click(host, NSPoint(x: 200, y: 300))
                // Held 6 points right of its center, the handle keeps that distance.
                try drag(host, [NSPoint(x: 421, y: 981), NSPoint(x: 455, y: 970), NSPoint(x: 581, y: 960)]) {
                    try png(host).write(to: URL(fileURLWithPath: path + "/held-\(name).png"))
                }
            }
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(store), size: NSSize(width: 580, height: 560), path: path + "/subscriptions-minimum-\(name).png")
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(store), size: NSSize(width: 580, height: 560), path: path + "/subscriptions-minimum-crossed-\(name).png") { host in
                try click(host, NSPoint(x: 160, y: 280))
            }
            store.windowRequest = .section(.subscriptions)
            try capture(MainWindow().environmentObject(store), size: NSSize(width: 1000, height: 780), path: path + "/subscriptions-window-\(name).png")
        }
        let many = try self.store()
        XCTAssertTrue(many.start(currency: "USD", cents: 240000, openAtLogin: false))
        for index in 0..<18 {
            XCTAssertTrue(many.addRule(Rule(cents: -[9900, 5999, 2000, 1799, 1549, 1199, 999, 799, 299, 99][index % 10],
                                            label: "Subscription with a long name \(index + 1)", cadence: index % 4 == 0 ? .yearly : .monthly,
                                            anchor: many.today.adding(days: 1 + index * 2),
                                            category: ["apps", "fun", "subscriptions", "bills", "games"][index % 5], subscription: true)))
        }
        try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(many), size: NSSize(width: 800, height: 1500), path: path + "/subscriptions-many.png")
        try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(many), size: NSSize(width: 580, height: 1500), path: path + "/subscriptions-many-minimum.png")
        let found = try self.store()
        XCTAssertTrue(found.start(currency: "USD", cents: 240000, openAtLogin: false))
        XCTAssertTrue(found.addRule(Rule(cents: -2000, label: "CHATGPT plus", cadence: .monthly, anchor: found.today.adding(days: 9), category: "subscriptions")))
        XCTAssertTrue(found.addRule(Rule(cents: -1999, label: "Google AI Pro", cadence: .monthly, anchor: found.today.adding(days: 12))))
        for (label, cents, days) in [("Google AI Pro", 1999, 18), ("Spotify premium (2 months)", 1100, 24), ("Twinby (3 Months)", 2400, 17), ("Proton VPN", 999, 70)] {
            XCTAssertNotNil(found.addEntry(cents: -cents, label: label, day: found.today.adding(days: -days), category: "subscriptions"))
        }
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(found), size: NSSize(width: 800, height: 1000), path: path + "/found-\(name).png")
            try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(found), size: NSSize(width: 580, height: 800), path: path + "/found-minimum-\(name).png")
            for suggestion in found.subscriptionSuggestions where suggestion.rule == nil {
                try capture(EditSheet(target: EditTarget(kind: .subscriptionFrom(suggestion))).environmentObject(found),
                            size: NSSize(width: 480, height: 640), path: path + "/found-editor-\(suggestion.label.prefix(6))-\(name).png")
            }
        }
        let empty = try self.store()
        NSApp.appearance = NSAppearance(named: .aqua)
        try capture(SubscriptionsView(onEdit: { _ in }).environmentObject(empty), size: NSSize(width: 580, height: 560), path: path + "/subscriptions-empty.png")
        store.windowRequest = .section(.subscriptions)
        try capture(MainWindow().environmentObject(store), size: NSSize(width: 1000, height: 780), path: path + "/subscriptions-window.png")
        try store.export(to: URL(fileURLWithPath: path + "/demo-ledger.json"))
    }

    func testTheYearAheadIsMarkedAtRoundAmounts() {
        XCTAssertEqual(SubscriptionYearView.ticks(upTo: 69_178), [0, 20_000, 40_000, 60_000])
        XCTAssertEqual(SubscriptionYearView.ticks(upTo: 100_000), [0, 20_000, 40_000, 60_000, 80_000, 100_000])
        XCTAssertEqual(SubscriptionYearView.ticks(upTo: 250_100), [0, 100_000, 200_000])
        XCTAssertEqual(SubscriptionYearView.ticks(upTo: 1_200), [0, 500, 1_000])
        XCTAssertEqual(SubscriptionYearView.ticks(upTo: 0), [0])
    }

    func testCrossingOffATileChangesTheViewButNeverTheLedger() throws {
        _ = NSApplication.shared
        let store = try store()
        for (label, cents) in [("Studio", 5999), ("Music", 1199)] {
            XCTAssertTrue(store.addRule(Rule(cents: -cents, label: label, cadence: .monthly, anchor: store.today.adding(days: 3), subscription: true)))
        }
        let before = store.ledger
        let view = SubscriptionsView(onEdit: { _ in }).environmentObject(store)
        try hosting(view, size: NSSize(width: 800, height: 900)) { host in
            let whole = try png(host)
            try click(host, NSPoint(x: 200, y: 280))
            let crossed = try png(host)
            XCTAssertNotEqual(whole, crossed, "The click should reach the tile")
            XCTAssertEqual(store.ledger, before)
        }
    }

    func testStoppingPaymentAfterCrossingOffATileKeepsItsHistory() throws {
        _ = NSApplication.shared
        let store = try store()
        for (label, cents) in [("Adobe Creative Cloud", 5999), ("Music", 1199)] {
            XCTAssertTrue(store.addRule(Rule(cents: -cents, label: label, cadence: .monthly, anchor: store.today.adding(days: 3), subscription: true)))
        }
        let entries = store.ledger.entries
        try hosting(SubscriptionsView(onEdit: { _ in }).environmentObject(store), size: NSSize(width: 800, height: 900)) { host in
            try click(host, NSPoint(x: 200, y: 280))
            try click(host, NSPoint(x: 446, y: 130))
        }
        let summary = SubscriptionSummary(ledger: store.ledger, today: store.today)
        XCTAssertEqual(summary.active.map(\.label), ["Music"], "I Stopped Paying should take the crossed-off one out")
        XCTAssertEqual(summary.paused.map(\.label), ["Adobe Creative Cloud"], "It stays in the list, ready to resume")
        XCTAssertEqual(summary.monthly, 1199)
        XCTAssertEqual(store.ledger.entries, entries)
    }

    private func click(_ host: NSView, _ point: NSPoint) throws { try drag(host, [point]) }

    /// Presses at the first point, moves through the rest and lets go at the last, looking before letting go.
    private func drag(_ host: NSView, _ points: [NSPoint], whileHeld: () throws -> Void = {}) throws {
        let window = try XCTUnwrap(host.window)
        func send(_ type: NSEvent.EventType, _ point: NSPoint) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: point.x, y: host.bounds.height - point.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)))
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        try send(.leftMouseDown, points[0])
        for point in points.dropFirst() { try send(.leftMouseDragged, point) }
        try whileHeld()
        try send(.leftMouseUp, points[points.count - 1])
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    }

    private func chooseYear(_ host: NSView) throws { try click(host, NSPoint(x: 736, y: 126)) }

    private func png(_ host: NSView) throws -> Data {
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func hosting<V: View>(_ view: V, size: NSSize, _ body: (NSView) throws -> Void) throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        window.orderFront(nil)
        defer {
            window.contentView = nil
            window.close()
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        try body(host)
    }

    private func capture<V: View>(_ view: V, size: NSSize, path: String, prepare: (NSView) throws -> Void = { _ in }) throws {
        try hosting(view, size: size) { host in
            try prepare(host)
            try png(host).write(to: URL(fileURLWithPath: path))
        }
    }

    /// Every logo is drawn by the system from its path: one it can't read would leave a blank tile.
    func testEveryLogoDraws() throws {
        for brand in Brand.all {
            let image = try XCTUnwrap(BrandLogo.image(brand), brand.slug)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4,
                                                        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            image.draw(in: NSRect(x: 0, y: 0, width: 24, height: 24))
            NSGraphicsContext.restoreGraphicsState()
            let inked = (0..<576).filter { (bitmap.colorAt(x: $0 % 24, y: $0 / 24)?.alphaComponent ?? 0) > 0.5 }.count
            XCTAssertTrue((20..<570).contains(inked), "\(brand.slug): \(inked) of 576 pixels")
        }
    }
}
