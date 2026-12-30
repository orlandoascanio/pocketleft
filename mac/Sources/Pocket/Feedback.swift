import AppKit

/// Opens the feedback form on the website, filled in with the app and macOS versions.
/// The link never includes a balance, entry or anything else from the ledger.
enum Feedback {
    static func link(
        version: String = UpdateChecker.currentVersion,
        system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        language: String? = SharePocket.systemLanguage
    ) -> URL {
        var link = URLComponents(string: "https://pocketleft.app\(SharePocket.isSpanish(language) ? "/es" : "")/feedback/")!
        link.queryItems = [
            URLQueryItem(name: "app", value: "mac"),
            URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "system", value: "macOS \(system.majorVersion).\(system.minorVersion)"),
        ]
        return link.url!
    }

    static func open() { NSWorkspace.shared.open(link()) }
}
