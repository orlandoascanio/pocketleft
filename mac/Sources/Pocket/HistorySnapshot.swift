import PocketCore

/// Prepare sorting and running balances only when entries change, rather than on sync status updates.
struct HistorySnapshot {
    let entries: [Entry]
    let balanceAfter: [Entry.ID: Cents]
    private(set) var matching: [Entry]
    private(set) var netByDay: [Day: Cents] = [:]
    private(set) var displayedLimit: Int = 100
    private(set) var displayedGroups: [(day: Day, entries: [Entry])] = []
    /// What the matching entries add up to. An estimate when they span a change of currency.
    private(set) var net: (cents: Cents, currency: String, estimated: Bool) = (0, "USD", false)
    private let ledger: Ledger
    /// Entries from before a change of currency, in the currency of their day. Empty when there's only been one.
    private let amounts: [Entry.ID: Cents]

    init(entries: [Entry] = [], query: EntryQuery = EntryQuery()) { self.init(ledger: Ledger(entries: entries), query: query) }

    init(ledger: Ledger, query: EntryQuery) {
        self.ledger = ledger
        entries = ledger.sortedEntries
        var balances: [Entry.ID: Cents] = [:]
        balances.reserveCapacity(entries.count)
        var balance: Cents = 0
        for entry in entries.reversed() {
            balance += entry.cents
            balances[entry.id] = balance
        }
        // Each earlier stretch adds up in its own currency.
        var amounts: [Entry.ID: Cents] = [:]
        var from: Day?
        for past in ledger.pastCurrencies {
            var balance: Cents = 0
            for entry in ledger.expressed(asOf: past.until.adding(days: -1)).sortedEntries.reversed() where entry.day < past.until {
                balance += entry.cents
                if let from, entry.day < from { continue }
                amounts[entry.id] = entry.cents
                balances[entry.id] = balance
            }
            from = past.until
        }
        self.amounts = amounts
        balanceAfter = balances
        matching = []
        filter(query)
    }

    /// What it counts for in the currency of its day.
    func counted(_ entry: Entry) -> Cents { amounts[entry.id] ?? entry.cents }

    func money(on day: Day) -> Money { Money(currency: ledger.currency(on: day)) }

    mutating func filter(_ query: EntryQuery) {
        let prepared = query.prepared()
        matching = prepared.isEmpty ? entries : entries.filter(prepared.matches)
        netByDay = matching.reduce(into: [:]) { $0[$1.day, default: 0] += amounts[$1.id] ?? $1.cents }
        let currencies = amounts.isEmpty ? [] : Set(matching.map { ledger.currency(on: $0.day) })
        if let only = currencies.first, currencies.count == 1 {
            net = (netByDay.values.reduce(0, +), only, false)
        } else {
            net = (matching.reduce(0) { $0 + $1.cents }, ledger.currency, currencies.count > 1)
        }
        displayedLimit = 100
        displayedGroups = grouped(limit: displayedLimit)
    }

    mutating func showMore(by count: Int = 100) {
        displayedLimit += count
        displayedGroups = grouped(limit: displayedLimit)
    }

    /// Groups the already newest-first `matching` prefix by day in a single linear pass.
    func grouped(limit: Int) -> [(day: Day, entries: [Entry])] {
        var groups: [(day: Day, entries: [Entry])] = []
        for entry in matching.prefix(limit) {
            if let last = groups.indices.last, groups[last].day == entry.day {
                groups[last].entries.append(entry)
            } else {
                groups.append((entry.day, [entry]))
            }
        }
        return groups
    }
}
