import PocketCore
import SwiftUI

extension Store {
    private var paydayLimit: Day { today.adding(days: 365) }
    /// The payday Plan estimates against: the one chosen, or the next scheduled income.
    var payday: Day? {
        if let chosen = Day(iso: paydayDate), chosen > today, chosen <= paydayLimit { return chosen }
        return suggestedPayday
    }

    /// What arrives on a payday, or nil when someone picked a date with no income planned on it.
    func income(on payday: Day) -> Occurrence? {
        ledger.upcoming(today: today, days: today.days(until: payday)).filter { $0.day == payday && $0.cents > 0 }.max { $0.cents < $1.cents }
    }

    /// Goes after "until" or "before". "Payday" reads as the day to pay things, so this says what's coming instead.
    func paydayName(_ payday: Day) -> String {
        guard payday == suggestedPayday, let income = income(on: payday) else { return payday.short }
        let isPaycheck = ["paycheck", "pay check", "salary", "payroll", "wage"].contains { income.label.localizedCaseInsensitiveContains($0) }
        return isPaycheck ? "your next paycheck" : "your next income"
    }

    /// What's left to live on before payday, once bills and the cushion are out, and what usually gets spent by then.
    func untilPayday(_ projection: Projection) -> (left: Cents, usual: Cents) {
        let usual = projection.toLowest.everyday
        return (projection.lowBalance + usual - paydayCushion, usual)
    }

    /// A balance that's still to come. Counting everyday spending makes it a guess, and cents would hide that.
    func forecastAmount(_ cents: Cents) -> String { forecastEveryday > 0 ? "about \(money.whole(cents))" : money.string(cents) }
}

/// What there is to live on until the next income: today's balance without the bills due first. Whether it lasts comes after.
struct PaydayCard: View {
    @EnvironmentObject private var store: Store
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let payday = store.payday, let projection = store.ledger.projectBeforePayday(
                today: store.today, payday: payday, everyday: store.everyday?.perDay ?? 0, excluding: store.everydayExcluded
            ) {
                content(payday, projection, store.untilPayday(projection))
            } else {
                Text("When does money come in next?").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Pocket works out what you have to spend before then.")
                    .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                Button("Set Date…") { editing = true }
                    .padding(.top, 8)
                    .popover(isPresented: $editing, arrowEdge: .bottom) { PaydayEditor().presentationBackground(Palette.surface) }
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
    }

