import Foundation
import UIKit

/// Shell images: .pna masks, colour keying, surfaces.txt elements composed into surfaces, and hit regions.
extension GhostImporter {
    /// Masks every surface image under `dir` and writes it as PNG into `outDir`. Returns how many were written.
    func processImages(in dir: URL, ignoreShellDirConstraint: Bool = false, to outDir: URL) throws -> Int {
        var written = 0
        var pngFiles = [URL](); var pnaFiles = [String: URL]()
        guard let fileEnumerator = fileManager.enumerator(at: dir, includingPropertiesForKeys: nil) else { return 0 }
        while let fileURL = fileEnumerator.nextObject() as? URL {
            let path = fileURL.path.lowercased()
            if (ignoreShellDirConstraint || path.contains("shell")) && fileURL.deletingPathExtension().lastPathComponent.lowercased().hasPrefix("surface") {
                let ext = fileURL.pathExtension.lowercased()
                if ext == "png" { pngFiles.append(fileURL) }
                else if ext == "pna" { pnaFiles[fileURL.deletingPathExtension().lastPathComponent.lowercased()] = fileURL }
            }
        }
        for pngURL in pngFiles {
            let name = pngURL.deletingPathExtension().lastPathComponent.lowercased()
            // Release each decoded bitmap before moving on to the next one
            try autoreleasepool {
                if let data = applyPNAMask(pngURL: pngURL, pnaURL: pnaFiles[name])?.pngData() {
                    try data.write(to: outDir.appendingPathComponent("\(normalizedSurfaceName(name)).png"))
                    written += 1
                }
            }
        }
        saveHitRegions(from: dir, to: outDir)
        composeElementSurfaces(from: dir, to: outDir)
        let seriko = serikoShell(in: dir)
        // The animations, for the stage (Stage_Plan.md); the widget draws their still frames (below)
        if !seriko.isEmpty, let json = try? JSONEncoder().encode(seriko) {
            try? json.write(to: outDir.appendingPathComponent(SerikoShell.file))
        }
        // The parts worn by default (dress-up) are drawn in too; the stage lets the user change them
        let dressUp = ShellDressUp.load(shellDir: dir)
        composeAnimationStills(seriko, to: outDir, worn: Set(dressUp.parts.filter(\.isDefault).map(\.id)))
        saveSurfaceAliases(from: dir, to: outDir)
        // The shell's descript.txt, for the stage: its dress-up and its characters' default surfaces
        if let descript = ((try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .first(where: { $0.lastPathComponent.lowercased() == "descript.txt" }) {
            let target = outDir.appendingPathComponent("descript.txt")
            try? fileManager.removeItem(at: target)
            try? fileManager.copyItem(at: descript, to: target)
        }
        keepRegionImages(seriko, from: dir, to: outDir)
        return written
    }

    /// Reads the shell's surfaces.txt collision lines into collisions.json next to the images, so the widget knows
    /// where each character's head, face, etc. are. Surface ids are normalised like the image names.
    func saveHitRegions(from shellDir: URL, to outDir: URL) {
        var regions = [String: [HitRegion]]()
        forEachSurfaceLine(in: shellDir) { ids, line in
            let current = ids.map { "surface\($0)" }
            // collisionN,left,top,right,bottom,part  (collisionex polygons and unused -1 regions are skipped)
            let lower = line.lowercased()
            guard lower.hasPrefix("collision"), !lower.hasPrefix("collisionex") else { return }
            let f = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 6, let l = Int(f[1]), let t = Int(f[2]), let r = Int(f[3]), let b = Int(f[4]),
                  l >= 0, t >= 0, r > l, b > t, !f[5].isEmpty else { return }
            for surface in current { regions[surface, default: []].append(HitRegion(left: l, top: t, right: r, bottom: b, part: f[5])) }
        }
        if !regions.isEmpty, let json = try? JSONEncoder().encode(regions) {
            try? json.write(to: outDir.appendingPathComponent("collisions.json"))
        }
    }

    /// Calls `body` for each line inside a "surfaceN { ... }" block of the shell's surfaces.txt, with the surface ids
    /// that block applies to ("surface0", "surface0,2,5", "surface10-12").
    /// With `includeAppends`, `surface.appendN { … }` blocks (lines added to surfaces defined elsewhere) count too.
    func forEachSurfaceLine(in shellDir: URL, includeAppends: Bool = false, _ body: ([Int], String) -> Void) {
        guard let file = ((try? fileManager.contentsOfDirectory(at: shellDir, includingPropertiesForKeys: nil)) ?? [])
                .first(where: { $0.lastPathComponent.lowercased() == "surfaces.txt" }),
              let data = try? Data(contentsOf: file) else { return }
        let headerRegex = try! NSRegularExpression(pattern: includeAppends ? "^surface(?:\\.append)?([\\d,\\-\\s]+)\\{?$" : "^surface([\\d,\\-\\s]+)\\{?$",
                                                   options: [.caseInsensitive])
        var current = [Int]()
        for raw in decodeFile(data: data).components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            if let m = headerRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                current = surfaceIDs(ns.substring(with: m.range(at: 1)))
                continue
            }
            if line.hasPrefix("}") { current = []; continue }
            if !current.isEmpty && !line.isEmpty { body(current, line) }
        }
    }

