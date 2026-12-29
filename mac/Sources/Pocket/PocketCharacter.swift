import PocketCore
import SwiftUI

// Same colors as the web app: warm off-white / near-black, pocket green.
enum Palette {
    private static func adaptiveNS(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }
    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: adaptiveNS(light: light, dark: dark))
    }
    static let bg = adaptive(light: NSColor(red: 0.965, green: 0.961, blue: 0.949, alpha: 1),
                             dark: NSColor(red: 0.11, green: 0.11, blue: 0.11, alpha: 1))
    static let surface = adaptive(light: .white, dark: NSColor(red: 0.16, green: 0.16, blue: 0.16, alpha: 1))
    static let chip = adaptive(light: NSColor(red: 0.925, green: 0.922, blue: 0.902, alpha: 1),
                               dark: NSColor(red: 0.15, green: 0.15, blue: 0.15, alpha: 1))
    /// Dividers and outlines: as strong in a dark card as in a white one, and 3:1 when macOS is set to increase contrast.
    static let lineNS = NSColor(name: nil) {
        lineColor(for: $0.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]))
    }
    static func lineColor(for appearance: NSAppearance.Name?) -> NSColor {
        switch appearance {
        case .darkAqua: NSColor(red: 0.240, green: 0.238, blue: 0.234, alpha: 1)
        case .accessibilityHighContrastAqua: NSColor(red: 0.54, green: 0.53, blue: 0.51, alpha: 1)
        case .accessibilityHighContrastDarkAqua: NSColor(red: 0.50, green: 0.495, blue: 0.485, alpha: 1)
        default: NSColor(red: 0.894, green: 0.886, blue: 0.863, alpha: 1)
        }
    }
    static let line = Color(nsColor: lineNS)
    /// Main text on a solid background in a popover, where `Color.primary` is washed out to suit the system's gray material.
    static let ink = adaptive(light: NSColor(white: 0.13, alpha: 1), dark: NSColor(white: 0.93, alpha: 1))
    /// Secondary text calibrated for >= 4.5:1 contrast on both `bg` and `surface`.
    static let muted = adaptive(light: NSColor(red: 0.36, green: 0.35, blue: 0.33, alpha: 1),
                                dark: NSColor(red: 0.72, green: 0.71, blue: 0.69, alpha: 1))
    /// Placeholder text calibrated for >= 4.5:1 contrast on `surface`.
    static let placeholderNS = adaptiveNS(light: NSColor(red: 0.43, green: 0.42, blue: 0.40, alpha: 1),
                                          dark: NSColor(red: 0.64, green: 0.63, blue: 0.61, alpha: 1))
    static let placeholder = Color(nsColor: placeholderNS)
    static let accent = adaptive(light: NSColor(red: 0.114, green: 0.42, blue: 0.278, alpha: 1),
                                 dark: NSColor(red: 0.298, green: 0.788, blue: 0.561, alpha: 1))
    /// The quieter parts of something in `accent`, still >= 4.5:1 on `bg` and `surface`.
    static let accentMuted = adaptive(light: NSColor(red: 0.267, green: 0.467, blue: 0.373, alpha: 1),
                                      dark: NSColor(red: 0.435, green: 0.71, blue: 0.58, alpha: 1))
    static let onAccent = adaptive(light: .white,
                                   dark: NSColor(red: 0.06, green: 0.12, blue: 0.09, alpha: 1))
    /// A main button that can't be used yet. Dimming the accent instead left its dark label unreadable in dark mode.
    static let disabled = Color.primary.opacity(0.08)
    static let negativeNS = adaptiveNS(light: NSColor(red: 0.76, green: 0.21, blue: 0.17, alpha: 1),
                                       dark: NSColor(red: 1, green: 0.42, blue: 0.37, alpha: 1))
    static let negative = Color(nsColor: negativeNS)
    /// Between fine and not. >= 4.5:1 on `bg` and `surface`.
    static let caution = adaptive(light: NSColor(red: 0.60, green: 0.36, blue: 0.02, alpha: 1),
                                  dark: NSColor(red: 0.95, green: 0.70, blue: 0.33, alpha: 1))
    /// `caution` for icons, which only need 3:1. As text it would be too light, and as an icon the darker one looks brown.
    static let cautionIcon = adaptive(light: NSColor(red: 0.80, green: 0.47, blue: 0, alpha: 1),
                                      dark: NSColor(red: 0.95, green: 0.70, blue: 0.33, alpha: 1))
}

