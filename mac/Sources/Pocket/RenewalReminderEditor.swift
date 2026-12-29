import PocketCore
import SwiftUI

enum RenewalReminderTarget: Hashable, Identifiable {
    case defaults
    case subscription(UUID)

    var id: Self { self }
}

struct RenewalReminderEditor: View {
    private enum Method: String, Identifiable {
        case days = "Days before"
        case date = "Specific date"
        case savedHours = "Hours before"

        var id: Self { self }
    }

    private struct Draft: Identifiable {
        let id = UUID()
        var method = Method.days
        var days = String(RenewalReminderTiming().amount)
        var time = Self.time(at: 600, on: .now)
        var exact = Date()
        var savedHours: RenewalReminderTiming?

        init(days: Int) { self.days = String(days) }

        init(_ reminder: RenewalReminder) {
            switch reminder {
            case .relative(let timing):
                if timing.unit == .hours {
                    method = .savedHours
                    savedHours = timing
                } else {
                    days = String(timing.amount)
                    time = Self.time(at: timing.minuteOfDay, on: .now)
                }
            case let .exact(day, minuteOfDay, _):
                method = .date
                exact = Self.time(at: minuteOfDay, on: day.localDate)
            }
        }

        func reminder(for renewal: Day?, now: Date) -> RenewalReminder? {
            switch method {
            case .days:
                guard let count = Int(days.trimmingCharacters(in: .whitespaces)) else { return nil }
                let timing = RenewalReminderTiming(amount: count, minuteOfDay: Self.minute(of: time))
                return timing.isValid ? .relative(timing) : nil
            case .date:
                guard let renewal else { return nil }
                let reminder = RenewalReminder.exact(day: Day(exact), minuteOfDay: Self.minute(of: exact), renewal: renewal)
                guard let fireDate = reminder.date(for: renewal), fireDate > now else { return nil }
                return reminder
            case .savedHours:
                return savedHours.map(RenewalReminder.relative)
            }
        }

        static func time(at minute: Int, on date: Date) -> Date {
            Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date) ?? date
        }

