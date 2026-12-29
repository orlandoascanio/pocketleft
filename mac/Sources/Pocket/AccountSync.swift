import Foundation
import PocketCore
import Security

// Optional sync with a Pocket account (the web app on a phone or any computer).
// Without an account nothing leaves this Mac. With one, the account is the source of truth and this Mac
// keeps a full copy on disk: changes show instantly, wait here while offline, and go out in order.

enum AccountConfig {
    static let webURL = URL(string: "https://pocketleft.app/app/")!
    static let selfHostGuide = URL(string: "https://github.com/orlandoascanio/pocketleft/blob/main/SELF-HOSTING.md")!
    static let deviceName = "Mac · Pocket"
    /// Keep visible accounts fresh; hidden accounts can wait to reduce idle work.
    static func syncInterval(active: Bool, lowPower: Bool, failures: Int) -> TimeInterval {
        let base: TimeInterval = lowPower ? 15 * 60 : active ? 30 : 5 * 60
        return min(30 * 60, base * pow(2, Double(min(max(0, failures), 6))))
    }
}

/// Where an account lives: a Supabase project (hosted or self-hosted) with Pocket's SQL loaded.
/// Each server holds one person's Pocket.
struct Server: Codable, Equatable {
    var url: URL
    /// Publishable (anon) key: safe to ship. On its own it can only call the key-gated pocket_* functions.
    var apiKey: String

    /// The original Pocket server, used by connections made before servers were configurable.
    static let original = Server(url: URL(string: "https://upmymrrfpwnqmnaclpyt.supabase.co")!,
                                 apiKey: "sb_publishable_0QeYqlwAKI0Eit1nTB5vFw_PK1fxCaB")

    var host: String { url.host ?? url.absoluteString }

    /// Reads what someone pasted: "xyz.supabase.co" or a full https URL.
    init?(url text: String, apiKey key: String) {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if !t.contains("://") { t = "https://" + t }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t), let scheme = u.scheme, ["https", "http"].contains(scheme), u.host != nil, k.count >= 20 else { return nil }
        self.init(url: u, apiKey: k)
    }

    init(url: URL, apiKey: String) {
        self.url = url
        self.apiKey = apiKey
    }

    /// Opens the web app pointed at this server and showing this ledger's currency, with a pairing code filled in.
    func webLink(code: String?, currency: String) -> URL {
        var parts: [String] = []
        if self != .original {
            let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&=+#"))
            parts.append("server=" + (url.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""))
            parts.append("apikey=" + (apiKey.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""))
        }
        if let code { parts.append("code=" + code) }
        parts.append("currency=" + currency)
        return URL(string: AccountConfig.webURL.absoluteString + "#" + parts.joined(separator: "&"))!
    }
}

struct APIError: Error {
    let badKey: Bool
    let message: String
}

enum SyncState: Equatable {
    case syncing, ok(Date), offline, badKey
}

/// Where this Mac's access key lives. The Keychain in the app; memory in tests and previews.
struct AccountKeyStore {
    var load: () -> String?
    var save: (String?) -> Void

    static func memory(_ initial: String? = nil) -> AccountKeyStore {
        final class Box { var value: String? }
        let box = Box()
        box.value = initial
        return AccountKeyStore(load: { box.value }, save: { box.value = $0 })
    }

