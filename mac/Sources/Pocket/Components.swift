import AppKit
import PocketCore
import SwiftUI

extension Categories {
    private static func adaptiveTint(_ color: NSColor, light: NSColor? = nil) -> Color {
        // Slightly deeper in light mode so the glyph keeps its contrast on the tinted tile.
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? color : light ?? color.blended(withFraction: 0.22, of: .black) ?? color
        })
    }

    private static let purpleTint = adaptiveTint(.systemPurple)
    private static let blueTint = adaptiveTint(.systemBlue)
    private static let orangeTint = adaptiveTint(.systemOrange)
    private static let indigoTint = adaptiveTint(.systemIndigo)
    private static let brownTint = adaptiveTint(.systemBrown)
    private static let pinkTint = adaptiveTint(.systemPink)
    private static let tealTint = adaptiveTint(.systemTeal)

    /// Tells subscriptions apart, in the order `SubscriptionSummary.colors(of:)` counts. The web app uses the same ones.
    /// In light mode orange and teal are the web app's exact values: deep enough for a white initial, without turning brown.
    static let subscriptionTints = [blueTint, adaptiveTint(.systemOrange, light: NSColor(srgbRed: 0.722, green: 0.373, blue: 0.047, alpha: 1)),
                                    purpleTint, adaptiveTint(.systemTeal, light: NSColor(srgbRed: 0.071, green: 0.486, blue: 0.561, alpha: 1)),
                                    pinkTint, indigoTint, brownTint]

    /// One hue per category, shared with Pocket Sync and the web app. Red stays reserved for "below zero".
    static func tint(_ id: String?, cents: Cents) -> Color {
        switch id {
        case "games": return purpleTint
        case "subscriptions": return blueTint
        case "bills", "fun": return orangeTint
        case "apps": return indigoTint
        case "food": return brownTint
        case "shopping": return pinkTint
        case "transport": return tealTint
        case "pay", "gift", "refund", "start", "otherin": return Palette.accent
        default: return cents > 0 ? Palette.accent : Color.secondary
        }
    }
}

/// The categories for spending or income, with "None" first. Goes inside a menu or a form.
struct CategoryPicker: View {
    let income: Bool
    let category: String?
    let onPick: (String?) -> Void

    var body: some View {
        Picker("Category", selection: Binding(get: { category }, set: onPick)) {
            Text("None").tag(String?.none)
            Divider()
            // A starting balance, or a category from another version of Pocket, stays selectable while it's the current one.
            if let category, !choices.contains(where: { $0.id == category }) { Text(Self.name(category)).tag(Optional(category)) }
            ForEach(choices) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) }
        }
        .labelsHidden()
    }

    private var choices: [PocketCore.Category] { income ? Categories.income : Categories.spending }

    static func name(_ id: String?) -> String {
        id == Categories.start ? "Starting balance" : Categories.find(id)?.name ?? id ?? "None"
    }
}

/// A category glyph on a tile of its own hue.
struct CategoryIcon: View {
    var category: String?
    var cents: Cents
    var size: CGFloat = 32
    /// Overrides the category's glyph (clock for one-time plans, repeat for rules).
    var symbol: String? = nil
    /// Shown in gray when no category is set, instead of the generic in/out arrow.
    var placeholder: String? = nil

    var body: some View {
        let empty = category == nil && placeholder != nil
        let tint = empty ? Color.secondary : Categories.tint(category, cents: cents)
        Image(systemName: empty ? placeholder! : symbol ?? Categories.symbol(category, cents: cents))
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(tint.opacity(empty ? 0.08 : 0.14)))
            .accessibilityHidden(true)
    }
}

/// A row in History, Coming up or Repeating.
struct MoneyRow: View {
    var category: String?
    var symbol: String? = nil
    var title: String
    var tag: String? = nil
    var note: String
    var cents: Cents
    /// Shown instead of `cents` when it was paid in another currency.
    var charged: Charge? = nil
    var rightNote: String? = nil
    var rightNegative = false
    var selected = false
    var dimmed = false
    var handlesHoverBackground = true
    @EnvironmentObject var store: Store

    var body: some View {
        MoneyRowContent(
            category: category,
            symbol: symbol,
            title: title,
            tag: tag,
            note: note,
            cents: cents,
            charged: charged,
            rightNote: rightNote,
            rightNegative: rightNegative,
            selected: selected,
            dimmed: dimmed,
            handlesHoverBackground: handlesHoverBackground,
            money: store.money
        )
    }
}

