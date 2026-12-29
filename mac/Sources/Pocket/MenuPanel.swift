import AppKit
import PocketCore
import SwiftUI

/// A bounded glance and quick entry; longer lists belong in the main window.
struct MenuPanel: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var quick = EditorState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !store.onboarded {
                setup.padding(20)
            } else {
                ScrollView {
                    content.padding(.bottom, 12)
                }
                .scrollIndicators(.automatic)
                .frame(height: min(bodyHeight, max(240, min(600, (NSScreen.main?.visibleFrame.height ?? 740) - 100))))
                Rectangle().fill(Palette.line).frame(height: 1)
                footer.padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
        .frame(width: 344)
        .background(Palette.bg)
        .tint(Palette.accent)
        .background(shortcutButtons)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: store.receipt?.text)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: quick.error)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: quick.showDetails)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: quick.isPlanned)
        .onAppear { quick.store = store; store.tick(); quick.focusAmount += 1 }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 16).padding(.top, 14)
            if store.saveError != nil { SaveFailureView().padding(.horizontal, 12).padding(.top, 10) }
            if !store.ledger.presets.isEmpty {
                QuickBar(onAsk: { quick.start(from: $0) }).padding(.horizontal, 12).padding(.top, 12)
            }
            Composer(state: quick, showSaveTitle: !store.hasRecordedEntries, onMore: openOptions)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .disabled(store.loadError != nil)
            if let error = quick.error {
                Text(error).font(.caption.weight(.medium)).foregroundStyle(Palette.negative)
                    .padding(.horizontal, 16).padding(.top, 6)
                    .transition(.opacity)
            }
            if store.receipt != nil {
                EntryReceiptView { request($0) }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
            if store.showSharePrompt { SharePromptView().padding(.horizontal, 12).padding(.top, 8) }
            if !store.hideDesktopBalance {
                if !store.waiting.isEmpty { waitingRow.padding(.horizontal, 12).padding(.top, 10) }
                recent.padding(.top, 14)
            }
        }
    }

    /// Rough height of the content, so the panel fits without showing an unnecessary scrollbar, yet never outgrows the screen.
    private var bodyHeight: CGFloat {
        88 + (store.hideDesktopBalance || store.loadError != nil ? 0 : (store.runway == nil ? 24 : 34))
            + (store.ledger.presets.isEmpty ? 0 : 46)
            + 122
            + (quick.showDetails ? (quick.isPlanned ? 104 : 78) : 0)
            + (store.hasRecordedEntries ? 0 : 44)
            + (quick.error == nil ? 0 : 22)
            + (store.receipt == nil ? 0 : 58)
            + (store.saveError == nil ? 0 : 132)
            + (store.showSharePrompt ? 48 : 0)
            + (store.hideDesktopBalance || store.waiting.isEmpty ? 0 : 46)
            + (store.hideDesktopBalance ? 0 : 48 + CGFloat(max(1, min(3, store.ledger.entries.count))) * 50)
    }

    // ⌘O, ⌘, and ⌘Q without spending space on buttons.
    private var shortcutButtons: some View {
        Group {
            Button("Open Pocket") { open("main") }.keyboardShortcut("o")
            Button("Settings") { request(.section(.settings)) }.keyboardShortcut(",")
            Button("New entry") { quick.reset(); quick.focusAmount += 1 }.keyboardShortcut("n")
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .hidden().accessibilityHidden(true).frame(width: 0, height: 0)
    }

    private var setup: some View {
        VStack(spacing: 12) {
            PocketStage(width: 96, fixedFace: .sleep)
            Text("Know what’s left").font(.headline).foregroundStyle(Palette.ink)
            Text("Start with your current balance.").foregroundStyle(Palette.muted)
            Button("Set my balance") { open("welcome") }
                .buttonStyle(AccentButtonStyle(fullWidth: false))
        }.frame(maxWidth: .infinity)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Money left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.muted)
                    if store.hideDesktopBalance {
                        Text("Balance hidden")
                            .font(.display(22, .semibold))
                            .foregroundStyle(Palette.ink)
                        Button("Show Balance") { store.hideDesktopBalance = false }
                            .buttonStyle(AccentLinkButtonStyle())
                            .padding(.top, 2)
                    } else if store.loadError == nil {
                        store.money.quietCents(
                            store.balance,
                            size: 36,
                            weight: .bold,
                            color: store.balance < 0 ? Palette.negative : Palette.ink,
                            quiet: store.balance < 0 ? Palette.negative.opacity(0.75) : Palette.muted
                        )
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .accessibilityLabel("Money left")
                        .accessibilityValue(store.money.string(store.balance))
                        .contentTransition(.numericText(value: Double(store.balance)))
                        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 1), value: store.balance)
                    } else {
                        Text("—")
                            .font(.display(34, .semibold))
                            .foregroundStyle(Palette.muted)
                            .accessibilityLabel("Money left")
                            .accessibilityValue("Unavailable")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PocketStage(width: 60)
                    .zIndex(1)
            }

            if !store.hideDesktopBalance && store.loadError == nil {
                moneyContextStrip
            }
        }
    }

    /// Trajectory and monthly spend grouped right under the balance so money reads at a glance.
    private var moneyContextStrip: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if let runway = store.runway { runwayPill(runway) }
                spentThisMonthButton
                    .padding(.leading, store.runway == nil ? -5 : 0)
            }
            VStack(alignment: .leading, spacing: 5) {
                if let runway = store.runway { runwayPill(runway) }
                spentThisMonthButton
                    .padding(.leading, -5)
            }
        }
    }

    private func runwayPill(_ runway: Projection.Runway) -> some View {
        RunwayStatusPill(runway: runway, range: store.range, fontSize: 11.5) {
            request(.section(.plan))
        }
    }

    private var spentThisMonthButton: some View {
        Button { request(.section(.insights)) } label: {
            HStack(spacing: 3) {
                Text(store.money.string(store.spentThisMonth))
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.ink)
                Text("spent this month")
                    .foregroundStyle(Palette.muted)
            }
            .font(.system(size: 11.5))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(QuietInlineLinkStyle())
        .help("Open Categories to see where your money went this month")
    }

    private var waitingRow: some View {
        Button { request(.waiting) } label: {
            HStack(spacing: 9) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Palette.cautionIcon)
                    .frame(width: 20)
                Text(store.waiting.count == 1 ? "1 payment waiting to confirm" : "\(store.waiting.count) payments waiting to confirm")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.caution)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(StatusBannerButtonStyle(tone: Palette.caution))
        .help("Confirm or skip them in the Pocket window")
    }

    private var recent: some View {
        let entries = store.recentEntries
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                Spacer()
                if !entries.isEmpty {
                    Button { request(.history) } label: {
                        HStack(spacing: 2) {
                            Text("See All")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .opacity(0.75)
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(AccentLinkButtonStyle())
                }
            }
            .padding(.horizontal, 16)

            if entries.isEmpty {
                Text("Add an expense above to keep your balance up to date.")
                    .font(.callout)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
            } else {
                Card {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        Button { request(.editEntry(entry.id)) } label: {
                            MoneyRow(
                                category: entry.category,
                                title: entry.label,
                                note: [entry.category.map(Categories.name), entry.day == store.today ? "Today" : entry.day.localDate.formatted(.dateTime.month(.abbreviated).day())]
                                    .compactMap { $0 }.joined(separator: " · "),
                                cents: entry.cents,
                                charged: entry.charged
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Edit in the Pocket window")
                        .accessibilityHint("Open to edit this entry")
                        if index < entries.count - 1 {
                            Rectangle()
                                .fill(Palette.line)
                                .frame(height: 1)
                                .padding(.leading, 53)
                                .padding(.trailing, 10)
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if store.connected {
                Button { Task { await store.syncNow() } } label: {
                    SyncStatusLabel().font(.caption).padding(.horizontal, 6).frame(height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Sync now")
            } else if store.loadError != nil {
                Text("Saved data unavailable")
                    .font(.caption.weight(.medium)).foregroundStyle(Palette.negative)
                    .padding(.horizontal, 6)
            } else {
                Button { open("main") } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("Open Pocket")
                            .font(.system(size: 12, weight: .medium))
                    }
                }
                .buttonStyle(FooterActionButtonStyle())
                .help("Open the Pocket window · ⌘O")
                .accessibilityLabel("Open the Pocket window")
            }
            Spacer(minLength: 4)
            if store.connected || store.loadError != nil {
                Button { open("main") } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(RoundButtonStyle())
                .help("Open the Pocket window · ⌘O")
                .accessibilityLabel("Open the Pocket window")
            }
            Menu {
                Button("Open Pocket") { open("main") }
                Button(store.hideDesktopBalance ? "Show Balance" : "Hide Balance") { store.hideDesktopBalance.toggle() }
                Button(store.hideDockIcon ? "Show Dock Icon" : "Hide Dock Icon") { store.hideDockIcon.toggle() }
                Button("Plan") { request(.section(.plan)) }
                Button("Subscriptions") { request(.section(.subscriptions)) }
                Button(AppSection.insights.title) { request(.section(.insights)) }
                Divider()
                Button("Settings…") { request(.section(.settings)) }
                if store.connected { Link("Open Web App", destination: store.server.webLink(code: nil, currency: store.ledger.currency)) }
                Divider()
                Button("About Pocket") { AboutPanel.show() }
                Button("Check for Updates…") { UpdateChecker.shared.checkAndReport() }
                Button("Share Pocket…") { store.sharePocket() }
                Divider()
                Button("Quit Pocket") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Palette.muted)
            }
            .menuStyle(.button).buttonStyle(RoundButtonStyle()).menuIndicator(.hidden).fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
    }

    private func openOptions() { let draft = quick.draft; quick.reset(); request(.newEntry(draft)) }
    private func request(_ destination: WindowRequest) { store.windowRequest = destination; open("main") }
    private func open(_ id: String) { openWindow(id: id); NSApp.activate(ignoringOtherApps: true) }
}

private struct StatusBannerButtonStyle: ButtonStyle {
    let tone: Color
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, tone: tone) }
    private struct Label: View {
        let configuration: Configuration
        let tone: Color
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            configuration.label
                .background(shape.fill(tone.opacity(configuration.isPressed ? 0.15 : hover ? 0.12 : 0.085)))
                .overlay(shape.strokeBorder(tone.opacity(hover ? 0.26 : 0.18), lineWidth: 1))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}

private struct FooterActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }
    private struct Label: View {
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            configuration.label
                .foregroundStyle(hover ? Palette.ink : Palette.muted)
                .padding(.leading, 7)
                .padding(.trailing, 9)
                .frame(height: 26)
                .background(shape.fill(Color.primary.opacity(configuration.isPressed ? 0.12 : hover ? 0.06 : 0)))
                .contentShape(shape)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}
