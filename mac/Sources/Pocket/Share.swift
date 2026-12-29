import AppKit

/// The macOS share sheet for telling someone about Pocket. The message is fixed text and a link:
/// it never includes a balance, entry or anything else from the ledger.
enum SharePocket {
    static var systemLanguage: String? { Locale.current.language.languageCode?.identifier }

    static func isSpanish(_ language: String? = systemLanguage) -> Bool {
        language?.lowercased().hasPrefix("es") == true
    }

    static func message(forLanguage language: String? = systemLanguage) -> String {
        if isSpanish(language) {
            return "Uso Pocket para ver cuánto me queda en la barra de menús del Mac. Es gratis, sin conexión y tus datos se quedan en tu Mac."
        }
        return "I use Pocket to keep my balance in the Mac menu bar. It's free, open source, and your data stays on your Mac."
    }

    /// A separate page so the website can count visits that came from a share (its analytics drop query strings).
    static func link(forLanguage language: String? = systemLanguage) -> URL {
        URL(string: isSpanish(language) ? "https://pocketleft.app/es/share/" : "https://pocketleft.app/share/")!
    }

    static func displayLink(forLanguage language: String? = systemLanguage) -> String {
        isSpanish(language) ? "pocketleft.app/es/share" : "pocketleft.app/share"
    }

    static var message: String { message(forLanguage: systemLanguage) }
    static var link: URL { link(forLanguage: systemLanguage) }

    static func show() {
        show(items: [message, link])
    }

    /// Invites a partner, roommate, or another device to join a synced ledger with a one-time 6-digit code.
    static func shareInvite(link: URL, code: String) {
        let pretty = "\(code.prefix(3)) \(code.suffix(3))"
        let text = "Join our shared Pocket ledger: open \(link.absoluteString) (or enter code \(pretty) in Pocket). This one-time code expires in 10 minutes."
        show(items: [text, link])
    }

    static func show(items: [Any]) {
        NSApp.activate(ignoringOtherApps: true)
        guard let view = (NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeKey })?.contentView else {
            // No window to anchor the sheet to: copy the text so the action still does something useful.
            let fallback = items.compactMap { item -> String? in
                if let text = item as? String { return text }
                if let url = item as? URL { return url.absoluteString }
                return nil
            }.joined(separator: " ")
            if !fallback.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(fallback, forType: .string)
            }
            return
        }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.maxY - 1, width: 1, height: 1), of: view, preferredEdge: .minY)
    }
}
