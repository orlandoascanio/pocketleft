import AppKit
import PocketCore
import SwiftUI

enum Frequency: String, CaseIterable, Identifiable {
    case once, weekly, biweekly, monthly, quarterly, yearly
    var id: String { rawValue }
    var cadence: Cadence? { Cadence(rawValue: rawValue) }
    var name: String {
        switch self {
        case .once: "Once"
        case .biweekly: "2 weeks"
        case .quarterly: "3 months"
        default: cadence!.name
        }
    }
    /// For a menu, where there's room: "Every 3 months".
    var longName: String { cadence?.name ?? name }
}

struct EntryDraft: Equatable {
    var spent: Bool
    var amount: String
    var label: String
    var category: String?
}

/// Form state for adding or editing an entry or a repeating payment.
@MainActor
final class EditorState: ObservableObject {
    enum Mode: Equatable {
        case new
        case entry(Entry)
        case rule(Rule)
    }

    @Published var mode: Mode = .new
    @Published var spent = true {
        didSet {
            let allowed = (spent ? Categories.spending : Categories.income).map(\.id)
            if let c = category, c != Categories.start, !allowed.contains(c) { category = nil }
            if mode == .new && !confirmTouched { confirm = !spent }
            if !spent && installments { installments = false }
        }
    }
    @Published var frequency: Frequency = .once {
        didSet {
            // The suggested renewal follows the billing cycle until someone picks a date.
            guard let suggestion, let suggestedDate, date == suggestedDate, frequency != oldValue, let cadence = frequency.cadence, let store else { return }
            date = suggestion.nextRenewal(cadence: cadence, today: store.today).localDate
            self.suggestedDate = date
        }
    }
    /// One purchase paid off in a set number of payments. Uses `frequency` and `times`, like anything else that repeats.
    @Published var installments = false {
        didSet {
            guard installments != oldValue else { return }
            frequency = installments ? .monthly : .once
            times = ""
        }
    }
    @Published var amount = "" {
        didSet {
            if let sign = amount.first, sign == "+" || sign == "-" || sign == "−" {
                let rest = String(amount.dropFirst())
                if !rest.hasPrefix("+") && !rest.hasPrefix("-") && !rest.hasPrefix("−") {
                    amount = rest
                    if !subscriptionOnly { spent = sign != "+" }
                }
            }
            if error != nil { error = nil }
            if amount != oldValue { recount() }
        }
    }
    /// What it's paid in, when that isn't the ledger's own currency.
    @Published private(set) var currency: String?
    /// What `amount` comes to in the ledger's currency. Only used with `currency`.
    @Published private(set) var counted = ""
    /// `counted` was typed, not converted.
    @Published private(set) var countedByHand = false
    @Published private(set) var rate: Double?
    @Published private(set) var lookingUpRate = false
    @Published var label = "" {
        didSet {
            if error != nil { error = nil }
            guard !categoryTouched, mode == .new, let store else { return }
            if let c = store.ledger.guessCategory(for: label, income: !spent) { category = c }
        }
    }
    @Published var category: String?
    @Published var subscription: Bool?
    @Published var categoryTouched = false
    @Published var date = Date()
    @Published var dateTouched = false
    @Published var times = "" {
        didSet { if error != nil { error = nil } }
    }
    @Published var confirm = false
    @Published var confirmTouched = false
    /// A one-time payment that is already due but hasn't arrived (or hasn't been paid) yet.
    @Published var awaiting = false
    @Published var savePreset = false
    @Published var error: String?
    @Published var saved = 0
    @Published var focusAmount = 0
    @Published var showDetails = false

    weak var store: Store?
    /// A sheet closes after it saves. Emptying the form first would show a blank "New entry" while it slides away.
    var closesOnSave = false
    private var subscriptionOnly = false
    /// The past payment a new subscription is being filled in from.
    private(set) var suggestion: SubscriptionSuggestion?
    private var suggestedDate: Date?

    var day: Day { Day(date) }
    var isFuture: Bool { day > Day.today }
    /// "Still waiting for it": saved as a payment that waits in Overview from today on.
    var waitsNow: Bool { mode == .new && frequency == .once && !isFuture && awaiting }
    var isPlanned: Bool { frequency != .once || isFuture || waitsNow }
    var editingEntry: Bool { if case .entry = mode { return true } else { return false } }
    var editingRule: Rule? { if case .rule(let r) = mode { return r } else { return nil } }