    @ViewBuilder private func content(_ payday: Day, _ projection: Projection, _ until: (left: Cents, usual: Cents)) -> some View {
        let money = store.money, short = until.left < 0, lasts = until.usual <= until.left
        let color = short ? Palette.negative : lasts ? Palette.accent : Palette.caution
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(short ? "Short before" : "Left until") \(store.paydayName(payday))").font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("Edit") { editing = true }.buttonStyle(AccentLinkButtonStyle())
                .accessibilityLabel("Edit the date and what you keep aside")
                .popover(isPresented: $editing, arrowEdge: .bottom) { PaydayEditor().presentationBackground(Palette.surface) }
        }
        money.quietCents(abs(until.left), size: 26, weight: .bold, color: color, quiet: !short && lasts ? Palette.accentMuted : color)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.vertical, 1)
        Text(meaning(payday, left: until.left, bills: projection.toLowest.bills > 0))
            .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        sum(projection, before: payday).padding(.top, 9)
        if !short, until.usual > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: lasts ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(lasts ? Palette.accent : Palette.cautionIcon).accessibilityHidden(true)
                Text("You usually spend about \(money.whole(until.usual)) in that time, so it \(lasts ? "should last" : "could run out first").")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout).padding(.top, 10)
        }
        if let waiting = waitingFor(before: payday) {
            Text(waiting).font(.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }

    private func meaning(_ payday: Day, left: Cents, bills: Bool) -> String {
        let days = store.today.days(until: payday), cushion = store.paydayCushion
        // Non-breaking, so the last line is never "8 days." alone.
        let away = days == 1 ? "tomorrow" : "\(payday.short), in\u{a0}\(days)\u{a0}days"
        let income = store.income(on: payday)
        // Income that has to be confirmed might not come on the day.
        let confirmed = income.map { income in store.ledger.rules.contains { $0.id == income.ruleID && $0.auto } } ?? false
        let when = income.map { "\($0.label) \(confirmed ? "arrives" : "is due") \(away)." } ?? "That's \(days == 1 ? away : "in\u{a0}\(days)\u{a0}days")."
        if left + cushion < 0 { return "Your bills come to more than you have. \(when)" }
        if left < 0 { return "Your bills are covered, but not the \(store.money.string(cushion)) you keep aside. \(when)" }
        return (bills ? "What you have after your bills. " : "You have no bills before then. ") + when
    }

    /// Adds up to the amount above it.
    private func sum(_ projection: Projection, before payday: Day) -> some View {
        let parts = projection.toLowest, cushion = store.paydayCushion
        // Income partway can make an earlier day the tightest one, and then only the bills up to it count.
        let all = projection.steps.reduce(0) { $0 - min(0, $1.occurrence.cents) } == parts.bills
        return VStack(spacing: 4) {
            line("Today's balance", projection.start)
            if parts.income > 0 { line("Income through \(projection.lowDay.short)", parts.income, signed: true) }
            if parts.bills > 0 { line(all ? "Bills before \(payday.short)" : "Bills through \(projection.lowDay.short)", -parts.bills) }
            if cushion > 0 { line("Kept aside", -cushion, color: .primary) }
        }
        .font(.callout)
    }

    private func line(_ title: String, _ cents: Cents, signed: Bool = false, color: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(Palette.muted)
            Spacer(minLength: 0)
            Text(store.money.string(cents, signed: signed)).fontWeight(.medium)
                .foregroundStyle(color ?? (cents < 0 ? Palette.negative : signed && cents > 0 ? Palette.accent : Color.primary))
        }
        .accessibilityElement(children: .combine)
    }

    /// The forecast above counts this income, so the two can disagree.
    private func waitingFor(before payday: Day) -> String? {
        let unconfirmed = Set(store.ledger.rules.lazy.filter { !$0.auto && $0.cents > 0 }.map(\.id))
        let list = store.ledger.upcoming(today: store.today, days: store.today.days(until: payday) - 1).filter { unconfirmed.contains($0.ruleID) }
        guard let first = list.first else { return nil }
        let total = store.money.string(list.reduce(0) { $0 + $1.cents })
        return list.count == 1 ? "\(first.label) (\(total)) isn't counted until it arrives." : "\(total) you're waiting for isn't counted until it arrives."
    }
}

/// The day money comes in next, and what to leave alone until then. Changes count right away, so the card behind it follows.
struct PaydayEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var cushionText = ""
    @FocusState private var typing: Bool

    private var proposed: Day { store.payday ?? store.today.adding(days: 7) }
    private var cushion: Cents? {
        let text = cushionText.trimmed
        return text.isEmpty ? 0 : Money.parse(text, allowZero: true)
    }
    /// Picking the day of the next planned income goes back to following it.
    private var date: Binding<Date> {
        Binding(get: { proposed.localDate }, set: { store.paydayDate = Day($0) == store.suggestedPayday ? "" : Day($0).iso })
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            PopoverRows {
                PopoverDayRow(title: "Next income", value: proposed.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                              date: date, from: store.today.adding(days: 1).localDate, to: store.today.adding(days: 365).localDate, typing: $typing)
                PopoverDivider()
                PopoverAmountRow(title: "Keep aside", text: $cushionText, typing: $typing, onSubmit: done)
            }
            Text(cushion == nil ? "Enter an amount of zero or more." : "What you keep aside isn't for spending.")
                .font(.callout).foregroundStyle(cushion == nil ? Palette.negative : Palette.muted)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                Button("Done", action: done)
                    .buttonStyle(WideButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(cushion == nil)
                if let next = store.suggestedPayday, next != proposed {
                    Button("Use Next Income, \(next.short)") { store.paydayDate = "" }.buttonStyle(WideButtonStyle())
                }
            }
        }
        .popoverCard(typing: $typing)
        .onAppear { cushionText = store.paydayCushion == 0 ? "" : Money.edit(store.paydayCushion) }
        .onChange(of: cushionText) { if let cushion { store.paydayCushion = cushion } }
    }

    /// The income on that day, as it looks in Coming up.
    @ViewBuilder private var header: some View {
        let away = SubscriptionRow.countdown(to: proposed, today: store.today)
        if let income = store.income(on: proposed), let rule = store.ledger.rules.first(where: { $0.id == income.ruleID }) {
            PopoverHeader(title: income.label, note: away, cents: income.cents) { RuleIcon(rule: rule) }
        } else {
            PopoverHeader(title: "No income planned", note: away, cents: nil) {
                CategoryIcon(category: nil, cents: 0, size: 34, placeholder: "calendar")
            }
        }
    }

    private func done() {
        guard cushion != nil else { return }
        if store.payday == nil { store.paydayDate = proposed.iso }
        dismiss()
    }
}

