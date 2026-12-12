import SwiftUI
import UIKit
import ShioriEngines

/// The `bln.dll` plugin: extra balloons a ghost defines in its `bln.txt` (Toxic Waltz's item descriptions, time
/// signals, the other characters' asides) and shows with `callsaori bln ID text`, `bln clear` taking them all away.
/// Each is a picture (`skin`) with the text in its `disparea`, at a corner or the middle of the stage or beside a
/// character (`position`, `offset`), for `life` milliseconds; a tap takes it away unless `clickerase,off`, and it can
/// slide (`slide.vx/vy`, until `slide.autostop`) or bob (`action.method,sinwave`).
enum StageBln {
    struct Definition: Equatable {
        var position = "center"
        var skin: String?
        var offset = CGPoint.zero
        /// The text's area in the skin's pixels
        var area = CGRect(x: 0, y: 0, width: 0, height: 0)
        var color: String?
        var fontSize: Double = 12
        /// Seconds; nil until cleared
        var life: Double?
        var clickErase = true
        /// Pixels per tenth of a second, and for how long (seconds)
        var slide = CGPoint.zero
        var slideFor: Double?
        /// action.method,sinwave: how far (pixels) and how long a swing takes (seconds)
        var wave: (height: Double, period: Double)?

        static func == (a: Definition, b: Definition) -> Bool {
            a.position == b.position && a.skin == b.skin && a.offset == b.offset && a.area == b.area && a.color == b.color
                && a.life == b.life && a.clickErase == b.clickErase && a.slide == b.slide
        }
    }

    /// One showing
    struct Shown: Identifiable {
        let id: String
        let definition: Definition
        let text: String
        let image: UIImage?
        let since: Date
    }

    /// A bln.txt's entries by ID
    static func parse(_ text: String) -> [String: Definition] {
        var out = [String: Definition]()
        var current: String?
        var top = 0.0, bottom = 0.0, left = 0.0, right = 0.0
        var method = "", references = [Int: Double]()
        func close() {
            guard let id = current, var definition = out[id] else { return }
            definition.area = CGRect(x: left, y: top, width: max(right - left, 0), height: max(bottom - top, 0))
            if method == "sinwave", let period = references[2], period > 0 { definition.wave = (references[1] ?? 5, period / 1000) }
            out[id] = definition
        }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("//") { continue }
            if line.hasPrefix("["), line.hasSuffix("]") {
                close()
                current = String(line.dropFirst().dropLast())
                out[current!] = Definition()
                (top, bottom, left, right, method, references) = (0, 0, 0, 0, "", [:])
                continue
            }
            guard let id = current else { continue }
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            let (key, value) = (parts[0].lowercased(), parts[1])
            let number = Double(value)
            switch key {
            case "position": out[id]?.position = value.lowercased()
            case "skin", "skin.left": if out[id]?.skin == nil || key == "skin" { out[id]?.skin = value }
            case "offset.x", "offsetx": out[id]?.offset.x = number ?? 0
            case "offset.y", "offsety": out[id]?.offset.y = number ?? 0
            case "disparea.top": top = number ?? 0
            case "disparea.bottom": bottom = number ?? 0
            case "disparea.left": left = number ?? 0
            case "disparea.right": right = number ?? 0
            case "font.color": out[id]?.color = "#" + value
            case "font.size": out[id]?.fontSize = number ?? 12
            case "life": out[id]?.life = number.map { $0 / 1000 }
            case "clickerase": out[id]?.clickErase = value.lowercased() != "off"
            case "slide.vx": out[id]?.slide.x = number ?? 0
            case "slide.vy": out[id]?.slide.y = number ?? 0
            case "slide.autostop": out[id]?.slideFor = number.map { $0 / 1000 }
            case "action.method": method = value.lowercased()
            default:
                if key.hasPrefix("action.reference"), let n = Int(key.dropFirst("action.reference".count)) { references[n] = number }
            }
        }
        close()
        return out
    }

    /// The text as the balloon shows it: \n breaks the line, other tags (waits) are left out
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\\\[a-zA-Z_!&*-]+(\\[[^\\]]*\\]|\\d)?", with: "", options: .regularExpression)
    }

    /// Where it goes on a stage of `bounds` (its top left), its skin `size` in points, a character drawn at `beside`
    /// for sakura/kero positions, offsets already in points
    static func origin(_ definition: Definition, size: CGSize, offset: CGPoint, in bounds: CGSize, beside: CGRect?) -> CGPoint {
        var p: CGPoint
        switch definition.position {
        case "sakura", "kero": p = CGPoint(x: (beside?.minX ?? bounds.width / 2) + offset.x, y: (beside?.minY ?? bounds.height / 3) + offset.y)
        case "lefttop": p = CGPoint(x: offset.x, y: offset.y)
        case "righttop": p = CGPoint(x: bounds.width + offset.x, y: offset.y)
        case "leftbottom": p = CGPoint(x: offset.x, y: bounds.height - size.height + offset.y)
        case "rightbottom": p = CGPoint(x: bounds.width + offset.x, y: bounds.height - size.height + offset.y)
        default: p = CGPoint(x: (bounds.width - size.width) / 2 + offset.x, y: (bounds.height - size.height) / 2 + offset.y)
        }
        p.x = min(max(p.x, 0), max(bounds.width - size.width, 0))
        p.y = min(max(p.y, 0), max(bounds.height - size.height, 0))
        return p
    }

    // MARK: The plugin

    static let notification = Notification.Name("StageBln")

    /// Answers at once; the stage model of the ghost calling shows it (`StageModel.bln`)
    static let plugin: SaoriBuiltins.Plugin = { arguments in
        guard let master = SaoriBuiltins.callingGhost, !arguments.isEmpty else { return nil }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: notification, object: nil, userInfo: ["ghost": master, "arguments": arguments])
        }
        // Nothing to say: a script's $(callsaori bln …) leaves no text
        return ("", [])
    }

    /// A ghost's bln.txt (the first under its folder) and the folder it's in, which its skins are relative to
    static func load(master: URL) -> (definitions: [String: Definition], folder: URL)? {
        guard let walker = FileManager.default.enumerator(at: master, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in walker where url.lastPathComponent.lowercased() == "bln.txt" {
            guard let data = try? Data(contentsOf: url) else { continue }
            let text = String(data: data, encoding: .shiftJIS) ?? String(decoding: data, as: UTF8.self)
            return (parse(text), url.deletingLastPathComponent())
        }
        return nil
    }

    /// A skin's picture: relative to the bln.txt's folder (..\skins\x.png), else found by name under the ghost. Its
    /// corner colour is see-through, as in balloon images (Toxic Waltz's skins are on green).
    @MainActor static func skin(_ path: String, folder: URL, ghost: String) -> UIImage? {
        let relative = path.replacingOccurrences(of: "\\", with: "/")
        let url = folder.appendingPathComponent(relative).standardizedFileURL
        guard let image = UIImage(contentsOfFile: url.path)
                ?? StageSound.find((relative as NSString).lastPathComponent, ghost: ghost).flatMap({ UIImage(contentsOfFile: $0.path) }) else { return nil }
        return BalloonManager.keyOutBackground(image) ?? image
    }
}

