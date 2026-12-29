import PocketCore
import SwiftUI

struct SubscriptionEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var state: EditorState
    let existing: Rule?
    var suggestion: SubscriptionSuggestion? = nil
    @FocusState private var nameFocused: Bool
    @State private var amountFocused = false
    /// The form fills in as the sheet opens, which shouldn't play as a change.
    @State private var opened = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(existing == nil ? "New subscription" : "Edit subscription", icon: { badge })
                .padding(.bottom, 2)
            priceCard
            SheetCard {
                SheetFrequencyRow(title: "Billing cycle", options: Frequency.allCases.filter { $0.cadence != nil }, frequency: $state.frequency)
                SettingsDivider(inset: 14)
                SheetDayRow(title: "Next renewal", date: $state.date)
                SettingsDivider(inset: 14)
                SheetCategoryRow(income: false, category: state.category) { state.category = $0 }
                SettingsDivider(inset: 14)
                SheetCountRow(title: "Renewals remaining", count: $state.times)
            }
            if let suggestion { note(suggestionNote(suggestion), symbol: "clock.arrow.circlepath") }
            savingNotice
            if store.saveError != nil { SaveFailureView() }
            if let error = state.error { SheetError(text: error) }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(SettingsButtonStyle(large: true)).keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Add Subscription" : "Save Changes", action: save)
                    .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true)).keyboardShortcut(.defaultAction)
                    .disabled(state.label.trimmed.isEmpty || Money.parse(state.amount) == nil)
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: 440)
        .onAppear {
            state.store = store
            state.closesOnSave = true
            if let suggestion { state.startSubscription(from: suggestion, today: store.today) } else { state.startSubscription(existing) }
            nameFocused = existing == nil && suggestion == nil
            DispatchQueue.main.async { opened = true }
        }
    }

    /// Becomes the logo as soon as the name is one Pocket knows.
    private var badge: some View {
        let brand = BrandLogo.brand(for: state.label)
        return ZStack {
            if let brand {
                SubscriptionBadge(label: state.label, color: brand.tint, size: 36).id(brand.slug)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            } else {
                SheetIcon(symbol: "repeat").transition(.opacity)
            }
        }
        .animation(!opened ? nil : reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 1), value: brand?.slug)
    }

    private var priceCard: some View {
        let focused = nameFocused || amountFocused
        let invalid = state.error != nil
        return VStack(spacing: 0) {
            TextField("Subscription name", text: $state.label, prompt: Text("Name, like Netflix").foregroundStyle(Palette.placeholder))
                .labelsHidden().textFieldStyle(.plain).font(.system(size: 15, weight: .medium))
                .focused($nameFocused)
                .onSubmit { if Money.parse(state.amount) == nil { amountFocused = true } else { save() } }
                .padding(.horizontal, 14).padding(.vertical, 12)
            Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 14)
            HStack(spacing: 3) {
                Text(Money(currency: state.shownCurrency).symbol)
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
                AmountField(text: $state.amount, focused: $amountFocused, size: 28, placeholder: store.money.placeholder,
                            textColor: NSColor(Palette.ink), showFocusRing: false, allowsSign: false,
                            accessibilityLabel: "Price per renewal",
                            accessibilityHelp: "Enter the price of one renewal. Return saves the subscription.") {
                    if state.label.trimmed.isEmpty { nameFocused = true } else { save() }
                }
                .frame(height: 38)
                AmountCurrencyMenu(state: state, suffix: " per renewal")
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
            if state.currency != nil {
                Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 14)
                CountsAsRow(state: state)
            }
        }
        .modifier(SurfaceElevationModifier(
            radius: 14,
            borderColor: invalid ? Palette.negative : focused ? Palette.accent.opacity(0.78) : nil,
            borderWidth: invalid || focused ? 1.25 : 1,
            focusRingColor: invalid ? Palette.negative : focused ? Palette.accent : nil
        ))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: focused)
    }

    private func save() {
        if state.save() { dismiss() }
    }

    private func note(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Palette.accent)
        }
        .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
    }

    private func price(_ cents: Cents, _ charged: Charge?) -> String {
        store.string(abs(cents), charged.map { Charge(currency: $0.currency, cents: abs($0.cents)) }, signed: false)
    }

    private func suggestionNote(_ suggestion: SubscriptionSuggestion) -> String {
        let paid = "Filled in from your payment on \(suggestion.lastPaid.localDate.formatted(.dateTime.month(.abbreviated).day()))."
        guard let months = suggestion.unmatchedMonths else { return paid + " Check the billing cycle before you add it." }
        return paid + " It covered \(months) months, so \(price(suggestion.centsPerRenewal, suggestion.chargedPerRenewal)) is the price for one."
    }

    @ViewBuilder private var savingNotice: some View {
        let charges = state.subscriptionChargesOnSave
        if let first = charges.first {
            let price = price(first.cents, first.charged)
            if charges.count > 1 {
                note("Saving will record \(charges.count) payments of \(price) each in History.", symbol: "info.circle")
            } else if first.day == store.today {
                note("Saving will record \(price) in History today.", symbol: "info.circle")
            } else {
                note("Saving will record \(price) in History for \(first.day.localDate.formatted(.dateTime.month(.abbreviated).day().year())).", symbol: "info.circle")
            }
        }
    }
}
