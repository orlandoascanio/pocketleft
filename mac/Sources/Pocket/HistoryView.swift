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
    @State private var choosingCategories = false
    @State private var choosingDates = false
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var historySnapshot = HistorySnapshot()
    @FocusState private var searchFocused: Bool

    private var isScoped: Bool { scope != nil }

    private var effectiveQuery: EntryQuery {
        guard var scoped = scope else { return query }
        scoped.text = query.text
        return scoped
    }

    private var hasUserSearch: Bool { !query.text.allSatisfy(\.isWhitespace) }

    private var hasActiveFilters: Bool {
        !isScoped && (query.kind != .all || !query.categories.isEmpty || query.from != nil || query.to != nil)
    }

    private var controlsVisible: Bool {
        showSearch || (!isScoped && showFilters) || hasUserSearch
    }

    private var showsMeta: Bool {
        isScoped ? hasUserSearch : !query.isEmpty
    }

    private var showsCategoryNote: Bool { effectiveQuery.categories.count != 1 }
    private var showsRunningBalance: Bool { !isScoped }

    var body: some View {
        history
            .onChange(of: store.ledger.entries, initial: true) { _, _ in
                historySnapshot = HistorySnapshot(ledger: store.ledger, query: effectiveQuery)
            }
            .onChange(of: store.ledger.currency) { _, _ in
                historySnapshot = HistorySnapshot(ledger: store.ledger, query: effectiveQuery)
            }
            .onChange(of: store.ledger.pastCurrencies) { _, _ in
                historySnapshot = HistorySnapshot(ledger: store.ledger, query: effectiveQuery)
            }
            .onChange(of: effectiveQuery) { _, value in
                historySnapshot.filter(value)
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
        let groups = historySnapshot.displayedGroups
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
                VStack(alignment: .leading, spacing: 8) {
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
                    if !isScoped && showFilters && query.categories.count > 1 {
                        selectedCategoryChips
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
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(groups, id: \.day) { day, entries in
                    let money = historyMoney(day)
                    let rows = entries.map { e in
                        let left = after[e.id] ?? 0
                        return HistoryRowModel(
                            entry: e,
                            note: [showsCategoryNote ? e.category.map(Categories.name) : nil,
                                   e.ruleID != nil ? "Scheduled payment" : nil,
                                   // In its day's own currency there's nothing to convert.
                                   e.charged != nil && e.charged?.currency != money.currency ? "counted as \(money.string(abs(historySnapshot.counted(e))))" : nil]
                                .compactMap { $0 }.joined(separator: " · "),
                            money: store.money,
                            rightNote: showsRunningBalance ? "left \(money.string(left))" : nil,
                            rightNegative: showsRunningBalance && left < 0,
                            canSaveAsPreset: store.canSaveAsPreset(e),
                            subscriptionSuggestion: store.subscriptionSuggestion(for: e)
                        )
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HistoryDayHeader(
                            day: day,
                            today: store.today,
                            yesterday: yesterday,
                            net: entries.count > 1 ? (historySnapshot.netByDay[day] ?? 0) : nil,
                            money: money
                        )
                        .equatable()
                        HistoryDayCard(
                            rows: rows,
                            onEdit: onEdit,
                            onSaveAsPreset: { store.saveAsPreset($0) },
                            onSetSubscription: { store.setSubscription($0, true) },
                            onDelete: { pendingDelete = $0 }
                        )
                    }
                }
                if shown.count > historySnapshot.displayedLimit {
                    Button("Show \(min(100, shown.count - historySnapshot.displayedLimit)) more") { historySnapshot.showMore() }
                        .buttonStyle(HistoryControlStyle())
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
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
        if let cat = scope?.singleCategory, cat != Categories.uncategorized {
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

    private var sortedSelectedCategories: [String] {
        Categories.sorted(query.categories)
    }

    private var categoryFilterTitle: String {
        switch query.categories.count {
        case 0: return "Any category"
        case 1: return Categories.name(query.categories.first)
        default: return "\(query.categories.count) categories"
        }
    }

    private var categoryNamesSummary: String {
        let names = sortedSelectedCategories.map(Categories.name)
        return names.isEmpty ? "Any category" : names.joined(separator: ", ")
    }

    private func toggleCategory(_ id: String) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
            if query.categories.contains(id) {
                query.categories.remove(id)
            } else {
                query.categories.insert(id)
            }
        }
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
        Button {
            choosingCategories.toggle()
        } label: {
            filterLabel(categoryFilterTitle, icon: "tag")
        }
            .buttonStyle(HistoryControlStyle(active: !query.categories.isEmpty)).fixedSize()
            .accessibilityLabel("Categories")
            .accessibilityValue(categoryNamesSummary)
            .help(query.categories.isEmpty ? "Filter by one or more categories" : "Showing: \(categoryNamesSummary)")
            .popover(isPresented: $choosingCategories, arrowEdge: .bottom) {
                CategoryFilterPopover(
                    selected: $query.categories,
                    onToggle: toggleCategory
                )
                .presentationBackground(Palette.surface)
            }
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

    private var selectedCategoryChips: some View {
        let selected = sortedSelectedCategories
        let hasBothOther = query.categories.contains("other") && query.categories.contains("otherin")
        return FlowRow(spacing: 6, rowSpacing: 6) {
            ForEach(selected, id: \.self) { id in
                let isUncategorized = id == Categories.uncategorized
                let isIncome = Categories.incomeIDs.contains(id)
                let tint = isUncategorized ? Palette.muted : Categories.tint(id, cents: isIncome ? 1 : -1)
                let symbol = isUncategorized ? "tag" : Categories.symbol(id, cents: isIncome ? 1 : -1)
                let label = (id == "otherin" && hasBothOther) ? "Other (in)" : Categories.name(id)
                Button {
                    toggleCategory(id)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: symbol)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Palette.muted)
                            .accessibilityHidden(true)
                    }
                    .padding(.leading, 9)
                    .padding(.trailing, 8)
                    .frame(height: 26)
                }
                .buttonStyle(CategoryChipButtonStyle())
                .accessibilityLabel("Remove \(label) filter")
                .help("Remove \(label) from filter")
            }
        }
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
            if let cat = scope?.singleCategory, !hasUserSearch {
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

private struct HistoryRowModel: Identifiable, Equatable {
    let entry: Entry
    let note: String
    let money: Money
    let rightNote: String?
    let rightNegative: Bool
    let canSaveAsPreset: Bool
    let subscriptionSuggestion: SubscriptionSuggestion?
    var id: Entry.ID { entry.id }
}

private struct HistoryDayHeader: View, Equatable {
    let day: Day
    let today: Day
    let yesterday: Day
    let net: Cents?
    let money: Money

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(day == today ? "Today" : day == yesterday ? "Yesterday"
                 : day.localDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Palette.muted)
            Spacer()
            if let net {
                Text(money.string(net, signed: true))
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(net > 0 ? Palette.accent : Palette.muted)
            }
        }
        .padding(.horizontal, 6)
    }
}

/// Isolates hover-driven divider hiding to a single multi-entry day card so scrolling never invalidates the list.
private struct HistoryDayCard: View {
    let rows: [HistoryRowModel]
    let onEdit: (EditTarget) -> Void
    let onSaveAsPreset: (Entry.ID) -> Void
    let onSetSubscription: (UUID) -> Void
    let onDelete: (Entry) -> Void

    @State private var hoveredEntryID: Entry.ID?

    var body: some View {
        let tracksDividerHover = rows.count > 1
        Card {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                HistoryEntryRow(
                    model: row,
                    onHoverChange: tracksDividerHover ? { isHovering in
                        if isHovering {
                            hoveredEntryID = row.id
                        } else if hoveredEntryID == row.id {
                            hoveredEntryID = nil
                        }
                    } : nil,
                    onEdit: onEdit,
                    onSaveAsPreset: onSaveAsPreset,
                    onSetSubscription: onSetSubscription,
                    onDelete: onDelete
                )
                .equatable()
                if index < rows.count - 1 {
                    let hidesDivider = hoveredEntryID == row.id || hoveredEntryID == rows[index + 1].id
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

private struct HistoryEntryRow: View, Equatable {
    let model: HistoryRowModel
    let onHoverChange: ((Bool) -> Void)?
    let onEdit: (EditTarget) -> Void
    let onSaveAsPreset: (Entry.ID) -> Void
    let onSetSubscription: (UUID) -> Void
    let onDelete: (Entry) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.model == rhs.model && (lhs.onHoverChange == nil) == (rhs.onHoverChange == nil)
    }

    var body: some View {
        let e = model.entry
        Button { onEdit(EditTarget(kind: .entry(e))) } label: {
            MoneyRowContent(
                category: e.category,
                title: e.label,
                note: model.note,
                cents: e.cents,
                charged: e.charged,
                rightNote: model.rightNote,
                rightNegative: model.rightNegative,
                handlesHoverBackground: false,
                money: model.money
            )
        }
        .buttonStyle(MoneyRowButtonStyle(onHoverChange: onHoverChange))
        .accessibilityHint("Open to edit this entry")
        .contextMenu {
            Button("Edit…") { onEdit(EditTarget(kind: .entry(e))) }
            if model.canSaveAsPreset {
                Button("Save as Quick-Add Button") { onSaveAsPreset(e.id) }
            }
            if let suggestion = model.subscriptionSuggestion {
                Button(suggestion.rule == nil ? "Add to Subscriptions…" : "Show in Subscriptions") {
                    if let rule = suggestion.rule { onSetSubscription(rule.id) }
                    else { onEdit(EditTarget(kind: .subscriptionFrom(suggestion))) }
                }
            }
            Divider()
            Button("Delete…", role: .destructive) { onDelete(e) }
        }
        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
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

/// Multi-select category popover for History filtering. Stays open so users can combine categories (e.g. Subscriptions + Games).
struct CategoryFilterPopover: View {
    @Binding var selected: Set<String>
    var onToggle: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Categories")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    if !selected.isEmpty {
                        Text("\(selected.count) selected")
                            .font(.caption)
                            .foregroundStyle(Palette.muted)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: 8)
                if !selected.isEmpty {
                    Button("Clear") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            selected.removeAll()
                        }
                    }
                    .buttonStyle(AccentLinkButtonStyle())
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Spending")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 2)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Categories.spending) { cat in
                        CategoryFilterOption(
                            name: cat.name,
                            iconCategory: cat.id,
                            cents: -1,
                            selected: selected.contains(cat.id),
                            action: { onToggle(cat.id) }
                        )
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Money in")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 2)
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Categories.income) { cat in
                        CategoryFilterOption(
                            name: cat.name,
                            iconCategory: cat.id,
                            cents: 1,
                            selected: selected.contains(cat.id),
                            action: { onToggle(cat.id) }
                        )
                    }
                }
            }

            Divider()

            CategoryFilterOption(
                name: "Uncategorized",
                iconCategory: nil,
                cents: -1,
                symbol: "tag",
                selected: selected.contains(Categories.uncategorized),
                action: { onToggle(Categories.uncategorized) }
            )
        }
        .padding(14)
        .frame(width: 340)
    }
}

