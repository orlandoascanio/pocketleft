import AppKit
import PocketCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var confirmErase = false
    @State private var pendingImport: URL?
    @State private var pendingRestore: Backup?
    @State private var message: String?
    @State private var statement: StatementFile?
    @State private var readingStatement = false
    @State private var pendingUndo: StatementBatch?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let currencies: [String] = {
        let common = ["USD", "EUR", "GBP", "CAD", "AUD", "MXN", "COP", "ARS", "BRL", "CLP", "PEN", "JPY", "KRW", "CHF", "INR"]
        let rest = Locale.commonISOCurrencyCodes.filter { !common.contains($0) }.sorted()
        return common + rest
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Settings")
                    .font(.display(26, .bold))
                    .tracking(-0.5)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)

                if store.saveError != nil {
                    SaveFailureView()
                        .padding(14)
                        .background(Palette.negative.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.negative.opacity(0.2)))
                }

                SyncSection()

                moneySection
                quickAddSection
                generalSection
                usageSection
                dataSection
                aboutSection
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 32)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("Erase everything?", isPresented: $confirmErase) {
            Button("Erase everything", role: .destructive) {
                store.eraseEverything()
                message = store.saveError == nil ? "Everything was erased." : "Couldn't erase your data. Try again."
            }
        } message: {
            Text("All entries, repeating payments and buttons are deleted from this Mac. Export first if you want a copy.")
        }
        .confirmationDialog("Restore the backup from \(pendingRestore?.day.localDate.formatted(.dateTime.month(.wide).day()) ?? "")?", isPresented: Binding(
            get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }), presenting: pendingRestore) { backup in
            Button("Restore") { runRestore(backup) }
        } message: { _ in
            Text("What's in Pocket now is replaced by that day's copy. Export first if you want to keep it.")
        }
        .sheet(item: $statement) { file in
            StatementImportSheet(file: file) { message = $0 }
        }
        .confirmationDialog("Undo the import from \(pendingUndo?.fileName ?? "")?", isPresented: Binding(
            get: { pendingUndo != nil }, set: { if !$0 { pendingUndo = nil } }), presenting: pendingUndo) { batch in
            Button("Remove Imported Entries", role: .destructive) {
                let count = store.remainingEntries(batch).count
                message = store.undoStatementImport(batch) ?? "Removed \(count) imported \(count == 1 ? "entry" : "entries")."
            }
        } message: { batch in
            let count = store.remainingEntries(batch).count
            Text("This removes the \(count) \(count == 1 ? "entry" : "entries") it added, including any you edited since. Entries you added yourself stay.")
        }
        .confirmationDialog("Replace your data with this file?", isPresented: Binding(
            get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }), presenting: pendingImport) { url in
            Button("Replace") { runImport(url) }
        } message: { _ in
            Text("What's in Pocket now is replaced by the file. Export first if you want to keep it.")
        }
    }

    // MARK: - Sections

    private var moneySection: some View {
        SettingsGroup(
            title: "Money",
            footer: "Changing currency changes how amounts are displayed. It doesn't convert your entries."
        ) {
            SettingsRow(title: "Currency") {
                Menu {
                    ForEach(Self.currencies, id: \.self) { code in
                        Button {
                            store.setCurrency(code)
                        } label: {
                            let label = "\(code) · \(Locale.current.localizedString(forCurrencyCode: code) ?? code)"
                            if store.ledger.currency == code {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    let current = store.ledger.currency
                    HStack(spacing: 6) {
                        Text("\(current) · \(Locale.current.localizedString(forCurrencyCode: current) ?? current)")
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(SettingsButtonStyle())
                .fixedSize()
                .accessibilityLabel("Currency")
            }
        }
    }

    private var quickAddSection: some View {
        let presets = store.ledger.presets
        return SettingsGroup(
            title: "Quick-add buttons",
            footer: "⌘1 to ⌘9 trigger the first nine buttons from anywhere. Leave the amount empty to ask each time, and save after editing.",
            accessory: {
                Menu {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
                            _ = store.savePreset(Preset(label: "New button", cents: nil, sign: -1, category: nil))
                        }
                    } label: { Label("Spending button", systemImage: "minus.circle") }
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1)) {
                            _ = store.savePreset(Preset(label: "Got paid", cents: nil, sign: 1, category: "pay"))
                        }
                    } label: { Label("Money in button", systemImage: "plus.circle") }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Add button")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .opacity(0.65)
                    }
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(SettingsButtonStyle(tone: .accent))
                .fixedSize()
            }
        ) {
            if presets.isEmpty {
                Text("No buttons yet. Add one above, or choose Save as button after logging an entry.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            } else {
                ForEach(Array(presets.enumerated()), id: \.element.id) { index, p in
                    PresetRow(
                        preset: p,
                        index: index,
                        total: presets.count,
                        canReorder: !store.connected
                    )
                    if index < presets.count - 1 {
                        SettingsDivider()
                    }
                }
            }
        }
    }

    private var generalSection: some View {
        SettingsGroup(title: "General") {
            SettingsRow(
                title: "Hide balance in the menu bar and Quick Entry",
                subtitle: "Replaces the dollar amount in your menu bar with a wallet icon."
            ) {
                Toggle("Hide balance in the menu bar and Quick Entry", isOn: $store.hideDesktopBalance)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            SettingsDivider()
            SettingsRow(
                title: "Hide icon in the Dock",
                subtitle: "Keep Pocket in the menu bar only, even while the main window is open."
            ) {
                Toggle("Hide icon in the Dock", isOn: $store.hideDockIcon)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            SettingsDivider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Remind me when a payment I'm waiting for is due")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        if let reminderMessage = store.reminderMessage {
                            Text(reminderMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                        } else if !store.notificationServicesAvailable {
                            Text("System notifications are disabled in this demo.")
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Send Test") { Task { await store.sendTestReminder() } }
                        .buttonStyle(SettingsButtonStyle())
                        .disabled(!store.notificationServicesAvailable || !store.reminders || store.sendingTestReminder)
                        .help("Send a reminder in five seconds to check macOS notifications.")
                    Toggle("Remind me when a payment I'm waiting for is due", isOn: $store.reminders)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            SettingsDivider()
            SettingsRow(title: "Open at login") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .onChange(of: launchAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
        }
    }

    private var usageSection: some View {
        SettingsGroup(
            title: "Usage data",
            footerMarkdown: "Pocket counts things like opening the app, adding an entry or scheduling a payment, with the app version, macOS version and language, and reports crashes to help fix them. Amounts, names, categories, balances and currency are never sent. Turn this off to stop both and delete the random ID that groups the counts. [Details](https://pocketleft.app/privacy/#mac-app)"
        ) {
            SettingsRow(title: "Share anonymous usage data and crash reports") {
                Toggle("Share anonymous usage data and crash reports", isOn: $store.shareUsageData)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
        }
    }

    private var dataSection: some View {
        SettingsGroup(
            title: "Your data",
            footer: store.connected
                ? "Synced with your account. This Mac keeps its own copy, with a daily backup for the last 7 days."
                : "Everything stays on this Mac in one file, with a daily backup for the last 7 days."
                    + (store.shareUsageData ? " Your money data isn't sent anywhere." : " Nothing is sent anywhere.")
        ) {
            SettingsRow(title: "Backup") {
                HStack(spacing: 8) {
                    Button("Export…", action: export)
                        .buttonStyle(SettingsButtonStyle())
                        .disabled(store.loadError != nil)
                    if !store.connected {
                        Button("Import…", action: chooseImport)
                            .buttonStyle(SettingsButtonStyle())
                    }
                }
            }
            SettingsDivider()
            SettingsRow(
                title: "Bank statement",
                subtitle: "Import a CSV or a PDF with selectable text. Likely duplicates start unchecked in the preview."
            ) {
                Button(readingStatement ? "Reading…" : "Import Statement…", action: chooseStatement)
                    .buttonStyle(SettingsButtonStyle())
                    .disabled(store.loadError != nil || readingStatement)
            }
            if let batch = store.lastStatementImport {
                let count = store.remainingEntries(batch).count
                SettingsDivider()
                SettingsRow(
                    title: "Last statement import",
                    subtitle: "\(count) \(count == 1 ? "entry" : "entries") from \(batch.fileName), \(batch.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
                ) {
                    Button("Undo Import…") { pendingUndo = batch }
                        .buttonStyle(SettingsButtonStyle(tone: .destructive))
                }
            }
            SettingsDivider()
            SettingsRow(
                title: "Spreadsheet",
                subtitle: "Every entry as a CSV file for Numbers, Excel or Google Sheets."
            ) {
                Button("Export CSV…") { message = saveCSV(store, entries: store.ledger.sortedEntries, name: "Pocket \(store.today.iso)") }
                    .buttonStyle(SettingsButtonStyle())
                    .disabled(store.loadError != nil || store.ledger.entries.isEmpty)
            }
            if !store.connected {
                let backups = store.backups
                SettingsDivider()
                SettingsRow(
                    title: "Daily backups",
                    subtitle: backups.isEmpty
                        ? "The first one is made the next time something changes."
                        : "Pocket keeps a copy from each of the last 7 days it was used."
                ) {
                    Menu {
                        ForEach(backups) { b in
                            Button(b.day.localDate.formatted(.dateTime.weekday(.wide).month(.wide).day())) { pendingRestore = b }
                        }
                        Divider()
                        Button("Show Backups in Finder") { store.showBackupsInFinder() }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Restore…")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .opacity(0.65)
                        }
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(SettingsButtonStyle())
                    .fixedSize()
                    .disabled(backups.isEmpty)
                }
            }
            SettingsDivider()
            SettingsRow(title: "Data file") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
                    .buttonStyle(SettingsButtonStyle())
            }
            if !store.connected {
                SettingsDivider()
                SettingsRow(
                    title: "Start over",
                    subtitle: "Removes all entries, schedules, and quick-add buttons from this Mac."
                ) {
                    Button("Erase Everything…") { confirmErase = true }
                        .buttonStyle(SettingsButtonStyle(tone: .destructive))
                }
            }
            if let message {
                SettingsDivider()
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
    }

    private var aboutSection: some View {
        SettingsGroup(
            title: "About",
            footer: "Checking for updates asks GitHub for the latest release, only when you click it. Nothing about your money is sent."
        ) {
            SettingsRow(title: "Version") {
                HStack(spacing: 10) {
                    Text(UpdateChecker.currentVersion)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(Palette.muted)
                    Button(updates.checking ? "Checking…" : "Check for Updates…") { updates.checkAndReport() }
                        .buttonStyle(SettingsButtonStyle())
                        .disabled(updates.checking)
                }
            }
            SettingsDivider()
            SettingsRow(title: "Pocket for Mac") {
                Button("About Pocket") { AboutPanel.show() }
                    .buttonStyle(SettingsButtonStyle())
            }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Pocket \(Day.today.iso).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.export(to: url)
            message = "Exported to \(url.lastPathComponent)."
        } catch {
            message = "Couldn't export: \(error.localizedDescription)"
        }
    }

    private func chooseImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingImport = url
    }

    private func chooseStatement() {
        guard let url = StatementFile.choose() else { return }
        readingStatement = true
        Task { @MainActor in
            defer { readingStatement = false }
            do {
                statement = try await Task.detached(priority: .userInitiated) { try StatementFile.read(url) }.value
            } catch {
                message = "Couldn't read \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }

    private func runRestore(_ backup: Backup) {
        do {
            try store.restore(backup)
            message = "Restored the backup from \(backup.day.localDate.formatted(.dateTime.month(.wide).day()))."
        } catch {
            message = "Couldn't restore: \(error.localizedDescription) Your saved data is unchanged."
        }
    }

    private func runImport(_ url: URL) {
        do {
            try store.importFile(url)
            message = "Imported \(url.lastPathComponent)."
        } catch {
            message = "Couldn't import: \(error.localizedDescription) Your saved data is unchanged."
        }
    }
}

// MARK: - Settings Layout Building Blocks

struct SettingsGroup<Accessory: View, Content: View>: View {
    let title: String
    var footer: String? = nil
    var footerMarkdown: LocalizedStringKey? = nil
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content

    init(
        title: String,
        footer: String? = nil,
        footerMarkdown: LocalizedStringKey? = nil,
        @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.footerMarkdown = footerMarkdown
        self.accessory = accessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory()
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(SurfaceElevationModifier(radius: 14))

            if let footer {
                Text(footer)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            } else if let footerMarkdown {
                Text(footerMarkdown)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .tint(Palette.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct SettingsDivider: View {
    var inset: CGFloat = 16
    var body: some View {
        Rectangle()
            .fill(Palette.line)
            .frame(height: 1)
            .padding(.leading, inset)
    }
}

struct SettingsButtonStyle: ButtonStyle {
    enum Tone { case neutral, accent, prominent, destructive }
    var tone: Tone = .neutral

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, tone: tone)
    }

    private struct Label: View {
        let configuration: Configuration
        let tone: Tone
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            configuration.label
                .font(.system(size: 12.5, weight: tone == .prominent ? .semibold : .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(shape.fill(background))
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.42)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }

        private var foreground: Color {
            switch tone {
            case .neutral: Palette.ink
            case .accent: Palette.accent
            case .prominent: Palette.onAccent
            case .destructive: Palette.negative
            }
        }

        private var background: Color {
            switch tone {
            case .neutral:
                Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.095 : 0.06)
            case .accent:
                Palette.accent.opacity(configuration.isPressed ? 0.18 : hover ? 0.14 : 0.095)
            case .prominent:
                Palette.accent.opacity(configuration.isPressed ? 0.82 : hover ? 0.92 : 1)
            case .destructive:
                Palette.negative.opacity(configuration.isPressed ? 0.18 : hover ? 0.14 : 0.09)
            }
        }
    }
}

/// Asks where to save a CSV of `entries`. Returns what to tell the person (nil when they cancel).
@MainActor
func saveCSV(_ store: Store, entries: [Entry], name: String) -> String? {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = name + ".csv"
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    do {
        try store.exportCSV(entries, to: url)
        return "Exported \(entries.count) \(entries.count == 1 ? "entry" : "entries") to \(url.lastPathComponent)."
    } catch {
        return "Couldn't export: \(error.localizedDescription)"
    }
}

/// A settings edit remains a draft until the whole button is valid and durably saved.
@MainActor
final class PresetEditorState: ObservableObject {
    @Published var label: String
    @Published var amount: String
    @Published var category: String?
    @Published private(set) var error: String?
    private var original: Preset

    init(_ preset: Preset) {
        original = preset
        label = preset.label
        amount = preset.cents.map(Money.edit) ?? ""
        category = preset.category
    }

    var hasChanges: Bool {
        label != original.label || amount != (original.cents.map(Money.edit) ?? "") || category != original.category
    }

    func revert(to preset: Preset) {
        original = preset
        label = preset.label
        amount = preset.cents.map(Money.edit) ?? ""
        category = preset.category
        error = nil
    }

    func refresh(_ preset: Preset) {
        if !hasChanges { revert(to: preset) }
    }

    @discardableResult
    func save(in store: Store) -> Bool {
        guard !label.trimmed.isEmpty else { error = "Give this button a name."; return false }
        let cents = Money.parse(amount)
        guard amount.trimmed.isEmpty || cents != nil else {
            error = "Enter an amount, like 6.50, or leave it empty to ask each time."
            return false
        }
        // Preserve changes arriving from sync while this row is being edited.
        guard var preset = store.ledger.presets.first(where: { $0.id == original.id }) else {
            error = "This button was removed. Add a new one to save these details."
            return false
        }
        if label != original.label { preset.label = label.trimmed }
        if amount != (original.cents.map(Money.edit) ?? "") { preset.cents = cents }
        if category != original.category { preset.category = category }
        guard store.savePreset(preset) else { error = "Couldn't save. Your edits are still here; try again."; return false }
        revert(to: preset)
        return true
    }
}

struct PresetRow: View {
    @EnvironmentObject var store: Store
    let preset: Preset
    var index: Int = 0
    var total: Int = 1
    var canReorder: Bool = false
    @StateObject private var editor: PresetEditorState
    @FocusState private var focusedField: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case name, amount }

    init(preset: Preset, index: Int = 0, total: Int = 1, canReorder: Bool = false) {
        self.preset = preset
        self.index = index
        self.total = total
        self.canReorder = canReorder
        _editor = StateObject(wrappedValue: PresetEditorState(preset))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    leadingBadge
                    nameField.frame(minWidth: 130, maxWidth: .infinity)
                    amountField.frame(width: 112)
                    categoryButton
                    rowActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        leadingBadge
                        nameField
                        rowActions
                    }
                    HStack(spacing: 8) {
                        amountField.frame(width: 118)
                        categoryButton
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, index < 9 ? 70 : 38)
                }
            }

            if editor.hasChanges {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Revert") { editor.revert(to: preset) }
                        .buttonStyle(SettingsButtonStyle())
                    Button("Save") { editor.save(in: store) }
                        .buttonStyle(SettingsButtonStyle(tone: .prominent))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if let error = editor.error {
                Text(error)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.negative)
                    .padding(.leading, 38)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1), value: editor.hasChanges)
        .onChange(of: preset) { _, value in editor.refresh(value) }
    }

    private var leadingBadge: some View {
        HStack(spacing: 8) {
            CategoryIcon(category: editor.category, cents: preset.sign, size: 28)
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Palette.muted)
                    .frame(width: 24, alignment: .leading)
            }
        }
    }

    private var nameField: some View {
        TextField("", text: $editor.label, prompt: Text("Name").foregroundStyle(Palette.placeholder))
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.ink)
            .textFieldStyle(.plain)
            .focused($focusedField, equals: .name)
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Palette.bg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(focusedField == .name ? Palette.accent.opacity(0.75) : Palette.line, lineWidth: focusedField == .name ? 1.25 : 1)
            )
            .onSubmit { editor.save(in: store) }
            .accessibilityLabel("Button name")
    }

    private var amountField: some View {
        HStack(alignment: .center, spacing: 3) {
            if !editor.amount.isEmpty {
                Text(store.money.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
            }
            TextField("", text: $editor.amount, prompt: Text("Ask each time").foregroundStyle(Palette.placeholder))
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
                .lineLimit(1)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: .amount)
                .amountInput($editor.amount)
                .onSubmit { editor.save(in: store) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Button amount")
        }
        .padding(.horizontal, 9)
        .frame(height: 28, alignment: .center)
        .background(Palette.bg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(focusedField == .amount ? Palette.accent.opacity(0.75) : Palette.line, lineWidth: focusedField == .amount ? 1.25 : 1)
        )
    }

    private var categoryButton: some View {
        let chosen = editor.category.flatMap(Categories.find)
        let tint: Color? = chosen.map { Categories.tint($0.id, cents: preset.sign) }
        return Menu {
            Button("No category") { editor.category = nil }
            Divider()
            ForEach(preset.sign > 0 ? Categories.income : Categories.spending) { c in
                Button { editor.category = c.id } label: { Label(c.name, systemImage: c.symbol) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(chosen?.name ?? "No category")
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .opacity(0.65)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint ?? Palette.muted)
            .padding(.leading, 9)
            .padding(.trailing, 8)
            .frame(height: 28)
            .background(
                (tint?.opacity(0.10) ?? Color.primary.opacity(0.05)),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Button category")
    }

    private var rowActions: some View {
        HStack(spacing: 2) {
            if canReorder && total > 1 {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1)) {
                        store.movePresets(from: IndexSet(integer: index), to: index - 1)
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.muted.opacity(index > 0 ? 1 : 0.3))
                }
                .buttonStyle(RoundButtonStyle(size: 24))
                .disabled(index == 0)
                .help("Move up")
                .accessibilityLabel("Move \(preset.label) up")

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1)) {
                        store.movePresets(from: IndexSet(integer: index), to: index + 2)
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Palette.muted.opacity(index < total - 1 ? 1 : 0.3))
                }
                .buttonStyle(RoundButtonStyle(size: 24))
                .disabled(index >= total - 1)
                .help("Move down")
                .accessibilityLabel("Move \(preset.label) down")
            }

            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1)) {
                    store.deletePreset(preset.id)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(TrashIconButtonStyle())
            .help("Delete this button")
            .accessibilityLabel("Delete \(preset.label) quick-add button")
        }
    }
}

private struct TrashIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }
    private struct Label: View {
        let configuration: Configuration
        @State private var hover = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        var body: some View {
            configuration.label
                .foregroundStyle(hover || configuration.isPressed ? Palette.negative : Palette.muted)
                .frame(width: 26, height: 26)
                .background(
                    Circle().fill(
                        configuration.isPressed ? Palette.negative.opacity(0.16)
                            : hover ? Palette.negative.opacity(0.10) : .clear
                    )
                )
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: configuration.isPressed)
                .onHover { hover = $0 }
        }
    }
}
