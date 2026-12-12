import Foundation

/// A shell's SERIKO animations (surfaces.txt `animationN.…` lines), read at import and saved beside the shell's images
/// as `seriko.json`, for the stage to play (Stage_Plan.md). The widget doesn't read it: it draws the still frames
/// that `GhostImporter.composeAnimationStills` bakes into the surfaces.
struct SerikoShell: Codable, Equatable {
    static let file = "seriko.json"

    /// Each surface's animations by surface id (as text, for JSON), in id order
    var surfaces: [String: [SerikoAnimation]] = [:]
    /// Each surface's hit areas beyond plain rectangles (`collisionexN`), by surface id
    var regions: [String: [SerikoRegion]] = [:]
    /// Where each surface puts its character's balloon (`sakura.balloon.offsetx,…` in the surface's block), by surface id:
    /// "0.x", "0.y" for the main character, "1.x" … for the partner, "*.x" for a plain `balloon.offsetx`
    var balloonOffsets: [String: [String: Double]] = [:]

    func animations(for surface: Int) -> [SerikoAnimation] { surfaces[String(surface)] ?? [] }
    func regions(for surface: Int) -> [SerikoRegion] { regions[String(surface)] ?? [] }
    var isEmpty: Bool { surfaces.values.allSatisfy(\.isEmpty) && regions.values.allSatisfy(\.isEmpty) && balloonOffsets.isEmpty }

    /// A surface's own balloon offset for a character, along "x" or "y"
    func balloonOffset(surface: Int, character: Int, axis: String) -> Double? {
        guard let offsets = balloonOffsets[String(surface)] else { return nil }
        return offsets["\(character).\(axis)"] ?? offsets["*.\(axis)"]
    }

    init(surfaces: [String: [SerikoAnimation]] = [:], regions: [String: [SerikoRegion]] = [:]) {
        self.surfaces = surfaces
        self.regions = regions
    }

    // seriko.json saved before hit areas were kept has no "regions"
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        surfaces = try c.decodeIfPresent([String: [SerikoAnimation]].self, forKey: .surfaces) ?? [:]
        regions = try c.decodeIfPresent([String: [SerikoRegion]].self, forKey: .regions) ?? [:]
        balloonOffsets = try c.decodeIfPresent([String: [String: Double]].self, forKey: .balloonOffsets) ?? [:]
    }

    /// The image files `region` hit areas read (to keep beside the stage's images)
    var regionFiles: Set<String> {
        Set((regions.values.flatMap { $0 } + surfaces.values.flatMap { $0.flatMap(\.regions) }).compactMap(\.file))
    }

    /// Reads the animation lines of a shell's surfaces.txt, given as (surface ids, line) pairs in file order
    /// (`GhostImporter.forEachSurfaceLine`). Both syntaxes: `animationN.patternM,method,surface,wait,x,y` (SERIKO 2) and
    /// `NpatternM,surface,wait,method,x,y` (the older one, waits in tens of milliseconds).
    static func parse(_ lines: [(ids: [Int], line: String)]) -> SerikoShell {
        var intervals = [Int: [Int: (kinds: [String], argument: Double?)]]()
        var patterns = [Int: [Int: [SerikoPattern]]]()
        var animationRegions = [Int: [Int: [SerikoRegion]]]()
        var options = [Int: [Int: [String]]]()
        var shell = SerikoShell()
        for (ids, line) in lines {
            if let (key, value) = balloonOffsetLine(line) {
                for id in ids { shell.balloonOffsets[String(id), default: [:]][key] = value }
                continue
            }
            // collisionexN,part,shape,… on the surface, or animationN.collisionexM,… on one of its animations
            if let (animation, region) = SerikoRegion.line(line) {
                for id in ids {
                    if let animation { animationRegions[id, default: [:]][animation, default: []].append(region) }
                    else { shell.regions[String(id), default: []].append(region) }
                }
                continue
            }
            guard let (animation, pattern, fields) = animationLine(line) else { continue }
            if pattern == Self.optionLine {
                let kinds = fields.joined(separator: ",").lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                for id in ids { options[id, default: [:]][animation] = kinds }
            } else if let pattern {
                guard let parsed = SerikoPattern(index: pattern, fields: fields) else { continue }
                for id in ids { patterns[id, default: [:]][animation, default: []].append(parsed) }
            } else {
                let kinds = (fields.first ?? "").lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
                let argument = fields.count > 1 ? Double(fields[1]) : nil
                for id in ids { intervals[id, default: [:]][animation] = (kinds, argument) }
            }
        }
        for (surface, byAnimation) in intervals {
            let animations = byAnimation.keys.sorted().map { id in
                SerikoAnimation(id: id, intervals: byAnimation[id]!.kinds, argument: byAnimation[id]!.argument,
                                patterns: (patterns[surface]?[id] ?? []).sorted { $0.index < $1.index },
                                regions: animationRegions[surface]?[id] ?? [], options: options[surface]?[id] ?? [])
            }
            shell.surfaces[String(surface)] = animations
        }
        return shell
    }

    /// An animation line: (animation id, the pattern's number, nil for `interval` or `optionLine` for `option`, the fields
    /// after the first comma). Other animation lines (`collisionex`) give nil.
    static func animationLine(_ line: String) -> (animation: Int, pattern: Int?, fields: [String])? {
        let ns = line as NSString
        guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              let animation = Int(ns.substring(with: m.range(at: 1))) else { return nil }
        let fields = ns.substring(with: m.range(at: 4)).split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let pattern = ns.substring(with: m.range(at: 2)).lowercased() == "option" ? optionLine
            : m.range(at: 3).location == NSNotFound ? nil : Int(ns.substring(with: m.range(at: 3)))
        return (animation, pattern, fields)
    }
    /// A surface's balloon offset line: ("0.x", 40) for `sakura.balloon.offsetx,40`, "1." for kero, "N." for charN,
    /// "*." with no character. Values that aren't numbers (`center`) give nil.
    static func balloonOffsetLine(_ line: String) -> (key: String, value: Double)? {
        let ns = line as NSString
        guard let m = offsetRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              let value = Double(ns.substring(with: m.range(at: 3))) else { return nil }
        let who = m.range(at: 1).location == NSNotFound ? "" : ns.substring(with: m.range(at: 1)).lowercased()
        let character = who == "sakura" ? "0" : who == "kero" ? "1" : who.hasPrefix("char") ? String(who.dropFirst(4)) : "*"
        return ("\(character).\(ns.substring(with: m.range(at: 2)).lowercased())", value)
    }
    private static let offsetRegex = try! NSRegularExpression(pattern: "^\\s*(?:(sakura|kero|char\\d+)\\.)?balloon\\.offset([xy])\\s*,\\s*(-?\\d+(?:\\.\\d+)?)\\s*$",
                                                              options: [.caseInsensitive])

    /// The "pattern number" `animationLine` gives an `option` line
    static let optionLine = -1
    private static let lineRegex = try! NSRegularExpression(pattern: "^(?:animation)?(\\d+)\\.?(interval|option|pattern(\\d+)),(.*)$",
                                                            options: [.caseInsensitive])
}

