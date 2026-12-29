import Foundation

/// What History shows: words to look for, money in or out, categories and a date range.
public struct EntryQuery: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case all, spending, income
        public var id: String { rawValue }
        public var name: String {
            switch self {
            case .all: "In and out"
            case .spending: "Spending"
            case .income: "Money in"
            }
        }
    }

    /// Quick date ranges, counted from today.
    public enum Period: String, CaseIterable, Identifiable, Sendable {
        case thisMonth, lastMonth, last3Months, thisYear
        public var id: String { rawValue }
        public var name: String {
            switch self {
            case .thisMonth: "This month"
            case .lastMonth: "Last month"
            case .last3Months: "Last 3 months"
            case .thisYear: "This year"
            }
        }

        public func range(today: Day) -> (from: Day, to: Day) {
            switch self {
            case .thisMonth: (today.yearMonth.first, today)
            case .lastMonth: (today.yearMonth.adding(-1).first, today.yearMonth.first.adding(days: -1))
            case .last3Months: (today.yearMonth.adding(-2).first, today)
            case .thisYear: (Day(year: today.year, month: 1, day: 1), today)
            }
        }
    }

    public var text: String
    public var kind: Kind
    /// Category keys to include (empty = any category), including `Categories.uncategorized` for entries with no category.
    public var categories: Set<String>
    public var from: Day?
    public var to: Day?

    public init(text: String = "", kind: Kind = .all, categories: Set<String> = [], from: Day? = nil, to: Day? = nil) {
        self.text = text
        self.kind = kind
        self.categories = categories
        self.from = from
        self.to = to
    }

    /// Filter by a single category (e.g. a category drill-down).
    public init(text: String = "", kind: Kind = .all, category: String?, from: Day? = nil, to: Day? = nil) {
        self.init(text: text, kind: kind, categories: category.map { [$0] } ?? [], from: from, to: to)
    }

    /// Everything in one month (what Insights links to).
    public init(category: String?, month: YearMonth?) {
        self.init(category: category, from: month?.first, to: month?.last)
    }

    /// Multiple categories in one month.
    public init(categories: Set<String>, month: YearMonth?) {
        self.init(categories: categories, from: month?.first, to: month?.last)
    }

    /// The single selected category key, or `nil` when filtering by zero or multiple categories.
    public var singleCategory: String? {
        categories.count == 1 ? categories.first : nil
    }

    public var isEmpty: Bool {
        kind == .all && categories.isEmpty && from == nil && to == nil
            && text.allSatisfy(\.isWhitespace)
    }

    /// The quick range this matches exactly, if any.
    public func period(today: Day) -> Period? {
        Period.allCases.first { let r = $0.range(today: today); return r.from == from && r.to == to }
    }

    /// The single month this covers exactly, if any.
    public var month: YearMonth? {
        guard let from, let to, from.day == 1, to == from.yearMonth.last else { return nil }
        return from.yearMonth
    }

    /// Pre-folded query state so scanning a large ledger folds and splits the search terms once.
    public struct Prepared: Sendable {
        let kind: Kind
        let categories: Set<String>
        let from: Day?
        let to: Day?
        let words: [String]

        private static let foldedCategories: [String: String] = Dictionary(
            uniqueKeysWithValues: Categories.all.map { ($0.id, EntryQuery.fold($0.name)) }
        )

        public var isEmpty: Bool { words.isEmpty && kind == .all && categories.isEmpty && from == nil && to == nil }

        public func matches(_ e: Entry) -> Bool {
            if let from, e.day < from { return false }
            if let to, e.day > to { return false }
            switch kind {
            case .all: break
            case .spending: if e.cents > 0 || e.category == Categories.start { return false }
            case .income: if e.cents <= 0 || e.category == Categories.start { return false }
            }
            if !categories.isEmpty && !categories.contains(Categories.key(e.category)) { return false }
            guard !words.isEmpty else { return true }
            let label = EntryQuery.fold(e.label)
            let catName: String? = e.category.map { Self.foldedCategories[$0] ?? EntryQuery.fold(Categories.name($0)) }
            var amount: String?
            for word in words {
                if label.contains(word) { continue }
                if let catName, catName.contains(word) { continue }
                let formatted = amount ?? {
                    let s = Money.edit(e.cents) + (e.charged.map { " " + Money.edit($0.cents) + " " + EntryQuery.fold($0.currency) } ?? "")
                    amount = s
                    return s
                }()
                if !formatted.contains(word) { return false }
            }
            return true
        }
    }

    public func prepared() -> Prepared {
        let words = text.allSatisfy(\.isWhitespace) ? [] : Self.fold(text).split(whereSeparator: \.isWhitespace).map(String.init)
        return Prepared(kind: kind, categories: categories, from: from, to: to, words: words)
    }

    private static func fold(_ s: String) -> String {
        let utf8 = s.utf8
        var hasNonASCII = false
        var hasUpperASCII = false
        for b in utf8 {
            if b >= 128 { hasNonASCII = true; break }
            if b >= 65 && b <= 90 { hasUpperASCII = true }
        }
        if !hasNonASCII {
            guard hasUpperASCII else { return s }
            return String(unsafeUninitializedCapacity: utf8.count) { buf in
                var i = 0
                for b in utf8 {
                    buf[i] = (b >= 65 && b <= 90) ? (b &+ 32) : b
                    i += 1
                }
                return i
            }
        }
        return s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Every word has to appear in the label, the category's name or the amount ("9.99").
    public func matches(_ e: Entry) -> Bool {
        prepared().matches(e)
    }
}