    /// Surfaces that surfaces.txt builds from parts ("elementN,method,file,x,y": a base image plus overlays at offsets)
    /// instead of one image file. Each is drawn into a single surfaceN.png, so the widget can show it.
    func composeElementSurfaces(from shellDir: URL, to outDir: URL) {
        typealias Element = (index: Int, method: String, file: String, x: CGFloat, y: CGFloat)
        var elements = [Int: [Element]]()
        forEachSurfaceLine(in: shellDir) { ids, line in
            guard line.lowercased().hasPrefix("element") else { return }
            let f = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard f.count >= 5, let index = Int(f[0].dropFirst("element".count)), let x = Double(f[3]), let y = Double(f[4]) else { return }
            for id in ids { elements[id, default: []].append((index, f[1].lowercased(), f[2], CGFloat(x), CGFloat(y))) }
        }
        guard !elements.isEmpty else { return }

        // Element files are named relative to the shell folder ("parts\\eye.png"); match them case-insensitively
        var files = [String: URL]()
        let base = shellDir.standardizedFileURL.path
        if let e = fileManager.enumerator(at: shellDir, includingPropertiesForKeys: nil) {
            while let url = e.nextObject() as? URL {
                let path = url.standardizedFileURL.path
                guard path.hasPrefix(base + "/") else { continue }
                files[String(path.dropFirst(base.count + 1)).lowercased()] = url
            }
        }
        // Drawn as-is; methods like "reduce" or "bind" aren't supported and are skipped
        let drawn: Set<String> = ["base", "overlay", "overlayfast", "asis", "interpolate", "replace"]
        for (id, parts) in elements {
            autoreleasepool {
                var layers = [(image: UIImage, origin: CGPoint, replace: Bool)]()
                for part in parts.sorted(by: { $0.index < $1.index }) where drawn.contains(part.method) {
                    let key = part.file.replacingOccurrences(of: "\\", with: "/").lowercased()
                    guard let png = files[key] else { continue }
                    let pna = files[(key as NSString).deletingPathExtension + ".pna"]
                    if let image = applyPNAMask(pngURL: png, pnaURL: pna) {
                        layers.append((image, CGPoint(x: part.x, y: part.y), part.method == "replace"))
                    }
                }
                guard !layers.isEmpty else { return }
                let size = CGSize(width: layers.map { $0.origin.x + $0.image.size.width }.max() ?? 1,
                                  height: layers.map { $0.origin.y + $0.image.size.height }.max() ?? 1)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = false
                let composed = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    for layer in layers { layer.image.draw(at: layer.origin, blendMode: layer.replace ? .copy : .normal, alpha: 1) }
                }
                try? composed.pngData()?.write(to: outDir.appendingPathComponent("surface\(id).png"))
            }
        }
    }

    /// The images `region` hit areas read (collisionex …,region,file,r,g,b), kept for the stage in `stage/regions/`
    /// under their lowercased path
    func keepRegionImages(_ shell: SerikoShell, from shellDir: URL, to outDir: URL) {
        let files = shell.regionFiles
        guard !files.isEmpty else { return }
        let base = shellDir.standardizedFileURL.path
        var found = [String: URL]()
        if let e = fileManager.enumerator(at: shellDir, includingPropertiesForKeys: nil) {
            while let url = e.nextObject() as? URL {
                let path = url.standardizedFileURL.path
                guard path.hasPrefix(base + "/") else { continue }
                found[String(path.dropFirst(base.count + 1)).lowercased()] = url
            }
        }
        let regionsDir = outDir.appendingPathComponent(StageAssets.originalsFolder).appendingPathComponent("regions")
        for file in files {
            let key = file.replacingOccurrences(of: "\\", with: "/").lowercased()
            guard let source = found[key] else { continue }
            let target = regionsDir.appendingPathComponent(key)
            try? fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileManager.removeItem(at: target)
            try? fileManager.copyItem(at: source, to: target)
        }
    }

    /// The shell's surface aliases (SurfaceAliases), saved as aliases.json for the widget and the stage
    func saveSurfaceAliases(from dir: URL, to outDir: URL) {
        guard let file = ((try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .first(where: { $0.lastPathComponent.lowercased() == "surfaces.txt" }),
              let data = try? Data(contentsOf: file) else { return }
        let aliases = SurfaceAliases.parse(decodeFile(data: data))
        guard !aliases.isEmpty, let json = try? JSONEncoder().encode(aliases) else { return }
        try? json.write(to: outDir.appendingPathComponent(SurfaceAliases.file))
    }

    /// The shell's SERIKO animations (surfaces.txt), appends included, after those of the oldest shells' files of
    /// one surface each (`surfaceNa.txt`), so surfaces.txt has the last word
    func serikoShell(in shellDir: URL) -> SerikoShell {
        var lines = [(ids: [Int], line: String)]()
        let files = ((try? fileManager.contentsOfDirectory(at: shellDir, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let single = try! NSRegularExpression(pattern: "^surface(\\d+)a\\.txt$", options: [.caseInsensitive])
        for file in files {
            let name = file.lastPathComponent as NSString
            guard let m = single.firstMatch(in: name as String, range: NSRange(location: 0, length: name.length)),
                  let id = Int(name.substring(with: m.range(at: 1))), let data = try? Data(contentsOf: file) else { continue }
            for raw in decodeFile(data: data).components(separatedBy: .newlines) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if !line.isEmpty, !line.hasPrefix("//") { lines.append(([id], line)) }
            }
        }
        forEachSurfaceLine(in: shellDir, includeAppends: true) { lines.append(($0, $1)) }
        return SerikoShell.parse(lines)
    }

    /// The still frames of each surface's animations that show without anything happening: those that play
    /// `always` or `runonce` (when the surface appears), each by its first frame that draws a surface. Blinking,
    /// talking and other triggered animations are left out, and so are `base` frames (they swap the whole picture:
    /// see `animationBases`). Dress-up parts in `worn` (`bind` animations) are drawn too: all their frames, or the
    /// first of one that also animates. Keyed by surface id, in drawing order (animation id).
    func animationStills(in shellDir: URL) -> [Int: [SerikoPattern]] { Self.animationStills(serikoShell(in: shellDir)) }

    /// With `background`, only those of animations drawn behind the surface (`option,background`), else only the rest.
    static func animationStills(_ shell: SerikoShell, worn: Set<Int> = [], background: Bool = false) -> [Int: [SerikoPattern]] {
        let shown = SerikoPattern.drawnMethods.subtracting(["reduce"])
        var stills = [Int: [SerikoPattern]]()
        for (key, animations) in shell.surfaces {
            guard let id = Int(key) else { continue }
            for animation in animations where animation.isBackground == background {
                if animation.plays("bind") {
                    guard worn.contains(animation.id) else { continue }
                    let frames = animation.patterns.filter { shown.contains($0.method) && $0.surface >= 0 && $0.surface != id }
                    if animation.intervals == ["bind"] { stills[id, default: []] += frames }
                    else if let first = frames.first { stills[id, default: []].append(first) }
                    continue
                }
                guard animation.plays("always") || animation.plays("runonce") else { continue }
                if let first = animation.patterns.first(where: { shown.contains($0.method) && $0.surface >= 0 && $0.surface != id }) {
                    stills[id, default: []].append(first)
                }
            }
        }
        return stills
    }

    /// Whole-picture swaps (`base` frames) that show without anything happening: a surface whose looping animation
    /// (`always`, or a `runonce` that starts itself again) starts with one is drawn as that frame's surface, and one whose
    /// `runonce` animation swaps it comes to rest on its last. A loop decides over a `runonce` (which plays before it),
    /// else the first by id. Keyed by surface id.
    static func animationBases(_ shell: SerikoShell) -> [Int: Int] {
        var bases = [Int: Int]()
        for (key, animations) in shell.surfaces {
            guard let id = Int(key) else { continue }
            func drawing(_ a: SerikoAnimation) -> [SerikoPattern] {
                a.patterns.filter { ($0.method == "base" || SerikoPattern.drawnMethods.contains($0.method)) && $0.surface >= 0 }
            }
            func loops(_ a: SerikoAnimation) -> Bool {
                a.plays("always") || (a.plays("runonce") && a.patterns.last.map { ["start", "alternativestart"].contains($0.method) && ($0.targets.contains(a.id) || $0.surface == a.id) } == true)
            }
            let shown = animations.filter { !$0.plays("bind") && ($0.plays("always") || $0.plays("runonce")) }.sorted { $0.id < $1.id }
            guard let animation = shown.first(where: loops) ?? shown.first else { continue }
            let frame = loops(animation)
                ? drawing(animation).first.flatMap { $0.method == "base" ? $0 : nil }
                : drawing(animation).last(where: { $0.method == "base" })
            if let frame, frame.surface != id { bases[id] = frame.surface }
        }
        return bases
    }

    /// Draws each surface's still animation frames (`animationStills`) over its image, at their offsets, so a shell
    /// that builds its picture from animations (balloons, by Zichqec) shows it in the widget. The surface's own
    /// image is the canvas; the frames are the shell's other surfaces, already masked and composed in `outDir`. The
    /// surface as it was is kept in `stage/` for the stage, which plays the animations itself.
    func composeAnimationStills(_ shell: SerikoShell, to outDir: URL, worn: Set<Int> = []) {
        let stills = Self.animationStills(shell, worn: worn)
        let behind = Self.animationStills(shell, worn: worn, background: true)
        let bases = Self.animationBases(shell)
        guard !stills.isEmpty || !behind.isEmpty || !bases.isEmpty else { return }
        func load(_ id: Int) -> UIImage? { UIImage(contentsOfFile: outDir.appendingPathComponent("surface\(id).png").path) }
        // Read every frame first, so a surface drawn over another uses that one as it was in the shell
        var originals = [Int: UIImage]()
        for id in Set((stills.values.flatMap { $0 } + behind.values.flatMap { $0 }).map(\.surface) + stills.keys + behind.keys + bases.keys + bases.values) {
            originals[id] = load(id)
        }
        let stageDir = outDir.appendingPathComponent(StageAssets.originalsFolder)
        for id in Set(stills.keys).union(behind.keys).union(bases.keys) {
            autoreleasepool {
                // A base frame's surface in place of the surface's own picture
                let swapped = bases[id].flatMap { originals[$0] }
                guard let base = swapped ?? originals[id] else { return }
                func layers(_ frames: [SerikoPattern]?) -> [(image: UIImage, origin: CGPoint, replace: Bool)] {
                    (frames ?? []).compactMap { f in
                        originals[f.surface].map { (image: $0, origin: CGPoint(x: f.x, y: f.y), replace: f.method == "replace") }
                    }
                }
                let over = layers(stills[id]), under = layers(behind[id])
                guard !over.isEmpty || !under.isEmpty || swapped != nil else { return }
                try? fileManager.createDirectory(at: stageDir, withIntermediateDirectories: true)
                try? fileManager.copyItem(at: outDir.appendingPathComponent("surface\(id).png"), to: stageDir.appendingPathComponent("surface\(id).png"))
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = false
                let composed = UIGraphicsImageRenderer(size: base.size, format: format).image { _ in
                    // What's behind the surface first, then the surface, then what's over it
                    for layer in under { layer.image.draw(at: layer.origin) }
                    base.draw(at: .zero)
                    for layer in over { layer.image.draw(at: layer.origin, blendMode: layer.replace ? .copy : .normal, alpha: 1) }
                }
                try? composed.pngData()?.write(to: outDir.appendingPathComponent("surface\(id).png"))
            }
        }
    }

    /// "0", "0,2,5" or "10-12" from a surfaces.txt block header.
    func surfaceIDs(_ spec: String) -> [Int] {
        var ids = [Int]()
        for item in spec.split(separator: ",") {
            let bounds = item.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if bounds.count == 2, bounds[0] <= bounds[1], bounds[1] - bounds[0] < 1000 { ids += Array(bounds[0]...bounds[1]) }
            else if bounds.count == 1 { ids.append(bounds[0]) }
        }
        return ids
    }

    /// Surface ids are integers, so some shells zero-pad file names (surface000.png, surface0010.png).
    /// Save them as surface0 / surface10 so they match the ids dialogue asks for. Other names
    /// (e.g. animation parts like surface0008_) are left as they are.
    func normalizedSurfaceName(_ name: String) -> String {
        let digits = name.dropFirst("surface".count)
        if !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let id = Int(digits) { return "surface\(id)" }
        return name
    }
    
    func removeBackgroundColor(from image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width, height = cgImage.height
        let bytesPerPixel = 4
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerPixel * width, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue), let data = context.data else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        let buffer = data.bindMemory(to: UInt8.self, capacity: width * height * bytesPerPixel)
        // A see-through corner means the PNG has its own transparency. Keying on that corner's colour (black once
        // premultiplied) would erase every black outline, so leave the image as it is.
        if buffer[3] < 255 { return image }
        let rKey = buffer[0], gKey = buffer[1], bKey = buffer[2]
        for i in 0..<(width * height) {
            let offset = i * bytesPerPixel
            let r = buffer[offset], g = buffer[offset + 1], b = buffer[offset + 2], a = buffer[offset + 3]
            if a > 0 {
                if abs(Int(r)-Int(rKey))<10 && abs(Int(g)-Int(gKey))<10 && abs(Int(b)-Int(bKey))<10 {
                    buffer[offset] = 0; buffer[offset+1] = 0; buffer[offset+2] = 0; buffer[offset+3] = 0
                }
            }
        }
        if let newCGImage = context.makeImage() { return UIImage(cgImage: newCGImage) }
        return nil
    }
    
    func applyPNAMask(pngURL: URL, pnaURL: URL?) -> UIImage? {
        guard let data = try? Data(contentsOf: pngURL), let img = UIImage(data: data) else { return nil }
        if let pnaURL = pnaURL, let pnaData = try? Data(contentsOf: pnaURL), let maskImg = UIImage(data: pnaData),
           let cgImg = img.cgImage, let cgMask = maskImg.cgImage, let masked = applyAlpha(from: cgMask, to: cgImg) {
            return UIImage(cgImage: masked)
        }
        return removeBackgroundColor(from: img) ?? img
    }

    /// A .pna is a greyscale alpha map (white = opaque) saved as an ordinary PNG, often RGB rather than grey,
    /// so it can't be handed to CGImage(maskWidth:) directly (that also treats white as transparent).
    /// Flatten it to one grey channel and multiply it into the image's alpha.
    func applyAlpha(from mask: CGImage, to image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let maskCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let maskData = maskCtx.data,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = ctx.data else { return nil }
        maskCtx.draw(mask, in: rect)
        ctx.draw(image, in: rect)
        let alpha = maskData.bindMemory(to: UInt8.self, capacity: width * height)
        let px = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        for i in 0..<(width * height) {
            let a = UInt16(alpha[i])
            if a == 255 { continue }
            let o = i * 4
            // Pixels are premultiplied, so colour and alpha all scale together
            for k in 0..<4 { px[o + k] = UInt8(UInt16(px[o + k]) * a / 255) }
        }
        return ctx.makeImage()
    }
}
