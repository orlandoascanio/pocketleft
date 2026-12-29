import XCTest
@testable import PocketCore

// Mirrored by mobile/src/core/__tests__/forecast-history.test.ts, so both apps agree.
final class ForecastAndHistoryTests: XCTestCase {
    private func day(_ s: String) -> Day { Day(iso: s)! }

    /// What Plan shows as "today's balance, money in, planned payments, everyday spending" adds up to the last balance.
    func testForecastBreakdownAddsUpToTheLastBalance() {
        let today = day("2026-12-26")
        var l = Ledger()
        l.add(Entry(cents: 50_000, label: "Starting balance", day: today, category: Categories.start))
        l.addRule(Rule(cents: -2_000, label: "Vercel", cadence: .monthly, anchor: day("2027-01-23")), today: today)
        l.addRule(Rule(cents: 90_000, label: "Pay", cadence: .biweekly, anchor: day("2027-01-02")), today: today)
        l.addRule(Rule(cents: 4_500, label: "Client", cadence: .monthly, anchor: day("2026-12-20"), auto: false), today: today)
        for overdue in [true, false] {
            let p = l.project(today: today, days: 91, everyday: 279, includeOverdueIncome: overdue)
            XCTAssertEqual(p.start + p.moneyIn - p.moneyOut - p.everydayTotal, p.endBalance)
            XCTAssertEqual(p.balance(on: p.end), p.endBalance)
            for step in p.steps where step.id == p.steps.last(where: { $0.occurrence.day == step.occurrence.day })?.id {
                XCTAssertEqual(p.balance(on: step.occurrence.day), step.after)
            }
        }
        let p = l.project(today: today, days: 91, everyday: 279, includeOverdueIncome: false)
        XCTAssertEqual(p.balance(on: today), 50_000)
        XCTAssertEqual(p.balance(on: day("2026-12-29")), 50_000 - 3 * 279, "between payments, only everyday spending counts")
        XCTAssertEqual(p.balance(on: day("2030-01-01")), p.endBalance, "stops at the end of the range")
    }

    /// The payday card shows this sum, so it has to land on the lowest balance wherever that is.
    func testWhatTakesTheBalanceToItsLowestPointAddsUp() throws {
        let today = day("2026-12-26")
        var l = Ledger()
        l.add(Entry(cents: 176_371, label: "Starting balance", day: today, category: Categories.start))
        l.addRule(Rule(cents: -145_000, label: "Rent", cadence: .monthly, anchor: day("2026-12-31")), today: today)
        let last = try XCTUnwrap(l.projectBeforePayday(today: today, payday: day("2027-01-04"), everyday: 2_942))
        XCTAssertEqual(last.toLowest.bills, 145_000)
        XCTAssertEqual(last.toLowest.everyday, 9 * 2_942, "today's usual spending counts too")
        XCTAssertEqual(last.lowBalance, 176_371 - 145_000 - 9 * 2_942)

        // Income after rent: the low point is right after rent, and what comes later isn't part of it.
        l.addRule(Rule(cents: 80_000, label: "Refund", cadence: .monthly, anchor: day("2027-01-01"), total: 1), today: today)
        l.addRule(Rule(cents: -1_000, label: "Later", cadence: .monthly, anchor: day("2027-01-02")), today: today)
        let early = try XCTUnwrap(l.projectBeforePayday(today: today, payday: day("2027-01-04"), everyday: 2_942))
        for p in [last, early] {
            let parts = p.toLowest
            XCTAssertEqual(p.start + parts.income - parts.bills - parts.everyday, p.lowBalance)
        }
        XCTAssertEqual(early.toLowest.income, 0)
        XCTAssertGreaterThanOrEqual(early.toLowest.everyday, 6 * 2_942)
    }

