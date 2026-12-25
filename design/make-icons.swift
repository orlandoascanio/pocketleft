// Renders the app icon at every size and place the apps need.
// Usage: swift design/make-icons.swift   (run from the repo root, after `npm install` in web/)
//
// Two sources:
//   design/icon-mascot.png  the 3D mascot, transparent: web/public/pocket-sculpture.webp with the "content" face
//   design/icon.svg         a flat, simplified version for 48 px and below
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let small = NSImage(data: try! Data(contentsOf: root.appendingPathComponent("design/icon.svg")))!
let mascot = NSImage(data: try! Data(contentsOf: root.appendingPathComponent("design/icon-mascot.png")))!

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(deviceRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func render(_ px: Int, draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func drawBackground(_ r: NSRect) {
    NSGradient(starting: rgb(0x4CCB8A), ending: rgb(0x17804F))!.draw(in: r, angle: -90)
    let center = NSPoint(x: r.midX, y: r.minY + r.height * 0.6)
    NSGradient(starting: rgb(0xFFFFFF, 0.26), ending: rgb(0xFFFFFF, 0))!
        .draw(fromCenter: center, radius: 0, toCenter: center, radius: r.width * 0.46, options: [])
}

// The mascot fills x 120-800, y 40-840 (from the top) of its 900 px canvas; center that box, not the canvas.
func drawMascot(_ r: NSRect, scale: CGFloat, shadow: Bool) {
    let s = r.width / 1024 * scale
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let drop = NSShadow()
        drop.shadowColor = rgb(0x06351F, 0.45)
        drop.shadowBlurRadius = 60 * s
        drop.shadowOffset = NSSize(width: 0, height: -28 * s)
        drop.set()
    }
    mascot.draw(in: NSRect(x: r.midX - 460 * s, y: r.midY - 460 * s, width: 900 * s, height: 900 * s))
    NSGraphicsContext.restoreGraphicsState()
}

func drawArt(_ r: NSRect, px: Int) {
    if px <= 48 { small.draw(in: r); return }
    drawBackground(r)
    drawMascot(r, scale: 0.94, shadow: true)
}

// Full-bleed square: iOS / Android mask it themselves.
func fullBleed(_ px: Int) -> Data { render(px) { drawArt($0, px: px) } }

// macOS: rounded square on the 1024 grid (824 body, 100 margin) with a soft shadow.
func macIcon(_ px: Int) -> Data {
    render(px) { r in
        let s = CGFloat(px) / 1024
        let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
        let path = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 20 * s
        shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
        shadow.set()
        rgb(0x17804F).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        drawArt(body, px: px)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// Windows .ico holding one PNG per size.
func ico(_ sizes: [Int], _ image: (Int) -> Data) -> Data {
    let images = sizes.map(image)
    var out = Data()
    func put(_ v: Int, _ bytes: Int) { for i in 0..<bytes { out.append(UInt8(v >> (8 * i) & 255)) } }
    put(0, 2); put(1, 2); put(sizes.count, 2)
    var offset = 6 + 16 * sizes.count
    for (px, png) in zip(sizes, images) {
        put(px & 255, 1); put(px & 255, 1); put(0, 2)   // 256 is stored as 0
        put(1, 2); put(32, 2); put(png.count, 4); put(offset, 4)
        offset += png.count
    }
    images.forEach { out.append($0) }
    return out
}

func write(_ data: Data, _ rel: String) {
    let url = root.appendingPathComponent(rel)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! data.write(to: url)
}

// Mac
let iconset = "mac/AppIcon.iconset"
for s in [16, 32, 128, 256, 512] {
    write(macIcon(s), "\(iconset)/icon_\(s)x\(s).png")
    write(macIcon(s * 2), "\(iconset)/icon_\(s)x\(s)@2x.png")
}
write(macIcon(1024), "design/icon-mac-preview.png")

// Windows
write(ico([16, 32, 48, 128, 256], macIcon), "windows/Pocket.ico")

// Website and web app
let flat = try! Data(contentsOf: root.appendingPathComponent("design/icon.svg"))
for dir in ["web/public", "web/public/app"] {
    write(flat, "\(dir)/icon.svg")
    write(fullBleed(180), "\(dir)/apple-touch-icon.png")
}
write(fullBleed(192), "web/public/app/icon-192.png")
write(fullBleed(512), "web/public/app/icon-512.png")
write(ico([16, 32], macIcon), "web/public/favicon.ico")

// AppKit can't write WebP, so this one goes through the website's copy of sharp.
let webp = Process()
webp.executableURL = URL(fileURLWithPath: "/usr/bin/env")
webp.currentDirectoryURL = root.appendingPathComponent("web")
webp.arguments = ["node", "-e", "require('sharp')('public/apple-touch-icon.png').removeAlpha().webp({quality: 90}).toFile('public/pocket-icon.webp').catch(e => { console.error(e); process.exit(1) })"]
try! webp.run()
webp.waitUntilExit()
guard webp.terminationStatus == 0 else { fatalError("pocket-icon.webp failed: run `npm install` in web/ first") }

// Pocket for iPhone and Android (mobile/, an Expo app). iOS masks the full-bleed square itself. Android's
// adaptive icon crops to the middle two thirds, so its mascot is smaller and sits on a separate background.
// The splash screen shows the mascot alone.
write(fullBleed(1024), "mobile/assets/icon.png")
write(render(1024) { drawMascot($0, scale: 0.68, shadow: true) }, "mobile/assets/android-icon-foreground.png")
write(render(1024) { drawBackground($0) }, "mobile/assets/android-icon-background.png")
write(render(1024) { drawMascot($0, scale: 0.8, shadow: false) }, "mobile/assets/splash-icon.png")
write(fullBleed(48), "mobile/assets/favicon.png")
print("icons written")
