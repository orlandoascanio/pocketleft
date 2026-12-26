import Foundation
import PocketCore
import XCTest

final class MoneyFormattingTests: XCTestCase {
    func testPartsSplitAnAmountAroundItsWholeUnits() {
        func parts(_ cents: Cents, _ currency: String, _ locale: String) -> [String] {
            let money = Money(currency: currency, locale: Locale(identifier: locale)), parts = money.parts(cents)
            XCTAssertEqual(parts.before + parts.whole + parts.after, money.string(cents))
            return [parts.before, parts.whole, parts.after].map { $0.replacingOccurrences(of: "\u{A0}", with: " ") }
        }
        XCTAssertEqual(parts(110352, "USD", "en_US"), ["$", "1,103", ".52"])
        XCTAssertEqual(parts(0, "USD", "en_US"), ["$", "0", ".00"])
        XCTAssertEqual(parts(110352, "EUR", "de_DE"), ["", "1.103", ",52 €"])
        XCTAssertEqual(parts(110300, "JPY", "en_US"), ["¥", "1,103", ""])
        _ = parts(110352, "EGP", "ar_EG")
    }

    func testFormattingModesDoNotChangeLaterAmounts() {
        let usd = Money(currency: "USD", locale: Locale(identifier: "en_US"))
        let yen = Money(currency: "JPY", locale: Locale(identifier: "en_US"))
        for _ in 0..<3 {
            XCTAssertEqual(usd.compact(123_450), "$1.2K")
            XCTAssertEqual(usd.compact(12_345), "$123")
            XCTAssertEqual(usd.whole(12_350), "$124")
            XCTAssertEqual(usd.string(12_345), "$123.45")
            XCTAssertEqual(usd.string(12_300, signed: true), "+$123.00")
            XCTAssertEqual(yen.string(12_345), "¥123.45")
            XCTAssertEqual(yen.string(12_300), "¥123")
            XCTAssertEqual(usd.symbol, "$")
            XCTAssertEqual(yen.symbol, "¥")
        }
    }

    func testConcurrentCurrenciesAndLocalesMatchFreshFormatters() {
        // Build independent Foundation results before concurrent use of the shared cache.
        let cases = ["en_US", "de_DE", "fr_FR"].flatMap { locale in
            ["USD", "EUR", "JPY"].map { currency -> (Money, String, String) in
                let formatter = NumberFormatter()
                formatter.numberStyle = .currency
                formatter.currencyCode = currency
                formatter.locale = Locale(identifier: locale)
                formatter.maximumFractionDigits = max(2, formatter.maximumFractionDigits)
                return (Money(currency: currency, locale: Locale(identifier: locale)),
                        formatter.string(from: NSNumber(value: -123.45))!, formatter.currencySymbol)
            }
        }
        DispatchQueue.concurrentPerform(iterations: 300) { index in
            let (money, expected, symbol) = cases[index % cases.count]
            _ = money.whole(98_765)
            _ = money.compact(9_876_543)
            XCTAssertEqual(money.string(-12_345), expected)
            XCTAssertEqual(money.symbol, symbol)
        }
    }

    func testParseSignedHandlesPositiveNegativeGroupedAndMalformedInputs() {
        XCTAssertEqual(Money.parseSigned("1,250", allowZero: true), 125_000)
        XCTAssertEqual(Money.parseSigned("1250.5", allowZero: true), 125_050)
        XCTAssertEqual(Money.parseSigned("1,250.5", allowZero: true), 125_050)
        XCTAssertEqual(Money.parseSigned("-50", allowZero: true), -5_000)
        XCTAssertEqual(Money.parseSigned("−50", allowZero: true), -5_000)
        XCTAssertEqual(Money.parseSigned("- 50.25", allowZero: true), -5_025)
        XCTAssertEqual(Money.parseSigned("-$50", allowZero: true), -5_000)
        XCTAssertEqual(Money.parseSigned("−$50", allowZero: true), -5_000)
        XCTAssertEqual(Money.parseSigned("$-50", allowZero: true), -5_000)
        XCTAssertEqual(Money.parseSigned("-1,250.5", allowZero: true), -125_050)
        XCTAssertEqual(Money.parseSigned("+1,250", allowZero: true), 125_000)
        XCTAssertEqual(Money.parseSigned("0", allowZero: true), 0)
        XCTAssertEqual(Money.parseSigned("-0", allowZero: true), 0)
        XCTAssertNil(Money.parseSigned("-0", allowZero: false))
        for invalid in ["", "-", "−", "+", "--50", "+-50", "−-50", "$$50", "$-$50", "-50-", "abc", "1,23,456"] {
            XCTAssertNil(Money.parseSigned(invalid, allowZero: true), invalid)
        }
    }
}
