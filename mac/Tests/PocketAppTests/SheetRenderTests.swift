import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

/// Opt-in native renders of every sheet, at the size each one asks for: POCKET_SHEET_SNAPSHOTS=/some/dir swift test --filter SheetRenderTests
@MainActor
final class SheetRenderTests: XCTestCase {
    private func makeStore(session: URLSession = .shared, keyStore: AccountKeyStore = .memory(nil)) throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-sheets-\(UUID())")
        let suite = "pocket-sheets-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        return Store(directory: directory, defaults: defaults, servicesEnabled: false, session: session, keyStore: keyStore)
    }

    // Two tests, so light and dark can render in separate processes at the same time.
    func testRenderLight() async throws { try await render("light", .aqua) }
    func testRenderDark() async throws { try await render("dark", .darkAqua) }

    private func render(_ name: String, _ appearance: NSAppearance.Name) async throws {
        guard let path = ProcessInfo.processInfo.environment["POCKET_SHEET_SNAPSHOTS"] else { throw XCTSkip("Opt-in native renders") }
        _ = NSApplication.shared
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)

        let store = try makeStore()
        XCTAssertTrue(store.start(currency: "USD", cents: 348_500, openAtLogin: false))
        XCTAssertNotNil(store.addEntry(cents: -650, label: "Coffee", day: store.today.adding(days: -2), category: "food"))
        let coffee = try XCTUnwrap(store.ledger.entries.first { $0.label == "Coffee" })
        let rent = Rule(cents: -115_000, label: "Rent", cadence: .monthly, anchor: store.today.adding(days: 6), category: "bills")
        let netflix = Rule(cents: -1_549, label: "Netflix", cadence: .monthly, anchor: store.today.adding(days: 12), category: "subscriptions", subscription: true)
        XCTAssertTrue(store.addRule(rent))
        XCTAssertTrue(store.addRule(netflix))
        XCTAssertTrue(store.addRule(Rule(cents: 45_000, label: "Freelance client", cadence: .monthly, anchor: store.today, auto: false, category: "pay")))
        store.subscriptionReminders = true

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SyncPreviewMock.self]
        let synced = try makeStore(session: URLSession(configuration: config), keyStore: .memory("preview-sync-key"))
        await synced.syncNow()

        let d = { (n: Int) in store.today.adding(days: -n).iso }
        let csv = "Date,Description,Amount\n\(d(6)),BAKERY ON MAIN,-3.20\n\(d(2)),COFFEE ROASTERS #12,-6.50\n\(d(5)),CITY TRANSIT PASS,-25.00\n\(d(4)),REFUND - BOOKSHOP,12.00\n\(d(3)),GROCERY MARKET,-61.38\n\(d(3)),GROCERY MARKET,-61.38\nbad,LINE,x\n"

        NSApp.appearance = NSAppearance(named: appearance)
        func shot<V: View>(_ view: V, _ file: String, _ store: Store) async throws {
            try await capture(view.environmentObject(store), path: "\(path)/\(file)-\(name).png")
        }
        func edit(_ kind: EditTarget.Kind) -> EditSheet { EditSheet(target: EditTarget(kind: kind)) }
        try await shot(edit(.new(nil)), "entry-new", store)
        try await shot(edit(.new(EntryDraft(spent: false, amount: "1250", label: "Sam owes me", category: "otherin"))), "entry-income", store)
        try await shot(edit(.entry(coffee)), "entry-edit", store)
        try await shot(edit(.rule(rent)), "entry-rule", store)
        for (file, source) in [("entry-installments", Entry?.some(coffee)), ("entry-new-installments", nil)] {
            let split = EditorState()
            split.store = store
            if let source { split.load(source) }
            split.amount = "53.07"
            split.label = "Apple Watch 12"
            split.category = "shopping"
            split.installments = true
            split.times = "6"
            try await shot(EntryEditor(state: split).frame(width: 440).fixedSize(horizontal: false, vertical: true), file, store)
        }
        let bad = EditorState()
        bad.store = store
        bad.amount = "12"
        bad.frequency = .monthly
        bad.save()
        try await shot(EntryEditor(state: bad).frame(width: 440).fixedSize(horizontal: false, vertical: true), "entry-error", store)
        try await shot(edit(.subscription(nil)), "subscription-new", store)
        try await shot(edit(.subscription(netflix)), "subscription-edit", store)
        try await shot(RenewalReminderEditor(target: .defaults, reminders: [.relative(.init(amount: 3, minuteOfDay: 600))]), "reminders-default", store)
        try await shot(RenewalReminderEditor(target: .subscription(netflix.id), reminders: [
            .relative(.init(amount: 3, minuteOfDay: 600)), .relative(.init(amount: 1, minuteOfDay: 540)),
        ]), "reminders", store)
        try await shot(RenewalReminderEditor(target: .subscription(netflix.id), reminders: []), "reminders-none", store)
        try await shot(StatementImportSheet(file: StatementFile(name: "checking.csv", rows: CSVReader.rows(csv)), onDone: { _ in }), "import", store)
        try await shot(StatementImportSheet(file: StatementFile(name: "notes.csv", rows: [["hello"]]), onDone: { _ in }), "import-failed", store)
        XCTAssertNotNil(store.ledger.rules.first { $0.id == netflix.id })
        try await shot(SubscriptionDetails(rule: netflix, color: .red, onReminders: {}, onEdit: {}, onStopPaying: {}).background(Palette.surface), "subscription-details", store)
        if let due = store.waiting.first {
            for width in [560.0, 360] {
                try await shot(WaitingCard(occurrence: due, initiallyExpanded: true).padding(16).frame(width: width).background(Palette.bg), "waiting-\(Int(width))", store)
            }
        }
        try await shot(ConnectSheet(), "connect", store)
        try await shot(PairSheet(), "pair", synced)
    }

    /// The window takes the sheet's own size, as a real one does, so clipped or stretched content shows.
    private func capture<V: View>(_ view: V, path: String) async throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        window.orderFront(nil)
        for _ in 0..<3 {
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
        }
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
        window.contentView = nil
        window.close()
    }
}
