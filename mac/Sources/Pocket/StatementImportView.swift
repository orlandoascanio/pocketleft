import AppKit
import PocketCore
import SwiftUI
import UniformTypeIdentifiers

/// A statement file someone chose, read and ready to preview.
struct StatementFile: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let rows: [[String]]

    static func read(_ url: URL) throws -> StatementFile {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 10_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let rows: [[String]]
        if url.pathExtension.lowercased() == "pdf" {
            rows = try PDFStatement.rows(from: data)
        } else {
            // Banks typically export UTF-8, or an older Windows encoding.
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
                    ?? String(data: data, encoding: .isoLatin1) else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            rows = CSVReader.rows(text)
        }
        return StatementFile(name: url.lastPathComponent, rows: rows)
    }

    /// Asks for a bank or card statement. nil when canceled.
    @MainActor static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText, .pdf]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a CSV or PDF statement exported from your bank or card."
        panel.prompt = "Preview"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

/// Preview a statement, uncheck what's already recorded, then add the rest in one step that can be undone.
struct StatementImportSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let file: StatementFile
    var onDone: (String) -> Void

    @State private var dayFirst: Bool?
    @State private var flipSigns = false
    @State private var preview: StatementPreview?
    @State private var failure: String?
    @State private var excluded: Set<Int> = []
    @State private var error: String?
    @State private var listHeight: CGFloat = 300

    private static let localeDayFirst: Bool = {
        let pattern = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: .current) ?? "M/d"
        return (pattern.firstIndex(of: "d") ?? pattern.endIndex) < (pattern.firstIndex(of: "M") ?? pattern.endIndex)
    }()

    private var chosen: [StatementRow] { preview?.rows.filter { !excluded.contains($0.line) } ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader("Import statement", note: subtitle, icon: { SheetIcon(symbol: "doc.text") })
                .padding(.bottom, 2)
            if let failure {
                SheetError(text: failure)
                Text("Export it from your bank again as a CSV with a date, a description and an amount on each line.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }
                        .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true)).keyboardShortcut(.defaultAction)
                }
                .padding(.top, 4)
            } else if let preview {
                options(preview)
                rows(preview)
                footer(preview)
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).frame(height: 120)
            }
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 18)
        .sheetSurface(width: failure == nil ? 640 : 440)
        .onAppear(perform: reload)
        .onChange(of: dayFirst) { reload() }
        .onChange(of: flipSigns) { reload() }
    }

    private var subtitle: String {
        guard let preview, let first = preview.firstDay, let last = preview.lastDay else { return file.name }
        let range = first == last ? short(first) : "\(short(first)) – \(short(last))"
        return "\(file.name) · \(preview.rows.count) \(preview.rows.count == 1 ? "row" : "rows") · \(range)"
    }

    private func short(_ day: Day) -> String { day.localDate.formatted(.dateTime.month(.abbreviated).day().year()) }

    private func reload() {
        do {
            let next = try StatementImport.preview(file.rows, ledger: store.ledger, today: store.today, dayFirst: dayFirst,
                                                   localeDayFirst: Self.localeDayFirst, flipSigns: flipSigns)
            preview = next
            excluded = Set(next.rows.filter { !$0.includedByDefault }.map(\.line))
            failure = next.rows.isEmpty ? "Pocket couldn't find any entries with a date and an amount in this file." : nil
        } catch {
            failure = error.localizedDescription
        }
    }

    @ViewBuilder private func options(_ preview: StatementPreview) -> some View {
        let spending = preview.rows.filter { $0.cents < 0 }.count
        let looksFlipped = !flipSigns && preview.columns.amount != nil && preview.columns.debit == nil && preview.columns.credit == nil
            && preview.rows.count >= 3 && spending * 4 < preview.rows.count
        SheetCard {
            if preview.ambiguousDates || dayFirst != nil {
                SheetRow(title: "Dates in this file", note: "They can be read both ways.") {
                    QuietSwitch(label: "Dates in this file",
                                options: [("Month first", "Month first, like 11/3", false), ("Day first", "Day first, like 3/11", true)],
                                selection: Binding(get: { dayFirst ?? preview.dayFirst }, set: { dayFirst = $0 }), optionWidth: 88)
                }
                SettingsDivider(inset: 14)
            }
            SheetToggleRow(title: "Spending is listed as positive amounts",
                           note: looksFlipped ? "Most amounts here are money in. If this is a card statement, you probably need this on."
                                              : "Card statements often list purchases this way.",
                           isOn: $flipSigns)
        }
        let recorded = preview.rows.filter { if case .recorded = $0.duplicate { return true } else { return false } }.count
        if recorded > 0 {
            Label {
                Text("\(recorded) \(recorded == 1 ? "row looks" : "rows look") like \(recorded == 1 ? "an entry" : "entries") already in Pocket, so \(recorded == 1 ? "it’s" : "they’re") unchecked.")
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.cautionIcon)
            }
            .font(.system(size: 12.5)).padding(.horizontal, 4)
        }
    }

    private func rows(_ preview: StatementPreview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("\(preview.rows.count - excluded.count) of \(preview.rows.count) selected")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted).monospacedDigit()
                if !preview.skipped.isEmpty {
                    Text("\(preview.skipped.count) \(preview.skipped.count == 1 ? "line" : "lines") skipped")
                        .font(.system(size: 12.5)).foregroundStyle(Palette.muted)
                        .help(preview.skipped.prefix(12).map { "Line \($0.line): \($0.reason)" }.joined(separator: "\n"))
                }
                Spacer()
                Button("Select All") { excluded = [] }.disabled(excluded.isEmpty)
                Button("Select None") { excluded = Set(preview.rows.map(\.line)) }.disabled(excluded.count == preview.rows.count)
            }
            .buttonStyle(AccentLinkButtonStyle())
            .padding(.horizontal, 4)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(preview.rows) { row in
                        if row.line != preview.rows.first?.line { SettingsDivider(inset: 40) }
                        StatementRowView(row: row, money: store.money, included: Binding(
                            get: { !excluded.contains(row.line) },
                            set: { if $0 { excluded.remove(row.line) } else { excluded.insert(row.line) } }))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(listHeight, 40), 300))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .modifier(SurfaceElevationModifier(radius: 14))
        }
    }

    private func footer(_ preview: StatementPreview) -> some View {
        let picked = chosen
        let spent = picked.filter { $0.cents < 0 }.reduce(0) { $0 - $1.cents }
        let into = picked.filter { $0.cents > 0 }.reduce(0) { $0 + $1.cents }
        var parts: [String] = []
        if spent > 0 { parts.append("\(store.money.string(spent)) spent") }
        if into > 0 { parts.append("\(store.money.string(into)) in") }
        return VStack(alignment: .leading, spacing: 8) {
            if let error { SheetError(text: error) }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(parts.isEmpty ? "Nothing selected" : parts.joined(separator: " · "))
                        .font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                    Text("You can undo the whole import from Settings.").font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SettingsButtonStyle(large: true)).keyboardShortcut(.cancelAction)
                Button(picked.count == 1 ? "Import 1 Entry" : "Import \(picked.count) Entries") {
                    guard store.importStatement(picked, fileName: file.name) != nil else {
                        error = "Couldn't import. Your saved data is unchanged."
                        return
                    }
                    onDone("Imported \(picked.count) \(picked.count == 1 ? "entry" : "entries") from \(file.name).")
                    dismiss()
                }
                .buttonStyle(SettingsButtonStyle(tone: .prominent, large: true))
                .keyboardShortcut(.defaultAction)
                .disabled(picked.isEmpty)
            }
        }
    }
}

private struct StatementRowView: View {
    let row: StatementRow
    let money: Money
    @Binding var included: Bool
    @State private var hovering = false
    /// Not the note, which says why the row is unchecked.
    private var dim: Double { included ? 1 : 0.55 }

    private var note: String? {
        switch row.duplicate {
        case .recorded(let entry):
            "Looks like “\(entry.label)” on \(entry.day.localDate.formatted(.dateTime.month(.abbreviated).day())), already in Pocket"
        case .repeated(let line): "Same as line \(line). Keep both if you were charged twice."
        case nil: nil
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Toggle(isOn: $included) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .accessibilityLabel("Import \(row.label)")
            Text(row.day.localDate.formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.muted)
                .frame(width: 50, alignment: .leading).opacity(dim)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.tail).opacity(dim)
                if let note {
                    Text(note).font(.system(size: 11.5)).foregroundStyle(Palette.muted).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text(money.string(row.cents, signed: true))
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(row.cents > 0 ? Palette.accent : Palette.ink)
                .opacity(dim)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(Color.primary.opacity(hovering ? 0.04 : 0))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { included.toggle() }
    }
}
