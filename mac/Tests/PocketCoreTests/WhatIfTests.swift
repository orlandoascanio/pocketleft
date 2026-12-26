import XCTest
@testable import PocketCore

final class WhatIfTests: XCTestCase {
    private func day(_ s: String) -> Day { Day(iso: s)! }
    // A Monday.
    private let today = Day(iso: "2026-11-23")!

    /// Rent Thursday and pay Friday: a $200 purchase Wednesday moves the low point and what's left until payday,
    /// without changing the ledger.
    func testPurchaseCheckComparesTheForecastWithoutSavingAnything() {
        var ledger = Ledger(entries: [Entry(cents: 100_000, label: "Opening balance", day: today)])
        ledger.addRule(Rule(cents: -80_000, label: "Rent", cadence: .monthly, anchor: day("2026-11-26")), today: today)
        ledger.addRule(Rule(cents: 150_000, label: "Paycheck", cadence: .biweekly, anchor: day("2026-11-27")), today: today)
        let idea = PurchaseIdea(cents: 20_000, day: day("2026-11-25"))

        let check = ledger.checkPurchase(idea, today: today, days: 30, everyday: 0, payday: day("2026-11-27"))
        XCTAssertEqual(check.before.lowBalance, 20_000)
        XCTAssertEqual(check.after.lowBalance, 0)
        XCTAssertEqual(check.after.lowDay, day("2026-11-26"))
        XCTAssertTrue(check.lowersLowPoint)
        XCTAssertFalse(check.causesShortfall, "Zero is not below zero")
        XCTAssertEqual(check.paydayBefore?.lowBalance, 20_000)
        XCTAssertEqual(check.paydayAfter?.lowBalance, 0)
        XCTAssertEqual(ledger.rules.count, 2, "Checking doesn't plan anything")

        let bigger = PurchaseIdea(cents: 30_000, day: day("2026-11-25"))
        XCTAssertTrue(ledger.checkPurchase(bigger, today: today, days: 30, everyday: 0).causesShortfall)

        let afterPayday = PurchaseIdea(cents: 5_000, day: day("2026-11-28"))
        XCTAssertNil(ledger.checkPurchase(afterPayday, today: today, days: 30, everyday: 0, payday: day("2026-11-27")).paydayAfter,
                     "A purchase after payday doesn't change what's available before it")
    }

    func testTheRangeStretchesToCoverALaterPurchase() {
        let ledger = Ledger(entries: [Entry(cents: 10_000, label: "Opening balance", day: today)])
        let check = ledger.checkPurchase(PurchaseIdea(cents: 2_000, day: today.adding(days: 100)), today: today, days: 30, everyday: 0)
        XCTAssertEqual(check.after.end, today.adding(days: 114))
        XCTAssertEqual(check.after.endBalance, 8_000)
    }

    /// Plan can leave out overdue income, and the purchase has to be checked against the same forecast.
    func testPurchaseCheckCanLeaveOutOverdueIncome() {
        let today = Day(iso: "2026-12-26")!
        var l = Ledger()
        l.add(Entry(cents: 10_000, label: "Starting balance", day: today, category: Categories.start))
        l.addRule(Rule(cents: 50_000, label: "Client", cadence: .monthly, anchor: Day(iso: "2026-12-20")!, total: 1, auto: false), today: today)
        let idea = PurchaseIdea(cents: 20_000, day: today.adding(days: 2))
        XCTAssertFalse(l.checkPurchase(idea, today: today, days: 30, everyday: 0).causesShortfall)
        let without = l.checkPurchase(idea, today: today, days: 30, everyday: 0, includeOverdueIncome: false)
        XCTAssertTrue(without.causesShortfall)
        XCTAssertEqual(without.after.lowBalance, -10_000)
    }

    // MARK: - The answer

