import AppKit
import CoreImage.CIFilterBuiltins
import PocketCore
import SwiftUI

/// Settings → Sync: connect this Mac to a Pocket account, or see how syncing is going.
struct SyncSection: View {
    @EnvironmentObject var store: Store
    @State private var connecting = false
    @State private var pairing = false
    @State private var confirmDisconnect = false
    @State private var devices: DevicesResponse?
    @State private var removing: Device?
    @State private var error: String?

    var body: some View {
        if store.connected { connected } else { local }
    }

    private var local: some View {
        SettingsGroup(title: "Sync") {
            SettingsRow(
                title: "Sync devices or share a ledger",
                subtitle: "Use the same Pocket on your phone, another computer, or with a partner or roommate. This Mac keeps a full copy and works offline."
            ) {
                Button("Connect…") { connecting = true }
                    .buttonStyle(SettingsButtonStyle(tone: .accent))
            }
        }
        .sheet(isPresented: $connecting) { ConnectSheet() }
    }

    @ViewBuilder private var connected: some View {
        SettingsGroup(
            title: "Sync",
            footer: store.outbox.isEmpty
                ? "Your account is the main copy; this Mac keeps a full copy in Application Support and works offline."
                : "Sending what's on this Mac to your account. It keeps going after a lost connection.",
            accessory: {
                Button { Task { await store.syncNow() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(RoundButtonStyle(size: 24))
                .help("Sync now")
                .accessibilityLabel("Sync now")
            }
        ) {
            SettingsRow(title: "Status") { SyncStatusLabel().font(.system(size: 13)) }
            SettingsDivider()
            SettingsRow(title: "Server") {
                Text(store.server == .original ? "Pocket" : store.server.host)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
            }
            SettingsDivider()
            SettingsRow(title: "Phone and web") {
                Link("Open Web App", destination: store.server.webLink(code: nil, currency: store.ledger.currency))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.accent)
            }
            ForEach(store.outbox) { op in
                SettingsDivider()
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: op.needsReview ? "exclamationmark.triangle" : "icloud.and.arrow.up")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(op.needsReview ? Palette.cautionIcon : Palette.muted)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(op.label)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        Text(op.needsReview ? (op.message ?? "Check before retrying.") : "Waiting to sync")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        if op.needsReview {
                            Button("Retry…") { store.retry(op.id) }
                                .buttonStyle(SettingsButtonStyle(tone: .accent))
                        }
                        Button("Discard") { store.discard(op.id) }
                            .buttonStyle(SettingsButtonStyle(tone: .destructive))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }

        SettingsGroup(
            title: "Devices",
            footer: error == nil ? "A removed device is locked out until you pair it again." : nil
        ) {
            if devices == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading devices…")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                SettingsDivider()
            }
            if devices?.master == true {
                HStack(spacing: 10) {
                    Image(systemName: "key")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 22)
                    Text("Main key")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                SettingsDivider()
            }
            ForEach(devices?.devices ?? []) { d in
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: (d.name ?? "").range(of: "phone|ipad|android", options: [.regularExpression, .caseInsensitive]) != nil ? "iphone" : "laptopcomputer")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text((d.name ?? "Device") + (d.this ? " (this Mac)" : ""))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        if let seen = d.last_seen.flatMap(Self.date) {
                            Text("Active \(seen.formatted(.relative(presentation: .named)))")
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Remove…") { removing = d }
                        .buttonStyle(SettingsButtonStyle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                SettingsDivider()
            }
            SettingsRow(
                title: "Add a device or invite someone",
                subtitle: "Pair your phone, or share this ledger with a partner or roommate."
            ) {
                Button("Pair / Invite…") { pairing = true }
                    .buttonStyle(SettingsButtonStyle(tone: .accent))
            }
            SettingsDivider()
            SettingsRow(title: "This Mac") {
                Button("Disconnect…") { confirmDisconnect = true }
                    .buttonStyle(SettingsButtonStyle(tone: .destructive))
            }
            if let error {
                SettingsDivider()
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.negative)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        .task { await loadDevices() }
        .sheet(isPresented: $pairing) { PairSheet() }
        .confirmationDialog("Disconnect this Mac?", isPresented: $confirmDisconnect) {
            Button("Disconnect", role: .destructive) { store.disconnect() }
        } message: {
            Text(store.outbox.isEmpty
                 ? "Your entries stay on this Mac as a local copy, but stop syncing with your phone."
                 : "Your entries stay on this Mac, including \(store.outbox.count) change\(store.outbox.count == 1 ? "" : "s") that never synced. Those won't reach your other devices.")
        }
        .alert("Remove this device?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                guard let d = removing else { return }
                removing = nil
                Task {
                    do { try await store.removeDevice(d); if !d.this { await loadDevices() } }
                    catch { self.error = "Couldn't remove the device. Check your connection." }
                }
            }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text(removing?.this == true ? "This Mac stops syncing and keeps a local copy." : "It will need a new pairing code to reconnect.") }
    }

    private static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }

