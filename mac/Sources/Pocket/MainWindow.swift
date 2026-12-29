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
    @State private var composerOpen = false
    @State private var scrollTarget: String?
    @State private var hoveredSection: AppSection?
    @State private var insightsNewEntryDraft: EntryDraft?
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
                            .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                switch section {
                case .overview: OverviewView(editor: editor, query: $query, waitingExpanded: $waitingExpanded, composerOpen: $composerOpen, scrollTarget: $scrollTarget, onEdit: { editTarget = $0 })
                case .plan: PlanView(onEdit: { editTarget = $0 })
                case .subscriptions: SubscriptionsView(onEdit: { editTarget = $0 })
                case .insights: InsightsView(onEdit: { editTarget = $0 }, onContextDraftChange: { insightsNewEntryDraft = $0 })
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
            if section == .overview {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) {
                        composerOpen.toggle()
                    }
                    if composerOpen {
                        scrollTarget = "entry"
                        DispatchQueue.main.async { editor.focusAmount += 1 }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: composerOpen ? "xmark" : "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text(composerOpen ? "Close" : "Add")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(composerOpen ? Palette.ink : Palette.onAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(composerOpen ? Color.primary.opacity(0.08) : Palette.accent)
                    )
                }
                .buttonStyle(PressStyle())
                .help(composerOpen ? "Hide quick entry" : "Add spending or money in · ⌘N")
                .disabled(store.loadError != nil)
            } else if section != .subscriptions {
                Button(action: newEntry) { Label("New Entry", systemImage: "plus") }
                    .help(newEntryHelpText)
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
        .onChange(of: section) { _, s in
            if focusedSection != nil { focusedSection = s }
            if s != .insights { insightsNewEntryDraft = nil }
        }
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

    private var newEntryHelpText: String {
        if section == .insights, let category = insightsNewEntryDraft?.category {
            return "New \(Categories.name(category)) entry · ⌘N"
        }
        return "New entry with date, category and repeat · ⌘N"
    }

    private func newEntry() {
        let draft = section == .insights ? insightsNewEntryDraft : nil
        editTarget = EditTarget(kind: .new(draft))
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
            composerOpen = true
            scrollTarget = "entry"
            DispatchQueue.main.async {
                editor.reset()
                editor.focusAmount += 1
            }
        case .quickAdd(let preset):
            section = .overview
            composerOpen = true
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
            if store.saveError != nil { SaveFailureView().padding(.horizontal, 20).padding(.top, 16) }
            EntryEditor(state: state, onClose: { dismiss() })
        }
            .sheetSurface(width: 440)
            .onAppear {
                state.store = store
                state.closesOnSave = true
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
    @Binding var composerOpen: Bool
    @Binding var scrollTarget: String?
    var onEdit: (EditTarget) -> Void

    @State private var isWide = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showComposer: Bool { composerOpen || !store.hasRecordedEntries }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 16) {
                        hero
                        if store.saveError != nil { SaveFailureView() }
                        if showComposer {
                            OverviewComposerSection(editor: editor, onEdit: onEdit)
                                .id("entry")
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if store.receipt != nil && !showComposer {
                            EntryReceiptView { store.windowRequest = $0 }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if store.loadError == nil {
                            OverviewBentoGrid(
                                wide: isWide,
                                onOpenPlan: { store.windowRequest = .section(.plan) },
                                onOpenCategories: { store.windowRequest = .section(.insights) }
                            )
                        }
                        if store.showSharePrompt { SharePromptView() }
                    }
                    if !store.waiting.isEmpty { waiting.id("waiting") }
                    HistoryView(query: $query, title: "Recent activity", onEdit: onEdit).id("history")
                }
                .frame(maxWidth: 760)
                .onGeometryChange(for: Bool.self) { $0.size.width >= 580 } action: { if isWide != $0 { isWide = $0 } }
                .padding(.horizontal, 32).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: showComposer)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: store.receipt?.text)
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
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Money left")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.muted)
                if store.loadError == nil {
                    store.money.quietCents(
                        store.balance,
                        size: 52,
                        weight: .bold,
                        color: store.balance < 0 ? Palette.negative : Palette.ink,
                        quiet: store.balance < 0 ? Palette.negative.opacity(0.75) : Palette.muted
                    )
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.45)
                    .accessibilityLabel("Money left")
                    .accessibilityValue(store.money.string(store.balance))
                    .contentTransition(.numericText(value: Double(store.balance)))
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1), value: store.balance)
                } else {
                    Text("—")
                        .font(.display(52, .bold))
                        .foregroundStyle(Palette.muted)
                        .accessibilityLabel("Money left")
                        .accessibilityValue("Unavailable until your saved data can be opened")
                }
                if store.loadError == nil {
                    heroVerdict
                        .padding(.top, 4)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 12)
            PocketStage(width: 92)
                .zIndex(1)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var heroVerdict: some View {
        if let runway = store.runway {
            HeroRunwayButton(runway: runway, range: store.range) {
                store.windowRequest = .section(.plan)
            }
        } else {
            Text(store.hasRecordedEntries ? "\(store.money.string(store.spentThisMonth)) spent this month" : "Add an expense or income to start tracking.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.muted)
                .monospacedDigit()
        }
    }

    /// Money that was due and needs a "Got it" or a "Skip". A long list shows the oldest few first.
    private var waiting: some View {
        let all = store.waiting
        let shown = waitingExpanded ? all : Array(all.prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Waiting for you", meta: all.count == 1 ? "Did it arrive?" : "\(all.count) payments")
            ForEach(shown) { WaitingCard(occurrence: $0) }
            if all.count > 3 {
                Button(waitingExpanded ? "Show less" : "Show all \(all.count)") {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { waitingExpanded.toggle() }
                }
                .buttonStyle(AccentLinkButtonStyle())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
        }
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
                VStack(alignment: .leading, spacing: 3) {
                    Text("Keep your balance current").font(.headline).foregroundStyle(Palette.ink)
                    Text("Add an expense or money you received. Your balance updates when you save.")
                        .font(.callout).foregroundStyle(Palette.muted)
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
                Text(error).font(.callout.weight(.medium)).foregroundStyle(Palette.negative).padding(.horizontal, 4)
            }
            if store.receipt != nil { EntryReceiptView { store.windowRequest = $0 } }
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
    @State private var amount: String
    @State private var date = Date()
    @State private var error: String?
    @FocusState private var amountFocused: Bool

    init(occurrence: Occurrence, compact: Bool = false, initiallyExpanded: Bool = false, initialError: String? = nil) {
        self.occurrence = occurrence
        self.compact = compact
        _confirming = State(initialValue: initiallyExpanded)
        _error = State(initialValue: initialError)
        _amount = State(initialValue: Money.edit(occurrence.cents))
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
                    Text(occurrence.label)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(due)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                waitingAmountText
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                if !confirming {
                    HStack(spacing: 6) {
                        Button("Skip", action: skip)
                            .buttonStyle(WaitingActionButtonStyle(prominent: false))
                            .help("Skip this payment. It won't count.")
                            .accessibilityLabel("Skip \(occurrence.label)")
                        Button(confirmTitle) {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1)) { confirming = true }
                        }
                        .buttonStyle(WaitingActionButtonStyle(prominent: true))
                        .help(income ? "Log it with the amount and date it actually arrived" : "Log it with the amount and date you actually paid")
                        .accessibilityLabel("\(confirmTitle): \(occurrence.label)")
                    }
                }
            }
            if confirming {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { actual; Spacer(minLength: 8); finish }
                    VStack(alignment: .leading, spacing: 8) { actual; finish.frame(maxWidth: .infinity, alignment: .trailing) }
                }
                .transition(.opacity)
                .onAppear { amountFocused = true }
            }
            if let error { Text(error).font(.caption).foregroundStyle(Palette.negative) }
        }
        .padding(compact ? 10 : 12)
        .modifier(SurfaceElevationModifier(radius: 14))
        .accessibilityElement(children: .contain)
        .onChange(of: amount) { error = nil }
    }

    /// What happened, as a sentence: "Arrived, $100.00, Today".
    private var actual: some View {
        HStack(spacing: 8) {
            Text(income ? "Arrived" : "Paid").foregroundStyle(Palette.muted)
            HStack(spacing: 3) {
                Text(store.money.symbol).foregroundStyle(Palette.muted).accessibilityHidden(true)
                TextField("Amount", text: $amount, prompt: Text(store.money.placeholder).foregroundStyle(Palette.placeholder))
                    .labelsHidden().fontWeight(.medium).monospacedDigit()
                    .focused($amountFocused)
                    .amountInput($amount)
                    .accessibilityLabel(income ? "Amount that arrived" : "Amount paid")
                    .onSubmit(confirm)
            }
            .sheetField(focused: amountFocused, invalid: error != nil)
            .frame(width: 104)
            DayButton(title: income ? "Date it arrived" : "Date paid", date: $date, to: Date())
        }
        .font(.system(size: 13))
        .fixedSize()
    }

    private var finish: some View {
        HStack(spacing: 6) {
            Button("Cancel") {
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1)) { confirming = false }
                error = nil
            }
            .buttonStyle(WaitingActionButtonStyle(prominent: false))
            .keyboardShortcut(.cancelAction)
            Button("Log It", action: confirm)
                .buttonStyle(WaitingActionButtonStyle(prominent: true))
        }
        .fixedSize()
    }

    private var waitingAmountText: Text {
        let color = income ? Palette.accent : Palette.ink
        let quiet = income ? Palette.accentMuted : Palette.muted
        let charged = occurrence.charged
        let base = (charged.map { Money(currency: $0.currency) } ?? store.money).quietCents(charged?.cents ?? occurrence.cents, size: 13.5, weight: .semibold, color: color, quiet: quiet, smallCents: false)
        guard income else { return base }
        return Text("\(Text("+").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(quiet))\(base)")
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

private struct WaitingActionButtonStyle: ButtonStyle {
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, prominent: prominent) }
    private struct Label: View {
        let configuration: Configuration
        let prominent: Bool
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            configuration.label
                .font(.system(size: 12.5, weight: prominent ? .semibold : .medium))
                .foregroundStyle(prominent ? Palette.onAccent : Palette.ink)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background {
                    shape.fill(prominent ? Palette.accent : Color.primary.opacity(0.06))
                    shape.fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.06 : 0))
                }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Interactive runway chip under the Overview hero balance that opens Plan.