/// Store-free row layout so scrolling lists do not subscribe every row to `Store` or attach duplicate hover tracking.
struct MoneyRowContent: View {
    var category: String?
    var symbol: String? = nil
    var title: String
    var tag: String? = nil
    var note: String
    var cents: Cents
    /// Shown instead of `cents` when it was paid in another currency.
    var charged: Charge? = nil
    var rightNote: String? = nil
    var rightNegative = false
    var selected = false
    var dimmed = false
    var handlesHoverBackground = true
    var money: Money
    @State private var hovering = false

    var body: some View {
        let row = HStack(spacing: 11) {
            CategoryIcon(category: category, cents: cents, size: 32, symbol: symbol)
                .opacity(dimmed ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let tag {
                        Text(tag).font(.caption2.weight(.semibold)).foregroundStyle(Palette.muted)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.line))
                    }
                }
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            .opacity(dimmed ? 0.55 : 1)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                amountText
                    .monospacedDigit()
                    .fixedSize()
                if let rightNote {
                    Text(rightNote).font(.system(size: 11.5)).monospacedDigit()
                        .foregroundStyle(rightNegative ? Palette.negative : Palette.muted)
                }
            }
            .opacity(dimmed ? 0.55 : 1)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)

        if handlesHoverBackground {
            row
                .background(
                    // Concentric inside Card (outer 14 = inner 10 + padding 4).
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Palette.accent.opacity(0.14) : hovering ? Color.primary.opacity(0.045) : .clear)
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        } else {
            row
        }
    }

    private var amountText: Text {
        let color = cents > 0 ? Palette.accent : Palette.ink
        let quiet = cents > 0 ? Palette.accentMuted : Palette.muted
        let base = (charged.map { Money(currency: $0.currency) } ?? money).quietCents(charged?.cents ?? cents, size: 13.5, weight: .semibold, color: color, quiet: quiet, smallCents: false)
        guard cents > 0 else { return base }
        return Text("\(Text("+").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(quiet))\(base)")
    }
}

/// Tactile press-down feedback and concentric hover fill for clickable rows inside `Card`.
struct MoneyRowButtonStyle: ButtonStyle {
    var selected = false
    var onHoverChange: ((Bool) -> Void)? = nil

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, selected: selected, onHoverChange: onHoverChange)
    }

    private struct Row: View {
        let configuration: Configuration
        let selected: Bool
        let onHoverChange: ((Bool) -> Void)?
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            configuration.label
                .background(
                    shape.fill(
                        selected
                            ? Palette.accent.opacity(configuration.isPressed ? 0.20 : 0.14)
                            : Color.primary.opacity(configuration.isPressed ? 0.085 : hovering ? 0.045 : 0)
                    )
                )
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.992 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { isHovering in
                    hovering = isHovering
                    onHoverChange?(isHovering)
                }
        }
    }
}

/// Layered surface elevation: subtle ring + lift + ambient shadow in light mode, crisp hairline ring in dark mode.
struct SurfaceElevationModifier: ViewModifier {
    var radius: CGFloat = 14
    var borderColor: Color? = nil
    var borderWidth: CGFloat = 1
    var focusRingColor: Color? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let stroke = borderColor ?? (contrast == .increased ? Palette.line : colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07))
        content
            .background {
                // Cast shadows from the card shape itself rather than rasterizing the entire card subtree offscreen.
                if colorScheme == .dark {
                    shape.fill(Palette.surface)
                } else {
                    ZStack {
                        shape.fill(Palette.surface)
                            .shadow(color: .black.opacity(0.03), radius: 5, y: 2)
                        shape.fill(Palette.surface)
                            .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                    }
                }
            }
            .overlay(shape.strokeBorder(stroke, lineWidth: borderWidth))
            .overlay {
                if let focusRingColor {
                    RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                        .strokeBorder(focusRingColor.opacity(0.18), lineWidth: 3)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// A rounded card like the web app's, with concentric inner padding (outer 14 = inner 10 + padding 4).
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(4)
            .modifier(SurfaceElevationModifier(radius: 14))
    }
}

extension View {
    /// The surface of a card that holds figures rather than rows. Same as the cash-flow card in Categories.
    func panel() -> some View {
        padding(.horizontal, 18).padding(.vertical, 16)
            .modifier(SurfaceElevationModifier(radius: 16))
    }
}