    var shownCurrency: String { currency ?? store?.ledger.currency ?? "USD" }
    /// The amount in the ledger's currency.
    private var homeCents: Cents? { currency == nil ? Money.parse(amount) : Money.parse(counted) }

    func pick(currency code: String) {
        guard let store else { return }
        let picked = code == store.ledger.currency ? nil : code
        guard picked != currency else { return }
        currency = picked
        error = nil
        useTodaysRate()
    }

    func useTodaysRate() {
        countedByHand = false
        rate = todaysRate
        recount()
        guard let store, let code = currency else { return }
        lookingUpRate = rate == nil
        Task {
            await store.refreshRates()
            guard currency == code else { return }
            lookingUpRate = false
            guard !countedByHand, let fresh = todaysRate, fresh != rate else { return }
            rate = fresh
            recount()
        }
    }

    private var todaysRate: Double? {
        guard let store, let currency else { return nil }
        return store.rates?.rate(from: currency, to: store.ledger.currency)
    }

    /// Someone typed what it came to. Changing the amount afterwards keeps that proportion.
    func count(as text: String) {
        guard text != counted else { return }
        counted = text
        countedByHand = true
        error = nil
        if let paid = Money.parse(amount), let home = Money.parse(text) { rate = Double(home) / Double(paid) }
    }

    private func recount() {
        guard currency != nil, let store else { return }
        guard let paid = Money.parse(amount), let rate else {
            if !countedByHand { counted = "" }
            return
        }
        counted = Money.edit(Exchange.convert(paid, rate: rate, to: store.ledger.currency))
    }

    private func load(_ charged: Charge?, cents: Cents) {
        amount = Money.edit(charged?.cents ?? cents)
        guard let charged, charged.cents != 0 else { return }
        currency = charged.currency
        rate = abs(Double(cents) / Double(charged.cents))
        counted = Money.edit(cents)
        countedByHand = charged.fixed == true
    }

    /// `signed` is the sign the amount is saved with.
    private func charge(spent: Bool, repeating: Bool) -> Charge? {
        guard let currency, let paid = Money.parse(amount) else { return nil }
        return Charge(currency: currency, cents: spent ? -paid : paid, fixed: repeating && countedByHand ? true : nil)
    }

    private var renewalCount: Int? { Int(times.trimmed) }
    private var hasValidRenewalCount: Bool {
        frequency == .once || times.trimmed.isEmpty || (1...1_000_000).contains(renewalCount ?? 0)
    }

    static let installmentCounts = 2...360
    /// How many installments, once it's a number that makes sense.
    var installmentCount: Int? { renewalCount.flatMap { Self.installmentCounts.contains($0) ? $0 : nil } }

    /// Something bought once, in a new entry or in History. A payment a schedule logged already has its schedule.
    var canPayInInstallments: Bool {
        guard spent, !subscriptionOnly else { return false }
        switch mode {
        case .new: return installments || frequency == .once
        case .entry(let e): return e.ruleID == nil && e.category != Categories.start
        case .rule: return false
        }
    }

    /// What the installments add up to, when they end, and which are due by now. nil until the form says enough.
    var installmentPlan: (total: Cents, last: Day, due: Int)? {
        guard installments, let count = installmentCount, let cadence = frequency.cadence, let cents = Money.parse(amount) else { return nil }
        let today = store?.today ?? .today
        let due = (0..<count).prefix { cadence.step(from: day, $0) <= today }.count
        return (cents * count, cadence.step(from: day, count - 1), due)
    }

    /// Preview just this schedule using the same posting rules as a save.
    var subscriptionChargesOnSave: [Entry] {
        guard subscriptionOnly, let store, day <= store.today, let cadence = frequency.cadence,
              !label.trimmed.isEmpty, let cents = homeCents, hasValidRenewalCount else { return [] }

        var preview = Ledger()
        if let original = editingRule {
            guard original.auto,
                  let current = store.ledger.rules.first(where: { $0.id == original.id }), current.active else { return [] }
            preview.rules.append(current)
            preview.updateRule(current.id, cents: -cents, label: label, cadence: cadence, next: day,
                               left: renewalCount, category: category, auto: original.auto, today: store.today,
                               charged: charge(spent: true, repeating: true))
        } else {
            preview.addRule(Rule(cents: -cents, label: label, cadence: cadence, anchor: day, total: renewalCount,
                                 category: category, subscription: true, once: false,
                                 charged: charge(spent: true, repeating: true)), today: store.today)
        }
        // Store also processes due charges after the rule mutation.
        preview.postDue(today: store.today)
        return preview.entries
    }