    static let keychain: AccountKeyStore = {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.orlandoascanio.pocket.account",
            kSecAttrAccount as String: "device-key",
        ]
        return AccountKeyStore(load: {
            var query = base
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }, save: { value in
            SecItemDelete(base as CFDictionary)
            guard let value, let data = value.data(using: .utf8) else { return }
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        })
    }()

    /// The key the older Pocket Sync app saved on this Mac, so moving over takes one click.
    static func pocketSyncKey() -> String? {
        let value = CFPreferencesCopyAppValue("key" as CFString, "com.orlandoascanio.pocket" as CFString) as? String
        return value.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A change made on this Mac that the account hasn't confirmed yet.
struct PendingOp: Codable, Identifiable, Equatable {
    var id = UUID()
    var function: String
    var arguments: Data
    var label: String
    /// The id this Mac gave a new entry, plan or button; the account answers with its own id.
    var localID: UUID?
    /// The request may or may not have arrived (a timeout, or the account refused it). Retrying could add it twice.
    var needsReview = false
    var message: String?
    /// Undo of an in-flight add waits for the server's transaction ID.
    var undoOf: UUID?
    /// What its amount is in. If the account moved to another currency meanwhile, sending it would mix the two.
    var currency: String?
}

/// Outbox and id translations, saved next to the account copy.
struct SyncJournal: Codable {
    var outbox: [PendingOp] = []
    var ids: [UUID: UUID] = [:]
    var lastSync: Date?
    /// Whether the server can keep more than one currency. nil until it says.
    var currencies: Bool?
}

struct Device: Decodable, Identifiable, Equatable {
    let id: String
    let name: String?
    let created_at: String?
    let last_seen: String?
    let this: Bool
}

struct DevicesResponse: Decodable {
    let master: Bool
    let devices: [Device]
}

/// The account's answer to pocket_state, turned into this app's ledger.
struct ServerState: Decodable {
    struct Tx: Decodable {
        let id: UUID
        let amount: Double
        let label: String
        let occurred_on: String
        let created_at: String?
        let recurring_id: UUID?
        let category: String?
        let charged_amount: Double?
        let charged_currency: String?
    }
    struct Recurring: Decodable {
        let id: UUID
        let amount: Double
        let label: String
        let cadence: String
        let active: Bool?
        let auto: Bool?
        let category: String?
        let next_on: String
        let remaining: Int?
        let subscription: Bool?
        let once: Bool?
        let charged_amount: Double?
        let charged_currency: String?
        let charged_fixed: Bool?
    }
    struct Button: Decodable {
        let id: UUID
        let label: String
        let sign: Int
        let amount: Double?
        let category: String?
    }
    let transactions: [Tx]
    let recurring: [Recurring]
    let presets: [Button]?
    let subscription_tracking: Bool?
    let currencies: Bool?
    let currency: String?
    let past_currencies: [PastCurrency]?

    static func cents(_ amount: Double) -> Cents { Int((amount * 100).rounded()) }

    private static func charge(_ amount: Double?, _ currency: String?, fixed: Bool? = nil) -> Charge? {
        guard let amount, let currency else { return nil }
        return Charge(currency: currency, cents: cents(amount), fixed: fixed == true ? true : nil)
    }

    private static let fallbackLock = NSLock()
    private static let fallbackFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let fallbackPlain = ISO8601DateFormatter()

    static func parseISO8601(_ text: String?) -> Date? {
        guard let text else { return nil }
        let utf8 = text.utf8
        let count = utf8.count
        if count >= 20 {
            var idx = utf8.startIndex
            let end = utf8.endIndex
            @inline(__always) func digit() -> Int? {
                guard idx < end else { return nil }
                let b = utf8[idx]
                guard b >= 48 && b <= 57 else { return nil }
                utf8.formIndex(after: &idx)
                return Int(b - 48)
            }
            @inline(__always) func byte(_ expected: UInt8) -> Bool {
                guard idx < end && utf8[idx] == expected else { return false }
                utf8.formIndex(after: &idx)
                return true
            }
            @inline(__always) func twoDigits() -> Int? {
                guard let a = digit(), let b = digit() else { return nil }
                return a * 10 + b
            }
            if let y0 = digit(), let y1 = digit(), let y2 = digit(), let y3 = digit(),
               byte(45), let month = twoDigits(), byte(45), let dayNum = twoDigits(),
               idx < end && (utf8[idx] == 84 || utf8[idx] == 116 || utf8[idx] == 32) {
                utf8.formIndex(after: &idx)
                guard let day = Day.validated(year: y0 * 1000 + y1 * 100 + y2 * 10 + y3, month: month, day: dayNum) else {
                    return nil
                }
                if let hour = twoDigits(), byte(58), let minute = twoDigits(), byte(58), let second = twoDigits(),
                   hour <= 23, minute <= 59, second <= 60 {
                    var fraction = 0.0
                    var validFraction = true
                    if idx < end && utf8[idx] == 46 { // '.'
                        utf8.formIndex(after: &idx)
                        var digits = 0
                        var scale = 0.1
                        while idx < end {
                            let b = utf8[idx]
                            guard b >= 48 && b <= 57 else { break }
                            if digits < 9 {
                                fraction += Double(b - 48) * scale
                                scale *= 0.1
                            }
                            digits += 1
                            utf8.formIndex(after: &idx)
                        }
                        validFraction = digits > 0
                    }
                    if validFraction && idx < end {
                        let tz = utf8[idx]
                        utf8.formIndex(after: &idx)
                        var offsetSeconds: Int?
                        if (tz == 90 || tz == 122) && idx == end { // 'Z' or 'z'
                            offsetSeconds = 0
                        } else if tz == 43 || tz == 45 { // '+' or '-'
                            let sign = tz == 43 ? 1 : -1
                            if let tzH = twoDigits(), tzH <= 23 {
                                if idx == end {
                                    offsetSeconds = sign * tzH * 3600
                                } else {
                                    if utf8[idx] == 58 { utf8.formIndex(after: &idx) }
                                    if let tzM = twoDigits(), tzM <= 59, idx == end {
                                        offsetSeconds = sign * (tzH * 3600 + tzM * 60)
                                    }
                                }
                            }
                        }
                        if let offsetSeconds {
                            let whole = day.unixDayStart + Double(hour * 3600 + minute * 60 + second - offsetSeconds)
                            return Date(timeIntervalSince1970: whole + fraction)
                        }
                    }
                }
            }
        }
        fallbackLock.lock()
        defer { fallbackLock.unlock() }
        if let d = fallbackFractional.date(from: text) { return d }
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return fallbackPlain.date(from: trimmed)
    }

    private static func date(_ text: String?) -> Date? { parseISO8601(text) }

    /// Repeating payments come as "next date + payments left", which is exactly a rule anchored at its next payment.
    /// `currency` is what this Mac uses, for an account that hasn't said.
    func ledger(currency: String) -> Ledger {
        let count = transactions.count
        let entries = transactions.enumerated().compactMap { i, t -> Entry? in
            guard let day = Day(iso: t.occurred_on) else { return nil }
            // The server lists newest first; keep that order even when two share a timestamp.
            let created = ServerState.date(t.created_at) ?? Date(timeIntervalSince1970: TimeInterval(count - i))
            return Entry(id: t.id, cents: ServerState.cents(t.amount), label: t.label, day: day,
                         category: t.category, ruleID: t.recurring_id, created: created,
                         charged: ServerState.charge(t.charged_amount, t.charged_currency))
        }
        let rules = recurring.compactMap { r -> Rule? in
            guard let cadence = Cadence(rawValue: r.cadence), let next = Day(iso: r.next_on) else { return nil }
            return Rule(id: r.id, cents: ServerState.cents(r.amount), label: r.label, cadence: cadence, anchor: next,
                        total: r.remaining, active: r.active ?? true, auto: r.auto ?? true, category: r.category,
                        subscription: r.subscription, once: r.subscription == true ? false : r.once,
                        charged: ServerState.charge(r.charged_amount, r.charged_currency, fixed: r.charged_fixed))
        }
        let buttons = (presets ?? []).map {
            Preset(id: $0.id, label: $0.label, cents: $0.amount.map(ServerState.cents), sign: $0.sign, category: $0.category)
        }
        return Ledger(currency: self.currency ?? currency, entries: entries, rules: rules, presets: buttons, pastCurrencies: past_currencies ?? [])
    }
}

struct AccountClient {
    let session: URLSession
    var server: Server

    func rpc(_ fn: String, _ args: [String: Any] = [:], key: String?) async throws -> Data {
        var req = URLRequest(url: server.url.appendingPathComponent("rest/v1/rpc/\(fn)"))
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue(server.apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body = args
        if let key { body["k"] = key }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 && fn != "pocket_setup" {
            throw APIError(badKey: false, message: "Pocket isn't set up on that server. Load Pocket's SQL first (see the self-hosting guide).")
        }
        guard (200..<300).contains(code) else {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw APIError(badKey: obj?["code"] as? String == "28000", message: obj?["message"] as? String ?? "HTTP \(code)")
        }
        return data
    }

    /// Network failures where the request certainly never left this Mac, so sending it again can't duplicate it.
    static let safeToRetry: Set<URLError.Code> = [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost]
}
