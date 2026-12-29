import PocketCore
import SwiftUI

// What Pocket's sheets are made of: a header, cards of rows like the ones in Settings, and a footer that never scrolls away.

extension View {
    /// The background, text and accent of a sheet, at the width it needs and as tall as its content.
    func sheetSurface(width: CGFloat) -> some View {
        frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(Palette.ink)
            .tint(Palette.accent)
            .background { Palette.bg.ignoresSafeArea() }
            .presentationBackground(Palette.bg)
    }

    /// A text field's box, for a field that sits in a card. The border answers focus and errors.
    func sheetField(focused: Bool, invalid: Bool = false, height: CGFloat = 28) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return textFieldStyle(.plain)
            .padding(.horizontal, 9)
            .frame(height: height)
            .background(Palette.bg, in: shape)
            .overlay(shape.strokeBorder(invalid ? Palette.negative : focused ? Palette.accent.opacity(0.75) : Palette.line,
                                        lineWidth: focused || invalid ? 1.25 : 1))
    }
}

struct SheetHeader<Icon: View, Accessory: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var icon: Icon
    @ViewBuilder var accessory: Accessory

    init(_ title: String, note: String? = nil, @ViewBuilder icon: () -> Icon = { EmptyView() },
         @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.note = note
        self.icon = icon()
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 11) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.display(20, .semibold)).tracking(-0.2).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let note { Text(note).font(.system(size: 12.5)).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.middle) }
            }
            Spacer(minLength: 8)
            accessory
        }
    }
}

/// A glyph on an accent tile, for a sheet that isn't about one category or brand.
struct SheetIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.accent)
            .frame(width: 36, height: 36)
            .background(Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct SheetCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .modifier(SurfaceElevationModifier(radius: 14))
    }
}

/// A label with its control at the end. Tighter than a row in Settings, so a whole form fits without scrolling.
struct SheetRow<Trailing: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                if let note {
                    Text(note).font(.system(size: 11.5)).foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.leading, 14).padding(.trailing, 9).padding(.vertical, 8)
    }
}

/// A switch with the reason to use it. A click anywhere on the row flips it.
struct SheetToggleRow: View {
    let title: String
    var note: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        // The switch sits over a button as wide as the row, so the words answer the press too.
        Button { isOn.toggle() } label: {
            SheetRow(title: title, note: note) { Color.clear.frame(width: 36, height: 20) }.contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle()).focusable(false).accessibilityHidden(true)
        .overlay(alignment: .trailing) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden().padding(.trailing, 14)
                .accessibilityHint(note ?? "")
        }
    }
}

/// The current choice, with the arrows of a pop-up button.
struct SheetMenuLabel: View {
    let title: String
    var symbol: String? = nil
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(tint ?? Palette.muted) }
            Text(title).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Palette.muted)
        }
    }
}

extension View {
    /// Makes a `Menu` look like the pop-up buttons in Settings.
    func sheetMenu() -> some View {
        menuStyle(.button).menuIndicator(.hidden).buttonStyle(SettingsButtonStyle()).fixedSize()
    }
}

struct SheetCategoryRow: View {
    let income: Bool
    let category: String?
    let onPick: (String?) -> Void

    var body: some View {
        let chosen = Categories.find(category)
        SheetRow(title: "Category") {
            Menu {
                CategoryPicker(income: income, category: category, onPick: onPick).pickerStyle(.inline)
            } label: {
                SheetMenuLabel(title: category == nil ? "None" : CategoryPicker.name(category), symbol: chosen?.symbol,
                               tint: chosen.map { Categories.tint($0.id, cents: income ? 1 : -1) })
            }
            .sheetMenu()
            .accessibilityLabel("Category: \(category == nil ? "None" : CategoryPicker.name(category))")
        }
    }
}

struct SheetFrequencyRow: View {
    let title: String
    var options = Frequency.allCases
    @Binding var frequency: Frequency

    var body: some View {
        SheetRow(title: title) {
            Menu {
                Picker(title, selection: $frequency) { ForEach(options) { Text($0.longName).tag($0) } }
                    .pickerStyle(.inline).labelsHidden()
            } label: {
                SheetMenuLabel(title: frequency.longName)
            }
            .sheetMenu()
            .accessibilityLabel("\(title): \(frequency.longName)")
        }
    }
}

/// A day, with a calendar that opens from it.
struct SheetDayRow: View {
    let title: String
    @Binding var date: Date
    var body: some View { SheetRow(title: title) { DayButton(title: title, date: $date) } }
}

struct DayButton: View {
    @EnvironmentObject private var store: Store
    let title: String
    @Binding var date: Date
    var to: Date? = nil
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: { SheetMenuLabel(title: name) }
            .buttonStyle(SettingsButtonStyle())
            .accessibilityLabel("\(title): \(date.formatted(date: .long, time: .omitted))")
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                DayCalendar(label: title, date: Binding(get: { date }, set: { date = $0; picking = false }), to: to)
                    .padding(12)
                    .presentationBackground(Palette.surface)
            }
    }

    private var name: String {
        let day = Day(date)
        let sameYear = day.yearMonth.year == store.today.yearMonth.year
        let full = date.formatted(sameYear ? .dateTime.weekday(.abbreviated).month(.abbreviated).day()
                                           : .dateTime.month(.abbreviated).day().year())
        switch day.days(until: store.today) {
        case 0: return "Today"
        case 1: return "Yesterday"
        case -1: return "Tomorrow"
        default: return full
        }
    }
}

/// How many payments are left. Empty means it never ends, unless a number is `required`.
struct SheetCountRow: View {
    let title: String
    var required = false
    @Binding var count: String
    @FocusState private var focused: Bool

    var body: some View {
        SheetRow(title: title) {
            TextField(title, text: $count, prompt: Text(required ? "e.g. 6" : "No end").foregroundStyle(Palette.placeholder))
                .labelsHidden().font(.system(size: 12.5)).monospacedDigit().multilineTextAlignment(.trailing)
                .focused($focused)
                .sheetField(focused: focused)
                .frame(width: 84)
                .accessibilityHint(required ? "" : "Leave empty if it never ends")
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }
}

/// What went wrong. Belongs above the buttons, where it can't be scrolled out of sight.
struct SheetError: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Palette.negative)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