    private func loadDevices() async {
        do { devices = try await store.devices(); error = nil }
        catch { self.error = "Couldn't load devices. Check your connection." }
    }
}

/// "Synced 3:17 PM", "Offline · 2 waiting", "Syncing…": a dot and a few words.
struct SyncStatusLabel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).monospacedDigit()
        }
        .foregroundStyle(Palette.muted)
        .accessibilityElement(children: .combine)
    }
    private var waiting: Int { store.outbox.count }
    private var color: Color {
        switch store.syncState {
        case .ok: waiting == 0 ? Palette.accent : Palette.cautionIcon
        case .syncing: Palette.muted
        case .offline, .badKey: Palette.cautionIcon
        }
    }
    private var text: String {
        switch store.syncState {
        case .badKey: return "Access removed"
        case .syncing: return "Syncing…"
        case .offline: return waiting == 0 ? "Offline" : "Offline · \(waiting) waiting"
        case .ok(let d): return waiting == 0 ? "Synced \(d.formatted(date: .omitted, time: .shortened))" : "\(waiting) waiting to sync"
        }
    }
}

/// Joins an account: a code from a connected device, the Pocket Sync app's access on this Mac,
/// or a brand-new server of your own.
struct ConnectSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var serverURL = ""
    @State private var serverKey = ""
    @State private var showServer = false
    @State private var busy = false
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Field { case code, address, key }
    @State private var error: String?
    private let syncKey = AccountKeyStore.pocketSyncKey()

    private var chosen: Server? { Server(url: serverURL, apiKey: serverKey) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader("Connect to your Pocket", note: "Your phone, another computer, or a shared household balance", icon: { SheetIcon(symbol: "iphone") })
                .padding(.bottom, 2)
            if syncKey != nil {
                SheetCard {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Pocket Sync is set up on this Mac", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Palette.accent)
                            Text("Use the same account here. Your balance and history come over as they are.")
                                .font(.system(size: 12.5)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        Button("Use Pocket Sync's Account") { run { try await store.connect(key: syncKey!, server: .original) } }
                            .buttonStyle(WideButtonStyle(prominent: true))
                    }
                    .padding(14)
                }
            }
            SheetCard {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Join with a pairing code").font(.system(size: 13.5, weight: .semibold))
                        Text("On a device that's already connected, open Settings and choose Pair a new device.")
                            .font(.system(size: 12.5)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        TextField("Pairing code", text: $code, prompt: Text("000000").foregroundStyle(Palette.placeholder.opacity(0.6)))
                            .labelsHidden()
                            .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit()).tracking(3)
                            .focused($focus, equals: .code)
                            .sheetField(focused: focus == .code, height: 38)
                            .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)); if !code.isEmpty { error = nil } }
                            .onSubmit(pair)
                        Button("Connect", action: pair)
                            .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                            .disabled(code.count != 6 || chosen == nil || busy)
                    }
                }
                .padding(14)
            }
            SheetCard {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1)) { showServer.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text("Server").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(chosen.map { $0 == .original ? "Pocket" : $0.host } ?? "Not set")
                            .font(.system(size: 13)).foregroundStyle(Palette.muted).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.muted)
                            .rotationEffect(.degrees(showServer ? 90 : 0))
                    }
                    .padding(.horizontal, 14).frame(height: 42).contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityValue(showServer ? "Expanded" : "Collapsed")
                if showServer {
                    SettingsDivider(inset: 0)
                    serverFields.transition(.opacity)
                }
            }
            if let error { SheetError(text: error) }
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Connecting…").font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SettingsButtonStyle(large: true)).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: 420)
        .disabled(busy)
        .onAppear {
            serverURL = store.server.url.absoluteString
            serverKey = store.server.apiKey
            if syncKey == nil { focus = .code }
        }
    }

    private var serverFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Address").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                TextField("Server address", text: $serverURL, prompt: Text("https://your-project.supabase.co").foregroundStyle(Palette.placeholder))
                    .labelsHidden().font(.system(size: 12.5)).focused($focus, equals: .address).sheetField(focused: focus == .address)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Publishable key").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.muted)
                TextField("Publishable key", text: $serverKey, prompt: Text("sb_publishable_…").foregroundStyle(Palette.placeholder))
                    .labelsHidden().font(.system(size: 12.5)).focused($focus, equals: .key).sheetField(focused: focus == .key)
            }
            Text("For a new, empty server: creates your Pocket there and moves everything on this Mac into it. Then pair your phone from Settings.")
                .font(.system(size: 12)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Set Up This Server") { if let s = chosen { run { try await store.setUp(s) } } }
                    .buttonStyle(SettingsButtonStyle(tone: .accent))
                    .disabled(chosen == nil || busy)
                Spacer()
                Link("How to make one", destination: AccountConfig.selfHostGuide)
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.accent)
            }
        }
        .padding(14)
    }

    private func pair() {
        guard code.count == 6, let s = chosen else { return }
        run { try await store.connect(code: code, server: s) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        busy = true; error = nil
        Task {
            do { try await action(); dismiss() }
            catch { self.error = (error as? APIError)?.message ?? "Couldn't connect. Check your connection." }
            busy = false
        }
    }
}