/// A segmented control quieter than the system's, so the numbers it changes stay the loudest thing on screen.
struct QuietSwitch<Value: Hashable>: View {
    let label: String
    let options: [(title: String, spoken: String, value: Value)]
    @Binding var selection: Value
    var optionWidth: CGFloat = 46
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var index: Int { options.firstIndex { $0.value == selection } ?? 0 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                Text(options[i].title)
                    .font(.system(size: 13, weight: i == index ? .semibold : .medium))
                    .foregroundStyle(i == index ? Color.primary : Palette.muted)
                    .frame(width: optionWidth, height: 26)
            }
        }
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.18) : .white)
                .shadow(color: .black.opacity(0.11), radius: 1, y: 1)
                .shadow(color: .black.opacity(0.05), radius: 3, y: 1)
                .frame(width: optionWidth)
                .offset(x: optionWidth * CGFloat(index))
        }
        // Changes on the press, and follows a press that slides to another option.
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { choose(Int(($0.location.x / optionWidth).rounded(.down))) })
        .padding(2)
        // Concentric: inner thumb cornerRadius 7 + padding 2 = outer 9.
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 9, style: .continuous))
        .focusable(interactions: .activate).focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { choose(index + ($0.key == .rightArrow ? 1 : -1)); return .handled }
        .fixedSize()
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(options.indices, id: \.self) { Text(options[$0].spoken).tag(options[$0].value) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func choose(_ i: Int) {
        let i = min(max(i, 0), options.count - 1)
        guard i != index else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { selection = options[i].value }
    }
}

struct SectionTitle: View {
    var title: String
    /// Leads `meta`, and stands out from it.
    var amount: Text? = nil
    var meta: String? = nil
    var inset: CGFloat = 4
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(title).font(.display(17, .semibold))
            Spacer()
            if let amount { amount.monospacedDigit() }
            if let meta { Text(meta).font(.callout).foregroundStyle(Palette.muted).monospacedDigit() }
        }
        .padding(.horizontal, inset)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A selectable capsule (frequency, category).
struct Chip: View {
    var title: String
    var symbol: String? = nil
    var on: Bool
    var action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(title)
            }
            .font(.callout)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .foregroundStyle(on ? Palette.bg : Color.primary)
            .background(on ? Color.primary : Palette.chip, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The row of quick-add buttons.
struct QuickBar: View {
    @EnvironmentObject var store: Store
    var onAsk: (Preset) -> Void
    @StateObject private var scroll = PresetScrollState()

    var body: some View {
        HStack(spacing: 4) {
            PresetScroller(state: scroll, presets: store.ledger.presets, money: store.money, onUse: use)
                .frame(height: 34)
                .mask {
                    HStack(spacing: 0) {
                        if scroll.canScrollBack {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 14)
                        }
                        Color.black
                        if scroll.canScrollForward {
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: 16)
                        }
                    }
                }
            if scroll.overflows {
                HStack(spacing: 1) {
                    Button { scroll.page(-1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.muted.opacity(scroll.canScrollBack ? 1 : 0.35))
                    }
                    .buttonStyle(RoundButtonStyle(size: 24))
                    .disabled(!scroll.canScrollBack)
                    .help("Previous quick-add buttons")
                    .accessibilityLabel("Previous quick-add buttons")
                    Button { scroll.page(1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Palette.muted.opacity(scroll.canScrollForward ? 1 : 0.35))
                    }
                    .buttonStyle(RoundButtonStyle(size: 24))
                    .disabled(!scroll.canScrollForward)
                    .help("Next quick-add buttons")
                    .accessibilityLabel("Next quick-add buttons")
                }
            }
        }
    }

    private func use(_ p: Preset) {
        guard !scroll.suppressActivation else { return }
        guard let c = p.cents else { onAsk(p); return }
        store.addEntry(cents: p.sign * c, label: p.label, day: store.today, category: p.category)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// A failed write is visible where the user is working, until a write succeeds.
struct SaveFailureView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if let error = store.saveError {
            VStack(alignment: .leading, spacing: 4) {
                Label(store.loadError == nil ? "Your last change wasn't saved" : "Your saved data couldn't be opened", systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold))
                Text(store.loadError == nil ? "Your saved balance is unchanged. Try the action again."
                     : "Your file is preserved. Restore a backup in Settings, or repair the file and try opening it again.")
                    .font(.system(size: 12)).foregroundStyle(Palette.ink)
                Text(error).font(.system(size: 11.5)).foregroundStyle(Palette.muted).textSelection(.enabled)
                if store.loadError != nil {
                    HStack(spacing: 8) {
                        Button("Show Data in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
                        Button("Try Again") { store.retryLoadingData() }
                    }
                    .buttonStyle(SettingsButtonStyle())
                    .padding(.top, 4)
                }
            }
            .foregroundStyle(Palette.negative)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.negative.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Palette.negative.opacity(0.2)))
            .accessibilityElement(children: .contain)
        }
    }
}

