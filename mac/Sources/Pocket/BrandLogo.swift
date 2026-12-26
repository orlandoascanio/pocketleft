import AppKit
import PocketCore
import SwiftUI

/// The logos of well-known subscriptions, ready to draw.
@MainActor enum BrandLogo {
    private static var brands: [String: Brand?] = [:]
    private static var images: [String: NSImage] = [:]

    static func brand(for label: String) -> Brand? {
        if let known = brands[label] { return known }
        let brand = Brand.named(label)
        brands[label] = .some(brand)
        return brand
    }

    static func image(_ brand: Brand) -> NSImage? {
        if let known = images[brand.slug] { return known }
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path d=\"\(brand.path)\"/></svg>"
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.isTemplate = true
        images[brand.slug] = image
        return image
    }
}

extension Brand {
    var background: Color { color(\.background) }
    var logo: Color { color(\.logo) }
    var tint: Color { color(\.tint) }

    private func color(_ part: KeyPath<Colors, UInt32>) -> Color {
        func make(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        let (light, dark) = (make(light[keyPath: part]), make(dark[keyPath: part]))
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
}