/// One animation of a surface: when it plays (`intervals`) and its frames
struct SerikoAnimation: Codable, Equatable {
    var id: Int
    /// "always", "sometimes", "rarely", "random", "periodic", "runonce", "never", "talk", "yen-e", "bind", … (several
    /// joined with + in surfaces.txt)
    var intervals: [String]
    /// The n of `random,n`, `periodic,n` and `talk,n`
    var argument: Double?
    var patterns: [SerikoPattern]
    /// Hit areas that are there while the animation shows a frame (moving with it)
    var regions: [SerikoRegion] = []
    /// `option` (`exclusive`: while it plays, the surface's other animations stop and wait)
    var options: [String] = []

    init(id: Int, intervals: [String], argument: Double?, patterns: [SerikoPattern], regions: [SerikoRegion] = [], options: [String] = []) {
        self.id = id; self.intervals = intervals; self.argument = argument; self.patterns = patterns; self.regions = regions
        self.options = options
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        intervals = try c.decode([String].self, forKey: .intervals)
        argument = try c.decodeIfPresent(Double.self, forKey: .argument)
        patterns = try c.decode([SerikoPattern].self, forKey: .patterns)
        regions = try c.decodeIfPresent([SerikoRegion].self, forKey: .regions) ?? []
        options = try c.decodeIfPresent([String].self, forKey: .options) ?? []
    }

    func plays(_ kind: String) -> Bool { intervals.contains(kind) }
    var isExclusive: Bool { options.contains("exclusive") }
    /// `option,background`: drawn behind the surface (hair at the back, wings)
    var isBackground: Bool { options.contains("background") }
}

/// A hit area beyond a plain rectangle (`collisionexN,part,shape,…`): rect, ellipse (left, top, right, bottom),
/// circle (centre x, y, radius), polygon (x, y pairs), or region (an image whose pixels of one colour are the area)
struct SerikoRegion: Codable, Equatable {
    var part: String
    var shape: String
    var values: [Double]
    /// For `region`: the image (relative to the shell) and the colour (r, g, b) in `values`
    var file: String?

    /// A collisionex line: (its animation, for `animationN.collisionexM`, or nil; the area)
    static func line(_ line: String) -> (animation: Int?, region: SerikoRegion)? {
        let ns = line as NSString
        guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let animation = m.range(at: 1).location == NSNotFound ? nil : Int(ns.substring(with: m.range(at: 1)))
        let f = ns.substring(with: m.range(at: 2)).split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard f.count >= 3, !f[0].isEmpty else { return nil }
        let shape = f[1].lowercased()
        if shape == "region" {
            guard f.count >= 3 else { return nil }
            return (animation, SerikoRegion(part: f[0], shape: shape, values: f.dropFirst(3).compactMap(Double.init), file: f[2]))
        }
        return (animation, SerikoRegion(part: f[0], shape: shape, values: f.dropFirst(2).compactMap(Double.init), file: nil))
    }
    private static let regex = try! NSRegularExpression(pattern: "^(?:animation(\\d+)\\.)?collisionex\\d+,(.*)$", options: [.caseInsensitive])