private struct HeroRunwayButton: View {
    let runway: Projection.Runway
    let range: Int
    var action: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = runway.text(range)
        let tone = runway.warn ? Palette.negative : Palette.accent
        let lead = runway.warn ? "At your usual pace, \(words.lead.lowercased())" : words.lead

        Button(action: action) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text(lead)
                        .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                    Text(words.strong)
                        .fontWeight(.semibold)
                        .foregroundStyle(tone)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(tone.opacity(hovering ? 0.95 : 0.65))
                    .offset(x: hovering && !reduceMotion ? 1.5 : 0)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 13))
            .lineLimit(1)
        }
        .buttonStyle(HeroRunwayButtonStyle(tone: tone, hovering: hovering))
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
        .help("Open Plan to see the full forecast")
        .accessibilityHint("Opens Plan to see the full forecast")
    }
}

private struct HeroRunwayButtonStyle: ButtonStyle {
    let tone: Color
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, tone: tone, hovering: hovering)
    }

    private struct Pill: View {
        let configuration: Configuration
        let tone: Color
        let hovering: Bool
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let pressed = configuration.isPressed
            let tintOpacity: Double = colorScheme == .dark
                ? (pressed ? 0.22 : hovering ? 0.16 : 0.10)
                : (pressed ? 0.14 : hovering ? 0.095 : 0.045)
            let borderOpacity: Double = contrast == .increased
                ? (hovering || pressed ? 0.65 : 0.50)
                : colorScheme == .dark
                    ? (pressed ? 0.48 : hovering ? 0.42 : 0.26)
                    : (pressed ? 0.42 : hovering ? 0.36 : 0.22)

            configuration.label
                .padding(.leading, 10)
                .padding(.trailing, 8)
                .padding(.vertical, 5)
                .background {
                    shape.fill(Palette.surface)
                    shape.fill(tone.opacity(tintOpacity))
                }
                .overlay(shape.strokeBorder(tone.opacity(borderOpacity), lineWidth: 1))
                .shadow(
                    color: colorScheme == .dark ? .clear : .black.opacity(pressed ? 0.02 : hovering ? 0.07 : 0.04),
                    radius: pressed ? 0.5 : hovering ? 3 : 1.5,
                    y: pressed ? 0 : 1
                )
                .contentShape(shape)
                .scaleEffect(pressed && !reduceMotion ? 0.975 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: pressed)
        }
    }
}