/// A price and a day: whether it's affordable, what changes, and a way to plan it. Nothing is saved until then.
struct TryPurchaseCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var price: String
    @State private var date: Date
    @State private var name = ""
    @State private var error: String?
    @State private var priceFocused = false
    @State private var pickingDate = false
    /// What the answer is about. It follows `idea`, animating only when the answer appears or goes.
    @State private var shown: PurchaseIdea?
    @FocusState private var nameFocused: Bool
    private let includeOverdueIncome: Bool
    /// Tells the chart what's being tried, or nil when nothing is.
    private let onTry: (PurchaseIdea?) -> Void

    init(price: String = "", day: Day = .today, includeOverdueIncome: Bool = true,
         onTry: @escaping (PurchaseIdea?) -> Void = { _ in }) {
        _price = State(initialValue: price)
        _date = State(initialValue: day.localDate)
        _shown = State(initialValue: Money.parse(price).map { PurchaseIdea(cents: $0, day: day) })
        self.includeOverdueIncome = includeOverdueIncome
        self.onTry = onTry
    }

    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1) }
    // The app can stay open past midnight, and a purchase can't be in the past.
    private var day: Day { max(Day(date), store.today) }
    private var idea: PurchaseIdea? { Money.parse(price).map { PurchaseIdea(cents: $0, day: day) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Can I afford it?").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if !price.isEmpty {
                    Button("Clear") { reset(); priceFocused = true }.buttonStyle(AccentLinkButtonStyle())
                }
            }
            priceAndDay
            if let shown {
                answer(shown).transition(.opacity)
            } else {
                hint.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel()
        .onChange(of: price) { error = nil }
        .onChange(of: idea, initial: true) { _, idea in
            onTry(idea)
            withAnimation((shown == nil) == (idea == nil) ? nil : spring) { shown = idea }
        }
    }

    // MARK: - What it costs, and when

    private var priceAndDay: some View {
        HStack(spacing: 2) {
            Text(store.money.symbol)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(price.isEmpty ? Palette.placeholder : Palette.muted)
                .accessibilityHidden(true)
            AmountField(text: $price, focused: $priceFocused, size: 24, placeholder: "0", showFocusRing: false, tightHeight: true, allowsSign: false,
                        accessibilityLabel: "Price", accessibilityHelp: "Enter what it costs to see if you can afford it.") {
                if idea != nil { nameFocused = true }
            }
            .fixedSize(horizontal: false, vertical: true)
            dayButton
        }
        .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
        .modifier(Well(focused: priceFocused))
        .onTapGesture { priceFocused = true }
    }

    private var dayButton: some View {
        Button { pickingDate = true } label: {
            HStack(spacing: 5) {
                Text(dayName).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.muted)
            }
        }
        .buttonStyle(WellButtonStyle(height: 32))
        .fixedSize()
        .help("Choose the day you'd buy it")
        .accessibilityLabel("Buy it on \(day.localDate.formatted(date: .long, time: .omitted))")
        .popover(isPresented: $pickingDate, arrowEdge: .bottom) {
            DayCalendar(label: "Buy it on", date: $date, from: store.today.localDate, to: store.today.adding(days: 365).localDate)
                .padding(12)
                .onChange(of: date) { pickingDate = false }
                .presentationBackground(Palette.surface)
        }
    }

    private var dayName: String {
        switch store.today.days(until: day) {
        case 0: "Today"
        case 1: "Tomorrow"
        default: day.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    private var hint: some View {
        Text(price.isEmpty ? "Enter a price to see what you'd have left. Nothing is saved until you add it." : "Enter a price like 45 or 1,200.50.")
            .font(.callout).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - The answer

    private enum Answer {
        case yes, maybe, no
        var symbol: String {
            switch self {
            case .yes: "checkmark.circle.fill"
            case .maybe: "exclamationmark.circle.fill"
            case .no: "xmark.circle.fill"
            }
        }
        var color: Color {
            switch self {
            case .yes: Palette.accent
            case .maybe: Palette.cautionIcon
            case .no: Palette.negative
            }
        }
    }

    /// The answer in words, and the one reason that decides it.
    private func words(_ verdict: PurchaseVerdict) -> (answer: Answer, text: String, reason: String?) {
        let money = store.money, payday = store.payday.map { store.paydayName($0) } ?? "then"
        switch verdict {
        case .yes(let note):
            let reason: String? = switch note {
            case .untilPayday(let left): "You'd still have \(money.string(left)) until \(payday)."
            case .shortBefore(let day): "But you're set to go below zero around \(day.short), before you'd buy it."
            case .shortAnyway(let day): "But you're set to go below zero around \(day.short), with or without it."
            case nil: nil
            }
            return (.yes, "Yes, you can afford it", reason)
        case .tight(let lowest, let day):
            return (.maybe, "Yes, but it would be tight", "You'd be down to about \(money.whole(lowest)) around \(day.short).")
        case .spendLess(let left, let usual):
            return (.maybe, "Only if you spend less than usual", "You'd have \(money.string(left)) until \(payday). You usually spend about \(money.whole(usual)).")
        case .spendLessBy(let day, let before):
            return (.maybe, "Only if you spend less than usual",
                    "At your usual pace, you'd go below zero around \(day.short)\(before.map { " instead of \($0.short)" } ?? "").")
        case .usesCushion(let cents):
            return (.maybe, "Only if you use what you keep aside", "It would take \(money.string(cents)) of your \(money.string(store.paydayCushion)).")
        case .needsIncome(let cents):
            return (.maybe, "Only if the money you're waiting for arrives",
                    cents > 0 ? "Without that \(money.string(cents)), you couldn't cover your bills." : "Otherwise you couldn't cover your bills.")
        case .missesBill(_, let day, let bill):
            // No amount: the lowest balance under it counts everyday spending too, and two numbers for one shortfall don't add up.
            return (.no, "No, you couldn't cover your bills", "You wouldn't have enough for \(bill) on \(day.short).")
        case .notEnough(let have, let day):
            return (.no, "No, it's more than you have", day == store.today ? "You have \(money.string(have))." : "You'd have \(money.string(have)) on \(day.short).")
        case .alreadyShort(let day):
            return (.no, "No, your bills aren't covered yet", "Even without it, you'd be short on \(day.short).")
        }
    }

    private func answer(_ idea: PurchaseIdea) -> some View {
        let check = store.ledger.checkPurchase(idea, today: store.today, days: store.range, everyday: store.forecastEveryday,
                                               includeOverdueIncome: includeOverdueIncome)
        let verdict = words(store.ledger.purchaseVerdict(
            idea, today: store.today, days: store.range, everyday: store.forecastEveryday, spending: store.everyday,
            payday: store.payday, cushion: store.paydayCushion, excluding: store.everydayExcluded, includeOverdueIncome: includeOverdueIncome))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: verdict.answer.symbol)
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(verdict.answer.color)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verdict.text).font(.system(size: 15, weight: .semibold))
                    if let reason = verdict.reason { Text(reason).font(.callout).foregroundStyle(Palette.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Grid(alignment: .trailingFirstTextBaseline, horizontalSpacing: 7, verticalSpacing: 6) {
                // What comes before the purchase isn't changed by it.
                change(idea.day == store.today ? "Lowest balance" : "Lowest after \(idea.day.short)",
                       check.before.lowest(from: idea.day).balance, check.after.lowest(from: idea.day).balance)
                change("Left on \(end(check.after.end))", check.before.endBalance, check.after.endBalance)
            }
            .font(.callout).monospacedDigit()
            VStack(alignment: .leading, spacing: 6) {
                nameAndSave(idea)
                if let error { Text(error).font(.callout).foregroundStyle(Palette.negative) }
            }
        }
    }

    /// A year from today is the same month and day, so it needs the year.
    private func end(_ day: Day) -> String {
        store.today.days(until: day) < 300 ? day.short : day.localDate.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// What a balance is now, and what it would be.
    private func change(_ title: String, _ before: Cents, _ after: Cents) -> some View {
        let guess = store.forecastEveryday > 0, money = store.money
        func text(_ cents: Cents) -> String { guess ? money.whole(cents) : money.string(cents) }
        return GridRow {
            Text(title).foregroundStyle(Palette.muted).lineLimit(1).gridColumnAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Text(text(before)).foregroundStyle(Palette.muted)
            Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.placeholder)
            Text(text(after)).fontWeight(.semibold).foregroundStyle(after < 0 ? Palette.negative : Color.primary)
                .contentTransition(.numericText(value: Double(after))).animation(spring, value: after)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(text(before)) now, \(text(after)) if you buy it")
    }

    // MARK: - Keeping it

    private func nameAndSave(_ idea: PurchaseIdea) -> some View {
        HStack(spacing: 8) {
            TextField("Name", text: $name, prompt: Text("What is it?").foregroundStyle(Palette.placeholder))
                .textFieldStyle(.plain).focused($nameFocused)
                .onSubmit { save(idea) }
            Button(idea.day == store.today ? "Log as Spent" : "Add to Plan") { save(idea) }
                .buttonStyle(WellButtonStyle(prominent: !name.trimmed.isEmpty)).fixedSize()
        }
        .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
        .modifier(Well(focused: nameFocused))
        .onTapGesture { nameFocused = true }
    }

    private func reset() {
        price = ""
        name = ""
        date = store.today.localDate
    }

    private func save(_ idea: PurchaseIdea) {
        let label = name.trimmed
        // The empty field is the message.
        guard !label.isEmpty else { nameFocused = true; return }
        guard store.planPurchase(idea, label: label) else { error = "Couldn't save. Try again."; return }
        reset()
    }
}

/// A soft inset field that can hold a button beside what's typed. The outline turns green while typing in it.
private struct Well: ViewModifier {
    let focused: Bool
    func body(content: Content) -> some View {
        content
            .background(Palette.bg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(focused ? Palette.accent : Palette.line, lineWidth: focused ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// A button that sits inside a `Well`: raised like a control, or green once it's ready to be pressed.
private struct WellButtonStyle: ButtonStyle {
    var prominent = false
    var height: CGFloat = 28
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, prominent: prominent, height: height) }
    private struct Label: View {
        let configuration: Configuration
        let prominent: Bool
        let height: CGFloat
        @State private var hover = false
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            // Concentric with the well: 11 outside, 5 of padding, 6 inside.
            let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(prominent ? Palette.onAccent : Color.primary)
                .padding(.horizontal, 11).frame(height: height)
                .background {
                    shape.fill(prominent ? Palette.accent : colorScheme == .dark ? Color.white.opacity(0.12) : .white)
                        .shadow(color: .black.opacity(prominent ? 0 : 0.12), radius: 1, y: 0.5)
                    shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : hover ? 0.05 : 0))
                }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0), value: configuration.isPressed)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: prominent)
                .onHover { hover = $0 }
        }
    }
}