extension Font {
    /// Display face for big numbers and headings.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

enum Face: String {
    case happy, worried, joy, oof, hope, sleep
}

/// The gold coin from the app icon.
struct CoinView: View {
    var size: CGFloat = 38

    private let ink = Color(red: 0.66, green: 0.42, blue: 0.09)

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color(red: 1, green: 0.96, blue: 0.77), Color(red: 1, green: 0.85, blue: 0.4),
                             Color(red: 0.92, green: 0.66, blue: 0.23)],
                    center: UnitPoint(x: 0.34, y: 0.28), startRadius: 1, endRadius: size * 0.62))
            Circle().strokeBorder(ink.opacity(0.4), lineWidth: max(1.5, size * 0.055))
            Text("$").font(.system(size: size * 0.55, weight: .heavy, design: .rounded)).foregroundStyle(ink)
        }
        .frame(width: size, height: size)
    }
}

/// The pocket's front panel and face, drawn in the icon's 560×430 coordinate space.
struct PocketFront: View {
    var face: Face
    var blink: Bool

    private let ink = Color(red: 0.23, green: 0.165, blue: 0.10)

    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 560
            ctx.scaleBy(x: s, y: s)

            var outline = Path()
            outline.move(to: .init(x: 0, y: 0))
            outline.addLine(to: .init(x: 560, y: 0))
            outline.addLine(to: .init(x: 560, y: 256))
            outline.addQuadCurve(to: .init(x: 528, y: 308), control: .init(x: 560, y: 292))
            outline.addLine(to: .init(x: 308, y: 416))
            outline.addQuadCurve(to: .init(x: 252, y: 416), control: .init(x: 280, y: 430))
            outline.addLine(to: .init(x: 32, y: 308))
            outline.addQuadCurve(to: .init(x: 0, y: 256), control: .init(x: 0, y: 292))
            outline.closeSubpath()
            ctx.fill(outline, with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 0.992, blue: 0.969), Color(red: 0.922, green: 0.878, blue: 0.784)]),
                startPoint: .zero, endPoint: .init(x: 0, y: 430)))
            ctx.fill(Path(CGRect(x: 0, y: 0, width: 560, height: 14)), with: .color(.black.opacity(0.08)))

            var stitch = Path()
            stitch.move(to: .init(x: 42, y: 48))
            stitch.addLine(to: .init(x: 518, y: 48))
            stitch.addLine(to: .init(x: 518, y: 242))
            stitch.addQuadCurve(to: .init(x: 495, y: 280), control: .init(x: 518, y: 268))
            stitch.addLine(to: .init(x: 294, y: 378))
            stitch.addQuadCurve(to: .init(x: 266, y: 378), control: .init(x: 280, y: 385))
            stitch.addLine(to: .init(x: 65, y: 280))
            stitch.addQuadCurve(to: .init(x: 42, y: 242), control: .init(x: 42, y: 268))
            stitch.closeSubpath()
            ctx.stroke(stitch, with: .color(Color(red: 0.80, green: 0.71, blue: 0.55)),
                       style: StrokeStyle(lineWidth: 10, lineCap: .round, dash: [26, 18]))

            // blush
            for x in [160.0, 400.0] {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 32, y: 220, width: 64, height: 32)),
                         with: .color(Color(red: 0.96, green: 0.65, blue: 0.63).opacity(0.55)))
            }

            let stroke = StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round)
            func line(_ build: (inout Path) -> Void, width: CGFloat = 13) {
                var p = Path()
                build(&p)
                ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }

            // eyes (blinking squashes them vertically)
            var eyes = ctx
            eyes.translateBy(x: 0, y: 172)
            eyes.scaleBy(x: 1, y: blink ? 0.1 : 1)
            eyes.translateBy(x: 0, y: -172)
            switch face {
            case .happy, .worried:
                for x in [210.0, 350.0] {
                    eyes.fill(Path(ellipseIn: CGRect(x: x - 25, y: 147, width: 50, height: 50)), with: .color(ink))
                    eyes.fill(Path(ellipseIn: CGRect(x: x + 1, y: 155, width: 16, height: 16)), with: .color(.white))
                }
            case .joy:
                for x in [210.0, 350.0] {
                    var p = Path()
                    p.move(to: .init(x: x - 26, y: 184))
                    p.addQuadCurve(to: .init(x: x + 26, y: 184), control: .init(x: x, y: 148))
                    eyes.stroke(p, with: .color(ink), style: stroke)
                }
            case .oof:
                var p = Path()
                p.move(to: .init(x: 190, y: 152)); p.addLine(to: .init(x: 230, y: 172)); p.addLine(to: .init(x: 190, y: 192))
                p.move(to: .init(x: 370, y: 152)); p.addLine(to: .init(x: 330, y: 172)); p.addLine(to: .init(x: 370, y: 192))
                eyes.stroke(p, with: .color(ink), style: stroke)
            case .hope:
                for x in [210.0, 350.0] {
                    var p = Path()
                    p.move(to: .init(x: x, y: 138))
                    p.addQuadCurve(to: .init(x: x + 34, y: 172), control: .init(x: x + 6, y: 166))
                    p.addQuadCurve(to: .init(x: x, y: 206), control: .init(x: x + 6, y: 178))
                    p.addQuadCurve(to: .init(x: x - 34, y: 172), control: .init(x: x - 6, y: 178))
                    p.addQuadCurve(to: .init(x: x, y: 138), control: .init(x: x - 6, y: 166))
                    eyes.fill(p, with: .color(ink))
                }
            case .sleep:
                for x in [210.0, 350.0] {
                    var p = Path()
                    p.move(to: .init(x: x - 24, y: 170))
                    p.addQuadCurve(to: .init(x: x + 24, y: 170), control: .init(x: x, y: 192))
                    eyes.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                }
            }

            // brows + sweat when worried
            if face == .worried {
                line { $0.move(to: .init(x: 178, y: 136)); $0.addLine(to: .init(x: 232, y: 116)) }
                line { $0.move(to: .init(x: 382, y: 136)); $0.addLine(to: .init(x: 328, y: 116)) }
                var drop = Path()
                drop.move(to: .init(x: 446, y: 92))
                drop.addQuadCurve(to: .init(x: 459, y: 140), control: .init(x: 466, y: 124))
                drop.addQuadCurve(to: .init(x: 437, y: 152), control: .init(x: 452, y: 156))
                drop.addQuadCurve(to: .init(x: 428, y: 128), control: .init(x: 422, y: 146))
                drop.addQuadCurve(to: .init(x: 446, y: 92), control: .init(x: 434, y: 110))
                ctx.fill(drop, with: .color(Color(red: 0.56, green: 0.82, blue: 0.96)))
            }

            // mouth
            switch face {
            case .happy, .hope:
                line { $0.move(to: .init(x: 248, y: 234)); $0.addQuadCurve(to: .init(x: 312, y: 234), control: .init(x: 280, y: 266)) }
            case .joy:
                var m = Path()
                m.move(to: .init(x: 238, y: 228))
                m.addQuadCurve(to: .init(x: 322, y: 228), control: .init(x: 280, y: 232))
                m.addQuadCurve(to: .init(x: 280, y: 286), control: .init(x: 318, y: 284))
                m.addQuadCurve(to: .init(x: 238, y: 228), control: .init(x: 242, y: 284))
                ctx.fill(m, with: .color(ink))
                var t = Path()
                t.move(to: .init(x: 256, y: 266))
                t.addQuadCurve(to: .init(x: 304, y: 266), control: .init(x: 280, y: 250))
                t.addQuadCurve(to: .init(x: 280, y: 285), control: .init(x: 298, y: 284))
                t.addQuadCurve(to: .init(x: 256, y: 266), control: .init(x: 262, y: 284))
                ctx.fill(t, with: .color(Color(red: 0.94, green: 0.49, blue: 0.49)))
            case .worried:
                line {
                    $0.move(to: .init(x: 244, y: 254))
                    $0.addQuadCurve(to: .init(x: 280, y: 254), control: .init(x: 262, y: 236))
                    $0.addQuadCurve(to: .init(x: 316, y: 254), control: .init(x: 298, y: 272))
                }
            case .oof:
                ctx.fill(Path(ellipseIn: CGRect(x: 263, y: 231, width: 34, height: 42)), with: .color(ink))
            case .sleep:
                line({ $0.move(to: .init(x: 264, y: 248)); $0.addQuadCurve(to: .init(x: 296, y: 248), control: .init(x: 280, y: 258)) }, width: 11)
            }
        }
        .aspectRatio(560.0 / 430.0, contentMode: .fit)
    }
}

