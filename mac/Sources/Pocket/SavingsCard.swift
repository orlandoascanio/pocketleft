import AppKit
import PocketCore
import SwiftUI
import UniformTypeIdentifiers

/// Privacy-safe summary of stopped subscriptions. Never holds balances, accounts, or service names.
struct SavingsWin: Identifiable, Equatable {
    let id = UUID()
    let annualCents: Cents
    let count: Int
    let money: Money

    static func == (lhs: SavingsWin, rhs: SavingsWin) -> Bool {
        lhs.id == rhs.id && lhs.annualCents == rhs.annualCents && lhs.count == rhs.count && lhs.money.currency == rhs.money.currency
    }

    var hasAmount: Bool { annualCents > 0 }

    var formattedAmount: String {
        annualCents % 100 == 0 ? money.whole(annualCents) : money.string(annualCents)
    }

    func headline(hideAmount: Bool) -> String {
        if hideAmount || !hasAmount {
            return count == 1 ? "Cut 1 unused subscription" : "Cut \(count) unused subscriptions"
        }
        return "Just freed up \(formattedAmount)/year"
    }

    func subtitle(hideAmount: Bool) -> String {
        if hideAmount || !hasAmount {
            return "Keeping more of what's left."
        }
        return count == 1 ? "by cutting an unused subscription" : "by cutting \(count) unused subscriptions"
    }

    func shareText(hideAmount: Bool, language: String? = SharePocket.systemLanguage) -> String {
        let link = SharePocket.link(forLanguage: language).absoluteString
        if hideAmount || !hasAmount {
            let lead = count == 1 ? "Just cut an unused subscription with Pocket." : "Just cut \(count) unused subscriptions with Pocket."
            return "\(lead) Free, offline-first, no bank login: \(link)"
        }
        return "\(headline(hideAmount: false)) \(subtitle(hideAmount: false)) with Pocket. Free, offline-first: \(link)"
    }
}

/// Branded 600×360 artwork exported as a crisp @2x (1200×720) PNG.
/// Always uses Pocket's warm light-paper & green palette so shared cards look consistent everywhere.
struct SavingsCardArtwork: View {
    let win: SavingsWin
    let hideAmount: Bool
    var displayLink: String = SharePocket.displayLink()

    private let paper = Color(red: 0.965, green: 0.961, blue: 0.949)
    private let card = Color.white
    private let ink = Color(red: 0.125, green: 0.125, blue: 0.12)
    private let muted = Color(red: 0.36, green: 0.35, blue: 0.33)
    private let green = Color(red: 0.114, green: 0.42, blue: 0.278)
    private let greenSoft = Color(red: 0.89, green: 0.945, blue: 0.915)
    private let border = Color(red: 0.875, green: 0.865, blue: 0.84)

    var body: some View {
        ZStack {
            paper
            // Soft organic green glow in the top-right corner, echoing pocketleft.app.
            RadialGradient(
                colors: [green.opacity(0.16), green.opacity(0.0)],
                center: UnitPoint(x: 0.92, y: 0.08),
                startRadius: 10,
                endRadius: 340
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 6) {
                            Circle().fill(green).frame(width: 7, height: 7)
                            Text("SUBSCRIPTION SAVINGS")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .tracking(0.8)
                                .foregroundStyle(green)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(greenSoft, in: Capsule())

                        Text(win.headline(hideAmount: hideAmount))
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                            .tracking(-0.8)
                            .foregroundStyle(ink)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(win.subtitle(hideAmount: hideAmount))
                            .font(.system(size: 19, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    mascot
                }

                Spacer(minLength: 16)

                Rectangle().fill(border).frame(height: 1)
                    .padding(.bottom, 14)

                HStack(alignment: .center, spacing: 8) {
                    Text("Found with Pocket")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("·")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(muted)
                    Text(displayLink)
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(green)
                    Spacer()
                    Text("Free · Offline-first")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(muted)
                }
            }
            .padding(28)
            .background(card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(border, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.06), radius: 14, y: 6)
            .padding(20)
        }
        .frame(width: 600, height: 360)
    }

    private var mascot: some View {
        ZStack(alignment: .top) {
            CoinView(size: 40)
                .offset(y: -8)
            PocketFront(face: .joy, blink: false)
                .frame(width: 108)
                .offset(y: 16)
        }
        .frame(width: 112, height: 110)
        .padding(.top, 4)
    }
}

@MainActor
enum SavingsCardRenderer {
    static func renderImage(win: SavingsWin, hideAmount: Bool, scale: CGFloat = 2) -> NSImage? {
        let renderer = ImageRenderer(content: SavingsCardArtwork(win: win, hideAmount: hideAmount))
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: 600, height: 360)
        return renderer.nsImage
    }

    static func pngData(win: SavingsWin, hideAmount: Bool, scale: CGFloat = 2) -> Data? {
        guard let image = renderImage(win: win, hideAmount: hideAmount, scale: scale),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    static func writeTemporaryPNG(win: SavingsWin, hideAmount: Bool) -> URL? {
        guard let data = pngData(win: win, hideAmount: hideAmount) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Pocket-Savings.png")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// Preview and share a privacy-safe subscription savings card.
struct SavingsCardSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let win: SavingsWin
    @State private var hideAmount = false
    @State private var copied = false
    @State private var savedMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(
                "Share your savings",
                note: "No account balance, bank info, or service names are included.",
                icon: { SheetIcon(symbol: "sparkles") }
            )

            SavingsCardArtwork(win: win, hideAmount: hideAmount)
                .scaleEffect(0.76, anchor: .topLeading)
                .frame(width: 600 * 0.76, height: 360 * 0.76, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))

            if win.hasAmount {
                SheetCard {
                    SheetToggleRow(
                        title: "Hide exact amount",
                        note: "Shows “\(win.headline(hideAmount: true))” instead of a dollar figure.",
                        isOn: $hideAmount
                    )
                }
            }

            if let savedMessage {
                Text(savedMessage)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 4)
            }

            HStack(spacing: 8) {
                Button(copied ? "Copied" : "Copy Image") { copyImage() }
                    .buttonStyle(SettingsButtonStyle(large: true))
                Button("Save PNG…") { savePNG() }
                    .buttonStyle(SettingsButtonStyle(large: true))
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(SettingsButtonStyle(large: true))
                    .keyboardShortcut(.cancelAction)
                Button("Share…") { shareCard() }
                    .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: 496)
    }

    private func copyImage() {
        guard let png = SavingsCardRenderer.pngData(win: win, hideAmount: hideAmount),
              let image = NSImage(data: png) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
        pb.setData(png, forType: .png)
        store.recordShareOpened()
        copied = true
        savedMessage = "Copied PNG to clipboard."
    }

    private func savePNG() {
        guard let png = SavingsCardRenderer.pngData(win: win, hideAmount: hideAmount) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "pocket-savings.png"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try png.write(to: url, options: .atomic)
            store.recordShareOpened()
            savedMessage = "Saved \(url.lastPathComponent)."
        } catch {
            savedMessage = "Couldn't save the image."
        }
    }

    private func shareCard() {
        store.recordShareOpened()
        let caption = win.shareText(hideAmount: hideAmount)
        if let fileURL = SavingsCardRenderer.writeTemporaryPNG(win: win, hideAmount: hideAmount) {
            SharePocket.show(items: [caption, fileURL])
        } else {
            SharePocket.show(items: [caption, SharePocket.link])
        }
    }
}