/// The one-time suggestion to tell someone about Pocket. "Not now" hides it for good;
/// Share Pocket… in the menus stays available either way.
struct SharePromptView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        if store.showSharePrompt {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Label("Know someone who'd like Pocket?", systemImage: "heart").font(.callout).lineLimit(2)
                Spacer(minLength: 0)
                Button("Not now") { store.dismissSharePrompt() }.buttonStyle(AccentLinkButtonStyle(color: Palette.muted)).fixedSize()
                Button("Share…") { store.shareFromPrompt() }.buttonStyle(AccentLinkButtonStyle()).fixedSize()
            }
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .contain)
        }
    }
}

/// "Added −$6.50 · Coffee", with entry actions in a calm completion banner.
struct EntryReceiptView: View {
    @EnvironmentObject var store: Store
    @State private var undoError: String?
    var onEdit: (WindowRequest) -> Void

    var body: some View {
        if let receipt = store.receipt {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            VStack(alignment: .leading, spacing: 5) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        receiptMessage(receipt.text).fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 8)
                        actions(for: receipt)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        receiptMessage(receipt.text)
                        actions(for: receipt)
                            .padding(.leading, 20)
                    }
                }
                if let undoError {
                    Text(undoError).font(.caption).foregroundStyle(Palette.negative)
                        .padding(.leading, 20)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.accent.opacity(0.08), in: shape)
            .overlay(shape.strokeBorder(Palette.accent.opacity(0.18), lineWidth: 1))
            .onChange(of: receipt.target) { undoError = nil }
            .accessibilityElement(children: .contain)
        }
    }

    private func receiptMessage(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    @ViewBuilder
    private func actions(for receipt: EntryReceipt) -> some View {
        HStack(spacing: 12) {
            if case .editEntry(let id) = receipt.target,
               let entry = store.ledger.entries.first(where: { $0.id == id }) {
                Button("Undo") { undoError = store.undoEntryReceipt(id) }
                    .buttonStyle(ReceiptActionButtonStyle(prominent: true))
                    .fixedSize()
                    .help("Undo the entry just added")
                if store.canSaveAsPreset(entry) {
                    Button("Save as button") { store.saveAsPreset(id) }
                        .buttonStyle(ReceiptActionButtonStyle())
                        .fixedSize()
                        .help("Make a quick-add button for “\(entry.label)”, so next time it's one click or ⌘-number")
                }
            }
            Button("Edit") { onEdit(receipt.target) }
                .buttonStyle(ReceiptActionButtonStyle())
                .fixedSize()
                .accessibilityLabel(receipt.target == .section(.settings) ? "Edit quick-add buttons" : "Edit the entry just saved")
        }
    }
}

private struct ReceiptActionButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, prominent: prominent) }
    private struct Label: View {
        let configuration: Configuration
        let prominent: Bool
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: prominent ? .semibold : .medium))
                .foregroundStyle(Palette.accent)
                .underline(hover, color: Palette.accent)
                .opacity(configuration.isPressed ? 0.65 : 1)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// Shrinks a little while pressed. Feedback lands on mouse-down, not on release.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
    }
}

/// Round icon button for chrome: the fill appears on hover and deepens on press, the way toolbar items do.
struct RoundButtonStyle: ButtonStyle {
    var size: CGFloat = 26
    func makeBody(configuration: Configuration) -> some View { RoundLabel(configuration: configuration, size: size) }
    private struct RoundLabel: View {
        let configuration: Configuration
        let size: CGFloat
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .frame(width: size, height: size)
                .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.07 : 0)))
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Semantic pill showing balance runway (green when safe, red when warning), clickable to open Plan.
struct RunwayStatusPill: View {
    let runway: Projection.Runway
    let range: Int
    var fontSize: CGFloat = 11.5
    var action: () -> Void