    func testQuarterlyCountsThreeMonthsFromTheAnchor() {
        let nov30 = day("2025-11-30")
        XCTAssertEqual(Cadence.quarterly.step(from: nov30, 1), day("2026-02-28"))
        XCTAssertEqual(Cadence.quarterly.step(from: nov30, 2), day("2026-05-30"))
        XCTAssertEqual(Cadence.quarterly.step(from: nov30, 4), day("2026-11-30"))
        var l = Ledger()
        l.addRule(Rule(cents: -3_000, label: "Insurance", cadence: .quarterly, anchor: nov30), today: day("2026-06-01"))
        XCTAssertEqual(l.entries.map(\.day.iso).sorted(), ["2025-11-30", "2026-02-28", "2026-05-30"])
        let json = try! JSONEncoder().encode(l)
        XCTAssertEqual(try JSONDecoder().decode(Ledger.self, from: json).rules[0].cadence, .quarterly)
    }

    /// The median of six full weeks: the laptop doesn't count as a usual week, and scheduled money, income,
    /// today and days before the window are left out.
    /// Spending the allowance never goes below zero, and spending a dollar a day more does.
    func testAllowanceIsTheMostThatNeverRunsOut() throws {
        let today = day("2026-12-29")
        for (start, events) in [(36_927, [(-4_099, 24)]), (30_000, [(-25_000, 14), (200_000, 15)]), (30_000, [(-29_000, 3), (200_000, 4)]),
                                (100_000, [(150_000, 10), (-165_000, 10), (-20_000, 28)])] {
            var l = Ledger(currency: "USD")
            l.entries = [Entry(cents: start, label: "Start", day: today, category: Categories.start)]
            l.rules = events.map { Rule(cents: $0.0, label: "Planned", cadence: .monthly, anchor: today.adding(days: $0.1), total: 1) }
            let a = try XCTUnwrap(l.project(today: today, days: 30).allowance)
            XCTAssertNil(l.project(today: today, days: 30, everyday: a.weekly / 7).hitZero)
            XCTAssertNotNil(l.project(today: today, days: 30, everyday: a.weekly / 7 + 100).hitZero)
        }
        var l = Ledger(currency: "USD")
        l.entries = [Entry(cents: 1_000, label: "Start", day: today, category: Categories.start)]
        XCTAssertEqual(l.project(today: today, days: 30).allowance, .init(weekly: 233, total: 1_000, until: today.adding(days: 30), days: 30))
        l.rules = [Rule(cents: -2_000, label: "Bill", cadence: .monthly, anchor: today.adding(days: 5), total: 1)]
        XCTAssertNil(l.project(today: today, days: 30).allowance, "the bill alone takes it below zero")
    }

    func testEverydaySpendingIsTheAverageWeekWithoutTheUnusualOnes() {
        var l = Ledger()
        l.add(Entry(cents: 100_000, label: "Starting balance", day: day("2026-09-01"), category: Categories.start))
        l.add(Entry(cents: -10_000, label: "Before the window", day: day("2026-09-02")))
        for (cents, d) in [(-2_000, "2026-10-14"), (-1_500, "2026-10-10"), (-3_000, "2026-10-03"), (-150_000, "2026-09-25"),
                           (-4_000, "2026-09-20"), (-2_500, "2026-09-12"), (-3_200, "2026-09-05")] {
            l.add(Entry(cents: cents, label: "Spent", day: day(d), category: "food"))
        }
        l.add(Entry(cents: -9_000, label: "Rent", day: day("2026-09-28"), ruleID: UUID()))
        l.add(Entry(cents: 50_000, label: "Pay", day: day("2026-10-01"), category: "pay"))
        l.add(Entry(cents: -700, label: "Today", day: day("2026-10-15")))
        let e = l.everydaySpending(today: day("2026-10-15"))
        XCTAssertEqual(e, EverydaySpending(weekly: 3_450, low: 3_000, high: 4_000, history: [3_200, 2_500, 4_000, 150_000, 3_000, 3_500]))
        XCTAssertEqual(e?.perDay, 493)
        XCTAssertEqual(l.everydaySources(today: day("2026-10-15")),
                       EverydaySources(weeks: 6, shares: [.init(category: "food", cents: 166_200, count: 7)]),
                       "no rent, pay, starting balance, today or days before the window")
        l.add(Entry(cents: -9_900, label: "Shoes", day: day("2026-10-13"), category: nil))
        XCTAssertEqual(l.everydaySources(today: day("2026-10-15"))?.shares.map(\.category), ["food", Categories.uncategorized])
        XCTAssertEqual(l.everydaySpending(today: day("2026-10-15"), excluding: [Categories.uncategorized]), e, "leaving a category out ignores its purchases")
        XCTAssertNil(l.everydaySpending(today: day("2026-10-15"), excluding: ["food", Categories.uncategorized]))

        var fresh = Ledger()
        fresh.add(Entry(cents: -500, label: "Snack", day: day("2026-10-05")))
        XCTAssertNil(fresh.everydaySpending(today: day("2026-10-15")), "needs two full weeks")
    }