/// The extra balloons showing on a ghost's stretch of the stage
struct StageBlnLayer: View {
    let shown: [StageBln.Shown]
    /// Points per skin pixel
    let scale: CGFloat
    let frames: [Int: CGRect]
    let onTap: (StageBln.Shown) -> Void

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: shown.allSatisfy { $0.definition.slide == .zero && $0.definition.wave == nil })) { timeline in
                ForEach(shown) { item in
                    let d = item.definition
                    let natural = item.image?.size ?? CGSize(width: max(d.area.maxX, 160), height: max(d.area.maxY, 60))
                    // Not wider than the stage
                    let s = min(scale, (geo.size.width - 16) / max(natural.width, 1))
                    let size = CGSize(width: natural.width * s, height: natural.height * s)
                    let beside = d.position == "kero" ? frames[1] : d.position == "sakura" ? frames[0] : nil
                    let origin = StageBln.origin(d, size: size, offset: CGPoint(x: d.offset.x * s, y: d.offset.y * s), in: geo.size, beside: beside)
                    let moved = Self.motion(d, since: item.since, now: timeline.date)
                    ZStack(alignment: .topLeading) {
                        if let image = item.image { Image(uiImage: image).resizable().frame(width: size.width, height: size.height) }
                        Text(item.text)
                            .font(.system(size: d.fontSize * max(s, 0.8) * 1.1))
                            .foregroundStyle(d.color.map { Color(hex: $0) } ?? .primary)
                            .frame(width: max(d.area.width * s, 40), height: d.area.height > 0 ? d.area.height * s : nil, alignment: .topLeading)
                            .minimumScaleFactor(0.6)
                            .offset(x: d.area.minX * s, y: d.area.minY * s)
                    }
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(item) }
                    .offset(x: origin.x + moved.x * s, y: origin.y + moved.y * s)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: shown.map(\.id))
    }

    /// How far it has moved since it appeared (skin pixels): sliding until its autostop, bobbing on its wave
    static func motion(_ d: StageBln.Definition, since: Date, now: Date) -> CGPoint {
        let t = max(now.timeIntervalSince(since), 0)
        let sliding = min(t, d.slideFor ?? t) * 10
        var p = CGPoint(x: d.slide.x * sliding, y: d.slide.y * sliding)
        if let wave = d.wave { p.y += wave.height * sin(2 * .pi * t / wave.period) }
        return p
    }
}