/// Loads the 3D Pocket mascot artwork safely across app bundles, `swift run`, and `swift test`.
enum PocketMascotArt {
    static let image: NSImage? = {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "pocket-mascot", withExtension: "png"),
            Bundle.main.resourceURL?
                .appendingPathComponent("Pocket_Pocket.bundle")
                .appendingPathComponent("pocket-mascot.png"),
            Bundle.main.bundleURL
                .appendingPathComponent("Pocket_Pocket.bundle")
                .appendingPathComponent("pocket-mascot.png"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if let img = NSImage(contentsOf: url) { return img }
        }
        for bundle in Bundle.allBundles where bundle.bundleURL.lastPathComponent == "Pocket_Pocket.bundle" {
            if let url = bundle.url(forResource: "pocket-mascot", withExtension: "png"),
               let img = NSImage(contentsOf: url) { return img }
        }
        if let url = Bundle.module.url(forResource: "pocket-mascot", withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        return nil
    }()
}

/// The pocket character: the 3D stitched pocket with its gold coin that reacts to money.
/// Drives its own animations from the store's balance changes and speech.
struct PocketStage: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var width: CGFloat = 104
    /// Fixed face (onboarding, empty states); nil = react to the balance.
    var fixedFace: Face?
    /// Optional preview bubble (used by tests to inspect bubble placement).
    var previewBubble: String? = nil

    @State private var transient: Face?
    @State private var bubble: String?
    @State private var drops = 0
    @State private var pops = 0
    @State private var squishes = 0
    @State private var tilts = 0
    @State private var floatText: String?
    @State private var floatPositive = true
    @State private var bubbleTask: Task<Void, Never>?
    @State private var faceTask: Task<Void, Never>?
    @State private var floatTask: Task<Void, Never>?
    @State private var squishTask: Task<Void, Never>?

    private var base: Face { store.balance < 0 ? .worried : .happy }
    private var face: Face { fixedFace ?? transient ?? base }
    private var unit: CGFloat { width / 104 }
    private var activeBubble: String? { previewBubble ?? bubble }
    private var stageHeight: CGFloat { (width * 1.04).rounded() }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // a coin falling in (money in)
            CoinView(size: 44 * unit)
                .keyframeAnimator(initialValue: CoinMotion(opacity: 0), trigger: drops) { content, v in
                    content.rotation3DEffect(.degrees(v.spin), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                        .offset(y: v.y).opacity(v.opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.y) {
                        LinearKeyframe(-64 * unit, duration: 0.001)
                        CubicKeyframe(26 * unit, duration: 0.56)
                    }
                    KeyframeTrack(\.spin) { LinearKeyframe(0, duration: 0.001); CubicKeyframe(720, duration: 0.56) }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(0, duration: 0.001)
                        LinearKeyframe(1, duration: 0.12)
                        LinearKeyframe(1, duration: 0.44)
                        LinearKeyframe(0, duration: 0.01)
                    }
                }
                .offset(x: 34 * unit, y: 4 * unit)

            // a coin popping out (money out)
            CoinView(size: 44 * unit)
                .keyframeAnimator(initialValue: CoinMotion(opacity: 0), trigger: pops) { content, v in
                    content.rotation3DEffect(.degrees(v.spin), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                        .offset(x: v.x, y: v.y).opacity(v.opacity).blur(radius: v.blur)
                } keyframes: { _ in
                    KeyframeTrack(\.y) {
                        LinearKeyframe(24 * unit, duration: 0.001)
                        CubicKeyframe(-42 * unit, duration: 0.36)
                        CubicKeyframe(8 * unit, duration: 0.40)
                    }
                    KeyframeTrack(\.x) { LinearKeyframe(0, duration: 0.001); LinearKeyframe(-54 * unit, duration: 0.76) }
                    KeyframeTrack(\.spin) { LinearKeyframe(0, duration: 0.001); LinearKeyframe(720, duration: 0.76) }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(1, duration: 0.001)
                        LinearKeyframe(1, duration: 0.46)
                        LinearKeyframe(0, duration: 0.30)
                    }
                    KeyframeTrack(\.blur) { LinearKeyframe(0, duration: 0.46); LinearKeyframe(2, duration: 0.30) }
                }
                .offset(x: 34 * unit, y: 4 * unit)

            mascotImage
                .keyframeAnimator(initialValue: 1.0, trigger: squishes) { content, s in
                    content.scaleEffect(x: 2 - s, y: s, anchor: .bottom)
                } keyframes: { _ in
                    CubicKeyframe(0.91, duration: 0.11)
                    SpringKeyframe(1, duration: 0.36, spring: .bouncy)
                }
                .keyframeAnimator(initialValue: 0.0, trigger: tilts) { content, deg in
                    content.rotationEffect(.degrees(deg), anchor: .bottom)
                } keyframes: { _ in
                    CubicKeyframe(-5, duration: 0.10)
                    CubicKeyframe(4, duration: 0.12)
                    SpringKeyframe(0, duration: 0.34, spring: .bouncy)
                }
                .rotationEffect(.degrees(face == .worried ? -4 : 0), anchor: .bottom)
                .saturation(face == .sleep ? 0.78 : face == .worried ? 0.85 : 1)
                .opacity(face == .sleep ? 0.88 : 1)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.14), radius: 6 * unit, y: 4 * unit)

            if let floatText {
                Text(floatText)
                    .font(.display(13 * max(unit, 0.85), .heavy))
                    .foregroundStyle(floatPositive ? Palette.accent : Palette.negative)
                    .fixedSize()
                    .offset(x: -14 * unit, y: 46 * unit)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)),
                                            removal: .opacity.combined(with: .offset(y: -22))))
            }
        }
        .frame(width: width, height: stageHeight, alignment: .center)
        // Speech bubble sits to the LEFT of the mascot inside the header's vertical bounds, so it is
        // never clipped by the top edge of the menu bar popover or the main window scroll view.
        .overlay(alignment: .topTrailing) {
            if let text = activeBubble {
                Text(text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 1))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 7, y: 3)
                    .padding(10)
                    .fixedSize()
                    .offset(x: -(width - 2), y: max(-8, 6 * unit - 10))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.72, anchor: .trailing).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .zIndex(10)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: face)
        .contentShape(Rectangle())
        .onTapGesture { if fixedFace == nil { poke() } }
        .help(fixedFace == nil ? "Poke your pocket" : "")
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(true)
        .onChange(of: store.change) { _, c in if let c, fixedFace == nil { react(c) } }
        .onChange(of: store.speech) { _, s in if let s, fixedFace == nil { setFace(s.face, for: 1.6); say(s.text) } }
    }

    @ViewBuilder
    private var mascotImage: some View {
        if let nsImage = PocketMascotArt.image {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: width, height: stageHeight)
        } else {
            PocketFront(face: face, blink: false)
                .frame(width: width)
        }
    }

    /// Poke it: it squishes, wiggles, and giggles.
    private func poke() {
        if !reduceMotion { squishes += 1; tilts += 1 }
        setFace(.joy, for: 1.1)
        say(Lines.shared.line("poke"))
    }

    private func react(_ c: BalanceChange) {
        if !reduceMotion {
            if c.diff > 0 {
                drops += 1
                squishTask?.cancel()
                squishTask = Task {
                    try? await Task.sleep(for: .milliseconds(520))
                    guard !Task.isCancelled else { return }
                    squishes += 1
                }
            } else {
                squishes += 1
                pops += 1
            }
            showFloat(store.money.string(c.diff, signed: true), positive: c.diff > 0)
        }
        if c.deleted { setFace(c.diff > 0 ? .joy : .oof, for: 1.2); say(Lines.shared.line("deleted")) }
        else if c.outOfRed { setFace(.joy, for: 2.6); say("We're out of the red!") }
        else if c.intoRed { setFace(.oof, for: 1.4); say("Uh oh, we're in the red") }
        else { setFace(c.diff > 0 ? .joy : .oof, for: 1.5); say(Lines.shared.forChange(c.diff, category: c.category)) }
    }

    private func showFloat(_ text: String, positive: Bool) {
        floatTask?.cancel()
        floatPositive = positive
        withAnimation(.easeOut(duration: 0.25)) { floatText = text }
        floatTask = Task {
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.5)) { floatText = nil }
        }
    }

    private func setFace(_ f: Face, for seconds: Double) {
        faceTask?.cancel()
        transient = f
        faceTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            transient = nil
        }
    }

    private func say(_ text: String) {
        bubbleTask?.cancel()
        // Spring pop from the mascot's edge; with Reduce Motion it just cross-fades.
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.8)) { bubble = text }
        bubbleTask = Task {
            try? await Task.sleep(for: .seconds(2.1))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) { bubble = nil }
        }
    }
}

struct CoinMotion {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var spin: Double = 0
    var opacity: Double = 1
    var blur: CGFloat = 0
}