    func testTheLikelyRangeFollowsTheLineAndWidensSlowerThanTheTotal() throws {
        let spending = EverydaySpending(weekly: 3_500, low: 700, high: 9_600, history: [14_100, 0, 700, 500, 9_600, 6_000, 1_500, 4_100, 2_400, 800])
        XCTAssertEqual(spending.swing(days: 0).over, 0)
        XCTAssertLessThanOrEqual(spending.swing(days: 1).under, spending.perDay, "never less than nothing spent")
        XCTAssertGreaterThan(spending.swing(days: 28).over, spending.swing(days: 7).over)
        XCTAssertLessThan(spending.swing(days: 28).over, 4 * spending.swing(days: 7).over)
        XCTAssertEqual([spending.swing(days: 30).under, spending.swing(days: 30).over], [11_085, 24_149], "the same numbers as the phone app")
        XCTAssertEqual(EverydaySpending(weekly: 3_500, low: 700, high: 9_600, history: [700, 700, 9_600, 9_600]).swing(days: 30).over, 0, "too few weeks to tell")

        let today = day("2026-10-01")
        var l = Ledger()
        l.add(Entry(cents: 50_000, label: "Cash", day: today))
        l.addRule(Rule(cents: -20_000, label: "Bill", cadence: .monthly, anchor: day("2026-10-05")), today: today)
        let p = l.project(today: today, days: 30, everyday: spending.perDay), range = p.likely(spending)
        XCTAssertEqual(Set(range.map(\.id)).count, range.count)
        for r in range where r.afterPayments {
            XCTAssertLessThanOrEqual(r.low, p.balance(on: r.day))
            XCTAssertGreaterThanOrEqual(r.high, p.balance(on: r.day))
        }
        let last = try XCTUnwrap(range.last), swing = spending.swing(days: 30)
        XCTAssertEqual([last.low, last.high], [p.endBalance - swing.over, p.endBalance + swing.under])
        let paid = range.filter { $0.day == day("2026-10-05") }
        XCTAssertEqual(paid.map(\.afterPayments), [false, true])
        XCTAssertEqual(paid[0].low - paid[1].low, 20_000)
        XCTAssertTrue(l.project(today: today, days: 365).likely(spending).allSatisfy { $0.low == $0.high }, "nothing to vary when it isn't counted")
    }

    /// Late means due before today, so looking further ahead never changes it.
    func testLateIncomeIsEveryMissedPaymentWhateverTheRange() {
        let today = day("2026-12-26")
        var l = Ledger()
        l.add(Entry(cents: 100_000, label: "Cash", day: day("2026-08-01")))
        func income(_ label: String, _ cents: Cents, _ from: String, _ cadence: Cadence = .monthly, total: Int? = nil, auto: Bool = false, active: Bool = true) {
            l.rules.append(Rule(cents: cents, label: label, cadence: cadence, anchor: day(from), total: total, active: active, auto: auto))
        }
        income("Client", 45_000, "2026-10-23")
        income("Invoice", 30_000, "2025-11-30", total: 1)
        income("Due today", 1_000, "2026-12-26")
        income("Tomorrow", 2_000, "2026-12-27")
        income("Paused", 9_000, "2026-11-01", active: false)
        l.rules.append(Rule(cents: -5_000, label: "Late bill", cadence: .monthly, anchor: day("2026-12-20"), auto: false))
        for days in [30, 91, 182, 365] {
            let p = l.project(today: today, days: days), without = l.project(today: today, days: days, includeOverdueIncome: false)
            XCTAssertEqual(p.lateIncome.map(\.label), ["Invoice", "Client", "Client", "Client"], "oldest first, \(days) days")
            XCTAssertEqual(p.overdueIncome, 165_000)
            XCTAssertEqual(p.endBalance - without.endBalance, 165_000)
            XCTAssertTrue(without.steps.contains { $0.occurrence.label == "Due today" }, "not late until tomorrow")
            XCTAssertTrue(without.steps.contains { $0.occurrence.label == "Late bill" }, "a late bill still has to be paid")
        }
    }

