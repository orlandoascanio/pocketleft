import AppKit
import PocketCore
import SwiftUI

private struct NewEntryActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var newEntryAction: (() -> Void)? {
        get { self[NewEntryActionKey.self] }
        set { self[NewEntryActionKey.self] = newValue }
    }
}

struct EditTarget: Identifiable {
    /// An existing entry or plan, or a new entry (optionally carrying what was typed in the menu).
    enum Kind { case entry(Entry), rule(Rule), new(EntryDraft?), subscription(Rule?), subscriptionFrom(SubscriptionSuggestion) }
    let kind: Kind
    let id = UUID()
}

extension Projection.Runway {
    func text(_ range: Int) -> (lead: String, strong: String) {
        let d = { (day: Day) in day.localDate.formatted(.dateTime.month(.abbreviated).day()) }
        switch self {
        case .backAboveOnce(let label): return ("Back above zero once", "\(label) pays")
        case .backAboveOn(let day): return ("Back above zero on", d(day))
        case .belowForWholeRange: return ("Below zero for the next", rangeName(range))
        case .runsOut(let day): return ("Runs out on", d(day))
        case .lastsPast(let day): return ("Lasts past", d(day))
        }
    }
}

func rangeName(_ days: Int) -> String {
    switch days {
    case ...31: "month"
    case ...92: "3 months"
    case ...183: "6 months"
    default: "year"
    }
}

/// "About 7 months of money at your usual pace."
func monthsLeftText(_ months: Double) -> String {
    let pace = "of money at your usual pace"
    if months < 1 { return "Less than a month \(pace)" }
    if months < 24 { let n = Int(months.rounded()); return "About \(n) month\(n == 1 ? "" : "s") \(pace)" }
    return "About \(Int(months / 12)) years \(pace)"
}

struct RunwayLine: View {
    var runway: Projection.Runway
    var range = 91
    var body: some View {
        let t = runway.text(range)
        HStack(spacing: 5) {
            Image(systemName: runway.warn ? "chart.line.downtrend.xyaxis" : "chart.line.uptrend.xyaxis")
                .foregroundStyle(.secondary)
            Text(t.lead)
            Text(t.strong).fontWeight(.semibold).foregroundStyle(runway.warn ? Palette.negative : Color.primary)
        }
    }
}

