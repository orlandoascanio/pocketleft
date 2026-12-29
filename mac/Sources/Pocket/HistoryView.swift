import PocketCore
import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var query: EntryQuery
    /// When set (e.g. inside a category drill-down), locks kind, category, and date range to this base scope
    /// while keeping Search and CSV export scoped to it.
    var scope: EntryQuery? = nil
    var title: String = "History"
    var onEdit: (EditTarget) -> Void

    @State private var pendingDelete: Entry?
    @State private var exportMessage: String?
    @State private var choosingDates = false
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var historySnapshot = HistorySnapshot()
    @State private var historyLimit = 100
    @State private var hoveredEntryID: Entry.ID?
    @FocusState private var searchFocused: Bool

    private var isScoped: Bool { scope != nil }

    private var effectiveQuery: EntryQuery {
        guard var scoped = scope else { return query }
        scoped.text = query.text
        return scoped
    }

    private var hasUserSearch: Bool { !query.text.allSatisfy(\.isWhitespace) }

    private var hasActiveFilters: Bool {
        !isScoped && (query.kind != .all || query.category != nil || query.from != nil || query.to != nil)
    }

    private var controlsVisible: Bool {
        showSearch || (!isScoped && showFilters) || hasUserSearch
    }

    private var showsMeta: Bool {
        isScoped ? hasUserSearch : !query.isEmpty
    }

    private var showsCategoryNote: Bool { effectiveQuery.category == nil }
    private var showsRunningBalance: Bool { !isScoped }

    var body: some View {
        history
            .onChange(of: store.ledger.entries, initial: true) { _, _ in
                historySnapshot = HistorySnapshot(ledger: store.ledger, query: effectiveQuery)
                historyLimit = 100
            }
            .onChange(of: effectiveQuery) { _, value in
                historySnapshot.filter(value)
                historyLimit = 100
                exportMessage = nil
            }
            .confirmationDialog("Delete “\(pendingDelete?.label ?? "")”?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { e in
                Button("Delete", role: .destructive) { store.deleteEntry(e.id) }
            } message: { e in
                Text("\(store.string(e.cents, e.charged)) on \(e.day.localDate.formatted(date: .abbreviated, time: .omitted)). This can't be undone.")
            }
    }

    private var history: some View {
        let all = historySnapshot.entries
        let after = historySnapshot.balanceAfter
        let shown = historySnapshot.matching
        let groups = historySnapshot.grouped(limit: historyLimit)
        let yesterday = store.today.adding(days: -1)
        let hasActionableEntries = isScoped ? (!shown.isEmpty || hasUserSearch) : !all.isEmpty

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.display(17, .semibold))
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    if showsMeta {
                        Text(resultsMeta(shown))
                            .font(.callout)
                            .foregroundStyle(Palette.muted)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 8)
                if hasActionableEntries {
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
                                if showSearch && query.text.isEmpty {
                                    showSearch = false
                                    searchFocused = false
                                } else {
                                    showSearch = true
                                    DispatchQueue.main.async { searchFocused = true }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Search")
                            }
                        }
                        .buttonStyle(HistoryToolPillStyle(active: showSearch || !query.text.isEmpty))
                        .help("Search history · ⌘F")

                        if !isScoped {
                            Button {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
                                    showFilters.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "line.3.horizontal.decrease")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text("Filter")
                                    if hasActiveFilters {
                                        Circle().fill(Palette.accent).frame(width: 5, height: 5)
                                    }
                                }
                            }
                            .buttonStyle(HistoryToolPillStyle(active: showFilters || hasActiveFilters))
                            .help("Filter by activity type, category, or date range")
                        }

                        exportButton(shown)
                    }
                }
            }
            .padding(.horizontal, 4)
            .background {
                Button("Search History") {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) { showSearch = true }
                    DispatchQueue.main.async { searchFocused = true }
                }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
            }

            if hasActionableEntries && controlsVisible {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        if showSearch || !query.text.isEmpty { searchField }
                        if !isScoped && showFilters { filterMenus }
                        clearFilterButton
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if showSearch || !query.text.isEmpty {
                            HStack(spacing: 8) {
                                searchField
                                clearFilterButton
                            }
                        }
                        if !isScoped && showFilters {
                            HStack(spacing: 8) {
                                filterMenus
                                if !(showSearch || !query.text.isEmpty) { clearFilterButton }
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if let exportMessage {
                Text(exportMessage).font(.callout).foregroundStyle(Palette.muted).padding(.horizontal, 4)
            }
            if groups.isEmpty {
                let emptyMessage: String = {
                    if isScoped {
                        return hasUserSearch ? "Nothing matches “\(query.text.trimmed)”." : "No entries in this period."
                    }
                    return all.isEmpty ? "Nothing here yet. Add your first entry to get started." : "Nothing matches. Try other words or clear the filters."
                }()
                Text(emptyMessage)
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
            }
            ForEach(groups, id: \.day) { day, entries in
                let money = historyMoney(day)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(day == store.today ? "Today" : day == yesterday ? "Yesterday"
                             : day.localDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                        Spacer()
                        if entries.count > 1 {
                            let net = historySnapshot.netByDay[day] ?? 0
                            Text(money.string(net, signed: true))
                                .font(.system(size: 12.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(net > 0 ? Palette.accent : Palette.muted)
                        }
                    }
                    .padding(.horizontal, 6)
                    Card {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, e in
                            let left = after[e.id] ?? 0
                            Button { onEdit(EditTarget(kind: .entry(e))) } label: {
                                MoneyRow(
                                    category: e.category,
                                    title: e.label,
                                    note: [showsCategoryNote ? e.category.map(Categories.name) : nil,
                                           e.ruleID != nil ? "Scheduled payment" : nil,
                                           // In its day's own currency there's nothing to convert.
                                           e.charged != nil && e.charged?.currency != money.currency ? "counted as \(money.string(abs(historySnapshot.counted(e))))" : nil]
                                        .compactMap { $0 }.joined(separator: " · "),
                                    cents: e.cents,
                                    charged: e.charged,
                                    rightNote: showsRunningBalance ? "left \(money.string(left))" : nil,
                                    rightNegative: showsRunningBalance && left < 0,
                                    handlesHoverBackground: false
                                )
                            }
                            .buttonStyle(MoneyRowButtonStyle(onHoverChange: { isHovering in
                                if isHovering {
                                    hoveredEntryID = e.id
                                } else if hoveredEntryID == e.id {
                                    hoveredEntryID = nil
                                }
                            }))
                            .accessibilityHint("Open to edit this entry")
                            .contextMenu {
                                Button("Edit…") { onEdit(EditTarget(kind: .entry(e))) }
                                if store.canSaveAsPreset(e) {
                                    Button("Save as Quick-Add Button") { store.saveAsPreset(e.id) }
                                }
                                if let suggestion = store.ledger.subscriptionSuggestion(for: e, today: store.today) {
                                    Button(suggestion.rule == nil ? "Add to Subscriptions…" : "Show in Subscriptions") {
                                        if let rule = suggestion.rule { store.setSubscription(rule.id, true) }
                                        else { onEdit(EditTarget(kind: .subscriptionFrom(suggestion))) }
                                    }
                                }
                                Divider()
                                Button("Delete…", role: .destructive) { pendingDelete = e }
                            }
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                            if index < entries.count - 1 {
                                let hidesDivider = hoveredEntryID == e.id || hoveredEntryID == entries[index + 1].id
                                Rectangle()
                                    .fill(Palette.line)
                                    .frame(height: 1)
                                    .padding(.leading, 53)
                                    .padding(.trailing, 10)
                                    .opacity(hidesDivider ? 0 : 1)
                            }
                        }
                    }
                }
            }
            if shown.count > historyLimit {
                Button("Show \(min(100, shown.count - historyLimit)) more") { historyLimit += 100 }
                    .buttonStyle(HistoryControlStyle())
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.ledger.entries.count)
    }

    private func historyMoney(_ day: Day) -> Money {
        store.ledger.pastCurrencies.isEmpty ? store.money : historySnapshot.money(on: day)
    }

    private func resultsMeta(_ shown: [Entry]) -> String {
        let net = historySnapshot.net
        let sum = (net.estimated ? "≈ " : "") + (store.ledger.pastCurrencies.isEmpty ? store.money : Money(currency: net.currency)).string(net.cents, signed: true)
        return "\(shown.count) \(shown.count == 1 ? "entry" : "entries") · \(sum)"
    }

    private var searchPlaceholder: String {
        if let cat = scope?.category, cat != Categories.uncategorized {
            return "Search \(Categories.name(cat))"
        }
        return "Search history"
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.muted)
            TextField(
                "",
                text: $query.text,
                prompt: Text(searchPlaceholder).foregroundStyle(Palette.placeholder)
            )
            .font(.system(size: 13))
            .foregroundStyle(Palette.ink)
            .textFieldStyle(.plain)
            .focused($searchFocused)
            .onExitCommand { query.text = ""; searchFocused = false }
            if !query.text.isEmpty {
                Button { query.text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain).foregroundStyle(Palette.muted)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(minWidth: 180, minHeight: 34)
        .modifier(SurfaceElevationModifier(
            radius: 9,
            borderColor: searchFocused ? Palette.accent.opacity(0.78) : nil,
            borderWidth: searchFocused ? 1.25 : 1,
            focusRingColor: searchFocused ? Palette.accent : nil
        ))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: searchFocused)
        .help("Search labels, categories and amounts · ⌘F")
    }

    private var periodTitle: String {
        if query.from == nil && query.to == nil { return "Any time" }
        if let p = query.period(today: store.today) { return p.name }
        if let m = query.month { return m.first.localDate.formatted(.dateTime.month(.wide).year()) }
        let d = { (day: Day?) in day?.localDate.formatted(.dateTime.month(.abbreviated).day()) ?? "…" }
        return "\(d(query.from)) – \(d(query.to))"
    }

    @ViewBuilder
    private var filterMenus: some View {
        Menu {
            Picker("Show", selection: $query.kind) {
                ForEach(EntryQuery.Kind.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            filterLabel(query.kind == .all ? "All activity" : query.kind.name, icon: "arrow.up.arrow.down")
        }
            .menuStyle(.button).menuIndicator(.hidden)
            .buttonStyle(HistoryControlStyle(active: query.kind != .all)).fixedSize()
            .accessibilityLabel("Activity type")
            .accessibilityValue(query.kind.name)
            .help("Show spending, money in, or both")
        Menu {
            Picker("Category", selection: $query.category) {
                Text("Any category").tag(String?.none)
                Section("Spending") { ForEach(Categories.spending) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) } }
                Section("Money in") { ForEach(Categories.income) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) } }
                Text("Uncategorized").tag(Optional(Categories.uncategorized))
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            filterLabel(query.category.map(Categories.name) ?? "Any category", icon: "tag")
        }
            .menuStyle(.button).menuIndicator(.hidden)
            .buttonStyle(HistoryControlStyle(active: query.category != nil)).fixedSize()
            .accessibilityLabel("Category")
            .accessibilityValue(query.category.map(Categories.name) ?? "Any category")
            .help("Show one category")
        Menu {
            Button("Any time") { query.from = nil; query.to = nil }
            Divider()
            ForEach(EntryQuery.Period.allCases) { p in
                Button(p.name) { (query.from, query.to) = p.range(today: store.today) }
            }
            Divider()
            Button("Choose Dates…") { choosingDates = true }
        } label: { filterLabel(periodTitle, icon: "calendar") }
            .menuStyle(.button).menuIndicator(.hidden)
            .buttonStyle(HistoryControlStyle(active: query.from != nil || query.to != nil)).fixedSize()
            .accessibilityLabel("Date range")
            .accessibilityValue(periodTitle)
            .help("Show a date range")
            .popover(isPresented: $choosingDates, arrowEdge: .bottom) { datesPopover }
    }

    private func filterLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .accessibilityHidden(true)
            Text(title)
            Image(systemName: "chevron.down")
                .font(.system(size: 8.5, weight: .bold))
                .opacity(0.6)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var clearFilterButton: some View {
        if isScoped {
            if hasUserSearch {
                Button("Clear") { query.text = "" }
                    .buttonStyle(AccentLinkButtonStyle())
                    .fixedSize()
                    .help("Clear the search")
            }
        } else if !query.isEmpty {
            Button("Clear") { query = EntryQuery() }
                .buttonStyle(AccentLinkButtonStyle())
                .fixedSize()
                .help("Clear the search and all History filters")
        }
    }

    private func exportButton(_ shown: [Entry]) -> some View {
        let exportName: String = {
            if let cat = scope?.category, !hasUserSearch {
                return "Pocket \(Categories.name(cat)) \(store.today.iso)"
            }
            return "Pocket \(effectiveQuery.isEmpty ? "" : "search ")\(store.today.iso)"
        }()
        return Button {
            exportMessage = saveCSV(store, entries: shown, name: exportName)
        } label: {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 11.5, weight: .semibold))
        }
        .buttonStyle(HistoryToolPillStyle(active: false))
        .help(effectiveQuery.isEmpty ? "Export History as CSV" : "Export these \(shown.count) entries as CSV")
        .accessibilityLabel("Export as CSV")
        .disabled(shown.isEmpty)
        .opacity(shown.isEmpty ? 0.45 : 1)
    }

    private var datesPopover: some View {
        let from = Binding(get: { (query.from ?? store.today.yearMonth.first).localDate },
                           set: { query.from = Day($0); if let to = query.to, to < query.from! { query.to = query.from } })
        let to = Binding(get: { (query.to ?? store.today).localDate },
                         set: { query.to = Day($0); if let f = query.from, f > query.to! { query.from = query.to } })
        return Form {
            DatePicker("From", selection: from, displayedComponents: .date)
            DatePicker("To", selection: to, displayedComponents: .date)
        }
        .padding(16)
        .frame(width: 260)
        .onAppear {
            if query.from == nil { query.from = store.today.yearMonth.first }
            if query.to == nil { query.to = store.today }
        }
    }
}