        private static func minute(of date: Date) -> Int {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 10) * 60 + (parts.minute ?? 0)
        }
    }

    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var drafts: [Draft]
    @State private var reminderRowsHeight: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let target: RenewalReminderTarget

    init(target: RenewalReminderTarget, reminders: [RenewalReminder]) {
        self.target = target
        _drafts = State(initialValue: reminders.map(Draft.init))
    }

    private var rule: Rule? {
        guard case let .subscription(id) = target else { return nil }
        return store.ledger.liveRules.first { $0.id == id && $0.active && $0.isSubscription }
    }

    private var canUseExactDate: Bool { rule.map { $0.next > store.today } ?? false }
    private var canRemove: Bool { target != .defaults || drafts.count > 1 }

    var body: some View {
        let rule = rule
        let reminders = drafts.compactMap { $0.reminder(for: rule?.next, now: .now) }
        let dates = rule.map { rule in reminders.compactMap { $0.date(for: rule.next) } } ?? []
        let duplicates = Set(reminders).count < reminders.count || Set(dates).count < dates.count
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(rule.map { "Reminders for \($0.label)" } ?? "Default renewal reminders",
                        note: rule.map { "Next renewal \($0.next.localDate.formatted(.dateTime.month(.abbreviated).day().year()))" }
                            ?? "For every subscription without its own", icon: {
                if let rule, let brand = BrandLogo.brand(for: rule.label) {
                    SubscriptionBadge(label: rule.label, color: brand.tint, size: 36)
                } else {
                    SheetIcon(symbol: "bell.badge")
                }
            })
            .padding(.bottom, 2)
            SheetCard {
                if drafts.isEmpty {
                    Text("No reminders. This subscription renews quietly.")
                        .font(.system(size: 13)).foregroundStyle(Palette.muted)
                        .padding(.horizontal, 14).padding(.vertical, 13)
                } else {
                    ScrollView {
                        reminderRows.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) {
                            if $0 > 0 { reminderRowsHeight = $0 }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(reminderRowsHeight, 290))
                }
                SettingsDivider(inset: 0)
                Button(action: addReminder) {
                    Label("Add Reminder", systemImage: "plus")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.accent)
                        .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
            }
            if !store.subscriptionReminders {
                Label("Renewal reminders are off. Turn them on in Subscriptions to get these.", systemImage: "bell.slash")
                    .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
            if duplicates { SheetError(text: "Give each reminder a different time.") }
            HStack(spacing: 8) {
                if let rule, store.renewalReminders.subscriptions[rule.id] != nil {
                    Button("Use Default") {
                        store.setRenewalReminders(nil, for: rule.id)
                        dismiss()
                    }
                    .help("Go back to the reminders every other subscription uses")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.setRenewalReminders(reminders, for: rule?.id)
                    dismiss()
                }
                .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                .keyboardShortcut(.defaultAction)
                .disabled(reminders.count != drafts.count || duplicates || (target != .defaults && rule == nil))
            }
            .buttonStyle(SettingsButtonStyle(large: true))
            .padding(.top, 4)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: 440)
    }

    private var reminderRows: some View {
        VStack(spacing: 0) {
            ForEach($drafts) { $draft in
                if draft.id != drafts.first?.id { SettingsDivider(inset: 14) }
                reminderRow($draft)
            }
        }
    }

    /// Reads as a sentence: "3 days before at 10:00 AM". The words in the middle choose the kind of reminder.
    private func reminderRow(_ draft: Binding<Draft>) -> some View {
        let renewal = rule?.next
        let now = Date()
        let reminder = draft.wrappedValue.reminder(for: renewal, now: now)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                switch draft.wrappedValue.method {
                case .days:
                    DaysField(days: draft.days, invalid: reminder == nil)
                    methodMenu(draft)
                    Text("at").foregroundStyle(Palette.muted)
                    DatePicker("At", selection: draft.time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.field).labelsHidden()
                case .date:
                    methodMenu(draft)
                    DatePicker("Date and time", selection: draft.exact, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.field).labelsHidden()
                case .savedHours:
                    if let timing = draft.wrappedValue.savedHours { Text("\(timing.amount)").monospacedDigit() }
                    methodMenu(draft)
                }
                Spacer(minLength: 4)
                if canRemove {
                    // Nothing is lost until Save, so this needs no confirmation.
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
                            drafts.removeAll { $0.id == draft.wrappedValue.id }
                        }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(TrashIconButtonStyle())
                    .accessibilityLabel("Remove reminder")
                    .help("Remove this reminder")
                }
            }
            .font(.system(size: 13))
            .frame(minHeight: 28)
            caption(draft.wrappedValue.method, reminder: reminder, renewal: renewal, now: now)
        }
        .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 9)
        .onChange(of: draft.wrappedValue.method) { _, current in
            let now = Date()
            guard current == .date, let rule,
                  draft.wrappedValue.exact <= now || Day(draft.wrappedValue.exact) >= rule.next else { return }
            let tomorrow = store.today.adding(days: 1)
            draft.wrappedValue.exact = tomorrow < rule.next
                ? Draft.time(at: 600, on: tomorrow.localDate)
                : min(now.addingTimeInterval(3_600), Draft.time(at: 1_439, on: now))
        }
    }

    @ViewBuilder private func methodMenu(_ draft: Binding<Draft>) -> some View {
        let value = draft.wrappedValue
        let days = Int(value.days.trimmed) == 1 ? "day before" : "days before"
        let hours = value.savedHours?.amount == 1 ? "hour before" : "hours before"
        let title = switch value.method { case .days: days; case .date: "On a date"; case .savedHours: hours }
        if canUseExactDate || value.savedHours != nil || value.method == .date {
            Menu {
                Picker("Reminder type", selection: draft.method) {
                    Text(Method.days.rawValue).tag(Method.days)
                    if canUseExactDate || value.method == .date { Text(Method.date.rawValue).tag(Method.date) }
                    if value.savedHours != nil { Text(Method.savedHours.rawValue).tag(Method.savedHours) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                SheetMenuLabel(title: title)
            }
            .sheetMenu()
            .accessibilityLabel("Reminder type: \(value.method.rawValue)")
        } else {
            Text(title)
        }
    }

    /// When it will arrive, or what to fix.
    @ViewBuilder private func caption(_ method: Method, reminder: RenewalReminder?, renewal: Day?, now: Date) -> some View {
        Group {
            if method == .days && reminder == nil {
                Text("Enter 1 to 365 days.").foregroundStyle(Palette.negative)
            } else if method == .date {
                Text(reminder == nil ? "Choose a future time before the next renewal date." : "One-time reminder for this renewal.")
                    .foregroundStyle(reminder == nil ? Palette.negative : Palette.muted)
            } else if let reminder, let renewal, let date = reminder.date(for: renewal) {
                Text(date > now ? "Next one \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))"
                                : "The time for this renewal has passed. It starts with the next one.")
                    .foregroundStyle(Palette.muted)
            }
        }
        .font(.system(size: 11.5))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func addReminder() {
        let used = Set(drafts.filter { $0.method == .days }.compactMap { Int($0.days) })
        let defaultDays = RenewalReminderTiming().amount
        let next = (defaultDays...365).first { !used.contains($0) } ?? 1
        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) { drafts.append(Draft(days: next)) }
    }
}

private struct DaysField: View {
    @Binding var days: String
    let invalid: Bool
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Days before renewal", text: $days)
            .labelsHidden().monospacedDigit().multilineTextAlignment(.center)
            .focused($focused)
            .sheetField(focused: focused, invalid: invalid)
            .frame(width: 44)
    }
}
