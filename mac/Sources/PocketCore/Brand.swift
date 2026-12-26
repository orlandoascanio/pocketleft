import Foundation

/// The logo of a well-known subscription. All of them ship with the app, so matching a name never leaves the Mac.
/// `BrandData.swift` holds the list; the web app has the same one.
public struct Brand: Sendable {
    public struct Colors: Sendable {
        /// 0xRRGGBB
        public let background: UInt32
        public let logo: UInt32
        public let tint: UInt32
    }

    public let slug: String
    let names: [String]
    /// An everyday word too, so it only counts as the whole name.
    let exact: Bool
    public let light: Colors
    public let dark: Colors
    /// The one of Pocket's own subscription colors its tint could be mistaken for, or -1.
    public let lookalike: Int
    /// SVG path in a 24 × 24 box.
    public let path: String

    /// Words that follow a service's name without changing which service it is.
    private static let planWords: Set<Substring> = Set("plus premium pro family duo student individual personal basic standard ultimate business team teams one monthly yearly annual annually month year subscription membership plan".split(separator: " "))

    /// The service a subscription's name refers to: "Netflix Premium" is Netflix. The longest name wins, so "Apple Music" isn't Apple.
    public static func named(_ label: String) -> Brand? {
        let text = words(label).joined(separator: " ")
        let padded = " \(text) "
        var best: (brand: Brand, length: Int)?
        for brand in all {
            for name in brand.names where name.count > best?.length ?? 0 {
                let found = brand.exact
                    ? text == name || text.hasPrefix(name + " ") && text.dropFirst(name.count).split(separator: " ").allSatisfy(planWords.contains)
                    : padded.contains(" \(name) ")
                if found { best = (brand, name.count) }
            }
        }
        return best?.brand
    }

    /// A name without its plan, to match a service Pocket has no logo for: "ChatGPT Plus" is "chatgpt".
    static func serviceName(_ label: String) -> String {
        let all = words(label)
        let service = all.filter { !planWords.contains($0) }
        let result = (service.isEmpty ? all : service).joined(separator: " ")
        return result.isEmpty ? label.lowercased() : result
    }

    private static func words(_ label: String) -> [Substring] {
        var letters = ""
        for scalar in label.decomposedStringWithCanonicalMapping.lowercased().unicodeScalars where scalar.properties.generalCategory != .nonspacingMark {
            letters.unicodeScalars.append(("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) ? scalar : " ")
        }
        return letters.split(separator: " ")
    }
}