private struct CategoryFilterOption: View {
    let name: String
    let iconCategory: String?
    let cents: Cents
    var symbol: String? = nil
    let selected: Bool
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            HStack(spacing: 7) {
                CategoryIcon(category: iconCategory, cents: cents, size: 22, symbol: symbol)
                Text(name)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.accent : Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Palette.accent)
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .background(
                shape.fill(
                    selected
                        ? Palette.accent.opacity(hovering ? 0.16 : 0.11)
                        : Color.primary.opacity(hovering ? 0.055 : 0)
                )
            )
            .overlay(
                shape.strokeBorder(
                    selected
                        ? Palette.accent.opacity(0.30)
                        : (hovering ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)) : .clear),
                    lineWidth: 1
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(CategoryOptionButtonStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(name)
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }
}

private struct CategoryOptionButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
    }
}

private struct CategoryChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Chip(configuration: configuration) }
    private struct Chip: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = Capsule()
            configuration.label
                .background {
                    shape.fill(Palette.surface)
                    shape.fill(Color.primary.opacity(configuration.isPressed ? 0.08 : hovering ? 0.04 : 0))
                }
                .overlay(
                    shape.strokeBorder(
                        colorScheme == .dark
                            ? Color.white.opacity(hovering ? 0.16 : 0.09)
                            : Color.black.opacity(hovering ? 0.14 : 0.08),
                        lineWidth: 1
                    )
                )
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

private struct FlowRow: Layout {
    var spacing: CGFloat = 6
    var rowSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + spacing + size.width > maxWidth {
                y += rowHeight + rowSpacing
                x = 0
                rowHeight = 0
            }
            if x > 0 { x += spacing }
            x += size.width
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x)
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + spacing + size.width > bounds.maxX {
                y += rowHeight + rowSpacing
                x = bounds.minX
                rowHeight = 0
            }
            if x > bounds.minX { x += spacing }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
    }
}
