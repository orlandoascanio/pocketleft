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
                title: "Use Pocket on your phone too",
                subtitle: "Your entries sync with the Pocket web app. This Mac keeps a full copy and works offline."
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
            SettingsRow(title: "Add another device") {
                Button("Pair…") { pairing = true }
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
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
    private var waiting: Int { store.outbox.count }
    private var color: Color {
        switch store.syncState {
        case .ok: waiting == 0 ? Palette.accent : .orange
        case .syncing: .secondary
        case .offline, .badKey: .orange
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
    @State private var error: String?
    private let syncKey = AccountKeyStore.pocketSyncKey()

    private var chosen: Server? { Server(url: serverURL, apiKey: serverKey) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect to Your Pocket").font(.headline).frame(maxWidth: .infinity)
            if syncKey != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Pocket Sync is set up on this Mac", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Palette.accent).font(.callout.weight(.medium))
                    Text("Use the same account here. Your balance and history come over as they are.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { run { try await store.connect(key: syncKey!, server: .original) } } label: {
                        Text("Use Pocket Sync's Account").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .padding(14)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Join with a pairing code").font(.callout.weight(.semibold))
                HStack {
                    TextField("000 000", text: $code)
                        .textFieldStyle(.roundedBorder).controlSize(.large)
                        .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                        .onSubmit(pair)
                    Button("Connect", action: pair).controlSize(.large)
                        .disabled(code.count != 6 || chosen == nil || busy)
                }
                Text("On a device that's already connected, open Settings and choose Pair a new device.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup(isExpanded: $showServer) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Server address", text: $serverURL, prompt: Text("https://your-project.supabase.co"))
                        .textFieldStyle(.roundedBorder)
                    TextField("Publishable key", text: $serverKey, prompt: Text("sb_publishable_…"))
                        .textFieldStyle(.roundedBorder)
                    HStack(alignment: .firstTextBaseline) {
                        Button("Set Up This Server") { if let s = chosen { run { try await store.setUp(s) } } }
                            .disabled(chosen == nil || busy)
                        Spacer()
                        Link("How to make one", destination: AccountConfig.selfHostGuide).font(.callout)
                    }
                    Text("For a new, empty server: creates your Pocket there and moves everything on this Mac into it. Then pair your phone from Settings.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 8)
            } label: {
                HStack {
                    Text("Server").font(.callout.weight(.semibold))
                    Spacer()
                    Text(chosen.map { $0 == .original ? "Pocket" : $0.host } ?? "Not set").font(.callout).foregroundStyle(.secondary)
                }
            }
            if let error { Text(error).font(.callout).foregroundStyle(Palette.negative).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 420)
        .tint(Palette.accent)
        .disabled(busy)
        .onAppear {
            serverURL = store.server.url.absoluteString
            serverKey = store.server.apiKey
        }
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
        VStack(spacing: 12) {
            Text("Pair a Device").font(.headline)
            Text("Scan this with your phone's camera. On another computer, open this link, or open Pocket and enter the code.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Link(store.server == .original ? "pocketleft.app/app" : "Open Pocket for this server",
                 destination: store.server.webLink(code: pairing?.code, currency: store.ledger.currency)).font(.callout)
            if let p = pairing {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, Int(p.expires.timeIntervalSince(ctx.date)))
                    VStack(spacing: 8) {
                        QRCode(url: store.server.webLink(code: p.code, currency: store.ledger.currency))
                            .opacity(left > 0 ? 1 : 0.15)
                        Text("\(p.code.prefix(3)) \(p.code.suffix(3))")
                            .font(.system(size: 44, weight: .bold, design: .rounded)).tracking(1).monospacedDigit()
                            .textSelection(.enabled)
                        Text(left > 0 ? "Enter this code there. Expires in \(left / 60):\(String(format: "%02d", left % 60))" : "Expired. Make a new code.")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        Button {
                            NSPasteboard.general.clearContents()
                            copied = NSPasteboard.general.setString(p.code, forType: .string)
                        } label: { Label(copied ? "Copied" : "Copy Code", systemImage: copied ? "checkmark" : "doc.on.doc") }
                            .disabled(left == 0)
                    }
                }
            } else if let error {
                Text(error).font(.callout).foregroundStyle(Palette.negative)
            } else {
                ProgressView().controlSize(.small).frame(height: 80)
            }
            HStack {
                Button("New Code", action: start)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 360)
        .tint(Palette.accent)
        .task { start() }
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