    func testEverydaySpendingSlopesTheForecastAndMovesTheRunway() {
        var l = Ledger()
        l.add(Entry(cents: 10_000, label: "Cash", day: day("2026-10-01")))
        l.addRule(Rule(cents: -5_000, label: "Bill", cadence: .monthly, anchor: day("2026-10-05")), today: day("2026-10-01"))

        let plain = l.project(today: day("2026-10-01"), days: 30)
        XCTAssertEqual(plain.endBalance, 5_000)
        XCTAssertEqual(plain.runway, .lastsPast(day("2026-10-31")))

        let p = l.project(today: day("2026-10-01"), days: 30, everyday: 1_000)
        XCTAssertEqual(p.everyday, 1_000)
        XCTAssertEqual(p.points.count, 2)
        XCTAssertEqual(p.points[1].before, 6_000, "four days of everyday spending before the bill")
        XCTAssertEqual(p.points[1].balance, 1_000)
        XCTAssertEqual(p.steps[0].after, 1_000)
        XCTAssertEqual(p.endBalance, -25_000)
        XCTAssertEqual(p.runway, .runsOut(day("2026-10-07")), "0 left on the 6th, below zero on the 7th")
        XCTAssertEqual(p.lowBalance, -25_000)
        XCTAssertEqual(p.lowDay, day("2026-10-31"))
    }

    func testOverdueIncomePreviewKeepsBillsAndCurrentIncomeWithoutEditingTheLedger() {
        let today = day("2026-10-30")
        var ledger = Ledger()
        ledger.add(Entry(cents: 70_000, label: "Cash", day: today))
        func schedule(_ cents: Cents, _ label: String, _ date: String, repeats: Bool = false) {
            ledger.addRule(Rule(cents: cents, label: label, cadence: .weekly, anchor: day(date),
                                total: repeats ? 4 : 1, auto: false), today: today)
        }
        schedule(60_000, "Retainer", "2026-10-16", repeats: true)
        schedule(-3_000, "Software", "2026-10-28")
        schedule(-90_000, "Rent", "2026-11-01")
        schedule(500, "Refund", "2026-10-30")
        schedule(80_000, "New invoice", "2026-11-05")
        let saved = ledger

        let full = ledger.project(today: today, days: 8, everyday: 100)
        let preview = ledger.project(today: today, days: 8, everyday: 100, includeOverdueIncome: false)
        XCTAssertEqual(full.overdueIncome, 120_000)
        XCTAssertEqual(preview.overdueIncome, full.overdueIncome)
        XCTAssertEqual(full.lateIncome.map(\.day), [day("2026-10-16"), day("2026-10-23")], "on the days it was due")
        XCTAssertEqual(preview.endBalance, full.endBalance - 120_000)
        XCTAssertEqual(preview.steps.filter { $0.occurrence.label == "Retainer" }.map(\.occurrence.day),
                       [today, day("2026-11-06")])
        XCTAssertEqual(preview.start, full.start)
        XCTAssertEqual(ledger, saved)

        // A missing one-off invoice alone can reverse whether rent is covered.
        var rentCase = Ledger()
        rentCase.add(Entry(cents: 70_000, label: "Cash", day: today))
        rentCase.addRule(Rule(cents: 120_000, label: "Invoice", cadence: .monthly, anchor: day("2026-10-15"),
                              total: 1, auto: false), today: today)
        rentCase.addRule(Rule(cents: -90_000, label: "Rent", cadence: .monthly, anchor: day("2026-11-01")), today: today)
        XCTAssertEqual(rentCase.project(today: today, days: 5).endBalance, 100_000)
        let shortfall = rentCase.project(today: today, days: 5, includeOverdueIncome: false)
        XCTAssertEqual(shortfall.lowBalance, -20_000)
        XCTAssertEqual(shortfall.runway, .runsOut(day("2026-11-01")))
        XCTAssertEqual(rentCase.balance, 70_000)
    }

