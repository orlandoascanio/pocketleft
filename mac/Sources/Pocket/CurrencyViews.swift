import PocketCore
import SwiftUI

// Choosing a currency: for one payment, and for the whole ledger.

enum CurrencyList {
    static let common = ["USD", "EUR", "GBP", "CAD", "AUD", "MXN", "COP", "ARS", "BRL", "CLP", "PEN", "JPY", "KRW", "CHF", "INR"]
    static let rest = Locale.commonISOCurrencyCodes.filter { !common.contains($0) }.sorted()

    static func name(_ code: String) -> String { Locale.current.localizedString(forCurrencyCode: code) ?? code }
    static func title(_ code: String) -> String { "\(code) · \(name(code))" }
}

/// Every currency, the ones already in use first.
struct CurrencyChoices: View {
    @EnvironmentObject private var store: Store
    let current: String
    let onPick: (String) -> Void

    var body: some View {
        let first = used
        ForEach(first, id: \.self, content: choice)
        Divider()
        ForEach(CurrencyList.common.filter { !first.contains($0) }, id: \.self, content: choice)
        Menu("More") { ForEach(CurrencyList.rest.filter { !first.contains($0) }, id: \.self, content: choice) }
    }

    private var used: [String] {
        let ledger = store.ledger
        let others = Set(ledger.rules.compactMap(\.charged?.currency) + ledger.pastCurrencies.map(\.currency) + [current])
        return [ledger.currency] + others.subtracting([ledger.currency]).sorted()
    }

    private func choice(_ code: String) -> some View {
        Button { onPick(code) } label: {
            if code == current { Label(CurrencyList.title(code), systemImage: "checkmark") } else { Text(CurrencyList.title(code)) }
        }
    }
}

/// "USD ⌄" beside an amount.
struct AmountCurrencyMenu: View {
    @ObservedObject var state: EditorState
    var suffix = ""

    var body: some View {
        Menu {
            CurrencyChoices(current: state.shownCurrency) { state.pick(currency: $0) }
        } label: {
            HStack(spacing: 4) {
                Text(state.shownCurrency + suffix)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8.5, weight: .semibold))
            }
            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.muted)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Paid in another currency? Choose it here.")
        .accessibilityLabel("Currency: \(CurrencyList.name(state.shownCurrency))")
    }
}

/// What an amount in another currency comes to in the ledger's own. Editable, because a bank's rate is its own.
struct CountsAsRow: View {
    @EnvironmentObject private var store: Store
    @ObservedObject var state: EditorState
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Counts as").font(.system(size: 13, weight: .medium))
                note.font(.system(size: 11.5)).foregroundStyle(Palette.muted).tint(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                Text(store.money.symbol).foregroundStyle(Palette.muted).accessibilityHidden(true)
                TextField("Counts as", text: Binding(get: { state.counted }, set: { state.count(as: $0) }),
                          prompt: Text(store.money.placeholder).foregroundStyle(Palette.placeholder))
                    .labelsHidden().fontWeight(.medium).monospacedDigit().multilineTextAlignment(.trailing)
                    .focused($focused)
                    .accessibilityLabel("Amount in \(CurrencyList.name(store.ledger.currency))")
            }
            .font(.system(size: 13))
            .sheetField(focused: focused)
            .frame(width: 118)
        }
        .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 8)
    }

    @ViewBuilder private var note: some View {
        if state.countedByHand {
            HStack(spacing: 6) {
                Text("Your own amount.")
                if store.rates?.rate(from: state.shownCurrency, to: store.ledger.currency) != nil {
                    Button("Use today's rate") { state.useTodaysRate() }.buttonStyle(AccentLinkButtonStyle())
                }
            }
        } else if state.rate != nil {
            RateCredit(prefix: state.editingEntry ? "Change it if your bank charged something else." : "At today's rate, by")
        } else if state.lookingUpRate {
            Text("Getting today's rate…")
        } else {
            Text("No rate available. Type what it comes to.")
        }
    }
}

/// The rate service asks for a link beside its rates.
struct RateCredit: View {
    let prefix: String
    var body: some View {
        if prefix.hasSuffix(".") { Text(prefix) }
        else { Text(credited) }
    }

    /// Underlined, because the grey caption gives no other sign that it's a link.
    private var credited: AttributedString {
        var name = AttributedString("ExchangeRate-API")
        name.link = ExchangeRateSource.credit
        name.underlineStyle = .single
        return AttributedString("\(prefix) ") + name
    }
}