/// Shows a code another device types in to join the same account.
struct PairSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var pairing: (code: String, expires: Date)?
    @State private var copied = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 5) {
                Text("Pair a device or invite someone").font(.display(20, .semibold)).tracking(-0.2).accessibilityAddTraits(.isHeader)
                Text("Scan this with a phone's camera, or send the link and code to a partner or roommate to share this ledger.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Link(store.server == .original ? "pocketleft.app/app" : "Open Pocket for this server",
                     destination: store.server.webLink(code: pairing?.code, currency: store.ledger.currency))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.accent)
            }
            if let p = pairing {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in codeCard(p, left: max(0, Int(p.expires.timeIntervalSince(ctx.date)))) }
            } else if let error {
                SheetError(text: error)
            } else {
                ProgressView().controlSize(.small).frame(height: 80)
            }
            HStack(spacing: 8) {
                Button("New Code", action: start)
                if let p = pairing {
                    Button("Send Invite…") {
                        store.recordShareOpened()
                        SharePocket.shareInvite(
                            link: store.server.webLink(code: p.code, currency: store.ledger.currency),
                            code: p.code
                        )
                    }
                    .buttonStyle(SettingsButtonStyle(tone: .accent, large: true))
                    .disabled(p.expires <= Date())
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true)).keyboardShortcut(.defaultAction)
            }
            .buttonStyle(SettingsButtonStyle(large: true))
            .padding(.top, 2)
        }
        .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 18)
        .sheetSurface(width: 380)
        .task { start() }
    }

    private func codeCard(_ p: (code: String, expires: Date), left: Int) -> some View {
        SheetCard {
            VStack(spacing: 8) {
                QRCode(url: store.server.webLink(code: p.code, currency: store.ledger.currency))
                    .opacity(left > 0 ? 1 : 0.15)
                HStack(spacing: 6) {
                    Text("\(p.code.prefix(3)) \(p.code.suffix(3))")
                        .font(.display(38, .bold)).tracking(1).monospacedDigit()
                        .textSelection(.enabled)
                        .opacity(left > 0 ? 1 : 0.35)
                    Button {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(p.code, forType: .string)
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(copied ? Palette.accent : Palette.muted)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(RoundButtonStyle(size: 30))
                    .disabled(left == 0)
                    .help(copied ? "Copied" : "Copy code")
                    .accessibilityLabel(copied ? "Copied" : "Copy code")
                }
                .padding(.leading, 36)
                Text(left > 0 ? "Expires in \(left / 60):\(String(format: "%02d", left % 60))" : "Expired. Make a new code.")
                    .font(.system(size: 12.5)).foregroundStyle(left > 0 ? Palette.muted : Palette.negative).monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
    }

    private func start() {
        error = nil
        Task {
            do { pairing = try await store.pairStart(); copied = false }
            catch { self.error = "Couldn't make a code. Check your connection." }
        }
    }
}

/// A link another device opens by pointing its camera at the screen. Black on white in both themes, so any camera reads it.
struct QRCode: View {
    let url: URL
    private static let context = CIContext()

    var body: some View {
        if let image = Self.image(for: url) {
            Image(decorative: image, scale: 1).interpolation(.none).resizable()
                .frame(width: 148, height: 148)
                .padding(10)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement()
                .accessibilityLabel("QR code that opens Pocket on your phone with this code filled in")
        }
    }

    static func image(for url: URL) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent)
    }
}