    func testMonthsLeftAtTheUsualPace() {
        XCTAssertEqual(Ledger.monthsLeft(balance: 10_000, everyday: 0, repeating: [(-5_000, .monthly), (2_000, .monthly)])!, 10.0 / 3, accuracy: 0.0001)
        XCTAssertEqual(Ledger.monthsLeft(balance: 10_000, everyday: 100, repeating: [(-3_000, .quarterly)])!, 10_000 / (100 * 365.25 / 12 + 1_000), accuracy: 0.0001)
        XCTAssertNil(Ledger.monthsLeft(balance: 10_000, everyday: 0, repeating: [(-1_000, .monthly), (2_000, .monthly)]), "money goes up")
        XCTAssertNil(Ledger.monthsLeft(balance: 0, everyday: 500, repeating: []), "nothing left")
    }

    func testPaydayEstimateUsesTheLowestBalanceBeforePayday() throws {
        let today = day("2026-11-23")
        let payday = day("2026-11-27")
        var ledger = Ledger(entries: [Entry(cents: 82_000, label: "Opening balance", day: today)])
        func schedule(_ cents: Cents, _ name: String, _ date: String, auto: Bool) {
            ledger.addRule(Rule(cents: cents, label: name, cadence: .monthly, anchor: day(date),
                                total: 1, auto: auto), today: today)
        }
        schedule(-45_000, "Rent", "2026-11-26", auto: true)
        schedule(500_000, "Client invoice", "2026-11-24", auto: false)
        schedule(25_000, "Bonus", "2026-11-26", auto: true)
        schedule(100_000, "Paycheck", "2026-11-27", auto: true)

        let projection = try XCTUnwrap(ledger.projectBeforePayday(today: today, payday: payday, everyday: 4_000))
        XCTAssertEqual(projection.end, day("2026-11-26"))
        XCTAssertEqual(projection.lowDay, day("2026-11-26"))
        XCTAssertEqual(projection.lowBalance, 21_000)
        XCTAssertEqual(projection.endBalance, 46_000)
        XCTAssertEqual(projection.steps.map(\.occurrence.label), ["Rent", "Bonus"])
        ledger.add(Entry(cents: -3_000, label: "Groceries", day: today))
        XCTAssertEqual(ledger.projectBeforePayday(today: today, payday: payday, everyday: 4_000)?.lowBalance, 21_000)
        XCTAssertNil(ledger.projectBeforePayday(today: today, payday: today, everyday: 4_000))
    }

    private func searchLedger() -> Ledger {
        var l = Ledger()
        l.add(Entry(cents: 5_000, label: "Starting balance", day: day("2026-09-01"), category: Categories.start))
        l.add(Entry(cents: -380, label: "Café Olé", day: day("2026-09-20"), category: "food"))
        l.add(Entry(cents: 200_000, label: "Paycheck", day: day("2026-10-01"), category: "pay"))
        l.add(Entry(cents: -999, label: "Valorant points", day: day("2026-10-02"), category: "games"))
        l.add(Entry(cents: -1_234, label: "Thing", day: day("2026-10-05")))
        l.add(Entry(cents: -450, label: "Coffee", day: day("2026-10-10"), category: "food"))
        return l
    }

    func testSearchMatchesLabelsCategoriesAndAmounts() {
        let l = searchLedger()
        let labels = { (q: EntryQuery) in l.search(q).map(\.label) }
        XCTAssertEqual(labels(EntryQuery(text: "cafe")), ["Café Olé"], "ignores accents and case")
        XCTAssertEqual(labels(EntryQuery(text: "food 4")), ["Coffee"], "every word has to match")
        XCTAssertEqual(labels(EntryQuery(text: "12.34")), ["Thing"])
        XCTAssertEqual(labels(EntryQuery(kind: .income)), ["Paycheck"], "the starting balance isn't income")
        XCTAssertEqual(labels(EntryQuery(kind: .spending)), ["Coffee", "Thing", "Valorant points", "Café Olé"])
        XCTAssertTrue(labels(EntryQuery(category: "other")).isEmpty)
        XCTAssertEqual(labels(EntryQuery(category: Categories.uncategorized)), ["Thing"])
        XCTAssertEqual(labels(EntryQuery(category: nil, month: YearMonth(year: 2026, month: 10))).count, 4)
        XCTAssertTrue(EntryQuery(text: "  ").isEmpty)
    }