    func reset() {
        suggestion = nil
        suggestedDate = nil
        subscriptionOnly = false
        installments = false
        mode = .new
        spent = true
        frequency = .once
        currency = nil
        counted = ""
        countedByHand = false
        rate = nil
        lookingUpRate = false
        amount = ""
        label = ""
        category = nil
        subscription = nil
        categoryTouched = false
        date = Date()
        dateTouched = false
        times = ""
        confirm = false
        confirmTouched = false
        awaiting = false
        savePreset = false
        error = nil
        showDetails = false
    }

    func load(_ e: Entry) {
        reset()
        showDetails = true
        mode = .entry(e)
        spent = e.cents < 0
        load(e.charged, cents: e.cents)
        label = e.label
        category = e.category
        categoryTouched = true
        date = e.day.localDate
    }

    func load(_ r: Rule) {
        reset()
        showDetails = true
        mode = .rule(r)
        spent = r.cents < 0
        frequency = r.isOnce ? .once : Frequency(rawValue: r.cadence.rawValue) ?? .monthly
        load(r.charged, cents: r.cents)
        label = r.label
        category = r.category
        categoryTouched = true
        date = r.next.localDate
        times = r.isOnce ? "" : r.remaining.map(String.init) ?? ""
        confirm = !r.auto
        confirmTouched = true
        subscription = r.subscription
    }

    func startSubscription(_ existing: Rule? = nil) {
        if let existing {
            load(existing)
        } else {
            reset()
            frequency = .monthly
            category = "subscriptions"
            subscription = true
        }
        subscriptionOnly = true
        categoryTouched = true
        showDetails = true
        focusAmount += 1
    }

    /// Fill the form from a payment already in History. It starts at the next renewal, so that payment isn't logged again.
    func startSubscription(from suggestion: SubscriptionSuggestion, today: Day) {
        startSubscription()
        label = suggestion.label
        load(suggestion.chargedPerRenewal, cents: suggestion.centsPerRenewal)
        category = suggestion.category ?? "subscriptions"
        frequency = Frequency(rawValue: suggestion.cadence.rawValue) ?? .monthly
        date = suggestion.nextRenewal(cadence: suggestion.cadence, today: today).localDate
        self.suggestion = suggestion
        suggestedDate = date
    }

    /// Fill the form from a quick-add button that asks for the amount each time.
    func start(from p: Preset) {
        reset()
        spent = p.sign < 0
        label = p.label
        category = p.category
        categoryTouched = true
        focusAmount += 1
    }

    var draft: EntryDraft { EntryDraft(spent: spent, amount: amount, label: label, category: category) }

    func load(_ draft: EntryDraft) {
        reset()
        spent = draft.spent
        amount = draft.amount
        label = draft.label
        category = draft.category
        categoryTouched = draft.category != nil
        showDetails = true
        focusAmount += 1
    }

    /// Filed under Subscriptions, installments would show up there as one. They end, so they don't belong.
    private var installmentMembership: Bool? { category == "subscriptions" ? false : nil }

