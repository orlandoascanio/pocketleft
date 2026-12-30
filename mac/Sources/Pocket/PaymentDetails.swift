import PocketCore
import SwiftUI

/// The brand's logo, or the icon of the category.
struct RuleIcon: View {
    let rule: Rule
    var size: CGFloat = 34
    var body: some View {
        if let brand = BrandLogo.brand(for: rule.label) {
            SubscriptionBadge(label: rule.label, color: brand.tint, size: size)
        } else {
            CategoryIcon(category: rule.category, cents: rule.cents, size: size,
                         symbol: rule.category != nil ? nil : rule.isOnce ? "clock" : "repeat")
        }
    }
}

/// One payment up close. The next of its schedule can be logged with the real amount and date, or skipped.
struct PaymentDetails: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let occurrence: Occurrence
    let onEdit: () -> Void
    @State private var amount: String
    @State private var date = Date()
    @State private var error: String?
    @FocusState private var typing: Bool

    init(occurrence: Occurrence, onEdit: @escaping () -> Void) {
        self.occurrence = occurrence
        self.onEdit = onEdit
        _amount = State(initialValue: Money.edit(occurrence.cents))
    }

    private var income: Bool { occurrence.cents > 0 }

    var body: some View {
        if let rule = store.ledger.rules.first(where: { $0.id == occurrence.ruleID }) {
            VStack(spacing: 14) {
                header(rule)
                PopoverRows {
                    categoryRow(rule)
                    if occurrence.isNext {
                        PopoverDivider()
                        PopoverAmountRow(title: income ? "Amount received" : "Amount paid", text: $amount, typing: $typing, onSubmit: log)
                            .onChange(of: amount) { error = nil }
                        PopoverDivider()
                        PopoverDayRow(title: income ? "Received on" : "Paid on", value: dayName, date: $date, to: Date(), typing: $typing)
                    }
                }
                if let error {
                    Text(error).font(.callout).foregroundStyle(Palette.negative).frame(maxWidth: .infinity, alignment: .leading)
                }
                actions(rule)
            }
            .popoverCard(typing: $typing)
        }
    }

    private func header(_ rule: Rule) -> some View {
        PopoverHeader(title: occurrence.label,
                      note: occurrence.day.localDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()), cents: occurrence.cents,
                      charged: occurrence.charged) {
            RuleIcon(rule: rule)
        }
    }

    // MARK: - What can change

    private func categoryRow(_ rule: Rule) -> some View {
        Menu {
            CategoryPicker(income: income, category: rule.category) {
                error = store.setCategory($0, ofRule: rule.id) ? nil : "Couldn't save. Try again."
            }
            .pickerStyle(.inline)
        } label: {
            PopoverRow(title: "Category") {
                Text(rule.category == nil ? "Add" : Categories.name(rule.category)).fontWeight(.medium).lineLimit(1)
                    .foregroundStyle(rule.category == nil ? Palette.accent : Palette.ink)
                RowChevron()
            }
        }
        .menuStyle(.button).buttonStyle(RowButtonStyle()).menuIndicator(.hidden)
        .accessibilityLabel("Category: \(rule.category == nil ? "None" : Categories.name(rule.category))")
    }

    private var dayName: String {
        switch Day(date).days(until: store.today) {
        case 0: "Today"
        case 1: "Yesterday"
        default: date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    // MARK: - What to do with it

    private func actions(_ rule: Rule) -> some View {
        VStack(spacing: 8) {
            if occurrence.isNext {
                Button(income ? "Mark as Received" : "Mark as Paid", action: log)
                    .buttonStyle(WideButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 8) {
                if occurrence.isNext {
                    Button(rule.isOnce ? "Skip" : "Skip This One") {
                        if store.skip(occurrence) { dismiss() } else { error = "Couldn't save. Try again." }
                    }
                }
                Button(rule.isOnce ? "Edit…" : "Edit Schedule…", action: onEdit)
            }
            .buttonStyle(WideButtonStyle())
        }
    }

    private func log() {
        guard let cents = Money.parse(amount) else { error = "Enter an amount, like 9.99."; typing = true; return }
        guard store.settle(occurrence, cents: income ? cents : -cents, on: Day(date)) else { error = "Couldn't save. Try again."; return }
        dismiss()
    }
}
