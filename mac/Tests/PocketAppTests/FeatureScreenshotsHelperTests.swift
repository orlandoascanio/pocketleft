import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

final class SyncPreviewMock: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let fn = request.url?.lastPathComponent ?? ""
        let iso = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-180))
        let exp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(590))
        let json: Any
        switch fn {
        case "pocket_state":
            json = [
                "transactions": [
                    ["id": UUID().uuidString, "amount": 2485.0, "label": "Starting balance", "occurred_on": Day.today.adding(days: -24).iso, "created_at": iso, "category": "start"],
                    ["id": UUID().uuidString, "amount": -6.50, "label": "Coffee", "occurred_on": Day.today.iso, "created_at": iso, "category": "food"],
                ],
                "recurring": [Any](),
                "upcoming": [Any](),
                "presets": [
                    ["id": UUID().uuidString, "label": "Coffee", "sign": -1, "amount": 6.50, "category": "food"],
                ],
                "subscription_tracking": true,
            ]
        case "pocket_devices":
            json = [
                "master": true,
                "devices": [
                    ["id": "mac-1", "name": "Mac · Pocket", "created_at": iso, "last_seen": iso, "this": true],
                    ["id": "iphone-1", "name": "iPhone Safari", "created_at": iso, "last_seen": iso, "this": false],
                ],
            ]
        case "pocket_pair_start":
            json = ["code": "482917", "expires_at": exp]
        default:
            json = [String: Any]()
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: json))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class FeatureScreenshotsHelperTests: XCTestCase {
    func testRenderAllFeatureScreenshots() async throws {
        guard let out = ProcessInfo.processInfo.environment["POCKET_FEATURE_DOCS_DIR"] else {
            throw XCTSkip("Set POCKET_FEATURE_DOCS_DIR to render feature screenshots")
        }
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-features-\(UUID())")
        let suite = "pocket-features-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }

        let store = Store(directory: dir, defaults: defaults, servicesEnabled: false)
        XCTAssertTrue(store.start(currency: "USD", cents: 348_500, openAtLogin: false))

        // Seed previous month (early in the month so month-to-date MoM comparison matches) + 3 weeks of everyday spending.
        let prevMonthEarly = store.today.yearMonth.adding(-1).first.adding(days: 1)
        _ = store.addEntry(cents: 210_000, label: "Paycheck", day: prevMonthEarly, category: "pay")
        _ = store.addEntry(cents: -8_400, label: "Groceries", day: prevMonthEarly.adding(days: 1), category: "food")
        _ = store.addEntry(cents: -4_500, label: "Headphones", day: prevMonthEarly.adding(days: 2), category: "shopping")
        _ = store.addEntry(cents: -2_200, label: "Transit pass", day: prevMonthEarly.adding(days: 3), category: "transport")

        for w in 1...3 {
            let base = store.today.adding(days: -7 * w)
            _ = store.addEntry(cents: -650, label: "Coffee", day: base, category: "food")
            _ = store.addEntry(cents: -4_280, label: "Grocery market", day: base.adding(days: 1), category: "food")
            _ = store.addEntry(cents: -1_850, label: "Lunch", day: base.adding(days: 3), category: "food")
            _ = store.addEntry(cents: -1_200, label: "Subway rides", day: base.adding(days: 4), category: "transport")
            _ = store.addEntry(cents: -2_400, label: "Bookshop", day: base.adding(days: 5), category: "shopping")
        }
        _ = store.addEntry(cents: -1_999, label: "Indie game", day: store.today.adding(days: -2), category: "games")
        _ = store.addEntry(cents: -1_450, label: "Corner market", day: store.today.adding(days: -1), category: nil)
        _ = store.addEntry(cents: -650, label: "Coffee", day: store.today, category: "food")
        _ = store.addEntry(cents: 4_500, label: "Cashback & refund", day: store.today, category: "refund")

        // Quick-add presets
        store.savePreset(Preset(label: "Coffee", cents: 650, sign: -1, category: "food"))
        store.savePreset(Preset(label: "Lunch", cents: 1_450, sign: -1, category: "food"))
        store.savePreset(Preset(label: "Transit", cents: 290, sign: -1, category: "transport"))
        store.savePreset(Preset(label: "Gift", cents: nil, sign: 1, category: "gift"))

        // Scheduled bills, paycheck, awaiting payment, and subscriptions
        _ = store.addRule(Rule(cents: -115_000, label: "Rent", cadence: .monthly, anchor: store.today.adding(days: 6), category: "bills"))
        _ = store.addRule(Rule(cents: 210_000, label: "Paycheck", cadence: .biweekly, anchor: store.today.adding(days: 8), category: "pay"))
        _ = store.addRule(Rule(cents: 45_000, label: "Freelance client · Design", cadence: .monthly, anchor: store.today, auto: false, category: "pay"))
        _ = store.addRule(Rule(cents: -24_000, label: "Car insurance", cadence: .monthly, anchor: store.today.adding(days: 11), total: 1, category: "bills", once: true))

        let netflix = Rule(cents: -1_549, label: "Netflix", cadence: .monthly, anchor: store.today.adding(days: 2), category: "subscriptions", subscription: true)
        _ = store.addRule(netflix)
        _ = store.addRule(Rule(cents: -299, label: "iCloud+", cadence: .monthly, anchor: store.today.adding(days: 4), category: "apps", subscription: true))
        _ = store.addRule(Rule(cents: -1_199, label: "Spotify", cadence: .monthly, anchor: store.today.adding(days: 8), category: "fun", subscription: true))
        _ = store.addRule(Rule(cents: -5_999, label: "Adobe Creative Cloud", cadence: .monthly, anchor: store.today.adding(days: 13), category: "apps", subscription: true))
        _ = store.addRule(Rule(cents: -1_800, label: "Domain renewal", cadence: .yearly, anchor: store.today.adding(days: 22), category: "apps", subscription: true))
        _ = store.addRule(Rule(cents: -3_500, label: "Gym", cadence: .monthly, anchor: store.today.adding(days: 3), active: false, category: "fun", subscription: true))

        store.subscriptionReminders = true
        store.setRenewalReminders([
            .relative(.init(amount: 3, minuteOfDay: 600)),
            .relative(.init(amount: 1, minuteOfDay: 540)),
        ], for: nil)

        // Export demo ledger so we can also launch PocketDev.app with it!
        try store.export(to: URL(fileURLWithPath: out + "/demo-ledger.json"))

        // 04: Menu bar hidden balance (2 presets so chips stay single-line; 1 saved entry then reload so no receipt & no Add expense button)
        let hiddenDir = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-hidden-\(UUID())")
        let hiddenDefaults = try XCTUnwrap(UserDefaults(suiteName: "pocket-hidden-\(UUID())"))
        hiddenDefaults.set(false, forKey: "reminders")
        addTeardownBlock { try? FileManager.default.removeItem(at: hiddenDir) }
        let seedHidden = Store(directory: hiddenDir, defaults: hiddenDefaults, servicesEnabled: false)
        XCTAssertTrue(seedHidden.start(currency: "USD", cents: 348_500, openAtLogin: false))
        _ = seedHidden.addEntry(cents: -650, label: "Coffee", day: seedHidden.today, category: "food")
        seedHidden.savePreset(Preset(label: "Coffee", cents: 650, sign: -1, category: "food"))
        seedHidden.savePreset(Preset(label: "Gift", cents: nil, sign: 1, category: "gift"))
        let hiddenMenuStore = Store(directory: hiddenDir, defaults: hiddenDefaults, servicesEnabled: false)
        hiddenMenuStore.hideDesktopBalance = true
        try await capture(MenuPanel().environmentObject(hiddenMenuStore), size: NSSize(width: 380, height: 390), path: out + "/04-menu-bar-hidden-balance.png")

        // 05: Overview
        store.windowRequest = .section(.overview)
        try await capture(MainWindow().environmentObject(store), size: NSSize(width: 1000, height: 860), path: out + "/05-overview.png")

        // 07 & 08: EntryEditor (unclipped by matching EditSheet's fixedSize)
        let repState = EditorState()
        repState.store = store
        repState.showDetails = true
        repState.spent = true
        repState.amount = "1150"
        repState.label = "Rent"
        repState.category = "bills"
        repState.frequency = .monthly
        try await capture(EntryEditor(state: repState).frame(width: 440).fixedSize(horizontal: false, vertical: true).environmentObject(store),
                          size: NSSize(width: 440, height: 615), path: out + "/07-entry-editor-repeating.png")

        let waitState = EditorState()
        waitState.store = store
        waitState.showDetails = true
        waitState.spent = false
        waitState.amount = "50"
        waitState.label = "Sam owes me"
        waitState.category = "otherin"
        waitState.awaiting = true
        try await capture(EntryEditor(state: waitState).frame(width: 440).fixedSize(horizontal: false, vertical: true).environmentObject(store),
                          size: NSSize(width: 440, height: 555), path: out + "/08-entry-editor-awaiting.png")

        // 09: History filtered by several categories (pinned to top; a click on Filter shows the menus and the category chips)
        let hQuery = EntryQuery(kind: .spending, categories: ["food", "transport", "shopping"])
        try await capture(
            VStack(alignment: .leading, spacing: 0) {
                HistoryView(query: .constant(hQuery), onEdit: { _ in })
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(width: 780, height: 520, alignment: .topLeading)
            .background(Palette.bg)
            .environmentObject(store),
            size: NSSize(width: 780, height: 520), click: NSPoint(x: 678, y: 38), fromScreen: true, path: out + "/09-history-search-filter.png"
        )

        // 10: Plan & Forecast (full with a weekly amount + payday + chart + coming up)
        store.weeklySpend = 30_000
        try await capture(PlanView(onEdit: { _ in }).environmentObject(store).frame(width: 820, height: 1520).background(Palette.bg),
                          size: NSSize(width: 820, height: 1520), path: out + "/10-plan-forecast.png")
        store.weeklySpend = 0

        // 12: Subscriptions (with reminders enabled)
        store.windowRequest = .section(.subscriptions)
        try await capture(MainWindow().environmentObject(store), size: NSSize(width: 1000, height: 860), path: out + "/12-subscriptions.png")

        // 13: Subscription Editor
        let subState = EditorState()
        subState.store = store
        try await capture(SubscriptionEditor(state: subState, existing: netflix).environmentObject(store),
                          size: NSSize(width: 460, height: 520), path: out + "/13-subscription-editor.png")

        // 14: Renewal Reminder Editor (give enough height so header, both reminder cards, Add Reminder, and footer fit)
        try await capture(RenewalReminderEditor(
            target: .subscription(netflix.id),
            reminders: [
                .relative(.init(amount: 3, minuteOfDay: 600)),
                .relative(.init(amount: 1, minuteOfDay: 540)),
            ]
        ).environmentObject(store), size: NSSize(width: 480, height: 470), path: out + "/14-renewal-reminders.png")

        // 15: Insights / Categories (rich MoM + all categories)
        store.windowRequest = .section(.insights)
        try await capture(MainWindow().environmentObject(store), size: NSSize(width: 1000, height: 800), path: out + "/15-categories-insights.png")

        // 19: Connect Sheet
        try await capture(ConnectSheet().environmentObject(store), size: NSSize(width: 420, height: 400), path: out + "/19-pocket-sync-connect.png")

        // 20 & 21: Connected Sync Section & Pair Sheet
        let syncDir = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-sync-preview-\(UUID())")
        let syncDefaults = try XCTUnwrap(UserDefaults(suiteName: "pocket-sync-preview-\(UUID())"))
        syncDefaults.set(false, forKey: "reminders")
        addTeardownBlock { try? FileManager.default.removeItem(at: syncDir) }

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SyncPreviewMock.self]
        let syncStore = Store(
            directory: syncDir,
            defaults: syncDefaults,
            servicesEnabled: false,
            session: URLSession(configuration: config),
            keyStore: .memory("preview-sync-key")
        )
        await syncStore.syncNow()

        try await capture(Form { SyncSection() }.formStyle(.grouped).frame(width: 720, height: 600).environmentObject(syncStore),
                          size: NSSize(width: 720, height: 600), path: out + "/20-pocket-sync-connected.png")
        try await capture(PairSheet().environmentObject(syncStore), size: NSSize(width: 360, height: 500), path: out + "/21-pair-device.png")
    }

    private func capture<V: View>(_ view: V, size: NSSize, click: NSPoint? = nil, fromScreen: Bool = false, path: String) async throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        window.orderFront(nil)
        host.layoutSubtreeIfNeeded()
        if let warmup = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: warmup)
        }
        if let click {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: click.x, y: size.height - click.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }
        try await Task.sleep(for: .milliseconds(550))
        host.layoutSubtreeIfNeeded()
        if let warmup2 = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: warmup2)
        }
        try await Task.sleep(for: .milliseconds(250))
        host.layoutSubtreeIfNeeded()
        if fromScreen {
            // cacheDisplay draws stray lines beside stroked capsules; the window on screen doesn't have them.
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
            try shot.run()
            shot.waitUntilExit()
            XCTAssertEqual(shot.terminationStatus, 0)
        } else {
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        }
        window.contentView = nil
        window.close()
    }
}
