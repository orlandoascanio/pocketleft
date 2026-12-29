import AppKit
import PocketCore
import SwiftUI

/// How many subscriptions there are, and what they cost over a month or a year.
struct SubscriptionCostHeader<Action: View>: View {
    @EnvironmentObject private var store: Store
    let summary: SubscriptionSummary
    let without: Set<UUID>
    @Binding var period: CostPeriod
    var onReset: () -> Void
    var onStopPaying: () -> Void
    @ViewBuilder var action: Action
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { figures(month: 44, other: 28, gap: 20); Spacer(minLength: 0); action }
                HStack(spacing: 16) { figures(month: 30, other: 21, gap: 12); Spacer(minLength: 0); action }
                VStack(alignment: .leading, spacing: 14) { figures(month: 30, other: 21, gap: 12); action }
            }
            // The period sits right above the tiles because it's their amounts it changes.
            HStack(spacing: 16) {
                Group {
                    if without.isEmpty {
                        Text("What each one costs").font(.display(17, .semibold)).accessibilityAddTraits(.isHeader)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { saving; savingActions }
                            VStack(alignment: .leading, spacing: 6) { saving; savingActions }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PeriodSwitch(period: $period)
            }
            .frame(minHeight: 28)
        }
    }

    private var saving: some View {
        Text("You'd save \(store.money.string(summary.annual - summary.annual(without: without))) a year \(withoutText)")
            .fontWeight(.medium).foregroundStyle(Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var savingActions: some View {
        HStack(spacing: 6) {
            Button("I Stopped Paying", action: onStopPaying).help(SubscriptionRow.stopPayingHelp)
            Button("Put Back", action: onReset).help("Put everything back in the total")
        }
        .controlSize(.small).fixedSize()
    }

    /// How many, a month and a year: three figures on one line, their labels on the next.
    private func figures(month: CGFloat, other: CGFloat, gap: CGFloat) -> some View {
        let count = summary.active.count
        let annual = summary.annual(without: without), monthly = summary.monthly(without: without)
        return HStack(alignment: .firstTextBaseline, spacing: gap) {
            figure("Subscriptions", Text("\(count - without.count)").font(.system(size: other, weight: .semibold)), spoken: "\(count - without.count)", value: count - without.count,
                   suffix: without.isEmpty ? nil : "of \(count)")
            divider(month)
            figure("Per month", store.money.quietCents(monthly, size: month, weight: .bold, color: Palette.accent, quiet: Palette.accentMuted),
                   spoken: store.money.string(monthly), value: monthly)
            divider(month)
            figure("Per year", store.money.quietCents(annual, size: other), spoken: store.money.string(annual), value: annual)
        }
        .fixedSize()
    }

    private func figure(_ label: String, _ text: Text, spoken: String, value: Int, suffix: String? = nil) -> some View {
        ZStack(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                text.contentTransition(.numericText(value: Double(value)))
                if let suffix { Text(suffix).font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.muted) }
            }
            // Measured from the figure's baseline, so the labels line up whatever size the figures are.
            Text(label).font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] - Self.labelDrop }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0), value: value)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue([spoken, suffix].compactMap { $0 }.joined(separator: " "))
    }

    /// From the figures' baseline to their labels'.
    private static var labelDrop: CGFloat { 22 }

    /// From the top of the biggest figure down to the labels.
    private func divider(_ size: CGFloat) -> some View {
        let above = (size * 0.7).rounded()
        return Rectangle().fill(Palette.line).frame(width: 1, height: above + Self.labelDrop)
            .alignmentGuide(.firstTextBaseline) { _ in above }
    }

    private var withoutText: String {
        let names = summary.active.filter { without.contains($0.id) }.map(\.label)
        return names.count <= 2 ? "without \(names.joined(separator: " and "))" : "without these \(names.count)"
    }
}

extension Store {
    /// What something costs, as a positive amount in the currency it's billed in.
    func quiet(_ cents: Cents, _ charged: Charge?, size: CGFloat) -> Text {
        (charged.map { Money(currency: $0.currency) } ?? money).quietCents(-(charged?.cents ?? cents), size: size)
    }
}

