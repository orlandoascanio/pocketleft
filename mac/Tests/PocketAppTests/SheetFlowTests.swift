import AppKit
import PocketCore
import SwiftUI
import XCTest
@testable import Pocket

@MainActor
final class SheetFlowTests: XCTestCase {
    private func makeStore() throws -> Store {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-sheet-flow-\(UUID())")
        let suite = "pocket-sheet-flow-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(false, forKey: "reminders")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let store = Store(directory: directory, defaults: defaults, servicesEnabled: false)
        XCTAssertTrue(store.start(currency: "USD", cents: 10_000, openAtLogin: false))
        return store
    }

    /// The sheet is still on screen while it slides away, so it keeps what was saved, and a second Return adds nothing.
    func testAClosingSheetKeepsItsFormAndSavesOnce() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        state.closesOnSave = true
        state.amount = "4.50"
        state.label = "Tea"
        XCTAssertTrue(state.save())
        XCTAssertEqual(state.label, "Tea")
        XCTAssertEqual(state.amount, "4.50")
        XCTAssertFalse(state.save())
        XCTAssertEqual(store.ledger.entries.filter { $0.label == "Tea" }.count, 1)
        XCTAssertEqual(store.balance, 9_550)
    }

    /// A watch already logged at full monthly price: that payment is the first of six, and the other five are scheduled.
    func testAPaymentInHistoryBecomesTheFirstInstallment() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        let id = try XCTUnwrap(store.addEntry(cents: -5_307, label: "Apple Watch 12", day: store.today, category: "shopping"))
        let balance = store.balance
        state.load(try XCTUnwrap(store.ledger.entries.first { $0.id == id }))
        XCTAssertTrue(state.canPayInInstallments)
        state.installments = true
        XCTAssertFalse(state.save(), "How many is still missing")
        XCTAssertNotNil(state.error)
        for bad in ["1", "0", "361", "six"] {
            state.times = bad
            XCTAssertNil(state.error, "Typing clears the message")
            XCTAssertFalse(state.save(), bad)
        }
        state.times = "6"
        XCTAssertEqual(state.installmentPlan?.total, 31_842)
        XCTAssertEqual(state.installmentPlan?.last, store.today.adding(months: 5))
        XCTAssertEqual(state.installmentPlan?.due, 1)
        XCTAssertTrue(state.save())

        XCTAssertEqual(store.balance, balance, "The payment already counted")
        let rule = try XCTUnwrap(store.ledger.rules.first)
        XCTAssertEqual(rule.remaining, 5)
        XCTAssertEqual(rule.next, store.today.adding(months: 1))
        XCTAssertEqual(rule.category, "shopping")
        let payments = store.ledger.entries.filter { $0.label == "Apple Watch 12" }
        XCTAssertEqual(payments.map(\.ruleID), [rule.id], "Linked, so the forecast doesn't count it as everyday spending")
        XCTAssertEqual(store.ledger.upcoming(today: store.today, days: 365).reduce(0) { $0 + $1.cents }, -26_535)

        state.load(payments[0])
        XCTAssertFalse(state.canPayInInstallments, "It has its schedule")
    }

    func testInstallmentsStartedInThePastCatchUp() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        let start = store.today.adding(days: -15)
        XCTAssertNotNil(store.addEntry(cents: -1_000, label: "Desk", day: start, category: "subscriptions"))
        state.load(try XCTUnwrap(store.ledger.entries.first { $0.label == "Desk" }))
        state.installments = true
        state.frequency = .weekly
        state.times = "4"
        XCTAssertEqual(state.installmentPlan?.due, 3)
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.ledger.entries.filter { $0.label == "Desk" }.count, 3)
        XCTAssertEqual(store.balance, 7_000)
        XCTAssertEqual(store.ledger.rules.first?.remaining, 1)
        XCTAssertEqual(store.ledger.rules.first?.isSubscription, false, "Installments end, whatever the category")
    }

    func testANewPurchaseInInstallments() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        state.amount = "20"
        state.label = "Phone"
        state.installments = true
        XCTAssertEqual(state.frequency, .monthly)
        state.spent = false
        XCTAssertFalse(state.installments, "Only for spending")
        XCTAssertEqual(state.frequency, .once)
        state.spent = true
        state.installments = true
        state.times = "3"
        XCTAssertTrue(state.save())
        XCTAssertEqual(store.balance, 8_000)
        XCTAssertEqual(store.ledger.rules.first?.remaining, 2)
        XCTAssertFalse(state.installments, "The form is ready for the next entry")
    }

    /// The sheet was open while the payment was deleted elsewhere. Saving must not add it again.
    func testInstallmentsNeedThePaymentToStillExist() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        let id = try XCTUnwrap(store.addEntry(cents: -1_000, label: "Desk", day: store.today, category: nil))
        state.load(try XCTUnwrap(store.ledger.entries.first { $0.id == id }))
        state.installments = true
        state.times = "4"
        XCTAssertTrue(store.deleteEntry(id))
        XCTAssertFalse(state.save())
        XCTAssertTrue(store.ledger.rules.isEmpty)
        XCTAssertEqual(store.balance, 10_000)
    }

    /// A failed save doesn't count as the one save.
    func testAClosingSheetCanSaveAfterAnError() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        state.closesOnSave = true
        state.amount = "4.50"
        XCTAssertFalse(state.save())
        XCTAssertNotNil(state.error)
        state.label = "Tea"
        XCTAssertNil(state.error, "Typing what was missing clears the message")
        XCTAssertTrue(state.save())
    }

    /// Dividers once had 1.05:1 on a dark card, which is to say none.
    func testDividersShowInEveryAppearance() throws {
        func luminance(_ color: NSColor, _ name: NSAppearance.Name) throws -> CGFloat {
            var rgb: NSColor?
            try XCTUnwrap(NSAppearance(named: name)).performAsCurrentDrawingAppearance { rgb = color.usingColorSpace(.sRGB) }
            let c = try XCTUnwrap(rgb)
            let linear = [c.redComponent, c.greenComponent, c.blueComponent].map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        for (name, minimum) in [(NSAppearance.Name.aqua, 1.25), (.darkAqua, 1.25),
                                (.accessibilityHighContrastAqua, 3), (.accessibilityHighContrastDarkAqua, 3)] {
            // macOS only hands out the high-contrast appearances while Increase Contrast is on, so those colors are asked for by name.
            let (line, card) = (try luminance(Palette.lineColor(for: name), name), try luminance(NSColor(Palette.surface), name))
            XCTAssertGreaterThan((max(line, card) + 0.05) / (min(line, card) + 0.05), minimum, name.rawValue)
        }
        for name in [NSAppearance.Name.aqua, .darkAqua] where !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            XCTAssertEqual(try luminance(Palette.lineNS, name), try luminance(Palette.lineColor(for: name), name), accuracy: 0.001, name.rawValue)
        }
    }

    func testQuickEntryStillClearsAfterSaving() throws {
        let store = try makeStore(), state = EditorState()
        state.store = store
        state.amount = "4.50"
        state.label = "Tea"
        XCTAssertTrue(state.save())
        XCTAssertEqual(state.label, "")
        XCTAssertEqual(state.amount, "")
    }

    /// The row and its switch both answer a click. One click must flip it once.
    func testAClickOnASwitchRowFlipsItOnce() throws {
        final class Box { var changes: [Bool] = [] }
        struct Host: View {
            let box: Box
            @State var on = false
            var body: some View {
                SheetToggleRow(title: "Confirm each payment", isOn: Binding(get: { on }, set: { on = $0; box.changes.append($0) }))
                    .frame(width: 400, height: 44)
            }
        }
        _ = NSApplication.shared
        let box = Box(), size = NSSize(width: 400, height: 44)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(box: box))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        func click(_ x: CGFloat) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 22), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                NSApp.postEvent(event, atStart: false)
            }
            let end = Date().addingTimeInterval(0.6)
            while Date() < end {
                if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            }
        }
        try click(60)
        XCTAssertEqual(box.changes, [true], "On the words")
        try click(373)
        XCTAssertEqual(box.changes, [true, false], "On the switch")
    }
}
