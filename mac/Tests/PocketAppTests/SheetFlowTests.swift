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