    @discardableResult
    func save() -> Bool {
        // Return pressed again while the sheet slides away must not save twice.
        guard let store, !(closesOnSave && saved > 0) else { return false }
        let startingBalance = editingEntry && category == Categories.start
        guard let entered = Money.parse(amount, allowZero: startingBalance) else { error = "Enter an amount, like 9.99"; return false }
        guard let cents = currency == nil || entered == 0 ? entered : homeCents else {
            error = "Enter what it comes to in \(store.ledger.currency)."
            return false
        }
        let l = label.trimmed
        guard !l.isEmpty else {
            error = subscriptionOnly ? "Enter the subscription name." : "Say what it was"
            return false
        }
        let count = renewalCount
        if installments && installmentCount == nil {
            error = "Enter how many payments in all, from \(Self.installmentCounts.lowerBound) to \(Self.installmentCounts.upperBound)."
            return false
        }
        if !hasValidRenewalCount {
            error = "Enter between 1 and 1,000,000 payments, or leave it empty."
            return false
        }
        let signed = spent ? -cents : cents
        let charged = charge(spent: spent, repeating: isPlanned || installments || editingRule != nil)
        let success: Bool
        switch mode {
        case .entry(let e) where installments:
            success = store.payInInstallments(e.id, Rule(cents: signed, label: l, cadence: frequency.cadence ?? .monthly, anchor: day,
                                                         total: count, category: category, subscription: installmentMembership, charged: charged))
        case .entry(var e):
            e.cents = signed
            e.charged = charged
            e.label = l
            e.day = day
            e.category = category
            success = store.updateEntry(e)
        case .rule(let r):
            let membership = subscriptionOnly && category != r.category ? true : subscription
            success = store.updateRule(r.id, cents: signed, label: l, cadence: frequency.cadence ?? .monthly, next: day,
                             left: frequency == .once ? 1 : count, category: category, auto: subscriptionOnly ? r.auto : !confirm,
                             subscription: spent && frequency != .once ? membership : (r.subscription == nil ? nil : false),
                             once: frequency == .once, charged: charged)
        case .new:
            if isPlanned {
                // A one-time entry in the future is a rule with a single payment, so it counts on its day.
                success = store.addRule(Rule(cents: signed, label: l, cadence: frequency.cadence ?? .monthly, anchor: day,
                                   total: frequency == .once ? 1 : count, auto: subscriptionOnly || (!waitsNow && !confirm),
                                   category: category,
                                   subscription: installments ? installmentMembership : spent && frequency != .once ? subscription : nil,
                                   once: subscriptionOnly ? false : nil, charged: charged))
            } else {
                let preset = savePreset ? Preset(label: l, cents: cents, sign: spent ? -1 : 1, category: category) : nil
                success = store.addEntry(cents: signed, label: l, day: day, category: category, preset: preset, charged: charged) != nil
            }
        }
        guard success else {
            error = "Couldn't save. Your entry is still here; try again."
            return false
        }
        saved += 1
        guard !closesOnSave else { return true }
        reset()
        focusAmount += 1
        return true
    }
}

/// A new entry or payment, or an existing one: how much and what for, then when, then the choices most people leave alone.
struct EntryEditor: View {
    @EnvironmentObject var store: Store
    @ObservedObject var state: EditorState
    var onClose: (() -> Void)? = nil

