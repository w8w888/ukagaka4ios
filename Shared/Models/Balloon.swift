import Foundation
import UIKit
import SwiftUI
import WidgetKit

class BalloonManager {
    static let shared = BalloonManager()
    
    /// The saved image name for character "A"'s or "B"'s balloon number `variant` (SakuraScript `\b[n]`:
    /// "balloonsakura2", …), if the balloon has it; nil means its usual balloon is used
    func variantImageName(name: String, character: String, variant: Int) -> String? {
        guard variant > 0, let groupURL = GhostFactory.containerURL else { return nil }
        let image = (character == "A" ? "balloonsakura" : "balloonkero") + String(variant)
        let url = groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent(image + ".png")
        return FileManager.default.fileExists(atPath: url.path) ? image : nil
    }

    /// The balloon image to draw when the balloon is set to face the other way (`flip`): the balloon's own
    /// right-facing image if it has one (the odd number after `variant`: balloons1, balloons3, …), drawn as is, else
    /// `variant` mirrored
    func facing(name: String, character: String, variant: Int, flip: Bool) -> (variant: Int, mirror: Bool) {
        guard flip else { return (variant, false) }
        return variantImageName(name: name, character: character, variant: variant + 1) != nil ? (variant + 1, false) : (variant, true)
    }

    /// The balloon image for character "A" (sakura side) or "B" (kero side). "None" = no legacy balloon (use the drawn bubble).
    /// `variant` is the balloon number a ghost asked for (`\b[n]`); a balloon without it gives its usual image.
    func getBalloonImage(name: String, character: String, variant: Int = 0) -> UIImage? {
        if name == "None" || name.isEmpty { return nil }
        if let image = variantImageName(name: name, character: character, variant: variant), let groupURL = GhostFactory.containerURL {
            return loadKeyed(groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent(image + ".png"))
        }
        let fileManager = FileManager.default
        guard let groupURL = GhostFactory.containerURL else { return nil }
        
        let imgName = character == "A" ? "balloonsakura.png" : "balloonkero.png"
        let balloonURL = groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent(imgName)
        
        if fileManager.fileExists(atPath: balloonURL.path) {
            return loadKeyed(balloonURL)
        }
        
        // Fallback: If kero is missing, try sakura
        if character == "B" {
            let fbURL = groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent("balloonsakura.png")
            if fileManager.fileExists(atPath: fbURL.path) {
                return loadKeyed(fbURL)
            }
        }
        
        return nil
    }
    
    /// File in a balloon's folder with each image's text area (and its font colour), saved by BalloonImporter
    static let textAreaFile = "textareas.json"
    /// Key in textAreaFile for the balloon's font colour: [r, g, b], 0-255
    static let fontColorKey = "fontColor"

    /// Added to an image's key in textAreaFile for where it puts its scroll arrows ([up x, up y, down x, down y], fractions)
    static let arrowsSuffix = ".arrows"

    /// A balloon's scroll arrow (0 up, 1 down), if it has one (installed with it since 2026-10-27)
    func arrowImage(name: String, _ n: Int) -> UIImage? {
        guard name != "None", let groupURL = GhostFactory.containerURL else { return nil }
        return UIImage(contentsOfFile: groupURL.appendingPathComponent("Balloons/\(name)/arrow\(n).png").path)
    }

    /// Where character "A"'s or "B"'s balloon image puts its scroll arrows: the up and down arrows' top left corners, as
    /// fractions of the image; nil when the balloon didn't say (or was installed before they were kept)
    func arrowPositions(name: String, character: String, variant: Int = 0) -> (up: CGPoint, down: CGPoint)? {
        guard let groupURL = GhostFactory.containerURL,
              let data = try? Data(contentsOf: groupURL.appendingPathComponent("Balloons/\(name)/\(Self.textAreaFile)")),
              let saved = try? JSONDecoder().decode([String: [Double]].self, from: data) else { return nil }
        let image = variantImageName(name: name, character: character, variant: variant)
            ?? (character == "A" || saved["balloonkero" + Self.arrowsSuffix] == nil ? "balloonsakura" : "balloonkero")
        guard let v = saved[image + Self.arrowsSuffix], v.count == 4 else { return nil }
        return (CGPoint(x: v[0], y: v[1]), CGPoint(x: v[2], y: v[3]))
    }

