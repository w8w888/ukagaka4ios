import Foundation
import UIKit
import ZIPFoundation
import Combine

class BalloonImporter: ObservableObject {
    @Published var isImporting = false
    @Published var importProgress: Double = 0.0
    @Published var importError: String? = nil

    private let fileManager = FileManager.default

    /// Imports a balloon .nar/.zip as `name`. `completion` runs on the main thread with true on success.
    func importBalloon(from url: URL, name: String, completion: @escaping (Bool) -> Void = { _ in }) {
        isImporting = true; importProgress = 0.0; importError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            // Files picked with .fileImporter are outside the sandbox and need this to be readable
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let tempDir = self.fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try self.fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? self.fileManager.removeItem(at: tempDir) }

                DispatchQueue.main.async { self.importProgress = 0.2 }

                if url.pathExtension.lowercased() == "nar" || url.pathExtension.lowercased() == "zip" {
                    try self.fileManager.unzipPackage(at: url, to: tempDir)
                    GhostImporter.fixWindowsPaths(in: tempDir)
                } else {
                    throw NSError(domain: "BalloonImporter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported format"])
                }

                DispatchQueue.main.async { self.importProgress = 0.5 }

                try Self.install(from: tempDir, name: name)

                DispatchQueue.main.async { self.importProgress = 1.0; self.isImporting = false; completion(true) }
            } catch {
                DispatchQueue.main.async { self.importError = error.localizedDescription; self.isImporting = false; completion(false) }
            }
        }
    }

    /// Installs the balloon images found anywhere under `folder` as `name` (replacing a balloon of that name).
    /// Also used by GhostImporter for the balloon a ghost package bundles.
    static func install(from folder: URL, name: String) throws {
        // Find balloon image files
        var images = [String: UIImage]()
        var areas = [String: CGRect]()
        var arrows = [String: [Double]]()
        var designColor: [Double]? = nil
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { throw NSError(domain: "BalloonImporter", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to read extracted files"]) }

        var files = [URL]()
        while let file = enumerator.nextObject() as? URL { files.append(file) }
        for file in files {
            let ext = file.pathExtension.lowercased()
            let filename = file.lastPathComponent.lowercased()
            // The scroll arrows (up, down), drawn on a balloon whose text runs past it
            if ext == "png", filename == "arrow0.png" || filename == "arrow1.png", images[String(filename.dropLast(4))] == nil {
                if let img = loadImage(from: file) { images[String(filename.dropLast(4))] = img }
                continue
            }
            if ext == "png" || ext == "jpg" {
                if filename == "balloonsakura.png" || filename == "balloonsakura.jpg" || filename == "balloons0.png" || filename == "balloons0.jpg" {
                    if let img = loadImage(from: file) { images["balloonsakura"] = img; areas["balloonsakura"] = textArea(of: file); designColor = designColor ?? fontColor(near: file) }
                }
                // Legacy balloons use balloons0 (sakura side) and balloonk0 (kero side); balloonc* is the communicate box
                else if filename == "balloonkero.png" || filename == "balloonkero.jpg" || filename == "balloonk0.png" || filename == "balloonk0.jpg" {
                    if let img = loadImage(from: file) { images["balloonkero"] = img; areas["balloonkero"] = textArea(of: file) }
                }
                // The other balloons a ghost can switch to (\b[2], \b[4], …), and the odd numbers after each, the same
                // balloon facing right (used when it's flipped): kept as balloonsakura1, balloonsakura2, …
                else if let key = variantKey(filename), let img = loadImage(from: file) {
                    images[key] = img; areas[key] = textArea(of: file)
                }
            }
        }

        // Where each balloon image puts its arrows
        for file in files {
            let filename = file.lastPathComponent.lowercased()
            let key = filename.hasPrefix("balloons0.") || filename.hasPrefix("balloonsakura.") ? "balloonsakura"
                : filename.hasPrefix("balloonk0.") || filename.hasPrefix("balloonkero.") ? "balloonkero" : variantKey(filename)
            if let key, areas[key] != nil, arrows[key] == nil, let positions = arrowPositions(of: file) { arrows[key] = positions }
        }

        if images.keys.allSatisfy({ $0.hasPrefix("arrow") }) {
            throw NSError(domain: "BalloonImporter", code: 4, userInfo: [NSLocalizedDescriptionKey: "No balloon images found"])
        }

        try saveBalloonToAppGroup(name: name, images: images)
        if let groupURL = GhostFactory.containerURL {
            let dir = groupURL.appendingPathComponent("Balloons").appendingPathComponent(name)
            var saved = areas.mapValues { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] }
            if let c = designColor { saved[BalloonManager.fontColorKey] = c }
            for (key, positions) in arrows { saved[key + BalloonManager.arrowsSuffix] = positions }
            try? JSONEncoder().encode(saved).write(to: dir.appendingPathComponent(BalloonManager.textAreaFile))
        }
        updateInstalledBalloons(name: name)
    }

    /// The most balloon numbers kept per side, so a balloon with dozens of variants doesn't fill the app group
    static let maxVariant = 21

    /// "balloons2.png" → "balloonsakura2", "balloonk3.jpg" → "balloonkero3"; nil for anything else
    static func variantKey(_ filename: String) -> String? {
        guard let m = filename.range(of: "^balloon([sk])(\\d+)\\.(png|jpg)$", options: .regularExpression) else { return nil }
        let base = filename[m].dropFirst("balloon".count)
        let side = base.first == "s" ? "balloonsakura" : "balloonkero"
        guard let n = Int(base.dropFirst().prefix { $0.isNumber }), n > 0, n <= maxVariant else { return nil }
        return side + String(n)
    }

    /// The text colour the balloon was designed for (descript.txt font.color.r/g/b), as 0-255 values.
    private static func fontColor(near image: URL) -> [Double]? {
        let files = (try? FileManager.default.contentsOfDirectory(at: image.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        guard let file = files.first(where: { $0.lastPathComponent.lowercased() == "descript.txt" }), let data = try? Data(contentsOf: file) else { return nil }
        var rgb = [String: Double]()
        for line in String(decoding: data, as: UTF8.self).components(separatedBy: .newlines) {
            let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            if parts.count == 2, ["font.color.r", "font.color.g", "font.color.b"].contains(parts[0]), let v = Double(parts[1]) { rgb[parts[0]] = v }
        }
        guard let r = rgb["font.color.r"], let g = rgb["font.color.g"], let b = rgb["font.color.b"] else { return nil }
        return [r, g, b]
    }

    /// Where a balloon image's text goes, as fractions of the image (so it still fits a downsampled copy). Read from
    /// the image's own settings file (balloons0.png -> balloons0s.txt), on top of the folder's descript.txt: text
    /// starts at origin.x/y and wraps at wordwrappoint.x; the bottom is validrect.bottom (the balloon's clickable
    /// area, used where those are missing). Right/bottom values <= 0 count from the right/bottom edge.
    /// nil when the image can't be read.
    private static func textArea(of image: URL) -> CGRect? {
        guard let size = UIImage(contentsOfFile: image.path)?.size, size.width > 0, size.height > 0 else { return nil }
        let values = settings(of: image)
        let w = Double(size.width), h = Double(size.height)
        let left = values["origin.x"] ?? values["validrect.left"] ?? w * 0.1
        let top = values["origin.y"] ?? values["validrect.top"] ?? h * 0.1
        var right = values["wordwrappoint.x"] ?? values["validrect.right"] ?? -w * 0.1
        var bottom = values["validrect.bottom"] ?? -top
        if right <= 0 { right += w }
        if bottom <= 0 { bottom += h }
        let l = min(max(left, 0), w - 1), t = min(max(top, 0), h - 1)
        let r = min(max(right, l + 1), w), b = min(max(bottom, t + 1), h)
        return CGRect(x: l / w, y: t / h, width: (r - l) / w, height: (b - t) / h)
    }

    /// Where a balloon image puts its scroll arrows' top left corners (arrow0.x/y up, arrow1.x/y down; negative counts
    /// from the right and bottom edges), as fractions of the image: [up x, up y, down x, down y]
    static func arrowPositions(of image: URL) -> [Double]? {
        guard let size = UIImage(contentsOfFile: image.path)?.size, size.width > 0, size.height > 0 else { return nil }
        let values = settings(of: image)
        let w = Double(size.width), h = Double(size.height)
        func value(_ key: String, _ base: Double, _ fallback: Double) -> Double {
            let v = values[key] ?? fallback
            return min(max(v < 0 ? base + v : v, 0), base) / base
        }
        return [value("arrow0.x", w, -30), value("arrow0.y", h, 10), value("arrow1.x", w, -30), value("arrow1.y", h, -30)]
    }

    /// A balloon image's numeric settings: the folder's descript.txt, then the image's own (balloons0.png → balloons0s.txt)
    private static func settings(of image: URL) -> [String: Double] {
        var settings = [String: Double]()
        let dir = image.deletingLastPathComponent()
        let base = image.deletingPathExtension().lastPathComponent.lowercased()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for wanted in ["descript.txt", base + "s.txt"] {
            guard let file = files.first(where: { $0.lastPathComponent.lowercased() == wanted }), let data = try? Data(contentsOf: file) else { continue }
            for line in String(decoding: data, as: UTF8.self).components(separatedBy: .newlines) {
                let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, let v = Double(parts[1]) { settings[parts[0].lowercased()] = v }
            }
        }
        return settings
    }

    private static func loadImage(from url: URL) -> UIImage? {
        guard let data = try? Data(contentsOf: url), let loaded = UIImage(data: data) else { return nil }
        let img = BalloonManager.keyOutBackground(loaded) ?? loaded
        // Downsample oversized
        if img.size.width > 1024 || img.size.height > 1024 {
            let maxDim: CGFloat = 1024
            let scale = min(maxDim / img.size.width, maxDim / img.size.height)
            let newSize = CGSize(width: img.size.width * scale, height: img.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
            return renderer.image { _ in img.draw(in: CGRect(origin: .zero, size: newSize)) }
        }
        return img
    }

    private static func saveBalloonToAppGroup(name: String, images: [String: UIImage]) throws {
        let fileManager = FileManager.default
        guard let groupURL = GhostFactory.containerURL else { throw NSError(domain: "BalloonImporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "No App Group Accessible"]) }
        let balloonDir = groupURL.appendingPathComponent("Balloons").appendingPathComponent(name)
        // Start empty, so nothing of an older balloon with the same name (e.g. its kero image) is left behind
        if fileManager.fileExists(atPath: balloonDir.path) { try fileManager.removeItem(at: balloonDir) }
        try fileManager.createDirectory(at: balloonDir, withIntermediateDirectories: true)

        for (imgName, uiImg) in images {
            if let data = uiImg.pngData() { try data.write(to: balloonDir.appendingPathComponent("\(imgName).png")) }
        }
    }

    private static func updateInstalledBalloons(name: String) {
        let defaults = GhostFactory.sharedDefaults
        var balloons = defaults?.stringArray(forKey: "installedBalloons") ?? []
        if !balloons.contains(name) { balloons.append(name); defaults?.set(balloons, forKey: "installedBalloons") }
    }
}