    var body: some View {
        let words = runway.text(range)
        let tone = runway.warn ? Palette.negative : Palette.accent
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: runway.warn ? "chart.line.downtrend.xyaxis" : "chart.line.uptrend.xyaxis")
                    .font(.system(size: fontSize - 1, weight: .semibold))
                    .foregroundStyle(tone)
                Text(words.lead)
                    .foregroundStyle(runway.warn ? tone.opacity(0.88) : Palette.muted)
                Text(words.strong)
                    .fontWeight(.semibold)
                    .foregroundStyle(tone)
                Image(systemName: "chevron.right")
                    .font(.system(size: max(8.5, fontSize - 2.5), weight: .bold))
                    .foregroundStyle(tone.opacity(0.65))
                    .padding(.leading, 1)
            }
            .font(.system(size: fontSize, weight: .medium))
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(StatusPillButtonStyle(tone: tone))
        .help("Open Plan to see the forecast")
    }
}

struct StatusPillButtonStyle: ButtonStyle {
    let tone: Color
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, tone: tone) }
    private struct Label: View {
        let configuration: Configuration
        let tone: Color
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            configuration.label
                .padding(.leading, 8)
                .padding(.trailing, 7)
                .padding(.vertical, 4)
                .background(shape.fill(tone.opacity(configuration.isPressed ? 0.16 : hover ? 0.13 : 0.085)))
                .overlay(shape.strokeBorder(tone.opacity(hover ? 0.24 : 0.16), lineWidth: 1))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

struct QuietInlineLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }
    private struct Label: View {
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(shape.fill(Color.primary.opacity(configuration.isPressed ? 0.09 : hover ? 0.05 : 0)))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Filled primary action in the brand accent color, staying unmistakable even when the window isn't active.
struct AccentButtonStyle: ButtonStyle {
    var fullWidth = true
    func makeBody(configuration: Configuration) -> some View {
        AccentLabel(configuration: configuration, fullWidth: fullWidth)
    }
    private struct AccentLabel: View {
        let configuration: Configuration
        let fullWidth: Bool
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(enabled ? Palette.onAccent : Palette.muted)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(enabled ? Palette.accent : Palette.disabled)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.black.opacity(configuration.isPressed ? 0.14 : hover ? 0.07 : 0))
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Text action styled in Pocket's accent color instead of system blue.
struct AccentLinkButtonStyle: ButtonStyle {
    var color = Palette.accent
    func makeBody(configuration: Configuration) -> some View {
        AccentLinkLabel(configuration: configuration, color: color)
    }
    private struct AccentLinkLabel: View {
        let configuration: Configuration
        let color: Color
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(.callout.weight(.medium))
                .foregroundStyle(enabled ? color : Palette.muted.opacity(0.6))
                .underline(hover && enabled, color: color)
                .opacity(configuration.isPressed ? 0.72 : 1)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

enum AmountInput {
    /// Keeps only characters valid in a typed or pasted amount: ASCII digits, `.` and `,`,
    /// plus a single leading `+`, `-`, or `−` when `allowsSign` is true.
    static func filter(_ text: String, allowsSign: Bool = false) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for ch in text {
            if ("0"..."9").contains(ch) || ch == "." || ch == "," {
                result.append(ch)
            } else if allowsSign && result.isEmpty && (ch == "+" || ch == "-" || ch == "−") {
                result.append(ch)
            }
        }
        return result
    }
}

extension View {
    func amountInput(_ text: Binding<String>, allowsSign: Bool = false) -> some View {
        onChange(of: text.wrappedValue) { _, newValue in
            let filtered = AmountInput.filter(newValue, allowsSign: allowsSign)
            if filtered != newValue { text.wrappedValue = filtered }
        }
    }
}

/// A month to pick a day from. SwiftUI's graphical DatePicker is the same control, stuck with a gray box behind it.
struct DayCalendar: NSViewRepresentable {
    let label: String
    @Binding var date: Date
    var from: Date? = nil
    var to: Date? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = .yearMonthDay
        picker.isBordered = false
        picker.drawsBackground = false
        picker.setAccessibilityLabel(label)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.pick(_:))
        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentHuggingPriority(.required, for: .vertical)
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.parent = self
        picker.minDate = from
        picker.maxDate = to
        if picker.dateValue != date { picker.dateValue = date }
    }

    @MainActor final class Coordinator: NSObject {
        var parent: DayCalendar
        init(_ parent: DayCalendar) { self.parent = parent }
        @objc func pick(_ picker: NSDatePicker) { parent.date = picker.dateValue }
    }
}

/// The amount, typed large. SwiftUI's plain TextField can clip its field editor when a large-font
/// value is cleared while focused, so this keeps the native control and its editor at the same size.
struct AmountField: NSViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    var size: CGFloat = 28
    var placeholder = "0.00"
    var textColor: NSColor = .labelColor
    var placeholderColor: NSColor = Palette.placeholderNS
    var showFocusRing = true
    var tightHeight = false
    var allowsSign = true
    var accessibilityLabel = "Amount"
    var accessibilityHelp = "Enter an amount with up to two decimal places. Return moves to the description or saves the entry."
    @Environment(\.isEnabled) private var enabled
    let onSubmit: () -> Void

    final class Control: NSTextField {
        var height: CGFloat = 40
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }
    }

    static func font(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let tabular = rounded.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
            NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]])
        return NSFont(descriptor: tabular, size: size) ?? base
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Control {
        let field = Control()
        let font = Self.font(size)
        field.font = font
        field.height = tightHeight ? ceil(font.ascender - font.descender + font.leading) : (size * 1.4).rounded()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = showFocusRing ? .exterior : .none
        field.textColor = textColor
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .font: field.font!, .foregroundColor: placeholderColor
        ])
        field.setAccessibilityLabel(accessibilityLabel)
        field.setAccessibilityHelp(accessibilityHelp)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: Control, context: Context) {
        context.coordinator.parent = self
        field.isEnabled = enabled
        field.focusRingType = showFocusRing ? .exterior : .none
        field.textColor = textColor
        if let editor = field.currentEditor() as? NSTextView, editor.textColor != textColor {
            editor.textColor = textColor
        }
        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
                .font: field.font!, .foregroundColor: placeholderColor
            ])
        }
        field.setAccessibilityLabel(accessibilityLabel)
        field.setAccessibilityHelp(accessibilityHelp)
        if field.stringValue != text {
            field.stringValue = text
            if let editor = field.currentEditor() as? NSTextView {
                editor.string = text
                editor.font = field.font
                editor.textColor = textColor
                editor.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
            }
        }
        if focused && enabled && field.currentEditor() == nil {
            DispatchQueue.main.async { [weak field] in
                guard let field, context.coordinator.parent.focused, context.coordinator.parent.enabled,
                      field.currentEditor() == nil else { return }
                field.window?.makeFirstResponder(field)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AmountField
        init(_ parent: AmountField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let raw = field.stringValue
            let filtered = AmountInput.filter(raw, allowsSign: parent.allowsSign)
            if filtered != raw {
                let editor = field.currentEditor() as? NSTextView
                let selection = editor?.selectedRange()
                editor?.unmarkText()
                field.stringValue = filtered
                if let editor {
                    editor.string = filtered
                    editor.font = field.font
                    editor.textColor = parent.textColor
                    if let font = field.font {
                        editor.typingAttributes = [.font: font, .foregroundColor: parent.textColor]
                    }
                    if let selection {
                        let rawNS = raw as NSString
                        let prefix = rawNS.substring(to: min(selection.location, rawNS.length))
                        let newLocation = min((AmountInput.filter(prefix, allowsSign: parent.allowsSign) as NSString).length,
                                              (filtered as NSString).length)
                        editor.setSelectedRange(NSRange(location: newLocation, length: 0))
                    }
                }
            }
            if parent.text != filtered { parent.text = filtered }
        }
        func controlTextDidBeginEditing(_ notification: Notification) { parent.focused = true }
        func controlTextDidEndEditing(_ notification: Notification) { parent.focused = false }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.onSubmit()
            return true
        }
    }
}