    /// The text colour the balloon was designed for, as "#RRGGBB" (nil if it doesn't say, or was installed before this was saved).
    func fontColorHex(name: String) -> String? {
        guard let groupURL = GhostFactory.containerURL,
              let data = try? Data(contentsOf: groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent(Self.textAreaFile)),
              let saved = try? JSONDecoder().decode([String: [Double]].self, from: data),
              let c = saved[Self.fontColorKey], c.count == 3 else { return nil }
        return String(format: "#%02X%02X%02X", Int(c[0]), Int(c[1]), Int(c[2]))
    }

    /// Where text goes on character "A"'s or "B"'s balloon image, as fractions of the image (the balloon's own
    /// validrect). Balloons installed before this was saved get a margin of about a tenth.
    func textArea(name: String, character: String, variant: Int = 0) -> CGRect {
        let fallback = CGRect(x: 0.1, y: 0.12, width: 0.8, height: 0.76)
        guard let groupURL = GhostFactory.containerURL,
              let data = try? Data(contentsOf: groupURL.appendingPathComponent("Balloons").appendingPathComponent(name).appendingPathComponent(Self.textAreaFile)),
              let areas = try? JSONDecoder().decode([String: [Double]].self, from: data) else { return fallback }
        // B falls back to the sakura image when the balloon has no kero image (see getBalloonImage)
        let v = variantImageName(name: name, character: character, variant: variant).flatMap { areas[$0] }
            ?? (character == "A" ? areas["balloonsakura"] : (areas["balloonkero"] ?? areas["balloonsakura"]))
        guard let v = v, v.count == 4 else { return fallback }
        return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
    }

    /// The colour behind the text on character "A"'s or "B"'s balloon image, as "#RRGGBB" (nil with no balloon image),
    /// so things drawn with the balloon's text colour (choice menus) can sit on the same colour.
    func backgroundColorHex(name: String, character: String, variant: Int = 0) -> String? {
        guard let cg = getBalloonImage(name: name, character: character, variant: variant)?.cgImage else { return nil }
        return BalloonColors.averageColorHex(of: cg, in: textArea(name: name, character: character, variant: variant))
    }

    /// Loads a saved balloon image. Balloons installed before keying was added may still be opaque: those are keyed
    /// now and saved back, so it happens only once.
    private func loadKeyed(_ url: URL) -> UIImage? {
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        guard let keyed = Self.keyOutBackground(image) else { return image }
        try? keyed.pngData()?.write(to: url)
        return keyed
    }
    
    /// Legacy balloon images without an alpha channel (BTH4th's Pardon, toxic666's snowblind) mark their transparent
    /// area with the colour of the top-left pixel, like shells without .pna masks. Returns the image with that colour
    /// made transparent, or nil if the image already has transparency.
    static func keyOutBackground(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: break
        default: return nil
        }
        let width = cg.width, height = cg.height
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let px = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        // Row 0 of the buffer is the top of the image
        let key = (Int(px[0]), Int(px[1]), Int(px[2]))
        for i in 0..<(width * height) {
            let o = i * 4
            // A little tolerance for JPEG balloons
            if abs(Int(px[o]) - key.0) < 4 && abs(Int(px[o + 1]) - key.1) < 4 && abs(Int(px[o + 2]) - key.2) < 4 {
                px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0
            }
        }
        guard let out = ctx.makeImage() else { return nil }
        return UIImage(cgImage: out)
    }
}


