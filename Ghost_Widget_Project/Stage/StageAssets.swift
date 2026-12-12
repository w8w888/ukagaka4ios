import Foundation
import UIKit

/// A shell as the stage draws it: its surface images, its animations (`seriko.json`) and its hit regions, all saved at
/// import in `Ghosts/<ghost>/shells/<shell>/`. Images are decoded on first use and cached, up to a limit.
final class StageAssets {
    /// Surfaces the importer drew still animation frames into for the widget keep their plain image here; the stage
    /// plays those animations itself
    static let originalsFolder = "stage"

    let ghost: String
    let shell: String
    let directory: URL
    let seriko: SerikoShell
    let regions: [String: [HitRegion]]
    let aliases: SurfaceAliases
    private let cache = NSCache<NSNumber, UIImage>()
    /// Surfaces with no image, so they aren't looked for on disk every frame
    private var missing = Set<Int>()

    /// Nil when the ghost has no such shell
    init?(ghost: String, shell: String, groupURL: URL? = GhostFactory.containerURL) {
        guard let g = groupURL else { return nil }
        let dir = g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/shells/\(shell)")
        guard FileManager.default.fileExists(atPath: dir.path) else { return nil }
        self.ghost = GhostFactory.normalize(ghost)
        self.shell = shell
        directory = dir
        seriko = (try? Data(contentsOf: dir.appendingPathComponent(SerikoShell.file)))
            .flatMap { try? JSONDecoder().decode(SerikoShell.self, from: $0) } ?? SerikoShell()
        regions = GhostDictionary.loadHitRegions(ghostName: ghost, shell: shell, groupURL: g)
        aliases = SurfaceAliases.load(ghost: ghost, shell: shell, groupURL: g)
        // About 64 MB of decoded images
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    /// The shell a ghost wears (the app's shell setting), as the widget picks it
    static func shell(for ghost: String, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> String {
        (defaults?.dictionary(forKey: "ghostShellMap") as? [String: String])?[GhostFactory.normalize(ghost)] ?? "master"
    }

    /// A surface's image: its plain one for the stage if it has one, else the one the widget draws
    func image(_ surface: Int) -> UIImage? {
        guard surface >= 0 else { return nil }
        if let cached = cache.object(forKey: NSNumber(value: surface)) { return cached }
        if missing.contains(surface) { return nil }
        let plain = directory.appendingPathComponent("\(Self.originalsFolder)/surface\(surface).png")
        let path = FileManager.default.fileExists(atPath: plain.path) ? plain.path : directory.appendingPathComponent("surface\(surface).png").path
        // Decoded now, once: a PNG left compressed is decoded again whenever it's drawn, 30 times a second
        guard let loaded = UIImage(contentsOfFile: path) else { missing.insert(surface); return nil }
        let image = loaded.preparingForDisplay() ?? loaded
        cache.setObject(image, forKey: NSNumber(value: surface), cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    func hasImage(_ surface: Int) -> Bool { image(surface) != nil }

    private var spans = [Int: (left: Double, right: Double)]()

    /// The columns of a surface's image that show anything (its first and last, plus one), in the shell's pixels: shells
    /// often leave wide see-through margins, which the stage doesn't keep room for. Nil for an image with nothing in it.
    func visibleSpan(_ surface: Int) -> (left: Double, right: Double)? {
        if let span = spans[surface] { return span }
        guard let cg = image(surface)?.cgImage else { return nil }
        let (w, h) = (cg.width, cg.height)
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var left = w, right = -1
        for y in 0..<h {
            let row = y * w
            if let first = (0..<left).first(where: { data[(row + $0) * 4 + 3] > 8 }) { left = first }
            if let last = stride(from: w - 1, to: right, by: -1).first(where: { data[(row + $0) * 4 + 3] > 8 }) { right = last }
        }
        guard right >= left else { return nil }
        // In points of the image (an @2x file is half its pixels)
        let unit = Double(cg.width) / Double(max(image(surface)?.size.width ?? 1, 1))
        let span = (Double(left) / unit, Double(right + 1) / unit)
        spans[surface] = span
        return span
    }

    /// The shell's descript.txt settings (kept at import), keys in lower case
    private(set) lazy var descript: [String: String] = {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        guard let file = files.first(where: { $0.lastPathComponent.lowercased() == "descript.txt" }),
              let data = try? Data(contentsOf: file) else { return [:] }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) ?? String(decoding: data, as: UTF8.self)
        var out = [String: String]()
        for line in text.components(separatedBy: .newlines) {
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, out[parts[0].lowercased()] == nil { out[parts[0].lowercased()] = parts[1] }
        }
        return out
    }()

    /// The default surface the shell gives character `n` (descript.txt `charN.seriko.defaultsurface`), for \p[2] and up
    func defaultSurface(character n: Int) -> Int? {
        descript["char\(n).seriko.defaultsurface"].flatMap { Int($0) }
    }

    /// Where character `n`'s balloon goes from the shell's top corner, in its pixels: the surface's own offset
    /// (surfaces.txt), else the shell's (descript.txt `sakura.balloon.offsetx`, …), else none. Positive x moves it in
    /// over the character, positive y down.
    func balloonOffset(character n: Int, surface: Int) -> CGPoint {
        let name = n == 0 ? "sakura" : n == 1 ? "kero" : "char\(n)"
        func value(_ axis: String) -> Double {
            seriko.balloonOffset(surface: surface, character: n, axis: axis)
                ?? descript["\(name).balloon.offset\(axis)"].flatMap { Double($0) } ?? 0
        }
        return CGPoint(x: value("x"), y: value("y"))
    }

    /// The hit regions of a surface, in its image's pixels
    func hitRegions(for surface: Int) -> [HitRegion] { regions["surface\(surface)"] ?? [] }

    /// The part of the shell under a point of the character (shell pixels from its top-left): the hit areas of the
    /// animations showing a frame first (top one first), then the surface's collisionex areas, then its rectangles
    func part(atX x: Double, y: Double, surface: Int, player: SerikoPlayer) -> String? {
        let animations = seriko.animations(for: surface)
        for frame in player.shownFrames {
            guard let animation = animations.first(where: { $0.id == frame.animation }) else { continue }
            if let hit = animation.regions.first(where: { $0.contains(x: x - frame.x, y: y - frame.y, pixel: maskPixel) }) { return hit.part }
        }
        if let hit = seriko.regions(for: surface).first(where: { $0.contains(x: x, y: y, pixel: maskPixel) }) { return hit.part }
        let (ix, iy) = (Int(x), Int(y))
        return hitRegions(for: surface).first { ix >= $0.left && ix < $0.right && iy >= $0.top && iy < $0.bottom }?.part
    }

    private var masks = [String: (data: [UInt8], width: Int, height: Int)]()

    /// A region image's colour at a point (r, g, b), from `stage/regions/`
    func maskPixel(_ file: String, _ x: Int, _ y: Int) -> (Int, Int, Int)? {
        let key = file.replacingOccurrences(of: "\\", with: "/").lowercased()
        if masks[key] == nil {
            let url = directory.appendingPathComponent("\(Self.originalsFolder)/regions/\(key)")
            guard let cg = UIImage(contentsOfFile: url.path)?.cgImage else { return nil }
            let (w, h) = (cg.width, cg.height)
            var data = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            masks[key] = (data, w, h)
        }
        guard let mask = masks[key], x >= 0, y >= 0, x < mask.width, y < mask.height else { return nil }
        let i = (y * mask.width + x) * 4
        guard mask.data[i + 3] > 0 else { return nil }
        return (Int(mask.data[i]), Int(mask.data[i + 1]), Int(mask.data[i + 2]))
    }

    /// Drops the decoded images (memory warnings, leaving the stage)
    func purge() { cache.removeAllObjects(); masks = [:]; missing = [] }
}