/// Compact sliding toggle between money out (−) and money in (+). Responds on pointer-down.
private struct DirectionSwitch: View {
    @Binding var spent: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let optionWidth: CGFloat = 26

    var body: some View {
        let index = spent ? 0 : 1
        HStack(spacing: 0) {
            Image(systemName: "minus")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(spent ? Palette.ink : Palette.muted)
                .frame(width: optionWidth, height: 24)
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(spent ? Palette.muted : Palette.onAccent)
                .frame(width: optionWidth, height: 24)
        }
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(spent ? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.white) : Palette.accent)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0 : (spent ? 0.10 : 0.12)), radius: 1.5, y: 1)
                .frame(width: optionWidth, height: 24)
                .offset(x: optionWidth * CGFloat(index))
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let nextSpent = drag.location.x < optionWidth
            guard nextSpent != spent else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) { spent = nextSpent }
        })
        .padding(2)
        // Concentric: inner thumb 6.5 + padding 2 = outer 8.5.
        .background(RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(Color.primary.opacity(0.065)))
        .fixedSize()
        .help(spent ? "Money out. Click +, or type +, for money in." : "Money in. Click −, or type −, for money out.")
        .accessibilityElement()
        .accessibilityLabel(spent ? "Spent" : "Got money")
        .accessibilityHint("Switches between money out and money in")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) { spent.toggle() }
        }
    }
}