/// A balloon image drawn at its own shape (scaled, never stretched), with the text laid out in its text area.
/// Flipping mirrors the image and moves the text area to match.
struct FixedBalloon<Content: View>: View {
    let image: UIImage
    /// Fractions of the image (BalloonManager.textArea)
    let textArea: CGRect
    let scale: Double
    let flip: Bool
    let opacity: Double
    @ViewBuilder let content: () -> Content

    var body: some View {
        let w = image.size.width * scale, h = image.size.height * scale
        let x = (flip ? 1 - textArea.maxX : textArea.minX) * w
        ZStack(alignment: .topLeading) {
            // Full colour even in the Clear/Tinted home screen looks (see GhostWidgetEntryView.renderingMode)
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).frame(width: w, height: h).scaleEffect(x: flip ? -1 : 1, y: 1).opacity(opacity)
            content()
                .frame(width: textArea.width * w, height: textArea.height * h, alignment: .topLeading)
                .offset(x: x, y: textArea.minY * h)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }
}

/// How much text fits in a character's balloon, so long messages are split into pages that fit
/// (used by the widget's timeline and by the settings preview, so both page the same way).
enum BalloonLayout {
    /// The space text has, in points
    struct TextBox { var width: Double; var height: Double; var fontSize: Double }

    /// - Parameters: the character's balloon settings. A balloon image kept in shape gives its scaled text area;
    ///   a drawn or stretched bubble gives its maximum size less padding.
    static func textBox(balloon: String, character: String, variant: Int = 0, flip: Bool = false, keepShape: Bool, scale: Double,
                        maxWidth: Double, maxHeight: Double, padding: Double, fontSize: Double) -> TextBox {
        // A flipped balloon may have its own right-facing image, with its own text area
        let variant = BalloonManager.shared.facing(name: balloon, character: character, variant: variant, flip: flip).variant
        if keepShape, let image = BalloonManager.shared.getBalloonImage(name: balloon, character: character, variant: variant) {
            let area = BalloonManager.shared.textArea(name: balloon, character: character, variant: variant)
            return TextBox(width: Double(image.size.width * area.width) * scale, height: Double(image.size.height * area.height) * scale, fontSize: fontSize)
        }
        return TextBox(width: maxWidth - 2 * padding, height: maxHeight - 2 * max(padding - 2, 0), fontSize: fontSize)
    }

    /// "Max Chars per Page" at this value (the slider's end) means no limit beyond what fits in the balloon
    static let noPageCap = 200.0

    /// Punctuation that shouldn't start a page (it belongs with the text before it)
    static let closingPunctuation: Set<Character> = ["。", "、", "」", "』", "）", "！", "？", "…", "‥", "～", "!", "?", ".", ",", ")"]