private struct HistoryToolPillStyle: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, active: active) }
    private struct Label: View {
        let configuration: Configuration
        let active: Bool
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? Palette.accent : (hover ? Palette.ink : Palette.muted))
                .padding(.horizontal, 9)
                .frame(height: 27)
                .background(shape.fill(active ? Palette.accent.opacity(hover ? 0.14 : 0.10) : Color.primary.opacity(configuration.isPressed ? 0.10 : hover ? 0.07 : 0.045)))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

private struct HistoryControlStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        Control(configuration: configuration, active: active)
    }

    private struct Control: View {
        let configuration: Configuration
        let active: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? Palette.accent : Palette.ink)
                .padding(.leading, 9)
                .padding(.trailing, 8)
                .frame(minHeight: 34)
                .background {
                    shape.fill(active ? Palette.accent.opacity(hovering ? 0.14 : 0.09) : Palette.surface)
                    if !active {
                        shape.fill(Color.primary.opacity(configuration.isPressed ? 0.08 : hovering ? 0.035 : 0))
                    } else if configuration.isPressed {
                        shape.fill(Palette.accent.opacity(0.08))
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        active ? Palette.accent.opacity(0.24)
                            : (colorScheme == .dark ? Color.white.opacity(hovering ? 0.14 : 0.09) : Color.black.opacity(hovering ? 0.12 : 0.07)),
                        lineWidth: 1
                    )
                )
                .shadow(color: (colorScheme == .dark || active) ? .clear : .black.opacity(0.04), radius: 2, y: 1)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}