struct MainWindow: View {
    @EnvironmentObject var store: Store
    @State private var section: AppSection = .overview
    @StateObject private var editor = EditorState()
    @State private var editTarget: EditTarget?
    @State private var query = EntryQuery()
    @State private var waitingExpanded = false
    @State private var scrollTarget: String?
    @State private var hoveredSection: AppSection?
    @FocusState private var focusedSection: AppSection?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 4) {
                    ForEach([AppSection.overview, .plan, .subscriptions, .insights]) { s in
                        sidebarRow(s)
                    }
                }
                sidebarRow(.settings)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.bg)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sidebar")
            .focusSection()
            .onMoveCommand { direction in
                let step: Int
                switch direction {
                case .up: step = -1
                case .down: step = 1
                default: return
                }
                let sections = AppSection.allCases
                guard let current = sections.firstIndex(of: focusedSection ?? section),
                      sections.indices.contains(current + step) else { return }
                section = sections[current + step]
                focusedSection = section
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            Group {
                if store.loadError != nil && section != .settings {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Your balance is unavailable").font(.title2.weight(.semibold))
                        SaveFailureView()
                        Button("Open Settings to Restore a Backup") { section = .settings }
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                switch section {
                case .overview: OverviewView(editor: editor, query: $query, waitingExpanded: $waitingExpanded, scrollTarget: $scrollTarget, onEdit: { editTarget = $0 })
                case .plan: PlanView(onEdit: { editTarget = $0 })
                case .subscriptions: SubscriptionsView(onEdit: { editTarget = $0 })
                case .insights: InsightsView(onEdit: { editTarget = $0 })
                case .settings: SettingsView()
                }
                }
            }
            .background(Palette.bg)
            .tint(Palette.accent)
            .navigationTitle(section.title)
        }
        .tint(Palette.accent)
        .toolbarBackground(Palette.bg, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbar {
            if section != .subscriptions {
                Button(action: newEntry) { Label("New Entry", systemImage: "plus") }
                    .help("New entry with date, category and repeat · ⌘N")
                    .disabled(store.loadError != nil)
            }
        }
        .focusedSceneValue(\.newEntryAction, store.loadError == nil ? newEntry : nil)
        .sheet(item: $editTarget) { EditSheet(target: $0) }
        .onAppear {
            editor.store = store
            updateDockIcon(windowVisible: true)
            NSApp.activate(ignoringOtherApps: true)
            handle(store.windowRequest)
        }
        .onDisappear { updateDockIcon(windowVisible: false) }
        .onChange(of: store.hideDockIcon) { _, _ in updateDockIcon(windowVisible: true) }
        .onChange(of: store.windowRequest) { _, r in handle(r) }
        // Focus entering the sidebar lands on the selected page, as in a native sidebar, and navigation
        // from the menu, a link or Categories moves it along with the selection.
        .onChange(of: focusedSection) { old, new in
            if old == nil, let new, new != section { focusedSection = section }
        }
        .onChange(of: section) { _, s in if focusedSection != nil { focusedSection = s } }
    }

    private func updateDockIcon(windowVisible: Bool) {
        guard let app = NSApp else { return }
        let policy = store.dockActivationPolicy(mainWindowVisible: windowVisible)
        guard app.activationPolicy() != policy else { return }
        let mainWindow = (app.keyWindow is NSPanel) ? nil : app.keyWindow
        app.setActivationPolicy(policy)
        if windowVisible, let mainWindow {
            DispatchQueue.main.async {
                app.activate(ignoringOtherApps: true)
                mainWindow.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func newEntry() {
        editTarget = EditTarget(kind: .new(nil))
    }

    private func sidebarRow(_ item: AppSection) -> some View {
        let selected = section == item
        let foreground = selected ? (colorScheme == .dark ? Color.black : Color.white)
                                  : (colorScheme == .dark ? Color.white : Color.black)
        return Button {
            section = item
            focusedSection = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbol).font(.system(size: 15, weight: .medium)).frame(width: 20)
                    .symbolRenderingMode(.monochrome).foregroundStyle(foreground)
                Text(item.title).font(.system(size: 14, weight: selected ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(foreground)
                Spacer(minLength: 4)
                if item == .overview && !store.waiting.isEmpty {
                    Text("\(store.waiting.count)")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(foreground.opacity(selected ? 0.16 : 0.08), in: Capsule())
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(foreground)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Palette.accent : hoveredSection == item ? Color.primary.opacity(0.05) : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable()
        .focusEffectDisabled()
        .focused($focusedSection, equals: item)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Palette.accent, lineWidth: focusedSection == item ? 2 : 0)
            .padding(-3))
        .onHover { hoveredSection = $0 ? item : nil }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func handle(_ r: WindowRequest?) {
        guard let r else { return }
        store.windowRequest = nil
        switch r {
        case .section(let s): section = s
        case .newEntry(let draft):
            editTarget = EditTarget(kind: .new(draft))
        case .firstEntry:
            section = .overview
            query = EntryQuery()
            scrollTarget = "entry"
            DispatchQueue.main.async {
                editor.reset()
                editor.focusAmount += 1
            }
        case .quickAdd(let preset):
            section = .overview
            scrollTarget = "entry"
            // After the switch, so the Overview's amount field exists to take focus.
            DispatchQueue.main.async { editor.start(from: preset) }
        case .waiting:
            section = .overview
            waitingExpanded = true
            scrollTarget = "waiting"
        case .history:
            section = .overview
            query = EntryQuery()
            scrollTarget = "history"
        case .editEntry(let id):
            if let e = store.ledger.entries.first(where: { $0.id == id }) { editTarget = EditTarget(kind: .entry(e)) }
        case .editRule(let id):
            if let rule = store.ledger.rules.first(where: { $0.id == id }) { editTarget = EditTarget(kind: .rule(rule)) }
        }
    }
}

struct EditSheet: View {
    let target: EditTarget
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = EditorState()

    var body: some View {
        if case let .subscription(rule) = target.kind {
            SubscriptionEditor(state: state, existing: rule)
        } else if case let .subscriptionFrom(suggestion) = target.kind {
            SubscriptionEditor(state: state, existing: nil, suggestion: suggestion)
        } else {
            entrySheet
        }
    }

    private var entrySheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            SaveFailureView().padding(.horizontal, 20).padding(.top, 16)
            EntryEditor(state: state, onClose: { dismiss() })
        }
            .frame(width: 440)
            .fixedSize(horizontal: false, vertical: true)
            .tint(Palette.accent)
            .onAppear {
                state.store = store
                switch target.kind {
                case .entry(let e): state.load(e)
                case .rule(let r): state.load(r)
                case .new(let draft?): state.load(draft)
                case .new(nil): state.showDetails = true; state.focusAmount += 1
                case .subscription, .subscriptionFrom: break
                }
            }
            .onChange(of: state.saved) { _, _ in dismiss() }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @EnvironmentObject var store: Store
    let editor: EditorState
    @Binding var query: EntryQuery
    @Binding var waitingExpanded: Bool
    @Binding var scrollTarget: String?
    var onEdit: (EditTarget) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    hero
                    if store.saveError != nil { SaveFailureView() }
                    OverviewComposerSection(editor: editor, onEdit: onEdit)
                        .frame(maxWidth: 520, alignment: .leading)
                        .id("entry")
                    if store.showSharePrompt { SharePromptView().frame(maxWidth: 520, alignment: .leading) }
                    if !store.waiting.isEmpty { waiting.id("waiting") }
                    HistoryView(query: $query, onEdit: onEdit).id("history")
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 32).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo(target, anchor: .top) }
                scrollTarget = nil
            }
            .onAppear {
                if let target = scrollTarget { proxy.scrollTo(target, anchor: .top); scrollTarget = nil }
            }
        }

    }

    private var hero: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Money left").font(.title3).foregroundStyle(.secondary)
                Text(store.loadError == nil ? store.money.string(store.balance) : "—")
                    .font(.display(60, .bold)).tracking(-1.2)
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .accessibilityLabel("Money left")
                    .accessibilityValue(store.loadError == nil ? store.money.string(store.balance) : "Unavailable until your saved data can be opened")
                    .contentTransition(.numericText(value: Double(store.balance)))
                    .foregroundStyle(store.balance < 0 ? Palette.negative : Color.primary)
                    .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0), value: store.balance)
                if store.loadError == nil {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { balanceContext }
                        VStack(alignment: .leading, spacing: 6) { balanceContext }
                    }
                    .padding(.top, 2)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 12)
            PocketStage(width: 96)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var balanceContext: some View {
        Text("\(store.money.string(store.spentThisMonth)) spent this month")
            .foregroundStyle(.secondary).monospacedDigit().fixedSize()
        if let runway = store.runway {
            Button { store.windowRequest = .section(.plan) } label: {
                HStack(spacing: 4) {
                    RunwayLine(runway: runway, range: store.range)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Plan to see the forecast")
        }
    }

    /// Money that was due and needs a "Got it" or a "Skip". A long list shows the oldest few first.
    private var waiting: some View {
        let all = store.waiting
        let shown = waitingExpanded ? all : Array(all.prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Waiting for you", meta: all.count == 1 ? "Did it arrive?" : "\(all.count) payments")
            ForEach(shown) { WaitingCard(occurrence: $0) }
            if all.count > 3 {
                Button(waitingExpanded ? "Show less" : "Show all \(all.count)") {
                    withAnimation(reduceMotion ? nil : .snappy) { waitingExpanded.toggle() }
                }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
        }
        .padding(.top, 6)
    }
}

/// Isolates composer keystroke updates from Overview's hero, waiting list, and history views.
private struct OverviewComposerSection: View {
    @EnvironmentObject var store: Store
    @ObservedObject var editor: EditorState
    var onEdit: (EditTarget) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.hasRecordedEntries {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keep your balance current").font(.headline)
                    Text("Add an expense or money you received. Your balance updates when you save.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !store.ledger.presets.isEmpty { QuickBar(onAsk: { editor.start(from: $0) }) }
            Composer(state: editor, amountSize: 30, showSaveTitle: !store.hasRecordedEntries, onMore: {
                let draft = editor.draft
                editor.reset()
                onEdit(EditTarget(kind: .new(draft)))
            })
            if let error = editor.error {
                Text(error).font(.callout).foregroundStyle(Palette.negative).padding(.horizontal, 4)
            }
            if store.receipt != nil { EntryReceiptView { store.windowRequest = $0 }.padding(.horizontal, 4) }
        }
    }
}

/// A payment that was due but hasn't been confirmed. "Got it" (or "Paid") asks what actually
/// happened, prefilled with what was expected; "Skip" drops this one.
struct WaitingCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let occurrence: Occurrence
    var compact = false
    @State private var confirming = false
    @State private var amount = ""
    @State private var date = Date()
    @State private var error: String?
    @FocusState private var amountFocused: Bool

    init(occurrence: Occurrence, compact: Bool = false, initiallyExpanded: Bool = false, initialError: String? = nil) {
        self.occurrence = occurrence
        self.compact = compact
        _confirming = State(initialValue: initiallyExpanded)
        _error = State(initialValue: initialError)
    }

    private var income: Bool { occurrence.cents > 0 }
    private var confirmTitle: String { income ? "Got it" : "Paid" }

    private var due: String {
        let d = occurrence.day.localDate.formatted(.dateTime.month(.abbreviated).day())
        if occurrence.day == store.today { return "Due today" }
        return "Was due \(d)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                CategoryIcon(category: occurrence.category, cents: occurrence.cents, size: 32,
                             symbol: occurrence.category == nil ? "clock" : nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(occurrence.label).fontWeight(.medium).lineLimit(2)
                    Text(due).font(.caption).foregroundStyle(.secondary)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                Text(store.money.string(occurrence.cents, signed: true))
                    .fontWeight(.medium).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                    .foregroundStyle(income ? Palette.accent : Color.primary)
                if !confirming {
                    Button("Skip", action: skip)
                        .help("Skip this payment. It won't count.")
                        .accessibilityLabel("Skip \(occurrence.label)")
                    Button(confirmTitle) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { confirming = true } }
                        .buttonStyle(.borderedProminent)
                        .help(income ? "Log it with the amount and date it actually arrived" : "Log it with the amount and date you actually paid")
                        .accessibilityLabel("\(confirmTitle): \(occurrence.label)")
                }
            }
            if confirming {
                HStack(spacing: 8) {
                    Text(income ? "Arrived" : "Paid").foregroundStyle(.secondary)
                    TextField("Amount", text: $amount, prompt: Text(store.money.placeholder))
                        .textFieldStyle(.roundedBorder).frame(width: 110).monospacedDigit()
                        .focused($amountFocused)
                        .amountInput($amount)
                        .accessibilityLabel(income ? "Amount that arrived" : "Amount paid")
                        .onSubmit(confirm)
                    Text("on").foregroundStyle(.secondary)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                        .labelsHidden().accessibilityLabel(income ? "Date it arrived" : "Date paid")
                    Spacer(minLength: 4)
                    Button("Cancel") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { confirming = false }
                        error = nil
                    }
                    Button("Log It", action: confirm).buttonStyle(.borderedProminent)
                }
                .controlSize(.regular)
                .transition(.opacity)
                .onAppear { amountFocused = true }
            }
            if let error { Text(error).font(.caption).foregroundStyle(Palette.negative) }
        }
        .padding(compact ? 10 : 12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line))
        .accessibilityElement(children: .contain)
        .onAppear { amount = Money.edit(occurrence.cents) }
    }

    private func skip() {
        if !store.skip(occurrence) { error = "Couldn't skip this payment. Try again." }
    }

    private func confirm() {
        guard let cents = Money.parse(amount) else {
            error = "Enter the actual amount, like 9.99."
            return
        }
        guard store.settle(occurrence, cents: occurrence.cents < 0 ? -cents : cents, on: Day(date)) else {
            error = "Couldn't save this payment. Try again."
            return
        }
        error = nil
    }
}