    /// Splits text into pages that fit `box`, each at most `cap` characters. Fitting is estimated from the font
    /// size: a line holds about width / fontSize Japanese characters (about twice as many for English), and lines
    /// are about 1.25 font sizes apart; line breaks in the text end a line early. A page breaks after its last
    /// space, so English words aren't cut in half; Japanese breaks at a line break in the second half of the page, else
    /// anywhere but right before closing punctuation.
    static func pages(_ text: String, in box: TextBox, cap: Int = Int.max) -> [String] {
        if text.isEmpty { return [""] }
        // Font markers ([FONT:…], SakuraScript) take no room, and gaps ([GAP:…]) count as line breaks: each stands
        // in as one private-use character until the pages are cut
        let ns = text as NSString
        let all = FontStyle.runMarkerRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        let found = all.count < 0x1900 ? all : []  // as many as there are private-use characters
        let markers = found.map { ns.substring(with: $0.range) }
        var masked = text
        for (n, m) in found.enumerated().reversed() {
            masked = (masked as NSString).replacingCharacters(in: m.range, with: String(Character(Unicode.Scalar(0xE000 + n)!)))
        }
        func isMarker(_ c: Character) -> Bool { c.unicodeScalars.first.map { (0xE000..<0xE000 + markers.count).contains(Int($0.value)) } ?? false }
        func isGap(_ c: Character) -> Bool { isMarker(c) && markers[Int(c.unicodeScalars.first!.value) - 0xE000].hasPrefix("[GAP") }
        func restore(_ page: String) -> String {
            String(page.flatMap { c -> [Character] in
                guard isMarker(c), let v = c.unicodeScalars.first?.value else { return [c] }
                return Array(markers[Int(v) - 0xE000])
            })
        }
        let chars = Array(masked)
        let font = max(box.fontSize, 1)
        let shown = chars.filter { !isMarker($0) }
        let ascii = shown.filter { $0.isASCII }.count
        let english = ascii * 2 > shown.count
        let charWidth = english ? font * 0.55 : font
        let lineLength = max(Int(box.width / charWidth), 4)
        let lineCount = max(Int(box.height / (font * 1.25)), 1)
        let cap = max(cap, 1)

        var pages = [String]()
        var carried = ""
        var start = 0
        while start < chars.count {
            var line = 0, column = 0, i = start, lastSpace = -1
            while i < chars.count && i - start < cap {
                if isMarker(chars[i]) && !isGap(chars[i]) { i += 1; continue }
                if chars[i] == "\n" || isGap(chars[i]) {
                    line += 1; column = 0
                } else {
                    column += 1
                    if column > lineLength { line += 1; column = 1 }
                }
                if line >= lineCount { break }
                // English breaks at spaces; Japanese only at its own line breaks
                if chars[i] == "\n" || isGap(chars[i]) || (english && chars[i] == " ") { lastSpace = i }
                i += 1
            }
            var end = max(i, start + 1)
            if end < chars.count {
                // ...unless that would leave the page less than half full
                if lastSpace > start && (english || lastSpace - start >= (end - start) / 2) {
                    end = lastSpace + 1
                } else {
                    while end > start + 1 && closingPunctuation.contains(chars[end]) { end -= 1 }
                }
            }
            let page = carried + restore(String(chars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines))
            // A page of markers alone shows nothing: they go on to the next page
            if FontStyle.plain(page).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { carried = page }
            else { pages.append(page); carried = "" }
            start = end
        }
        return pages.isEmpty ? [""] : pages
    }
}

/// Colour helpers for drawing UI (e.g. choice menus) that should match a balloon image and stay readable on it.
/// Plain CoreGraphics so it can be checked outside the app.
enum BalloonColors {
    /// The average colour of `area` (fractions of the image, origin top-left) over its visible pixels, as "#RRGGBB".
    /// nil if the area is fully transparent.
    static func averageColorHex(of image: CGImage, in area: CGRect) -> String? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let crop = CGRect(x: area.minX * w, y: area.minY * h, width: area.width * w, height: area.height * h).integral
        guard let region = image.cropping(to: crop) else { return nil }
        // Scaled down to a small grid: enough to average, cheap enough to do on every widget render
        let size = 16
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = ctx.data else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(region, in: CGRect(x: 0, y: 0, width: size, height: size))
        let px = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        // Premultiplied, so summing colour and alpha separately gives the alpha-weighted average
        var r = 0, g = 0, b = 0, a = 0
        for i in 0..<(size * size) {
            let o = i * 4
            r += Int(px[o]); g += Int(px[o + 1]); b += Int(px[o + 2]); a += Int(px[o + 3])
        }
        guard a > 0 else { return nil }
        func channel(_ c: Int) -> Int { min(255, c * 255 / a) }
        return String(format: "#%02X%02X%02X", channel(r), channel(g), channel(b))
    }

    /// `textHex` if it reads clearly on `fillHex`, otherwise black or white, whichever reads better.
    static func readableTextHex(_ textHex: String, on fillHex: String) -> String {
        guard let fill = luminance(fillHex) else { return textHex }
        if let text = luminance(textHex), contrast(text, fill) >= 3 { return textHex }
        return contrast(0, fill) >= contrast(1, fill) ? "#000000" : "#FFFFFF"
    }

    /// WCAG contrast ratio of two relative luminances (1 to 21)
    static func contrast(_ l1: Double, _ l2: Double) -> Double { (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05) }

    /// WCAG relative luminance of "#RRGGBB" (0 black to 1 white)
    static func luminance(_ hex: String) -> Double? {
        let digits = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        func linear(_ c: UInt32) -> Double {
            let s = Double(c) / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(v >> 16 & 0xFF) + 0.7152 * linear(v >> 8 & 0xFF) + 0.0722 * linear(v & 0xFF)
    }
}