extension Money {
    /// An amount whose whole units stand out: the currency sign and the cents are gray, and smaller in the big figures.
    func quietCents(_ cents: Cents, size: CGFloat, weight: Font.Weight = .semibold, color: Color? = nil, quiet: Color = Palette.muted,
                    smallCents: Bool? = nil) -> Text {
        let parts = parts(cents)
        let small = Font.system(size: smallCents ?? (size >= 20) ? (size * 0.58).rounded() : size, weight: weight)
        let whole = Text(parts.whole).font(.system(size: size, weight: weight))
        return Text("\(Text(parts.before).font(small).foregroundStyle(quiet))\(color.map { whole.foregroundStyle($0) } ?? whole)\(Text(parts.after).font(small).foregroundStyle(quiet))")
            .tracking(size >= 20 ? -size * 0.02 : 0)
    }
}

/// Month or Year. Quieter than the system's, whose dark selected half drew more attention than the costs it changes.
private struct PeriodSwitch: View {
    @Binding var period: CostPeriod
    @FocusState private var focused: Bool
    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let half = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 0) {
            option("Month", .month)
            option("Year", .year)
        }
        .background(alignment: period == .month ? .leading : .trailing) {
            half.fill(colorScheme == .dark ? Color.white.opacity(0.18) : .white)
                .shadow(color: .black.opacity(0.14), radius: 1, y: 1)
                .frame(width: width / 2)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Changes on the press, and follows a press that slides to the other half.
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { choose($0.location.x < width / 2 ? .month : .year) })
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 8, style: .continuous))
        .focusable(interactions: .activate).focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { choose($0.key == .leftArrow ? .month : .year); return .handled }
        .onKeyPress(.space) { choose(period == .month ? .year : .month); return .handled }
        .fixedSize()
        .accessibilityRepresentation {
            Picker("Show cost per", selection: $period) {
                Text("Month").tag(CostPeriod.month)
                Text("Year").tag(CostPeriod.year)
            }
            .pickerStyle(.segmented)
        }
    }

    private func option(_ title: String, _ value: CostPeriod) -> some View {
        Text(title).font(.system(size: 13, weight: .medium))
            .foregroundStyle(period == value ? Color.primary : Palette.muted)
            .frame(width: 60, height: 24)
    }

    private func choose(_ value: CostPeriod) {
        guard value != period else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { period = value }
    }
}