    @State private var amountFocused = false
    @FocusState private var labelFocused: Bool
    @State private var confirmDelete = false
    @State private var bodyHeight: CGFloat = 380
    /// The form fills in as the sheet opens, which shouldn't play as a change.
    @State private var opened = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var spring: Animation? { reduceMotion || !opened ? nil : .spring(response: 0.28, dampingFraction: 1) }
    private var allowsZero: Bool { state.editingEntry && state.category == Categories.start }
    private var scrolls: Bool { bodyHeight > maximumBodyHeight }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title, accessory: {
                QuietSwitch(label: "Type", options: [("Spent", "Spent", true), ("Got money", "Got money", false)],
                            selection: $state.spent, optionWidth: 84)
            })
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)

            ScrollView {
                fields
                    .padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 18)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(bodyHeight, maximumBodyHeight))

            if scrolls { Rectangle().fill(Palette.line).frame(height: 1) }
            VStack(spacing: 12) {
                if let error = state.error {
                    SheetError(text: error).accessibilityLabel("Couldn't save. \(error)")
                }
                footer
            }
            .padding(.horizontal, 20).padding(.top, scrolls ? 14 : 0).padding(.bottom, 18)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.bg)
        .confirmationDialog(deleteQuestion, isPresented: $confirmDelete) {
            Button(deleteTitle, role: .destructive) { performDelete() }
        } message: { Text(deleteMessage) }
        .onChange(of: state.focusAmount) { _, _ in amountFocused = true }
        .onAppear {
            state.store = store
            if state.mode == .new { amountFocused = true }
            DispatchQueue.main.async { opened = true }
        }
    }

    private var maximumBodyHeight: CGFloat {
        max(240, min(500, (NSScreen.main?.visibleFrame.height ?? 780) - 220))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if state.mode != .new {
                Button("\(deleteTitle)…", role: .destructive) { confirmDelete = true }
                    .buttonStyle(SettingsButtonStyle(tone: .destructive, large: true))
                if let rule = state.editingRule, !rule.isOnce {
                    Button(rule.active ? "Pause" : "Resume") {
                        if store.setActive(rule.id, !rule.active) { onClose?() }
                    }
                }
            }
            Spacer(minLength: 0)
            Button("Cancel") { onClose?() }.keyboardShortcut(.cancelAction)
            Button(buttonTitle, action: save)
                .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                .keyboardShortcut(.defaultAction)
                .disabled(Money.parse(state.amount, allowZero: allowsZero) == nil)
        }
        .buttonStyle(SettingsButtonStyle(large: true))
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 12) {
            amountCard
            SheetCard {
                SheetCategoryRow(income: !state.spent, category: state.category) {
                    state.category = $0
                    state.categoryTouched = true
                }
                SettingsDivider(inset: 14)
                SheetDayRow(title: dateCaption, date: $state.date)
                if !state.editingEntry && !state.installments {
                    SettingsDivider(inset: 14)
                    SheetFrequencyRow(title: "Repeat", frequency: $state.frequency)
                    if state.frequency != .once {
                        SettingsDivider(inset: 14)
                        SheetCountRow(title: state.editingRule != nil ? "Payments left" : "Number of payments", count: $state.times)
                            .transition(.opacity)
                    }
                }
            }
            if state.canPayInInstallments { installments.transition(.opacity) }
            if !state.editingEntry { choices }
        }
        .animation(spring, value: state.installments)
        .animation(spring, value: state.canPayInInstallments)
        .animation(spring, value: state.frequency == .once)
        .animation(spring, value: state.isPlanned)
    }

    /// The same shape as quick entry in Overview: a large amount, then what it was for.
    private var amountCard: some View {
        let invalid = state.error != nil
        let focused = amountFocused || labelFocused
        return VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(Money(currency: state.shownCurrency).symbol)
                    .font(.system(size: 25, weight: .semibold, design: .rounded))
                    .foregroundStyle(state.spent ? Palette.muted : Palette.accent)
                    .accessibilityHidden(true)
                AmountField(text: $state.amount, focused: $amountFocused, size: 32, placeholder: store.money.placeholder,
                            textColor: NSColor(state.spent ? Palette.ink : Palette.accent), showFocusRing: false) {
                    if state.label.trimmed.isEmpty { labelFocused = true } else { save() }
                }
                .frame(height: 42)
                AmountCurrencyMenu(state: state)
            }
            .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 7)
            if state.currency != nil {
                Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 14)
                CountsAsRow(state: state)
            }
            Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 14)
            TextField("Description", text: $state.label, prompt: Text(placeholder).foregroundStyle(Palette.placeholder))
                .labelsHidden().textFieldStyle(.plain).font(.system(size: 14))
                .focused($labelFocused)
                .onSubmit(save)
                .padding(.horizontal, 14).padding(.vertical, 11)
        }
        .modifier(SurfaceElevationModifier(
            radius: 14,
            borderColor: invalid ? Palette.negative : focused ? Palette.accent.opacity(0.78) : nil,
            borderWidth: invalid || focused ? 1.25 : 1,
            focusRingColor: invalid ? Palette.negative : focused ? Palette.accent : nil
        ))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: focused)
    }

    private var installments: some View {
        SheetCard {
            SheetToggleRow(title: "Pay in installments", note: installmentNote, isOn: $state.installments)
            if state.installments {
                SettingsDivider(inset: 14)
                SheetFrequencyRow(title: "How often", options: Frequency.allCases.filter { $0.cadence != nil }, frequency: $state.frequency)
                SettingsDivider(inset: 14)
                SheetCountRow(title: state.editingEntry ? "Payments, counting this one" : "Number of payments", required: true, count: $state.times)
            }
        }
    }

    private var installmentNote: String {
        guard state.installments else { return "For a purchase you pay off over several months." }
        guard let plan = state.installmentPlan else { return "The amount above is one payment. Pocket logs the rest until it's paid off." }
        let last = plan.last.localDate.formatted(.dateTime.month(.abbreviated).day().year())
        let sum = "\(Money(currency: state.shownCurrency).string(plan.total)) in all, paid off on \(last)."
        guard plan.due > 1, state.editingEntry || !state.confirm else { return sum }
        return sum + " \(plan.due) payments are due by now, so Pocket logs each one in History."
    }

    private var choices: some View {
        SheetCard {
            if state.mode == .new && state.frequency == .once && !state.isFuture {
                SheetToggleRow(title: state.spent ? "I haven't paid this yet" : "I'm still waiting for this money",
                               note: state.awaiting ? "Waits in Overview until you confirm the real amount and date. Your balance doesn't change until then."
                                   : state.spent ? "For a bill you owe but haven't paid." : "For money someone owes you, like a client payment or a refund.",
                               isOn: $state.awaiting)
            } else {
                SheetToggleRow(title: state.spent ? "Confirm each payment" : "Confirm when money arrives",
                               note: state.confirm ? "Waits in Overview until you confirm the real amount and date." : "Counts automatically on its date.",
                               isOn: Binding(get: { state.confirm }, set: { state.confirm = $0; state.confirmTouched = true }))
            }
            if state.spent && state.frequency != .once && !state.installments {
                SettingsDivider(inset: 14)
                SheetToggleRow(title: "Show in Subscriptions", note: "It keeps its category, and stays the same payment in Plan.",
                               isOn: Binding(get: { state.subscription ?? (state.category == "subscriptions") }, set: { state.subscription = $0 }))
            }
            if state.mode == .new && !state.isPlanned {
                SettingsDivider(inset: 14)
                SheetToggleRow(title: "Also save as a quick-add button", note: "⌘1 to ⌘9 trigger the first nine.", isOn: $state.savePreset)
            }
        }
    }

    private func save() {
        guard !state.save() else { return }
        // Take the cursor to what's missing.
        if Money.parse(state.amount, allowZero: allowsZero) == nil { amountFocused = true } else if state.label.trimmed.isEmpty { labelFocused = true }
    }

    private var title: String {
        switch state.mode {
        case .new: return state.waitsNow ? (state.spent ? "Not paid yet" : "Waiting for money") : state.isPlanned ? "New payment" : "New entry"
        case .entry: return "Edit entry"
        case .rule: return "Edit payment"
        }
    }

    private var placeholder: String {
        if state.installments { return "e.g. Phone, laptop" }
        if state.frequency != .once { return state.spent ? "e.g. Netflix, rent" : "e.g. Paycheck" }
        return state.spent ? "What was it?" : "Where's it from?"
    }

    private var dateCaption: String {
        if state.editingRule != nil { return state.frequency == .once ? "Expected on" : "Next payment" }
        if state.frequency == .once { return state.isFuture ? (state.spent ? "Planned for" : "Expected on") : state.awaiting ? "Due" : "Date" }
        return state.spent ? "First payment" : "First payday"
    }

    private var buttonTitle: String {
        if state.mode != .new { return "Save" }
        if state.installments { return "Add Installments" }
        if state.frequency != .once { return "Add Repeating" }
        if state.waitsNow { return "Add to Waiting" }
        return state.isFuture ? (state.spent ? "Add Planned" : "Add Expected") : (state.spent ? "Add Spending" : "Add Money In")
    }

    private var deleteTitle: String {
        switch state.mode {
        case .rule(let r): r.isOnce ? "Remove" : "Stop repeating"
        default: "Delete"
        }
    }

    private var deleteQuestion: String {
        switch state.mode {
        case .entry(let e): "Delete “\(e.label)”?"
        case .rule(let r): r.isOnce ? "Remove expected “\(r.label)”?" : "Stop “\(r.label)”?"
        case .new: ""
        }
    }

    private var deleteMessage: String {
        switch state.mode {
        case .entry(let e): "\(store.string(e.cents, e.charged)) on \(e.day.localDate.formatted(date: .abbreviated, time: .omitted)). This can't be undone."
        case .rule: "Payments already logged stay in your history."
        case .new: ""
        }
    }

    private func performDelete() {
        switch state.mode {
        case .entry(let e): guard store.deleteEntry(e.id) else { return }
        case .rule(let r): guard store.removeRule(r.id) else { return }
        case .new: break
        }
        onClose?()
    }
}