    /// $1,763.71, rent and small bills of $1,480.47, payday on Jan 4, and about $24 a day: the numbers someone asked about.
    private let dec26 = Day(iso: "2026-12-26")!
    private let usual = EverydaySpending(weekly: 16_660, low: 12_700, high: 23_900, history: Array(repeating: 16_660, count: 10))
    private func household(late: Bool = false) -> Ledger {
        var l = Ledger(entries: [Entry(cents: 176_371, label: "Starting balance", day: dec26, category: Categories.start)])
        l.addRule(Rule(cents: -148_047, label: "Rent", cadence: .monthly, anchor: day("2026-12-31")), today: dec26)
        l.addRule(Rule(cents: 145_000, label: "Paycheck", cadence: .biweekly, anchor: day("2027-01-04")), today: dec26)
        if late { l.addRule(Rule(cents: 45_000, label: "Client", cadence: .monthly, anchor: day("2026-12-23"), total: 1, auto: false), today: dec26) }
        return l
    }
    private func ask(_ l: Ledger, _ cents: Cents, _ on: String, days: Int = 30, cushion: Cents = 0, spending: EverydaySpending?? = nil,
                     late: Bool = true) -> PurchaseVerdict {
        let spending = spending ?? usual
        return l.purchaseVerdict(PurchaseIdea(cents: cents, day: day(on)), today: dec26, days: days, everyday: spending?.perDay ?? 0,
                                 spending: spending, payday: day("2027-01-04"), cushion: cushion, includeOverdueIncome: late)
    }

    func testTheAnswerGoesFromYesToNoAsThePriceGrows() {
        let l = household()
        XCTAssertEqual(ask(l, 500, "2026-12-26"), .yes(.untilPayday(27_824)))
        // $283.24 after rent, less $50 and eight days of $23.80. The forecast starts counting everyday spending tomorrow.
        XCTAssertEqual(ask(l, 5_000, "2026-12-26"), .tight(lowest: 4_284, on: day("2027-01-03")))
        XCTAssertEqual(ask(l, 20_000, "2026-12-28"), .spendLess(left: 8_324, usual: 21_420))
        XCTAssertEqual(ask(l, 30_000, "2026-12-28"), .missesBill(short: 1_676, on: day("2026-12-31"), bill: "Rent"))
        XCTAssertEqual(ask(l, 200_000, "2026-12-28"), .notEnough(have: 176_371, on: day("2026-12-28")))
    }

    /// $1 in February was called tight because of a low point in January.
    func testALowPointBeforeThePurchaseIsNotHeldAgainstIt() {
        for days in [30, 91, 182, 365] {
            XCTAssertEqual(ask(household(), 100, "2027-02-18", days: days), .yes(nil), "\(days) days")
        }
        var l = household()
        l.addRule(Rule(cents: -40_000, label: "Car", cadence: .monthly, anchor: day("2027-01-02"), total: 1), today: dec26)
        XCTAssertEqual(ask(l, 100, "2027-02-18"), .yes(.shortBefore(day("2027-01-02"))), "It's still worth saying")
        XCTAssertEqual(ask(l, 100, "2026-12-26"), .alreadyShort(day("2027-01-02")))
    }

    /// Someone who'd run out in the autumn can still buy a coffee today, but something big makes it come sooner.
    func testAShortfallFarAwayOnlyCountsWhenThePurchaseMovesIt() {
        let l = Ledger(entries: [Entry(cents: 600_000, label: "Starting balance", day: dec26, category: Categories.start)])
        func ask(_ cents: Cents) -> PurchaseVerdict {
            l.purchaseVerdict(PurchaseIdea(cents: cents, day: dec26), today: dec26, days: 365, everyday: 2_380, spending: usual)
        }
        let runsOut = dec26.adding(days: 600_000 / 2_380 + 1)
        XCTAssertEqual(ask(500), .yes(.shortAnyway(runsOut)))
        XCTAssertEqual(ask(200_000), .spendLessBy(dec26.adding(days: 400_000 / 2_380 + 1), insteadOf: runsOut))
    }

    func testTheAnswerCanDependOnLateIncomeOrTheCushion() {
        XCTAssertEqual(ask(household(late: true), 30_000, "2026-12-28"), .needsIncome(45_000))
        XCTAssertEqual(ask(household(late: true), 30_000, "2026-12-28", late: false), .missesBill(short: 1_676, on: day("2026-12-31"), bill: "Rent"))
        XCTAssertEqual(ask(household(late: true), 500, "2026-12-28"), .yes(.untilPayday(27_824)))
        XCTAssertEqual(ask(household(), 20_000, "2026-12-28", cushion: 10_000), .usesCushion(1_676))
    }

    func testWithoutHistoryOnlyTheBillsDecide() {
        XCTAssertEqual(ask(household(), 28_324, "2026-12-28", spending: .some(nil)), .yes(.untilPayday(0)))
        XCTAssertEqual(ask(household(), 28_325, "2026-12-28", spending: .some(nil)), .missesBill(short: 1, on: day("2026-12-31"), bill: "Rent"))
    }
}
