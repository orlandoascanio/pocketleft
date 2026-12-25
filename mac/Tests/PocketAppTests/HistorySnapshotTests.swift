import Foundation
import PocketCore
import XCTest
@testable import Pocket

final class HistorySnapshotTests: XCTestCase {
    func testFilteringPreservesBalancesFromTheFullLedger() {
        let day = Day(year: 2026, month: 11, day: 15)
        let entries = (0..<250).map { i in
            Entry(cents: i == 0 ? 100_000 : -100, label: i % 2 == 0 ? "Coffee" : "Other",
                  day: day, created: Date(timeIntervalSince1970: Double(i)))
        }
        var history = HistorySnapshot(entries: entries)
        XCTAssertEqual(history.entries.first?.id, entries.last?.id)
        XCTAssertEqual(history.balanceAfter[entries[0].id], 100_000)
        XCTAssertEqual(history.balanceAfter[entries[249].id], 75_100)
        XCTAssertEqual(history.matching.count, 250)
        XCTAssertEqual(history.netByDay[day], 75_100, "Daily totals must include rows beyond the display page")
        XCTAssertEqual(history.balanceAfter[history.matching[100].id], 85_100)
        history.filter(EntryQuery(text: "Coffee"))
        XCTAssertEqual(history.matching.count, 125, "Filtering searches beyond the first display page")
        XCTAssertEqual(history.netByDay[day], 87_600, "Daily totals follow the full search result")
        XCTAssertEqual(history.matching.first?.id, entries[248].id)
        XCTAssertEqual(history.balanceAfter[entries[248].id], 75_200, "Hidden entries still affect the balance")
        history.filter(EntryQuery())
        XCTAssertEqual(history.matching.count, 250)
    }

    func testReplacingEntriesRebuildsRunningBalances() {
        let entry = Entry(cents: 100, label: "Income", day: .today)
        var edited = entry
        edited.cents = 200
        let old = HistorySnapshot(entries: [entry])
        let new = HistorySnapshot(entries: [edited], query: EntryQuery(text: "missing"))
        XCTAssertEqual(old.balanceAfter[entry.id], 100)
        XCTAssertEqual(new.balanceAfter[entry.id], 200)
        XCTAssertTrue(new.matching.isEmpty)
    }

    func testGroupedRespectsLimitAndPreservesDescendingDayOrder() {
        let d1 = Day(year: 2026, month: 12, day: 1)
        let d2 = Day(year: 2026, month: 12, day: 2)
        let d3 = Day(year: 2026, month: 12, day: 3)
        let entries = [
            Entry(cents: -100, label: "A", day: d1, created: Date(timeIntervalSince1970: 1)),
            Entry(cents: -200, label: "B", day: d2, created: Date(timeIntervalSince1970: 2)),
            Entry(cents: -300, label: "C", day: d2, created: Date(timeIntervalSince1970: 3)),
            Entry(cents: -400, label: "D", day: d3, created: Date(timeIntervalSince1970: 4)),
        ]
        let snap = HistorySnapshot(entries: entries)
        let top2 = snap.grouped(limit: 2)
        XCTAssertEqual(top2.map(\.day), [d3, d2])
        XCTAssertEqual(top2[0].entries.map(\.label), ["D"])
        XCTAssertEqual(top2[1].entries.map(\.label), ["C"])
        let all = snap.grouped(limit: 10)
        XCTAssertEqual(all.map(\.day), [d3, d2, d1])
        XCTAssertEqual(all[1].entries.map(\.label), ["C", "B"])
    }

    func testServerStateISO8601ParserHandlesPostgresAndOffsetFormats() throws {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fPlain = ISO8601DateFormatter()

        for text in [
            "2026-12-25T14:23:45Z",
            "2026-12-25T14:23:45.123Z",
            "2026-12-25T14:23:45.123456+00:00",
            "2026-12-25T09:23:45-05:00",
            "2024-02-29T23:59:59.5+02:00",
            "2026-12-25T14:23:45+0530",
        ] {
            let parsed = try XCTUnwrap(ServerState.parseISO8601(text), "failed to parse \(text)")
            let expected = f.date(from: text) ?? fPlain.date(from: text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))!
            XCTAssertEqual(parsed.timeIntervalSince1970, expected.timeIntervalSince1970, accuracy: 0.001, text)
        }
        // Postgres space-separated timestamp with short offset
        let pg = try XCTUnwrap(ServerState.parseISO8601("2026-12-25 14:23:45.250000+00"))
        let pgExpected = try XCTUnwrap(ServerState.parseISO8601("2026-12-25T14:23:45.25Z"))
        XCTAssertEqual(pg.timeIntervalSince1970, pgExpected.timeIntervalSince1970, accuracy: 0.0001)
        XCTAssertNil(ServerState.parseISO8601("not-a-date"))
        XCTAssertNil(ServerState.parseISO8601("2026-02-29T10:00:00Z"))
    }

    @MainActor
    func testStoreDerivedCachesInvalidateWhenLedgerAndSettingsChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: "pocket-cache-\(UUID().uuidString)")!
        let store = Store(directory: dir, defaults: defaults, servicesEnabled: false)

        XCTAssertEqual(store.balance, 0)
        XCTAssertEqual(store.spentThisMonth, 0)
        XCTAssertTrue(store.recentEntries.isEmpty)
        XCTAssertFalse(store.hasRecordedEntries)

        store.addEntry(cents: 50_000, label: "Pay", day: store.today, category: "pay")
        store.addEntry(cents: -1_200, label: "Coffee", day: store.today, category: "food")
        store.addEntry(cents: -2_400, label: "Lunch", day: store.today, category: "food")
        store.addEntry(cents: -3_600, label: "Dinner", day: store.today, category: "food")
        XCTAssertEqual(store.balance, 42_800)
        XCTAssertEqual(store.spentThisMonth, 7_200)
        XCTAssertTrue(store.hasRecordedEntries)
        XCTAssertEqual(store.recentEntries.map(\.label), ["Dinner", "Lunch", "Coffee"])

        store.range = 30
        XCTAssertEqual(store.projection().days, 30)
        store.range = 182
        XCTAssertEqual(store.projection().days, 182)
    }
}
