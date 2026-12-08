// Posters for demo titles without one (a still, its title set like a title card) and each title's
// UltraBlur colours (the four corners of its art), from what fetch.py saved.
// Usage: swift Scripts/demo/art.swift
import AppKit
import CoreText
import CoreImage

let root = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let art = root.appending(path: "build.noindex/demo/art")
let fontURL = root.appending(path: "Mezzanine/Resources/Fonts/BigShouldersDisplay.ttf")
CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
struct Title: Decodable { let id: String; let type: String; let title: String; let year: Int; let artOf: String?; let focus: Double? }
struct Artist: Decodable { let id: String; let name: String; let artOf: String }
struct Album: Decodable { let id: String; let title: String; let coverTitle: String?; let artist: String; let artOf: String; let focus: Double? }
struct Music: Decodable { let artists: [Artist]; let albums: [Album] }
struct Library: Decodable { let titles: [Title]; let music: Music }
let library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: root.appending(path: "Scripts/demo/library.json")))
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func image(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}
func corners(_ img: CGImage) -> [String: String] {
    var px = [UInt8](repeating: 0, count: 2 * 2 * 4)
    let ctx = CGContext(data: &px, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: 2, height: 2))
    func hex(_ i: Int) -> String { String(format: "%02x%02x%02x", px[i * 4], px[i * 4 + 1], px[i * 4 + 2]) }
    return ["topLeft": hex(0), "topRight": hex(1), "bottomLeft": hex(2), "bottomRight": hex(3)]
}
func poster(_ t: Title, from img: CGImage, to url: URL) {
    let w = 800.0, h = 1200.0
    let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = max(w / Double(img.width), h / Double(img.height))
    let iw = Double(img.width) * scale, ih = Double(img.height) * scale
    ctx.interpolationQuality = .high
    // The part of the picture that matters, kept in frame.
    let x = min(0, max(w - iw, w / 2 - iw * (t.focus ?? 0.5)))
    ctx.draw(img, in: CGRect(x: x, y: (h - ih) / 2, width: iw, height: ih))
    let shade = CGGradient(colorsSpace: sRGB, colors: [CGColor(srgbRed: 0.055, green: 0.06, blue: 0.067, alpha: 0.94), CGColor(srgbRed: 0.055, green: 0.06, blue: 0.067, alpha: 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: 720), options: [])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    var size = 150.0
    let text = t.title.uppercased()
    func attr(_ s: Double) -> NSAttributedString {
        let style = NSMutableParagraphStyle(); style.lineHeightMultiple = 0.86
        let d = NSFontDescriptor(fontAttributes: [.family: "Big Shoulders Display", .traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.heavy]])
        return NSAttributedString(string: text, attributes: [.font: NSFont(descriptor: d, size: s) ?? .systemFont(ofSize: s, weight: .heavy), .foregroundColor: NSColor(white: 0.95, alpha: 1), .paragraphStyle: style])
    }
    let longest = text.split(separator: " ").map(String.init).max { $0.count < $1.count } ?? text
    while NSAttributedString(string: longest, attributes: attr(size).attributes(at: 0, effectiveRange: nil)).size().width > 680 { size -= 4 }
    let box = attr(size).boundingRect(with: CGSize(width: 690, height: 800), options: [.usesLineFragmentOrigin])
    attr(size).draw(with: CGRect(x: 56, y: 285, width: 690, height: box.height), options: [.usesLineFragmentOrigin])
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])?.write(to: url)
}

/// A square sleeve: the film's picture, shaded at the foot, the album's title set over it and a small
/// line under it (the artist). Artists get the same square without the small line, over the picture
/// blurred to a colour field, so no one in a film reads as a photo of the composer.
func blurred(_ img: CGImage) -> CGImage {
    let ci = CIImage(cgImage: img).clampedToExtent().applyingGaussianBlur(sigma: 60).cropped(to: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    return CIContext().createCGImage(ci, from: ci.extent)!
}
func cover(_ title: String, line: String?, from img: CGImage, focus: Double?, to url: URL) {
    let w = 1000.0, h = 1000.0
    let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = max(w / Double(img.width), h / Double(img.height))
    let iw = Double(img.width) * scale, ih = Double(img.height) * scale
    ctx.interpolationQuality = .high
    let x = min(0, max(w - iw, w / 2 - iw * (focus ?? 0.5)))
    ctx.draw(img, in: CGRect(x: x, y: (h - ih) / 2, width: iw, height: ih))
    let shade = CGGradient(colorsSpace: sRGB, colors: [CGColor(srgbRed: 0.055, green: 0.06, blue: 0.067, alpha: 0.92), CGColor(srgbRed: 0.055, green: 0.06, blue: 0.067, alpha: 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: 560), options: [])
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let heavy = NSFontDescriptor(fontAttributes: [.family: "Big Shoulders Display", .traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.heavy]])
    func attr(_ s: Double) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle(); style.lineHeightMultiple = 0.86
        return [.font: NSFont(descriptor: heavy, size: s) ?? .systemFont(ofSize: s, weight: .heavy), .foregroundColor: NSColor(white: 0.95, alpha: 1), .paragraphStyle: style]
    }
    let text = title.uppercased()
    var size = 170.0
    let longest = text.split(separator: " ").map(String.init).max { $0.count < $1.count } ?? text
    while NSAttributedString(string: longest, attributes: attr(size)).size().width > 860 { size -= 4 }
    let words = NSAttributedString(string: text, attributes: attr(size))
    let box = words.boundingRect(with: CGSize(width: 880, height: 900), options: [.usesLineFragmentOrigin])
    let base = line == nil ? 70.0 : 120.0
    words.draw(with: CGRect(x: 64, y: base, width: 880, height: box.height), options: [.usesLineFragmentOrigin])
    if let line {
        NSAttributedString(string: line.uppercased(), attributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .kern: 3, .foregroundColor: NSColor(white: 0.95, alpha: 0.78)])
            .draw(at: CGPoint(x: 68, y: 62))
    }
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])?.write(to: url)
}

var colours: [String: [String: String]] = [:]
for t in library.titles {
    guard let img = image(art.appending(path: "\(t.artOf ?? t.id)-art.jpg")) else { print("no art: \(t.id)"); continue }
    colours[t.id] = corners(img)
    let out = art.appending(path: "\(t.id)-poster.jpg")
    if t.type != "episode", !FileManager.default.fileExists(atPath: out.path) { poster(t, from: img, to: out); print("poster: \(t.id)") }
}
let names = Dictionary(uniqueKeysWithValues: library.music.artists.map { ($0.id, $0.name) })
for a in library.music.albums {
    guard let img = image(art.appending(path: "\(a.artOf)-art.jpg")) else { print("no art: \(a.id)"); continue }
    colours[a.id] = corners(img)
    let out = art.appending(path: "\(a.id)-cover.jpg")
    if !FileManager.default.fileExists(atPath: out.path) { cover(a.coverTitle ?? a.title, line: names[a.artist], from: img, focus: a.focus, to: out); print("cover: \(a.id)") }
}
for a in library.music.artists {
    guard let img = image(art.appending(path: "\(a.artOf)-art.jpg")) else { print("no art: \(a.id)"); continue }
    colours[a.id] = corners(img)
    let out = art.appending(path: "\(a.id)-cover.jpg")
    if !FileManager.default.fileExists(atPath: out.path) { cover(a.name, line: nil, from: blurred(img), focus: 0.5, to: out); print("artist: \(a.id)") }
}
let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
try enc.encode(colours).write(to: art.appending(path: "colours.json"))
print("colours: \(colours.count)")
