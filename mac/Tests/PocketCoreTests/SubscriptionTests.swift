import Foundation
import XCTest
@testable import PocketCore

final class SubscriptionTests: XCTestCase {
    private let today = Day(iso: "2026-11-09")!

    func testLegacyMembershipAndExplicitOverridesPreserveCategories() throws {
        let legacy = Rule(cents: -999, label: "Music", cadence: .monthly, anchor: today, category: "subscriptions")
        let data = try JSONEncoder().encode(legacy)
        XCTAssertTrue(try JSONDecoder().decode(Rule.self, from: data).isSubscription)
        var excluded = legacy
        excluded.subscription = false
        XCTAssertFalse(try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(excluded)).isSubscription)
        let included = Rule(cents: -1500, label: "Cloud", cadence: .yearly, anchor: today, category: "apps", subscription: true)
        XCTAssertTrue(included.isSubscription)
        XCTAssertEqual(included.category, "apps")
        var income = legacy; income.cents = 999
        var once = legacy; once.total = 1
        XCTAssertFalse(income.isSubscription)
        XCTAssertFalse(once.isSubscription)
    }

    func testSuggestionsComeFromPaymentsFiledUnderSubscriptions() throws {
        let day = { Day(iso: $0)! }
        let now = day("2026-12-26")
        func paid(_ label: String, _ cents: Cents, _ iso: String, rule: UUID? = nil, category: String? = "subscriptions") -> Entry {
            Entry(cents: -cents, label: label, day: day(iso), category: category, ruleID: rule)
        }
        let chat = Rule(cents: -2000, label: "CHATGPT plus", cadence: .monthly, anchor: day("2026-10-24"), posted: 3, category: "subscriptions")
        let google = Rule(cents: -999, label: "Google AI Pro", cadence: .monthly, anchor: day("2026-12-06"), posted: 1)
        let gym = Rule(cents: -3000, label: "Gym", cadence: .monthly, anchor: day("2027-01-02"), subscription: false)
        let ledger = Ledger(entries: [
            paid("ChatGPT · Sep", 2000, "2026-10-11"), paid("ChatGPT - Nov", 2000, "2026-12-01"),
            paid("Google AI Pro", 999, "2026-12-06", rule: google.id), paid("Gym", 3000, "2026-12-02"),
            paid("Spotify premium (2 months)", 699, "2026-12-02"),
            paid("Twinby", 2202, "2026-10-11"), paid("Twinby (3 Months)", 2202, "2026-12-09"),
            paid("Hosting", 500, "2026-11-20"), paid("Hosting", 500, "2026-12-20"),
            paid("Ancient", 500, "2025-10-01"), paid("Lunch", 1200, "2026-12-20", category: "food"),
        ], rules: [chat, google, gym])
        let found = ledger.subscriptionSuggestions(today: now)
        XCTAssertEqual(found.map(\.label), ["Hosting", "Twinby", "Google AI Pro", "Spotify premium"])
        XCTAssertEqual(found[0].cadence, .monthly)
        XCTAssertEqual(found[1].cadence, .quarterly)
        XCTAssertEqual(found[1].nextRenewal(cadence: .quarterly, today: now), day("2027-03-09"))
        XCTAssertEqual(found[2].rule?.id, google.id, "An existing schedule is included, never added twice")
        XCTAssertEqual(found[3].unmatchedMonths, 2)
        XCTAssertEqual(found[3].cadence, .monthly)
        XCTAssertEqual(found[3].centsPerRenewal, Int((Double(found[3].cents) / 2).rounded()))
        XCTAssertEqual(found[3].nextRenewal(cadence: .monthly, today: now), day("2027-02-02"))
        XCTAssertEqual(found[3].nextRenewal(cadence: .yearly, today: now), day("2027-12-02"))

        XCTAssertNil(ledger.subscriptionSuggestion(for: ledger.entries[0], today: now), "ChatGPT is already tracked")
        XCTAssertEqual(ledger.subscriptionSuggestion(for: ledger.entries[10], today: now)?.label, "Lunch")
    }

    func testTotalsNormalizeCadencesAndExcludePausedFinishedAndNonSubscriptions() {
        let rules = [
            Rule(cents: -100, label: "Weekly", cadence: .weekly, anchor: today, subscription: true),
            Rule(cents: -100, label: "Fortnightly", cadence: .biweekly, anchor: today, subscription: true),
            Rule(cents: -100, label: "Monthly", cadence: .monthly, anchor: today, subscription: true),
            Rule(cents: -100, label: "Quarterly", cadence: .quarterly, anchor: today, subscription: true),
            Rule(cents: -100, label: "Yearly", cadence: .yearly, anchor: today, subscription: true),
            Rule(cents: -99999, label: "Paused", cadence: .monthly, anchor: today, active: false, subscription: true),
            Rule(cents: -99999, label: "Finished", cadence: .monthly, anchor: today, posted: 2, total: 2, subscription: true),
            Rule(cents: -99999, label: "Rent", cadence: .monthly, anchor: today, category: "bills"),
        ]
        let summary = SubscriptionSummary(ledger: Ledger(rules: rules), today: today)
        XCTAssertEqual(summary.active.count, 5)
        XCTAssertEqual(summary.paused.count, 1)
        XCTAssertEqual(summary.otherRepeating.map(\.label), ["Rent"])
        XCTAssertEqual(summary.annual, 9500)
        XCTAssertEqual(summary.monthly, 792)
    }

    /// The web check expects the same numbers.
    func testRunningTotalAddsEveryRealChargeOfTheNextYear() {
        let weekly = Rule(cents: -500, label: "Weekly", cadence: .weekly, anchor: today.adding(days: 1), subscription: true)
        let monthly = Rule(cents: -1000, label: "Monthly", cadence: .monthly, anchor: today, auto: false, subscription: true)
        let yearly = Rule(cents: -9900, label: "Yearly", cadence: .yearly, anchor: Day(iso: "2027-03-31")!, subscription: true)
        let rent = Rule(cents: -90000, label: "Rent", cadence: .monthly, anchor: today, category: "bills")
        let ledger = Ledger(rules: [weekly, monthly, yearly, rent])
        let summary = SubscriptionSummary(ledger: ledger, today: today)
        let paid = summary.runningTotal()
        XCTAssertEqual(paid.count, 365)
        XCTAssertEqual(Array(paid.prefix(9)), [1000, 1500, 1500, 1500, 1500, 1500, 1500, 1500, 2000], "A charge counts from its own day")
        let renewal = today.days(until: yearly.next)
        XCTAssertEqual(paid[renewal] - paid[renewal - 1], 9900)
        XCTAssertEqual(paid.last, 52 * 500 + 12 * 1000 + 9900, "A full year costs what the header says")
        XCTAssertEqual(paid.last, summary.annual)
        XCTAssertEqual(summary.runningTotal(without: [weekly.id, yearly.id]).last, 12000)
        XCTAssertEqual(summary.occasionalCharges.map(\.day.iso), ["2027-03-31"])
        // Tuesdays: December 1, 8, 15, 22 and 29.
        let december = YearMonth(year: 2026, month: 12)
        XCTAssertEqual(summary.charges(in: december).reduce(0) { $0 + $1.cents }, 3500)
        XCTAssertEqual(summary.charges(in: december, without: [weekly.id]).map(\.label), ["Monthly"])
        XCTAssertEqual(SubscriptionSummary(ledger: Ledger(), today: today).runningTotal().last, 0)
        XCTAssertEqual(ledger.entries.count, 0, "Opening Subscriptions must never log money")
    }

    /// The web check expects the same numbers.
    func testAPlanThatEndsCostsOnlyThePaymentsLeft() {
        func watch(posted: Int = 0, total: Int?, cadence: Cadence = .monthly) -> Rule {
            Rule(cents: -5307, label: "Watch", cadence: cadence, anchor: today, posted: posted, total: total, auto: false, subscription: true)
        }
        XCTAssertEqual(watch(total: 6).cost(per: .year), 6 * 5307)
        XCTAssertEqual(watch(total: 6).cost(per: .month), 5307, "Still the whole payment each month")
        XCTAssertEqual(watch(posted: 2, total: 6).cost(per: .year), 4 * 5307)
        XCTAssertEqual(watch(total: 24).cost(per: .year), 12 * 5307)
        XCTAssertEqual(watch(total: nil).cost(per: .year), 12 * 5307)
        XCTAssertEqual(watch(total: 2, cadence: .weekly).cost(per: .month), 2 * 5307, "Never more than what's left")

        let music = Rule(cents: -1000, label: "Music", cadence: .monthly, anchor: today, auto: false, subscription: true)
        let plan = watch(total: 6)
        let summary = SubscriptionSummary(ledger: Ledger(rules: [plan, music]), today: today)
        XCTAssertEqual(summary.annual, 43842)
        XCTAssertEqual(summary.annual, summary.runningTotal().last, "The same as the year ahead")
        XCTAssertEqual(summary.monthly, 6307)
        XCTAssertEqual(summary.monthly(without: [plan.id]), 1000)
    }

    func testRenewalsAreGroupedByDateWithWhatEachOneCharges() {
        func rule(_ label: String, _ cents: Cents, _ iso: String, _ cadence: Cadence = .monthly) -> Rule {
            Rule(cents: -cents, label: label, cadence: cadence, anchor: Day(iso: iso)!, auto: false, subscription: true)
        }
        let overdue = rule("Overdue", 2000, "2026-11-07")
        let week = rule("Week", 500, "2026-11-16")
        let rules = [rule("Next year", 9900, "2027-12-01", .yearly), rule("Later", 300, "2026-11-17"), week,
                     rule("Today", 100, "2026-11-09"), overdue, rule("January", 1200, "2027-01-02", .yearly)]
        let summary = SubscriptionSummary(ledger: Ledger(rules: rules), today: today)
        XCTAssertEqual(summary.renewals.map(\.period), [
            .overdue, .nextSevenDays, .month(YearMonth(year: 2026, month: 11)),
            .month(YearMonth(year: 2027, month: 1)), .month(YearMonth(year: 2027, month: 12)),
        ])
        XCTAssertEqual(summary.renewals.map { $0.rules.map(\.label) }, [["Overdue"], ["Today", "Week"], ["Later"], ["January"], ["Next year"]])
        XCTAssertEqual(summary.renewals.map { $0.total() }, [2000, 600, 300, 1200, 9900], "The charge itself, not a monthly share")
        XCTAssertEqual(summary.renewals[1].total(without: [week.id]), 100)
        XCTAssertEqual(summary.overdue.map(\.label), ["Overdue"])
        XCTAssertTrue(SubscriptionSummary(ledger: Ledger(), today: today).renewals.isEmpty)
    }

    func testColorsTellSubscriptionsApartAndStayPutWhenOthersChange() {
        let rules = ["Netflix", "netflix", "Spotify", "iCloud+", "Adobe", "Gym", "Notion", "Domain"].enumerated().map { index, label in
            Rule(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index)")!, cents: -100, label: label, cadence: .monthly,
                 anchor: today, active: index != 5, subscription: true)
        }
        func colors(_ rules: [Rule]) -> [UUID: Int] { SubscriptionSummary(ledger: Ledger(rules: rules), today: today).colors(of: 7) }
        let all = colors(rules)
        XCTAssertEqual(Set(rules.prefix(7).compactMap { all[$0.id] }).count, 7, "The first seven never share a color")
        XCTAssertEqual(all.count, 8)
        // The web app's check expects the same numbers.
        XCTAssertEqual(rules.map { all[$0.id] }, [6, 0, 5, 4, 3, 1, 2, 2])
        var dearer = rules
        dearer[2].cents = -99999
        XCTAssertEqual(colors(dearer.reversed()), all)

        // Spotify's green looks like none of them, but iCloud's logo is blue: nothing without a logo is blue next to it.
        let mixed = SubscriptionSummary(ledger: Ledger(rules: Array(rules[2...])), today: today)
        let beside = mixed.colors(of: 7) { Brand.named($0.label) }
        XCTAssertEqual(Set(beside.keys), Set([rules[4].id, rules[5].id, rules[7].id]))
        XCTAssertFalse(beside.values.contains(0))
    }

    func testComingDaysCountEveryRepeatOnce() {
        let weekly = Rule(cents: -100, label: "Weekly", cadence: .weekly, anchor: today, auto: false, subscription: true)
        let edge = Rule(cents: -5000, label: "Edge", cadence: .yearly, anchor: today.adding(days: 30), subscription: true)
        let after = Rule(cents: -70000, label: "After", cadence: .yearly, anchor: today.adding(days: 31), subscription: true)
        let summary = SubscriptionSummary(ledger: Ledger(rules: [weekly, edge, after]), today: today)
        // Today, then 7, 14, 21 and 28 days from now.
        XCTAssertEqual(summary.charged(inNext: 30), 5500)
        XCTAssertEqual(summary.charged(inNext: 30, without: [edge.id]), 500)
    }

    func testLeavingSubscriptionsOutOnlyLowersTheTotal() {
        let music = Rule(cents: -1000, label: "Music", cadence: .monthly, anchor: today, subscription: true)
        let domain = Rule(cents: -1800, label: "Domain", cadence: .yearly, anchor: today, subscription: true)
        let summary = SubscriptionSummary(ledger: Ledger(rules: [music, domain]), today: today)
        XCTAssertEqual(summary.annual(without: []), summary.annual)
        XCTAssertEqual(summary.annual(without: [music.id]), 1800)
        XCTAssertEqual(summary.annual(without: [music.id, domain.id]), 0)
        XCTAssertEqual(domain.cost(per: .month), 150)
        XCTAssertEqual(domain.cost(per: .year), 1800)
        XCTAssertEqual(summary.byCost.map(\.label), ["Music", "Domain"])
    }

    /// The web check uses the same names.
    func testLogosMatchNames() {
        let cases: [(String, String?)] = [
            ("Netflix", "netflix"),
            ("NETFLIX Premium", "netflix"),
            ("My Netflix", "netflix"),
            ("iCloud+ 200GB", "icloud"),
            ("YouTube Premium", "youtube"),
            ("YouTube Music", "youtubemusic"),
            ("Apple Music", "applemusic"),
            ("Apple TV+", "appletv"),
            ("Apple One", "apple"),
            ("Apple pie club", nil),
            ("1Password", "1password"),
            ("Chess.com", "chessdotcom"),
            ("The New York Times", "newyorktimes"),
            ("Max", "hbomax"),
            ("Claude Max", "claude"),
            ("HBO Max", "hbomax"),
            ("Box", "box"),
            ("Box rent", nil),
            ("Notion Plus", "notion"),
            ("X Premium", "x"),
            ("Spotifý Dúo", "spotify"),
            ("Domain (Namecheap)", "namecheap"),
            ("Uber Eats", "ubereats"),
            ("Uber One", "uber"),
            ("Proton VPN", "protonvpn"),
            ("Gym", nil),
            ("", nil),
            ("Domain renewal", nil),
            ("Adobe Creative Cloud", nil),
        ]
        for (label, slug) in cases { XCTAssertEqual(Brand.named(label)?.slug, slug, label) }

        // Every alias in Brand.all must resolve cleanly through the word index.
        for brand in Brand.all {
            for alias in brand.names {
                XCTAssertEqual(Brand.named(alias)?.slug, brand.slug, "alias '\(alias)'")
            }
        }
    }

    func testTreemapFillsItsBoundsInProportionWithoutOverlap() {
        let size = CGSize(width: 700, height: 250)
        for weights in [[5.0], [6, 6, 4, 3, 2, 2, 1], [1000, 1, 1], [5, 1, 1, 4], Array(repeating: 1.0, count: 12)] {
            let frames = Treemap.layout(weights, in: size)
            let total = weights.reduce(0, +)
            XCTAssertEqual(frames.count, weights.count)
            for (index, frame) in frames.enumerated() {
                XCTAssertEqual(Double(frame.width * frame.height), 175_000 * weights[index] / total, accuracy: 0.5)
                XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains(frame))
                for other in frames[(index + 1)...] {
                    let overlap = frame.intersection(other)
                    XCTAssertTrue(overlap.isNull || overlap.width * overlap.height < 0.5)
                }
            }
        }
        XCTAssertEqual(Treemap.layout([1, 1], in: .zero), [.zero, .zero])
    }

    func testReadableTreemapFitsEveryTileWithoutReorderingSizesOrGettingTall() {
        func fits(_ size: CGSize) -> Bool { size.width >= 95 && size.height >= 56 }
        let cases: [([Double], CGFloat)] = [([5999, 1549, 1199, 299, 150], 280), ([90000, 10, 10], 220),
                                            (Array(repeating: 1, count: 40), 1300), ((0..<18).map { 9900 / Double($0 + 1) }, 520)]
        for (weights, tallest) in cases {
            for width: CGFloat in [292, 350, 520, 740] {
                let result = Treemap.readable(weights, width: width, first: 220) { fits($1) }
                XCTAssertTrue(result.frames.allSatisfy { fits($0.size) }, "\(weights.count) tiles at \(width)")
                XCTAssertLessThanOrEqual(result.height, tallest, "\(weights.count) tiles at \(width)")
                let areas = result.frames.map { $0.width * $0.height }
                for (bigger, smaller) in zip(areas, areas.dropFirst()) { XCTAssertGreaterThanOrEqual(bigger, smaller - 0.5) }
                XCTAssertEqual(areas.reduce(0, +), width * result.height, accuracy: 1)
            }
        }
        // Nothing to adjust: the shortest height and the true proportions.
        let plain = Treemap.readable([2, 1], width: 600, first: 220) { fits($1) }
        XCTAssertEqual(plain.height, 220)
        XCTAssertEqual(plain.frames, Treemap.layout([2, 1], in: CGSize(width: 600, height: 220)))
        XCTAssertTrue(Treemap.readable([], width: 600, first: 220) { fits($1) }.frames.isEmpty)
    }

    func testMembershipSurvivesOrdinaryRuleEdits() {
        let rule = Rule(cents: -999, label: "Cloud", cadence: .monthly, anchor: today.adding(days: 1), category: "apps", subscription: true)
        var ledger = Ledger(rules: [rule])
        ledger.updateRule(rule.id, cents: -1200, label: "Cloud Pro", cadence: .monthly, next: rule.next,
                          left: nil, category: "apps", auto: true, today: today)
        XCTAssertTrue(ledger.rules[0].isSubscription)
        XCTAssertEqual(ledger.rules[0].category, "apps")
        ledger.updateRule(rule.id, cents: -1200, label: "Cloud Pro", cadence: .monthly, next: rule.next,
                          left: nil, category: "apps", auto: true, today: today, subscription: false)
        XCTAssertFalse(ledger.rules[0].isSubscription)
        XCTAssertEqual(ledger.entries.count, 0)
    }

    func testLastRenewalOfFiniteSubscriptionStillAppears() {
        let last = Rule(cents: -999, label: "Last renewal", cadence: .monthly, anchor: today.adding(days: 1),
                        total: 1, subscription: true, once: false)
        let summary = SubscriptionSummary(ledger: Ledger(rules: [last]), today: today)
        XCTAssertEqual(summary.active.count, 1)
        XCTAssertEqual(summary.charges.count, 1)
    }
}