    /// Whether a point (in the shell's pixels, relative to the area's own origin) is inside. `pixel` gives a
    /// region image's colour at a point.
    func contains(x: Double, y: Double, pixel: (String, Int, Int) -> (Int, Int, Int)?) -> Bool {
        let v = values
        switch shape {
        case "rect" where v.count >= 4:
            return x >= v[0] && x < v[2] && y >= v[1] && y < v[3]
        case "ellipse" where v.count >= 4:
            let rx = (v[2] - v[0]) / 2, ry = (v[3] - v[1]) / 2
            guard rx > 0, ry > 0 else { return false }
            let dx = (x - (v[0] + rx)) / rx, dy = (y - (v[1] + ry)) / ry
            return dx * dx + dy * dy <= 1
        case "circle" where v.count >= 3:
            return (x - v[0]) * (x - v[0]) + (y - v[1]) * (y - v[1]) <= v[2] * v[2]
        case "polygon" where v.count >= 6:
            // Even-odd rule
            var inside = false
            let n = v.count / 2
            var j = n - 1
            for i in 0..<n {
                let (xi, yi, xj, yj) = (v[2 * i], v[2 * i + 1], v[2 * j], v[2 * j + 1])
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
                j = i
            }
            return inside
        case "region":
            guard let file, v.count >= 3, let (r, g, b) = pixel(file, Int(x), Int(y)) else { return false }
            return abs(r - Int(v[0])) <= 2 && abs(g - Int(v[1])) <= 2 && abs(b - Int(v[2])) <= 2
        default:
            return false
        }
    }
}

/// One frame (pattern) of an animation
struct SerikoPattern: Codable, Equatable {
    var index: Int
    /// overlay, overlayfast, base, move, replace, interpolate, asis, reduce, add, start, stop, alternativestart,
    /// alternativestop, parallelstart, parallelstop, insert, …
    var method: String
    /// The surface drawn; -1 hides the animation's frame, -2 stops every animation
    var surface: Int
    /// How long to wait before this frame shows, in milliseconds (a range picks a time in it)
    var waitMin: Int
    var waitMax: Int
    var x: Double
    var y: Double
    /// The animations a start/stop/alternativestart/parallelstart/insert pattern names
    var targets: [Int] = []

    static let controlMethods: Set<String> = ["start", "stop", "alternativestart", "alternativestop", "parallelstart",
                                              "parallelstop", "insert"]

    /// Methods that draw a surface over the character
    static let drawnMethods: Set<String> = ["overlay", "overlayfast", "interpolate", "asis", "replace", "add",
                                            "overlaymultiply", "reduce"]

    init(index: Int, method: String, surface: Int, waitMin: Int, waitMax: Int, x: Double, y: Double, targets: [Int] = []) {
        self.index = index; self.method = method; self.surface = surface
        self.waitMin = waitMin; self.waitMax = waitMax; self.x = x; self.y = y; self.targets = targets
    }

    /// A pattern line's fields, in either syntax
    init?(index: Int, fields f: [String]) {
        guard !f.isEmpty else { return nil }
        self.index = index
        func number(_ i: Int) -> Double { i < f.count ? Double(f[i]) ?? 0 : 0 }
        /// "100" or "100-200", times `scale`
        func wait(_ text: String, scale: Int) -> (Int, Int) {
            let parts = text.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard let low = parts.first else { return (0, 0) }
            return (low * scale, (parts.count > 1 ? max(parts[1], low) : low) * scale)
        }
        /// "(2,3,4)", "[2.3.4]" or plain numbers, from `from` on
        func targets(from: Int) -> [Int] {
            guard from < f.count else { return [] }
            return f[from...].joined(separator: ",")
                .components(separatedBy: CharacterSet(charactersIn: "()[]., "))
                .compactMap { Int($0) }
        }
        if let surface = Int(f[0]) {
            // Old: surface, wait, method, x, y (or surface, wait, start, targets)
            guard f.count >= 3 else { return nil }
            method = f[2].lowercased()
            self.surface = surface
            (waitMin, waitMax) = wait(f[1], scale: 10)
            if Self.controlMethods.contains(method) {
                self.targets = targets(from: 3); x = 0; y = 0
            } else {
                x = number(3); y = number(4)
            }
        } else {
            method = f[0].lowercased()
            if Self.controlMethods.contains(method) {
                // start,5 / alternativestart,(2,3,4)
                surface = -1; waitMin = 0; waitMax = 0; x = 0; y = 0
                self.targets = targets(from: 1)
            } else {
                guard f.count >= 2, let surface = Int(f[1]) else { return nil }
                self.surface = surface
                (waitMin, waitMax) = f.count > 2 ? wait(f[2], scale: 1) : (0, 0)
                x = number(3); y = number(4)
            }
        }
    }
}
