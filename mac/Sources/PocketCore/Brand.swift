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

    private struct NameEntry: Sendable {
        let brand: Brand
        let words: [String]
        let length: Int
        let exact: Bool
        let order: Int
    }

    private static let indexByFirstWord: [String: [NameEntry]] = {
        var table: [String: [NameEntry]] = [:]
        var order = 0
        for brand in all {
            for name in brand.names {
                let parts = name.split(separator: " ").map(String.init)
                guard let first = parts.first else { continue }
                table[first, default: []].append(NameEntry(
                    brand: brand, words: parts, length: name.count, exact: brand.exact, order: order
                ))
                order += 1
            }
        }
        return table
    }()

    /// The service a subscription's name refers to: "Netflix Premium" is Netflix. The longest name wins, so "Apple Music" isn't Apple.
    public static func named(_ label: String) -> Brand? {
        let tokens = words(label)
        guard !tokens.isEmpty else { return nil }
        var best: (brand: Brand, length: Int, order: Int)?
        for start in tokens.indices {
            guard let candidates = indexByFirstWord[String(tokens[start])] else { continue }
            for entry in candidates {
                if let best, entry.length < best.length || (entry.length == best.length && entry.order >= best.order) {
                    continue
                }
                if entry.exact && start != 0 { continue }
                let end = start + entry.words.count
                guard end <= tokens.count else { continue }
                var matched = true
                for offset in 1..<entry.words.count where tokens[start + offset] != entry.words[offset] {
                    matched = false
                    break
                }
                guard matched else { continue }
                if entry.exact && !tokens[end...].allSatisfy(planWords.contains) { continue }
                best = (entry.brand, entry.length, entry.order)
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
