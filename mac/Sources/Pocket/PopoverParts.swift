import PocketCore
import SwiftUI

// What Plan's popovers are made of: a header like a row in the list, a group of rows to change, and wide buttons.

extension View {
    /// The popover puts the cursor in its first field, which rarely needs changing, so this takes it out again.
    func popoverCard(typing: FocusState<Bool>.Binding) -> some View {
        foregroundStyle(Palette.ink)
            .padding(16)
            .frame(width: 300)
            .onAppear { DispatchQueue.main.async { typing.wrappedValue = false } }
    }
}

struct PopoverHeader<Icon: View>: View {
    @EnvironmentObject private var store: Store
    let title: String
    let note: String
    let cents: Cents?
    var charged: Charge? = nil
    @ViewBuilder var icon: Icon

    var body: some View {
        HStack(spacing: 11) {
            icon
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(note).lineLimit(1).font(.callout).foregroundStyle(Palette.muted)
            }
            Spacer(minLength: 8)
            if let cents {
                Text(store.string(cents, charged)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(cents > 0 ? Palette.accent : Palette.ink).fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PopoverRows<Rows: View>: View {
    @ViewBuilder var rows: Rows
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(spacing: 0) { rows }
            .background(Palette.bg)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.line))
    }
}

struct PopoverDivider: View {
    var body: some View { Rectangle().fill(Palette.line).frame(height: 1) }
}

struct RowChevron: View {
    var body: some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.muted)
    }
}

struct PopoverRow<Value: View>: View {
    let title: String
    @ViewBuilder var value: Value
    var body: some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            value
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12).frame(height: 38)
        .contentShape(Rectangle())
    }
}

struct PopoverAmountRow: View {
    @EnvironmentObject private var store: Store
    let title: String
    @Binding var text: String
    let typing: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            // The whole row starts typing, not only the few digits at its end.
            Button { typing.wrappedValue = true } label: { PopoverRow(title: title) { EmptyView() } }
                .buttonStyle(RowButtonStyle()).focusable(false).accessibilityHidden(true)
            HStack(spacing: 1) {
                Text(store.money.symbol).foregroundStyle(Palette.muted).accessibilityHidden(true).allowsHitTesting(false)
                TextField(title, text: $text, prompt: Text(store.money.placeholder).foregroundStyle(Palette.placeholder))
                    .textFieldStyle(.plain).fontWeight(.medium).monospacedDigit().fixedSize()
                    .focused(typing).amountInput($text)
                    .onSubmit(onSubmit)
            }
            .font(.system(size: 13)).padding(.trailing, 12)
        }
        .background(Palette.accent.opacity(typing.wrappedValue ? 0.08 : 0))
    }
}

/// A day, with a calendar beside it to change it.
struct PopoverDayRow: View {
    let title: String
    let value: String
    @Binding var date: Date
    var from: Date? = nil
    var to: Date? = nil
    let typing: FocusState<Bool>.Binding
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            PopoverRow(title: title) {
                Text(value).fontWeight(.medium)
                RowChevron()
            }
        }
        .buttonStyle(RowButtonStyle())
        // Closing the calendar would put the cursor in the amount.
        .onChange(of: picking) { if !picking { DispatchQueue.main.async { typing.wrappedValue = false } } }
        .accessibilityLabel("\(title) \(date.formatted(date: .long, time: .omitted))")
        .popover(isPresented: $picking, arrowEdge: .trailing) {
            DayCalendar(label: title, date: $date, from: from, to: to)
                .padding(12)
                .onChange(of: date) { picking = false }
                .presentationBackground(Palette.surface)
        }
    }
}

/// A row that's a button from edge to edge.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }
    private struct Label: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.09 : hover ? 0.04 : 0))
                .onHover { hover = $0 }
        }
    }
}

/// Fills the width it's given, so stacked buttons share both edges.
struct WideButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, prominent: prominent) }
    private struct Label: View {
        let configuration: Configuration
        let prominent: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.system(size: 13, weight: prominent ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(!prominent ? Palette.ink : enabled ? Palette.onAccent : Palette.muted)
                .frame(maxWidth: .infinity).frame(height: prominent ? 36 : 32)
                .background {
                    shape.fill(!prominent ? Color.primary.opacity(0.06) : enabled ? Palette.accent : Palette.disabled)
                    shape.fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.05 : 0))
                }
                .opacity(enabled || prominent ? 1 : 0.4)
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}