    func testSearchFiltersByMultipleCategories() {
        var l = searchLedger()
        l.add(Entry(cents: -2_999, label: "Shadow PC", day: day("2026-10-08"), category: "subscriptions"))
        l.add(Entry(cents: -99, label: "iCloud", day: day("2026-10-09"), category: "subscriptions"))
        let labels = { (q: EntryQuery) in l.search(q).map(\.label) }

        let subsAndGames = EntryQuery(categories: ["subscriptions", "games"])
        XCTAssertFalse(subsAndGames.isEmpty)
        XCTAssertNil(subsAndGames.singleCategory)
        XCTAssertEqual(labels(subsAndGames), ["iCloud", "Shadow PC", "Valorant points"])

        let withUncategorized = EntryQuery(categories: ["games", Categories.uncategorized])
        XCTAssertEqual(labels(withUncategorized), ["Thing", "Valorant points"])

        let withDateRange = EntryQuery(categories: ["subscriptions", "food"], from: day("2026-10-01"), to: day("2026-10-31"))
        XCTAssertEqual(labels(withDateRange), ["Coffee", "iCloud", "Shadow PC"])

        let withSearchText = EntryQuery(text: "shadow", categories: ["subscriptions", "games"])
        XCTAssertEqual(labels(withSearchText), ["Shadow PC"])

        let withKind = EntryQuery(kind: .spending, categories: ["subscriptions", "pay"])
        XCTAssertEqual(labels(withKind), ["iCloud", "Shadow PC"])

        let single = EntryQuery(category: "games")
        XCTAssertEqual(single.singleCategory, "games")
        XCTAssertEqual(single.categories, ["games"])

        XCTAssertEqual(
            Categories.sorted(["pay", Categories.uncategorized, "subscriptions", "games"]),
            ["games", "subscriptions", "pay", Categories.uncategorized]
        )
    }

    func testQuickDateRanges() {
        let today = day("2026-03-15")
        XCTAssertTrue(EntryQuery.Period.lastMonth.range(today: today) == (day("2026-02-01"), day("2026-02-28")))
        XCTAssertTrue(EntryQuery.Period.last3Months.range(today: today) == (day("2026-01-01"), today))
        XCTAssertTrue(EntryQuery.Period.thisYear.range(today: today) == (day("2026-01-01"), today))
        let (from, to) = EntryQuery.Period.lastMonth.range(today: today)
        let q = EntryQuery(from: from, to: to)
        XCTAssertEqual(q.period(today: today), .lastMonth)
        XCTAssertEqual(q.month, YearMonth(year: 2026, month: 2))
        XCTAssertNil(EntryQuery(from: day("2026-02-02"), to: to).month)
    }

    func testCSVQuotesTextAndKeepsFormulasOut() {
        let entries = [
            Entry(cents: 300, label: "=SUM(A1)", day: day("2026-09-03"), ruleID: UUID()),
            Entry(cents: 5_000, label: "Starting balance", day: day("2026-09-01"), category: Categories.start),
            Entry(cents: -1_250, label: "Lunch, with \"Sam\"", day: day("2026-09-02"), category: "food"),
        ]
        XCTAssertEqual(CSV.entries(entries, currency: "USD"),
                       "\u{FEFF}Date,Description,Category,Amount,Currency,Type,Scheduled\r\n"
                       + "2026-09-01,Starting balance,Starting balance,50.00,USD,Starting balance,No\r\n"
                       + "2026-09-02,\"Lunch, with \"\"Sam\"\"\",Food,-12.50,USD,Spent,No\r\n"
                       + "2026-09-03,'=SUM(A1),,3.00,USD,Money in,Yes\r\n")
        XCTAssertEqual(CSV.amount(-5), "-0.05")
    }
}