/// Settings → Currency: moving to another one, from today on.
struct CurrencySwitchSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let target: String
    @State private var rateText = ""
    @State private var balanceText = ""
    /// The balance follows the rate until someone types what they really have.
    @State private var balanceByHand = false
    @State private var rateByHand = false
    @State private var loading = false
    @State private var error: String?
    @FocusState private var focus: Field?
    private enum Field { case rate, balance }

    private var from: String { store.ledger.currency }
    private var money: Money { Money(currency: target) }
    /// The number typed is the rate shown, unless it's still the one looked up, which has more digits.
    private var rate: Double? {
        if !rateByHand, let looked = store.rates?.rate(from: from, to: target) { return looked }
        return Exchange.parseRate(rateText)
    }
    private var converted: Cents? { rate.map { Exchange.convert(store.balance, rate: $0, to: target) } }
    private var balance: Cents? {
        guard balanceByHand else { return converted }
        return Money.parse(balanceText, allowZero: true).map { store.balance < 0 ? -$0 : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader("Switch to \(CurrencyList.name(target))", note: "From today on", icon: { SheetIcon(symbol: "arrow.left.arrow.right") })
                .padding(.bottom, 2)
            SheetCard {
                SheetRow(title: "You have") {
                    Text(store.money.string(store.balance)).font(.system(size: 13, weight: .medium)).monospacedDigit().padding(.trailing, 9)
                }
                SettingsDivider(inset: 14)
                rateRow
                SettingsDivider(inset: 14)
                balanceRow
            }
            VStack(alignment: .leading, spacing: 7) {
                point("clock.arrow.circlepath", "What you've already paid stays in \(from), and so do past months.")
                point("repeat", "Subscriptions and other repeating payments stay in \(from). Totals show them in \(target).")
                point("plus.circle", "New entries and quick-add buttons are in \(target).")
            }
            .padding(.horizontal, 4)
            if let error { SheetError(text: error) }
            HStack(spacing: 8) {
                if store.canRenameCurrency {
                    Button("Only Change the Symbol") { rename() }
                        .help("For when \(from) was picked by mistake. Every number stays the same.")
                }
                Spacer(minLength: 0)
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Switch to \(target)", action: save)
                    .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true)).keyboardShortcut(.defaultAction)
                    .disabled(rate == nil || balance == nil)
            }
            .buttonStyle(SettingsButtonStyle(large: true))
            .padding(.top, 4)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: 470)
        .task {
            loading = true
            await store.refreshRates()
            loading = false
            if !rateByHand { showLookedUpRate() }
            if rate == nil { focus = .rate }
        }
    }

    private var rateRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Exchange rate").font(.system(size: 13, weight: .medium))
                Group {
                    if rateByHand {
                        HStack(spacing: 6) {
                            Text("Your own rate.")
                            if store.rates?.rate(from: from, to: target) != nil {
                                Button("Use today's") { rateByHand = false; showLookedUpRate() }.buttonStyle(AccentLinkButtonStyle())
                            }
                        }
                    } else if rate != nil {
                        RateCredit(prefix: "Today's rate, by").tint(Palette.muted)
                    } else {
                        Text(loading ? "Getting today's rate…" : "Couldn't get today's rate. Type one.")
                    }
                }
                .font(.system(size: 11.5)).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Text("1 \(from) =").foregroundStyle(Palette.muted).fixedSize()
                TextField("Exchange rate", text: Binding(get: { rateText }, set: { new in
                    guard new != rateText else { return }
                    rateText = new
                    rateByHand = true
                    error = nil
                    showConvertedBalance()
                }), prompt: Text("0.00").foregroundStyle(Palette.placeholder))
                    .labelsHidden().fontWeight(.medium).monospacedDigit().multilineTextAlignment(.trailing)
                    .focused($focus, equals: .rate)
                    .sheetField(focused: focus == .rate, invalid: rateByHand && rate == nil && !rateText.isEmpty)
                    .frame(width: 104)
                    .accessibilityLabel("One \(CurrencyList.name(from)) in \(CurrencyList.name(target))")
                Text(target).foregroundStyle(Palette.muted).fixedSize()
            }
            .font(.system(size: 13))
        }
        .padding(.leading, 14).padding(.trailing, 14).padding(.vertical, 8)
    }

    private var balanceRow: some View {
        SheetRow(title: "Your new balance", note: "Change it if your bank gave you a different amount.") {
            HStack(spacing: 3) {
                Text((store.balance < 0 ? "−" : "") + money.symbol).foregroundStyle(Palette.muted).accessibilityHidden(true)
                TextField("New balance", text: Binding(get: { balanceText }, set: { new in
                    guard new != balanceText else { return }
                    balanceText = new
                    balanceByHand = !new.isEmpty
                    error = nil
                }), prompt: Text(money.placeholder).foregroundStyle(Palette.placeholder))
                    .labelsHidden().fontWeight(.semibold).monospacedDigit().multilineTextAlignment(.trailing)
                    .focused($focus, equals: .balance)
            }
            .font(.system(size: 13))
            .sheetField(focused: focus == .balance, invalid: balanceByHand && balance == nil)
            .frame(width: 132)
            .padding(.trailing, 5)
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(Palette.accent).frame(width: 16)
        }
        .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
    }

    private func showLookedUpRate() {
        rateText = store.rates?.rate(from: from, to: target).map { Exchange.string(rate: $0) } ?? ""
        showConvertedBalance()
    }

    private func showConvertedBalance() {
        if !balanceByHand { balanceText = converted.map(Money.edit) ?? "" }
    }

    private func save() {
        guard let rate, let balance else { return }
        error = store.switchCurrency(to: target, rate: rate, balance: balance)
        if error == nil { dismiss() }
    }

    private func rename() {
        if store.setCurrency(target) { dismiss() } else { error = store.saveError ?? "Couldn't save. Try again." }
    }
}