/// A subscription's logo, or its initial on its own color when Pocket doesn't know the service.
/// The same in its tile, its renewal and the year ahead.
struct SubscriptionBadge: View {
    let label: String
    let color: Color
    var size: CGFloat = 34
    var crossedOff = false
    /// Frosted treatment when placed on top of a saturated Wallet Pass tile.
    var onPass = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Group {
            if let brand = BrandLogo.brand(for: label), let logo = BrandLogo.image(brand) {
                Image(nsImage: logo).resizable().scaledToFit().foregroundStyle(brand.logo)
                    .frame(width: size * 0.6, height: size * 0.6)
                    .frame(width: size, height: size)
                    .background(shape.fill(brand.background))
                    // Keeps a white logo tile from melting into a white card, and a black one into a dark pass.
                    .overlay(shape.strokeBorder(
                        onPass && !crossedOff
                            ? Color.white.opacity(0.24)
                            : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.10),
                        lineWidth: 1
                    ))
                    .shadow(color: crossedOff ? .clear : Color.black.opacity(onPass ? 0.22 : (colorScheme == .dark ? 0.28 : 0.09)),
                            radius: onPass ? 3.5 : 2.5, y: onPass ? 1.5 : 1)
                    .saturation(crossedOff ? 0 : 1).opacity(crossedOff ? 0.42 : 1)
            } else if onPass && !crossedOff {
                Text(label.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "•")
                    .font(.display(size * 0.5, .bold)).foregroundStyle(Color.white)
                    .frame(width: size, height: size)
                    .background(shape.fill(Color.white.opacity(0.22)))
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.14)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                    )
                    .shadow(color: Color.black.opacity(0.16), radius: 3, y: 1.5)
            } else {
                Text(label.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "•")
                    .font(.display(size * 0.5, .bold)).foregroundStyle(Palette.onAccent)
                    .frame(width: size, height: size)
                    .background {
                        shape.fill(crossedOff ? Palette.muted : color)
                            .overlay {
                                if !crossedOff {
                                    shape.fill(
                                        LinearGradient(colors: [Color.white.opacity(0.24), .clear], startPoint: .top, endPoint: .bottom)
                                    )
                                }
                            }
                    }
                    .overlay {
                        if !crossedOff {
                            shape.strokeBorder(
                                LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 1
                            )
                        }
                    }
                    .shadow(color: crossedOff ? .clear : color.opacity(colorScheme == .dark ? 0.30 : 0.26), radius: 3, y: 1.5)
                    .opacity(crossedOff ? 0.42 : 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Every subscription as a tile sized by what it costs, always with its name and price.
/// Clicking one crosses it off to preview the savings.
struct SubscriptionMap: View {
    @EnvironmentObject private var store: Store
    /// Priciest first.
    let rules: [Rule]
    /// What they all cost in `period`.
    let total: Cents
    let period: CostPeriod
    let without: Set<UUID>
    let colors: [UUID: Color]
    var onToggle: (UUID) -> Void

    var body: some View {
        SubscriptionMapLayout(weights: rules.map { Double($0.annualCost) }, labels: rules.map { rule in
            // Room for the longer of the two amounts, so switching period never moves the tiles.
            SubscriptionMapLayout.Label(name: rule.label, amount: store.money.string(rule.annualCost))
        }) {
            ForEach(rules) { rule in
                SubscriptionTileView(rule: rule, tint: colors[rule.id] ?? Palette.muted, share: Double(rule.cost(per: period)) / Double(max(1, total)), period: period,
                                     crossedOff: without.contains(rule.id), onToggle: { onToggle(rule.id) })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cost map")
    }
}

/// Places the tiles, and grows taller when that's what it takes to fit every name.
struct SubscriptionMapLayout: Layout {
    struct Label {
        let longestWord: CGFloat
        let name: CGFloat
        let amount: CGFloat

        init(name: String, amount: String) {
            func width(_ text: String, _ font: NSFont) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
            let font = NSFont.systemFont(ofSize: 13, weight: .medium)
            self.name = width(name, font)
            longestWord = name.split(separator: " ").map { width(String($0), font) }.max() ?? 0
            self.amount = width(amount, .systemFont(ofSize: 15, weight: .semibold))
        }

        /// One line when it fits, else two. Only a very long name ends in "…" rather than force a huge tile.
        func fits(_ size: CGSize) -> Bool {
            let inside = size.width - SubscriptionMapLayout.gap - 2 * SubscriptionMapLayout.padding
            let height = size.height - SubscriptionMapLayout.gap
            let limit: CGFloat = 120
            guard inside >= min(max(amount, longestWord), limit), height >= 60 else { return false }
            return inside >= name || height >= 76 && inside * 1.7 >= min(name, limit * 1.7)
        }
    }

    static let gap: CGFloat = 6
    /// The same on every side of every tile, so logos sit evenly in their corner and line up across a row.
    static let padding: CGFloat = 12
    let weights: [Double]
    let labels: [Label]
    typealias Cache = (width: CGFloat, frames: [CGRect], height: CGFloat)?

    func makeCache(subviews: Subviews) -> Cache { nil }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = nil }

    private func arrange(_ width: CGFloat, _ cache: inout Cache) -> (frames: [CGRect], height: CGFloat) {
        if let cache, cache.width == width { return (cache.frames, cache.height) }
        let first: CGFloat = weights.count == 1 ? 110 : weights.count < 4 ? 160 : 220
        let result = Treemap.readable(weights, width: width + Self.gap, first: first) { labels[$0].fits($1) }
        cache = (width, result.frames, result.height)
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 700, height: 0)).width
        guard width.isFinite, width > 0 else { return CGSize(width: 0, height: 220) }
        return CGSize(width: width, height: arrange(width, &cache).height - Self.gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        for (subview, frame) in zip(subviews, arrange(bounds.width, &cache).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(width: max(0, frame.width - Self.gap), height: max(0, frame.height - Self.gap)))
        }
    }
}

/// Derives a contrast-safe jewel-tone top/bottom gradient for white Wallet Pass typography (>= 4.5:1 WCAG AA).
private enum WalletPassColors {
    static func ramp(from tint: Color, dark: Bool) -> (top: Color, bottom: Color) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var resolved = NSColor(tint)
        appearance?.performAsCurrentDrawingAppearance {
            resolved = NSColor(tint).usingColorSpace(.sRGB) ?? NSColor(tint)
        }
        guard let srgb = resolved.usingColorSpace(.sRGB) else { return (tint, tint) }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

        if s < 0.08 {
            // Neutral brands (Netflix, Apple, Cursor): brushed obsidian titanium.
            let top = dark
                ? NSColor(srgbRed: 0.235, green: 0.24, blue: 0.265, alpha: 1)
                : NSColor(srgbRed: 0.23, green: 0.235, blue: 0.26, alpha: 1)
            let bottom = NSColor(srgbRed: 0.12, green: 0.125, blue: 0.145, alpha: 1)
            return (Color(nsColor: top), Color(nsColor: bottom))
        }

        let sat = min(1, s > 0.2 ? max(s, 0.58) : s * 1.15)
        let maxLum: CGFloat = dark ? 0.145 : 0.17
        var lo: CGFloat = 0
        var hi: CGFloat = min(b, 0.88)
        let initial = NSColor(hue: h, saturation: sat, brightness: hi, alpha: 1)
        let topBrightness: CGFloat
        if relativeLuminance(initial) > maxLum {
            for _ in 0..<18 {
                let mid = (lo + hi) / 2
                let candidate = NSColor(hue: h, saturation: sat, brightness: mid, alpha: 1)
                if relativeLuminance(candidate) > maxLum { hi = mid } else { lo = mid }
            }
            topBrightness = lo
        } else {
            topBrightness = max(hi, 0.42)
        }

        let top = NSColor(hue: h, saturation: sat, brightness: topBrightness, alpha: 1)
        let bottom = NSColor(hue: h, saturation: min(1, sat * 1.08), brightness: topBrightness * 0.64, alpha: 1)
        return (Color(nsColor: top), Color(nsColor: bottom))
    }

    private static func relativeLuminance(_ color: NSColor) -> CGFloat {
        guard let c = color.usingColorSpace(.sRGB) else { return 0.5 }
        func linear(_ v: CGFloat) -> CGFloat {
            v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

private struct SubscriptionTileView: View {
    @EnvironmentObject private var store: Store
    let rule: Rule
    let tint: Color
    let share: Double
    let period: CostPeriod
    let crossedOff: Bool
    var onToggle: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var amount: String { store.money.string(rule.cost(per: period)) }
    private var shareText: String { share < 0.01 ? "<1%" : "\(Int((share * 100).rounded()))%" }
    private var initial: String {
        rule.label.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "•"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let ramp = WalletPassColors.ramp(from: tint, dark: colorScheme == .dark)
        let detail = "\(amount) a \(period.rawValue), \(share < 0.01 ? "under 1" : "\(Int((share * 100).rounded()))")% of your total"
        Button(action: onToggle) {
            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    surface(size: size, shape: shape, ramp: ramp)
                    if !crossedOff {
                        ambientArtwork(size: size)
                    }
                    content(size: size)
                }
                .clipShape(shape)
                .overlay { borderOverlay(shape: shape) }
                .shadow(color: crossedOff ? .clear : ramp.bottom.opacity(colorScheme == .dark ? (hovering ? 0.45 : 0.28) : (hovering ? 0.38 : 0.24)),
                        radius: hovering ? 10 : 5, y: hovering ? 5 : 2.5)
                .shadow(color: crossedOff ? .clear : Color.black.opacity(hovering ? 0.16 : 0.10),
                        radius: hovering ? 3 : 2, y: 1)
                .offset(y: hovering && !crossedOff && !reduceMotion ? -1.5 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovering)
            }
            .contentShape(shape)
        }
        .buttonStyle(TileStyle())
        .onHover { hovering = $0 }
        .help("\(rule.label)\n\(detail)")
        .accessibilityLabel("\(rule.label), \(detail)")
        .accessibilityValue(crossedOff ? "Crossed off" : "")
        .accessibilityHint(crossedOff ? "Puts it back in the total" : "Shows what you'd save without it. Your subscription doesn't change.")
    }

    @ViewBuilder
    private func surface(size: CGSize, shape: RoundedRectangle, ramp: (top: Color, bottom: Color)) -> some View {
        if crossedOff {
            shape.fill(Color.primary.opacity(hovering ? 0.055 : 0.025))
        } else {
            ZStack {
                LinearGradient(
                    colors: [ramp.top, ramp.bottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color.white.opacity(hovering ? 0.28 : 0.20), .clear],
                    center: UnitPoint(x: 0.12, y: 0.08),
                    startRadius: 4,
                    endRadius: max(size.width, size.height) * 0.65
                )
                RadialGradient(
                    colors: [Color.black.opacity(0.22), .clear],
                    center: UnitPoint(x: 0.92, y: 0.90),
                    startRadius: 4,
                    endRadius: max(size.width, size.height) * 0.68
                )
                if hovering {
                    Color.white.opacity(0.05)
                }
            }
        }
    }

    @ViewBuilder
    private func ambientArtwork(size: CGSize) -> some View {
        if size.width >= 92 && size.height >= 72 {
            let brand = BrandLogo.brand(for: rule.label)
            let logo = brand.flatMap { BrandLogo.image($0) }
            let emblem = min(max(min(size.width * 0.42, size.height * 0.62), 40), 112)
            let sheen = LinearGradient(
                colors: [Color.white.opacity(0.02), Color.white.opacity(hovering ? 0.20 : 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [.clear, Color.white.opacity(0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    .frame(width: emblem * 1.55, height: emblem * 1.55)
                    .offset(x: emblem * 0.46, y: emblem * 0.44)

                if let logo {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(sheen)
                        .frame(width: emblem, height: emblem)
                        .rotationEffect(.degrees(-11))
                        .offset(x: emblem * 0.12, y: emblem * 0.10)
                } else if size.width >= 125 && size.height >= 86 {
                    Text(initial)
                        .font(.display(emblem * 0.98, .heavy))
                        .foregroundStyle(sheen)
                        .rotationEffect(.degrees(-8))
                        .offset(x: emblem * 0.06, y: emblem * 0.12)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .bottomTrailing)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func borderOverlay(shape: RoundedRectangle) -> some View {
        if crossedOff {
            shape.strokeBorder(
                Color.secondary.opacity(hovering ? 0.55 : 0.36),
                style: StrokeStyle(lineWidth: 1.25, dash: [5, 4])
            )
        } else {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(contrast == .increased ? 0.55 : (hovering ? 0.42 : 0.30)),
                        Color.white.opacity(0.06),
                        Color.black.opacity(0.18),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let large = size.width >= 170 && size.height >= 130
        let showTopRow = size.height >= 86
        let compactRow = !showTopRow && size.width >= 164
        let showShare = size.width >= 106
        let mainInk: Color = crossedOff ? Palette.muted : .white
        let quietInk: Color = crossedOff ? Palette.muted : Color.white.opacity(0.76)

        if showTopRow {
            let pad: CGFloat = large ? 15 : SubscriptionMapLayout.padding
            let badgeSize: CGFloat = large ? 34 : (size.height >= 104 ? 26 : 22)
            VStack(alignment: .leading, spacing: large ? 2 : 1) {
                HStack(alignment: .top, spacing: 6) {
                    SubscriptionBadge(label: rule.label, color: tint, size: badgeSize, crossedOff: crossedOff, onPass: true)
                    Spacer(minLength: 4)
                    trailingPill(wide: size.width >= 170, showShare: showShare)
                }
                Spacer(minLength: 4)
                Text(rule.label)
                    .font(.system(size: large ? 16 : 13, weight: .semibold))
                    .tracking(large ? -0.22 : 0)
                    .strikethrough(crossedOff)
                    .lineLimit(size.height >= 96 ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                store.money.quietCents(rule.cost(per: period), size: large ? 25 : 15.5, weight: .bold, color: mainInk, quiet: quietInk, smallCents: false)
                    .monospacedDigit()
                    .strikethrough(crossedOff)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText(value: Double(rule.cost(per: period))))
                if large && size.height >= 152 && size.width >= 185 && !crossedOff {
                    cadenceMeta
                        .padding(.top, 2)
                }
            }
            .foregroundStyle(mainInk)
            .padding(pad)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        } else if compactRow {
            HStack(alignment: .center, spacing: 10) {
                SubscriptionBadge(label: rule.label, color: tint, size: 26, crossedOff: crossedOff, onPass: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(rule.label)
                        .font(.system(size: 13, weight: .semibold))
                        .strikethrough(crossedOff)
                        .lineLimit(size.height >= 70 ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                    store.money.quietCents(rule.cost(per: period), size: 14.5, weight: .bold, color: mainInk, quiet: quietInk, smallCents: false)
                        .monospacedDigit()
                        .strikethrough(crossedOff)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentTransition(.numericText(value: Double(rule.cost(per: period))))
                }
                Spacer(minLength: 4)
                if hovering || crossedOff || size.width >= 220 {
                    trailingPill(wide: false, showShare: size.width >= 220)
                }
            }
            .foregroundStyle(mainInk)
            .padding(.horizontal, SubscriptionMapLayout.padding)
            .padding(.vertical, 8)
            .frame(width: size.width, height: size.height, alignment: .leading)
        } else {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 1) {
                    Spacer(minLength: 0)
                    Text(rule.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .strikethrough(crossedOff)
                        .lineLimit(size.height >= 72 ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                    store.money.quietCents(rule.cost(per: period), size: 14.5, weight: .bold, color: mainInk, quiet: quietInk, smallCents: false)
                        .monospacedDigit()
                        .strikethrough(crossedOff)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText(value: Double(rule.cost(per: period))))
                }
                .foregroundStyle(mainInk)
                .frame(width: size.width - 20, height: size.height - 16, alignment: .bottomLeading)

                if hovering || crossedOff {
                    trailingPill(wide: false, showShare: false)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func trailingPill(wide: Bool, showShare: Bool) -> some View {
        let capsule = Capsule()
        if crossedOff {
            HStack(spacing: 4) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 9.5, weight: .bold))
                if wide {
                    Text(hovering ? "Put back" : "Off")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundStyle(hovering ? Palette.ink : Palette.muted)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, wide ? 8 : 6)
            .padding(.vertical, 3.5)
            .background(capsule.fill(Palette.surface.opacity(colorScheme == .dark ? 0.45 : 0.85)))
            .overlay(capsule.strokeBorder(Color.primary.opacity(hovering ? 0.16 : 0.10), lineWidth: 1))
        } else if hovering {
            HStack(spacing: 4) {
                if wide {
                    Text("Hide")
                        .font(.system(size: 11, weight: .semibold))
                }
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, wide ? 8 : 6)
            .padding(.vertical, 3.5)
            .background(capsule.fill(Color.white.opacity(0.28)))
            .overlay(capsule.strokeBorder(Color.white.opacity(0.42), lineWidth: 1))
        } else if showShare {
            Text(shareText)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(capsule.fill(Color.white.opacity(0.18)))
                .overlay(capsule.strokeBorder(Color.white.opacity(0.26), lineWidth: 1))
        }
    }

    private var cadenceMeta: some View {
        let overdue = rule.next < store.today
        let soon = !overdue && store.today.days(until: rule.next) <= 7
        return HStack(spacing: 5) {
            if overdue || soon {
                Circle()
                    .fill(overdue ? Color(red: 1, green: 0.72, blue: 0.68) : Color.white)
                    .frame(width: 5.5, height: 5.5)
            }
            Text("\(rule.cadence.name) · \(SubscriptionRow.countdown(to: rule.next, today: store.today))")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(overdue ? 0.96 : 0.80))
                .lineLimit(1)
        }
    }

    private struct TileStyle: ButtonStyle {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
                .animation(reduceMotion ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
        }
    }
}

/// Before the first subscription: the shape of the cost map, waiting to be filled in.
struct SubscriptionsEmptyView: View {
    @Environment(\.colorScheme) private var colorScheme
    let canInclude: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GeometryReader { proxy in
                let gap: CGFloat = 6
                let frames = Treemap.layout([9, 4, 3, 2, 1], in: CGSize(width: proxy.size.width + gap, height: proxy.size.height + gap))
                ForEach(frames.indices, id: \.self) { index in
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    let strength = 0.14 - Double(index) * 0.018
                    ZStack {
                        Palette.surface
                        LinearGradient(
                            colors: [Palette.accent.opacity(strength * 0.65), Palette.accent.opacity(strength * 1.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Palette.accent.opacity(colorScheme == .dark ? 0.24 : 0.16), lineWidth: 1))
                    .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.03), radius: 2, y: 1)
                    .frame(width: max(0, frames[index].width - gap), height: max(0, frames[index].height - gap))
                    .offset(x: frames[index].minX, y: frames[index].minY)
                }
            }
            .frame(height: 150)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("No subscriptions yet").font(.display(20, .semibold))
                Text(canInclude ? "Add one, or include a repeating payment below, to see what they cost you a month and a year."
                     : "Add the apps and services you pay for to see what they cost you a month and a year.")
                    .foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
        }
    }
}