/// Subtle pill button used inside the Composer's bottom metadata row.
private struct ComposerChipStyle: ButtonStyle {
    var tinted: Color? = nil
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, tinted: tinted) }
    private struct Label: View {
        let configuration: Configuration
        let tinted: Color?
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tinted ?? Palette.muted)
                .padding(.leading, 7)
                .padding(.trailing, 9)
                .padding(.vertical, 4)
                .background {
                    if let tinted {
                        shape.fill(tinted.opacity(configuration.isPressed ? 0.18 : hover ? 0.15 : 0.11))
                    } else {
                        shape.fill(Color.primary.opacity(configuration.isPressed ? 0.10 : hover ? 0.06 : 0.035))
                    }
                }
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

/// Amount-first entry, shared by the menu and the window: direction, a large amount, then what it was for.
struct Composer: View {
    @EnvironmentObject var store: Store
    @ObservedObject var state: EditorState
    var amountSize: CGFloat = 28
    var showSaveTitle = false
    var onMore: (() -> Void)? = nil
    @State private var amountFocused = false
    @State private var pickingDate = false
    @FocusState private var labelFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canSave: Bool { Money.parse(state.amount) != nil }
    private var isFocused: Bool { amountFocused || labelFocused }
    private var categories: [PocketCore.Category] { state.spent ? Categories.spending : Categories.income }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1) }
    private var hasScheduleOverride: Bool { state.frequency != .once || state.day != store.today }

    private var dateLabel: String {
        let d = state.day
        if d == store.today { return "Today" }
        if d == store.today.adding(days: -1) { return "Yesterday" }
        if d == store.today.adding(days: 1) { return "Tomorrow" }
        return d.localDate.formatted(.dateTime.month(.abbreviated).day())
    }

    private var scheduleChipTitle: String {
        switch (state.frequency != .once, state.day != store.today) {
        case (false, false): "Date & repeat"
        case (false, true): dateLabel
        case (true, false): state.frequency.name
        case (true, true): "\(state.frequency.name) · \(dateLabel)"
        }
    }

    private var placeholderNS: NSColor {
        NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? NSColor(white: 0.45, alpha: 1) : NSColor(red: 0.62, green: 0.61, blue: 0.59, alpha: 1)
        }
    }

    var body: some View {
        let amountTextColor: NSColor = state.spent ? NSColor(Palette.ink) : NSColor(Palette.accent)
        let borderColor: Color? = state.error != nil ? Palette.negative : isFocused ? Palette.accent.opacity(0.78) : nil
        let borderWidth: CGFloat = (state.error != nil || isFocused) ? 1.25 : 1

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                DirectionSwitch(spent: $state.spent)
                HStack(spacing: 2) {
                    Text(store.money.symbol)
                        .font(.system(size: (amountSize * 0.78).rounded(), weight: .semibold, design: .rounded))
                        .foregroundStyle(state.spent ? Palette.muted : Palette.accent)
                        .accessibilityHidden(true)
                    AmountField(
                        text: $state.amount,
                        focused: $amountFocused,
                        size: amountSize,
                        placeholder: store.money.placeholder,
                        textColor: amountTextColor,
                        placeholderColor: placeholderNS,
                        showFocusRing: false
                    ) {
                        if state.label.trimmed.isEmpty { labelFocused = true } else { save() }
                    }
                    .frame(height: (amountSize * 1.32).rounded())
                }
                if canSave && !showSaveTitle {
                    Button(action: save) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: amountSize * 0.9))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Palette.onAccent, Palette.accent)
                    }
                    .buttonStyle(PressStyle())
                    .keyboardShortcut(.defaultAction)
                    .help(state.spent ? "Add spending · Return" : "Add money in · Return")
                    .accessibilityLabel(state.spent ? "Add spending" : "Add money in")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 7)
            .animation(spring, value: canSave)

            Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 12)

            TextField(
                "",
                text: $state.label,
                prompt: Text(state.spent ? "What was it for?" : "Where's it from?").foregroundStyle(Palette.placeholder)
            )
                .font(.system(size: 13.5))
                .foregroundStyle(Palette.ink)
                .textFieldStyle(.plain)
                .focused($labelFocused)
                .onSubmit(save)
                .accessibilityLabel("Description")
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 7)

            HStack(spacing: 8) {
                categoryMenu
                Spacer(minLength: 4)
                Button {
                    withAnimation(spring) { state.showDetails.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: state.frequency != .once ? "repeat" : "calendar")
                            .font(.system(size: 11, weight: .semibold))
                        Text(scheduleChipTitle)
                            .lineLimit(1)
                        Image(systemName: state.showDetails ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .opacity(0.65)
                    }
                }
                .buttonStyle(ComposerChipStyle(tinted: (hasScheduleOverride || state.showDetails) ? Palette.accent : nil))
                .help("Choose a date or repeat schedule right here")
                .accessibilityLabel("Date and repeat, \(scheduleChipTitle)")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, (showSaveTitle || state.showDetails) ? 8 : 9)
            .padding(.top, 1)

            if state.showDetails {
                inlineScheduleDrawer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if showSaveTitle {
                Button(state.spent ? "Add expense" : "Add money in", action: save)
                    .buttonStyle(AccentButtonStyle(fullWidth: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .modifier(SurfaceElevationModifier(
            radius: 14,
            borderColor: borderColor,
            borderWidth: borderWidth,
            focusRingColor: state.error != nil ? Palette.negative : isFocused ? Palette.accent : nil
        ))
        .animation(spring, value: state.spent)
        .animation(spring, value: state.showDetails)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
        .onChange(of: state.focusAmount) { _, _ in amountFocused = true }
        .onAppear { state.store = store }
    }

    private var inlineScheduleDrawer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Palette.line).frame(height: 1).padding(.horizontal, 12)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text(state.frequency == .once ? "Date" : "Starts")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 8)
                    Button { pickingDate = true } label: {
                        HStack(spacing: 5) {
                            Text(dateLabel)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Palette.ink)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(state.frequency == .once ? "Date" : "Starts") \(state.date.formatted(date: .long, time: .omitted))")
                    .popover(isPresented: $pickingDate, arrowEdge: .bottom) {
                        DayCalendar(label: "Date", date: Binding(
                            get: { state.date },
                            set: { state.date = $0; state.dateTouched = true; pickingDate = false }
                        ))
                        .padding(12)
                        .presentationBackground(Palette.surface)
                    }
                }

                HStack(spacing: 8) {
                    Text("Repeat")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.muted)
                    Spacer(minLength: 8)
                    Menu {
                        ForEach(Frequency.allCases) { f in
                            Button {
                                withAnimation(spring) { state.frequency = f }
                            } label: {
                                if state.frequency == f {
                                    Label(f.name, systemImage: "checkmark")
                                } else {
                                    Text(f.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(state.frequency.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(state.frequency == .once ? Palette.ink : Palette.accent)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            (state.frequency == .once ? Color.primary.opacity(0.05) : Palette.accent.opacity(0.11)),
                            in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        )
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Repeat, \(state.frequency.name)")
                }

                if state.isPlanned {
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { state.confirm },
                            set: { state.confirm = $0; state.confirmTouched = true }
                        )) {
                            Text("Ask me before logging")
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                        }
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        Spacer(minLength: 4)
                        if let onMore {
                            Button("More…", action: onMore)
                                .buttonStyle(AccentLinkButtonStyle())
                                .font(.system(size: 12))
                                .help("Open full entry options in the Pocket window")
                        }
                    }
                    .padding(.top, 1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 10)
        }
    }

    private var categoryMenu: some View {
        let chosen = state.category.flatMap(Categories.find)
        let tint: Color? = chosen.map { Categories.tint($0.id, cents: state.spent ? -1 : 1) }
        return Menu {
            ForEach(categories) { c in
                Button { state.category = c.id; state.categoryTouched = true } label: { Label(c.name, systemImage: c.symbol) }
            }
            Divider()
            Button("No category") { state.category = nil; state.categoryTouched = true }
            if let onMore {
                Divider()
                Button("Open full form…", action: onMore)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: chosen?.symbol ?? "tag")
                    .font(.system(size: 11, weight: .semibold))
                Text(chosen?.name ?? "Category")
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .opacity(0.65)
            }
        }
        .menuStyle(.button)
        .buttonStyle(ComposerChipStyle(tinted: tint))
        .menuIndicator(.hidden)
        .fixedSize()
        .help(chosen?.name ?? "Choose a category")
        .accessibilityLabel("Category, " + (chosen?.name ?? "none"))
    }

    private func save() {
        if !state.dateTouched { state.date = Date() }
        if state.label.trimmed.isEmpty && Money.parse(state.amount) != nil {
            labelFocused = true
            state.error = state.spent ? "Say what it was for." : "Say where it's from."
            return
        }
        state.save()
    }
}
