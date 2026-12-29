import Foundation
import PocketCore

/// Daily exchange rates. Only asked for when something needs converting, and always the same full table,
/// so the request says nothing about which currencies someone uses, let alone their amounts.
enum ExchangeRateSource {
    typealias Loader = () async throws -> ExchangeRates

    static let url = URL(string: "https://open.er-api.com/v6/latest/USD")!
    /// The free service asks for a link wherever its rates are shown.
    static let credit = URL(string: "https://www.exchangerate-api.com")!
    /// The table changes once a day.
    static let freshFor: TimeInterval = 12 * 3600

    private struct Response: Decodable {
        let result: String
        let base_code: String
        let rates: [String: Double]
    }

    static func network(_ session: URLSession) -> Loader {
        {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try parse(data)
        }
    }

    static func parse(_ data: Data, now: Date = Date()) throws -> ExchangeRates {
        let r = try JSONDecoder().decode(Response.self, from: data)
        let rates = r.rates.filter { $0.value.isFinite && $0.value > 0 }
        guard r.result == "success", !rates.isEmpty else { throw URLError(.cannotParseResponse) }
        return ExchangeRates(base: r.base_code, rates: rates, fetched: now)
    }
}
