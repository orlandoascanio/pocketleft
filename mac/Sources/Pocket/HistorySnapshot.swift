import PocketCore

/// Prepare sorting and running balances only when entries change, rather than on sync status updates.
struct HistorySnapshot {
    let entries: [Entry]
    let balanceAfter: [Entry.ID: Cents]
    private(set) var matching: [Entry]
    private(set) var netByDay: [Day: Cents] = [:]

    init(entries: [Entry] = [], query: EntryQuery = EntryQuery()) {
        self.entries = Ledger(entries: entries).sortedEntries
        var balances: [Entry.ID: Cents] = [:]
        balances.reserveCapacity(self.entries.count)
        var balance: Cents = 0
        for entry in self.entries.reversed() {
            balance += entry.cents
            balances[entry.id] = balance
        }
        balanceAfter = balances
        matching = []
        filter(query)
    }

    mutating func filter(_ query: EntryQuery) {
        let prepared = query.prepared()
        matching = prepared.isEmpty ? entries : entries.filter(prepared.matches)
        netByDay = matching.reduce(into: [:]) { $0[$1.day, default: 0] += $1.cents }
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