/// The choice menu's placement and colours (Balloons > Choice Menu), shared by the widget and the settings preview so
/// both draw it in the same place.
enum ChoiceMenuLayout {
    /// Where the menu goes by default: over Character B, on the left
    static let defaultPosition = "B"
    static let defaultWidth = 200.0
    static let defaultFontSize = 12.0
    static let buttonSpacing: CGFloat = 6

    /// The menu's size from its settings (the widget can't measure it before drawing): one button per choice, each a
    /// line of text plus its vertical padding
    static func size(choices: Int, fontSize: Double, width: Double) -> CGSize {
        let row = fontSize * 1.25 + 12
        return CGSize(width: width, height: Double(choices) * row + Double(max(choices - 1, 0)) * Double(buttonSpacing))
    }

    /// A character's frame on the widget. A is placed from the bottom right (X moves it right, Y down), B from the
    /// bottom left (X moves it right, Y up); its image is fitted to `width`.
    static func characterFrame(_ character: String, x: Double, y: Double, width: Double, image: UIImage?, widget: CGSize) -> CGRect {
        let height = image.map { width * Double($0.size.height / max($0.size.width, 1)) } ?? width
        let origin = character == "A" ? CGPoint(x: widget.width - width + x, y: widget.height - height + y)
                                       : CGPoint(x: x, y: widget.height - height - y)
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    /// The point the menu is centred on before its X/Y offset: the middle of Character A or B, or of the widget
    static func anchor(position: String, widget: CGSize, characterA: CGRect, characterB: CGRect) -> CGPoint {
        switch position {
        case "A": return CGPoint(x: characterA.midX, y: characterA.midY)
        case "center": return CGPoint(x: widget.width / 2, y: widget.height / 2)
        default: return CGPoint(x: characterB.midX, y: characterB.midY)
        }
    }

    /// The menu's centre: its anchor moved by `offset`, kept far enough in that the whole menu is on the widget
    static func center(anchor: CGPoint, offset: CGSize, menu: CGSize, widget: CGSize) -> CGPoint {
        let halfW = min(menu.width, widget.width) / 2, halfH = min(menu.height, widget.height) / 2
        return CGPoint(x: min(max(anchor.x + offset.width, halfW), widget.width - halfW),
                       y: min(max(anchor.y + offset.height, halfH), widget.height - halfH))
    }

    /// Text and button colours as "#RRGGBB". "balloonA" / "balloonB" take that character's look: on a balloon image,
    /// the image's colour with the text colour set for it; on a drawn bubble, the bubble's colours. Text that wouldn't
    /// read on the button is switched to black or white. "custom" uses the chosen colours as they are.
    static func colors(style: String, customText: String, customButton: String,
                       balloonA: String, fontHexA: String, bubbleHexA: String,
                       balloonB: String, fontHexB: String, bubbleHexB: String) -> (text: String, fill: String) {
        if style == "custom" { return (customText, customButton) }
        let b = style == "balloonB"
        let fill = BalloonManager.shared.backgroundColorHex(name: b ? balloonB : balloonA, character: b ? "B" : "A") ?? (b ? bubbleHexB : bubbleHexA)
        return (BalloonColors.readableTextHex(b ? fontHexB : fontHexA, on: fill), fill)
    }
}