extension Ledger {
    /// History that matches, newest first.
    public func search(_ query: EntryQuery) -> [Entry] {
        let prepared = query.prepared()
        return prepared.isEmpty ? sortedEntries : sortedEntries.filter(prepared.matches)
    }
}

/// Entries as a spreadsheet file.
public enum CSV {
    /// Oldest first, one row per entry. Amounts are plain numbers (negative = spent) so spreadsheets can add them up.
    /// What was paid in another currency is listed in that one, with one more column for what it counts as.
    public static func entries(_ entries: [Entry], currency: String) -> String {
        let mixed = entries.contains { $0.charged != nil }
        var rows: [String] = []
        rows.reserveCapacity(entries.count + 1)
        rows.append("Date,Description,Category,Amount,Currency,Type,Scheduled" + (mixed ? ",Amount in \(currency)" : ""))
        for e in entries.sorted(by: { ($0.day, $0.created) < ($1.day, $1.created) }) {
            let type = e.category == Categories.start ? "Starting balance" : e.cents < 0 ? "Spent" : "Money in"
            let row = [e.day.iso, text(e.label), text(e.category == nil ? "" : Categories.name(e.category)),
                         amount(e.charged?.cents ?? e.cents), e.charged?.currency ?? currency, type, e.ruleID == nil ? "No" : "Yes"]
            rows.append((mixed ? row + [amount(e.cents)] : row).joined(separator: ","))
        }
        // The byte order mark tells Excel the file is UTF-8, so names with accents open correctly.
        return "\u{FEFF}" + rows.joined(separator: "\r\n") + "\r\n"
    }

    static func amount(_ cents: Cents) -> String {
        let mag = cents.magnitude
        let units = mag / 100
        let rem = mag % 100
        let prefix = cents < 0 ? "-" : ""
        return rem < 10 ? "\(prefix)\(units).0\(rem)" : "\(prefix)\(units).\(rem)"
    }

    /// Quotes a value when it needs it, and keeps spreadsheets from running text as a formula.
    static func text(_ value: String) -> String {
        var s = value
        if let first = s.first, "=+-@\t\r".contains(first) { s = "'" + s }
        guard s.contains(where: { ",\"\n\r".contains($0) }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
