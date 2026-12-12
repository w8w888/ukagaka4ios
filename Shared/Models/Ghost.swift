import Foundation
import UIKit
import SwiftUI

protocol Ghost {
    var name: String { get }
    func getSurface(name: String, shell: String, groupURL: URL?, bundle: Bundle?) -> UIImage?
    func getConversations(groupURL: URL?, bundle: Bundle?) -> [GhostConversation]
}

struct ImportedGhost: Ghost {
    var name: String

    func getSurface(name: String, shell: String, groupURL: URL?, bundle: Bundle?) -> UIImage? {
        guard let g = groupURL else { return nil }
        let shellPath = g.appendingPathComponent("Ghosts/\(self.name)/shells/\(shell)/\(name).png")
        if let i = UIImage(contentsOfFile: shellPath.path) { return i }
        let legacyPath = g.appendingPathComponent("Ghosts/\(self.name)/\(name).png")
        if let i = UIImage(contentsOfFile: legacyPath.path) { return i }
        return nil
    }

    func getConversations(groupURL: URL?, bundle: Bundle?) -> [GhostConversation] {
        if let g = groupURL {
            // English translation (made in the app by GhostTranslator) when English dialogue is applied
            let p = GhostDictionary.localizedFile("dialogues.json", in: g.appendingPathComponent("Ghosts/\(name)"))
            if let d = try? Data(contentsOf: p), let res = try? JSONDecoder().decode([GhostConversation].self, from: d), !res.isEmpty {
                return res
            }
        }
        return [GhostConversation(charA_text: "...", charA_surface: "surface0", charB_text: "...", charB_surface: "surface10")]
    }
}

struct GhostFactory {
    /// The App Group the app and widget share (also in both .entitlements files). Use `sharedDefaults` and
    /// `containerURL` rather than this directly.
    static let appGroupID = "group.com.joshalbrightpersonalteam.GhostWidgetProject"
    /// Settings shared by the app and the widget
    static var sharedDefaults: UserDefaults? { UserDefaults(suiteName: appGroupID) }
    /// The shared folder ghosts, balloons and other files are installed in
    static var containerURL: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) }
    /// The ghosts that may be bundled with the app, in the order the picker shows them. Mr. Beaver is the tutorial
    /// ghost and always ships; Nini-tan and Mayura are bundled in Debug builds only (their packages are left out of
    /// Release builds, EXCLUDED_SOURCE_FILE_NAMES), for testing.
    static let bundledGhostNames = ["Mr. Beaver", "Nini-tan", "Mayura"]
    /// The bundled ghosts this copy of the app has: Mr. Beaver, and any other that's installed
    static var defaultGhostNames: [String] {
        bundledGhostNames.filter { $0 == defaultGhostName || isInstalled($0) }
    }
    static let defaultGhostName = "Mr. Beaver"

    /// Maps old saved names (from before Nini-tan replaced Sakura) to current ones. An imported ghost that really is
    /// called Sakura (the classic default ghost, so a common name) keeps its name.
    static func normalize(_ name: String) -> String {
        guard name == "Sakura" else { return name }
        let installed = sharedDefaults?.stringArray(forKey: "installedGhosts") ?? []
        return installed.contains(name) ? name : "Nini-tan"
    }

    /// The ghost's files are in the App Group (bundled ghosts aren't until the app has been opened once)
    static func isInstalled(_ name: String) -> Bool {
        guard let g = containerURL else { return false }
        return FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(normalize(name))/dialogues.json").path)
    }

    /// Every installed ghost, the bundled ones first (they're always there, from the app bundle until installed)
    static func installedGhostNames() -> [String] {
        var names = defaultGhostNames
        let installed = sharedDefaults?.stringArray(forKey: "installedGhosts") ?? []
        for name in installed.map(normalize) where !names.contains(name) { names.append(name) }
        return names
    }

    /// A ghost or shell name from a package's install.txt made safe to use as a folder name: no path separators,
    /// no leading dots, not empty.
    static func folderSafeName(_ name: String) -> String {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.controlCharacters))
        let joined = parts.joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = String(joined.drop { $0 == "." }).trimmingCharacters(in: .whitespaces)
        return safe.isEmpty ? "Ghost" : safe
    }

    static func isDefaultGhost(_ name: String) -> Bool {
        return defaultGhostNames.contains(normalize(name))
    }

    /// The ghost as installed in the App Group (the bundled ones are installed from their .nar files on first
    /// launch; until then they have no lines or images)
    static func getGhost(name rawName: String) -> Ghost {
        ImportedGhost(name: normalize(rawName))
    }
}



/// A ghost's own layout: its balloons, bubble and text settings and character placement, saved per ghost so switching
/// ghosts brings back that ghost's look. Stored in the app group as "ghostLayout.<ghost>" (setting key -> value, the
/// same keys as the global settings, which are the fallback for anything missing).
enum GhostLayout {
    static let keys: [String] = [
        "charAx", "charAy", "charAScale", "charBx", "charBy", "charBScale",
        "masterStackOrder", "charStackOrder", "bubbleStackOrder", "bubbleOpacityA", "fontSizeA", "bubblePaddingA",
        "fontColorHexA", "bubbleColorHexA", "cornerRadiusA", "showTailA", "flipBalloonA", "bubbleAx",
        "bubbleAy", "bubbleMaxWidthA", "bubbleMaxHeightA", "activeBalloonA", "balloonInsetA", "balloonFixedA",
        "balloonScaleA", "textOffsetX_A", "textOffsetY_A", "bubbleOpacityB", "fontSizeB", "bubblePaddingB",
        "fontColorHexB", "bubbleColorHexB", "cornerRadiusB", "showTailB", "flipBalloonB", "bubbleBx",
        "bubbleBy", "bubbleMaxWidthB", "bubbleMaxHeightB", "activeBalloonB", "balloonInsetB", "balloonFixedB",
        "balloonScaleB", "textOffsetX_B", "textOffsetY_B",
        "menuPosition", "menuX", "menuY", "menuWidth", "menuFontSize", "menuColors", "menuTextColorHex", "menuButtonColorHex", "menuOpacity"
    ]

    static func storageKey(_ ghost: String) -> String { "ghostLayout.\(GhostFactory.normalize(ghost))" }

    /// The ghost's layout: the one saved for it, over the default layout its package came with (anything in neither
    /// falls back to the global settings). nil if it has neither.
    static func load(_ ghost: String, defaults: UserDefaults?) -> [String: Any]? {
        let saved = defaults?.dictionary(forKey: storageKey(ghost))
        guard let packaged = loadDefault(ghost, defaults: defaults) else { return saved }
        return packaged.merging(saved ?? [:]) { _, mine in mine }
    }

    /// The layout a ghost's package came with (`widgetLayoutFile`), recorded at install. Kept apart from the saved
    /// layout so installing never overwrites the user's own, and so it can be gone back to.
    /// A ghost whose package has none but that this app knows (`builtIn`) gets its built-in layout instead.
    static func loadDefault(_ ghost: String, defaults: UserDefaults?) -> [String: Any]? {
        if let packaged = defaults?.dictionary(forKey: defaultStorageKey(ghost)) { return packaged }
        guard let known = builtIn[GhostFactory.normalize(ghost)] else { return nil }
        return starting(for: ghost, defaults: defaults).merging(known) { _, mine in mine }
    }

    /// Layouts made here for the most widely used ghosts, whose packages bring none: their shells are drawn too big
    /// for the widget, or their partner ends up behind the balloons. Keyed by the ghost's installed name (its
    /// install.txt `name`, made folder-safe). Only what differs from `defaults`. Balloon B's bottom sits at
    /// 150 - bubbleBy points above the widget's bottom, so a partner h points tall is clear of it at bubbleBy <= 150 - h.
    static let builtIn: [String: [String: Any]] = [
        // SSP's own ghost: Emily fills the widget and her partner Teddy sits under the lower balloon
        "Emily-Phase4": [
            "charAScale": 0.68, "charAx": 0.0, "charBScale": 0.8, "charBx": 10.0,
            "bubbleBy": 70.0
        ],
        // 翔子's partner is hidden behind her long lines
        "レジ打ちファイター翔子": [
            "charAScale": 0.8, "charBScale": 0.7, "charBx": 6.0,
            "fontSizeA": 9.0, "fontSizeB": 9.0, "bubbleMaxHeightA": 100.0, "bubbleMaxHeightB": 100.0,
            "bubbleBy": 100.0
        ],
        // Taromati2's cat is drawn larger than its own picture and the lower balloon covers it
        "Taromati2": [
            "charAScale": 0.85, "charBScale": 0.6, "charBx": 10.0,
            "bubbleBy": 30.0
        ]
    ]
    static func defaultStorageKey(_ ghost: String) -> String { "ghostDefaultLayout.\(GhostFactory.normalize(ghost))" }
    /// Optional file in a ghost package (next to its dictionaries): a JSON object of layout settings, with the same
    /// keys as `keys` and values in widget points. Our own addition, not part of the ukagaka format.
    static let widgetLayoutFile = "widget_layout.json"

    static func save(_ values: [String: Any], for ghost: String, defaults: UserDefaults?) { defaults?.set(values, forKey: storageKey(ghost)) }

    /// A layout as a widget_layout.json file (only the layout's settings, sorted, readable)
    static func json(_ layout: [String: Any]) -> Data? {
        let known = layout.filter { defaults[$0.key] != nil }
        return try? JSONSerialization.data(withJSONObject: known, options: [.prettyPrinted, .sortedKeys])
    }

    /// The settings in a widget_layout.json: known keys whose value has the right type (number, text or true/false).
    /// nil if it isn't a layout at all.
    static func parse(_ data: Data) -> [String: Any]? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var layout = [String: Any]()
        for (key, value) in json {
            let isFlag = (value as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false
            switch defaults[key] {
            case is Bool: if isFlag, let v = value as? Bool { layout[key] = v }
            case is Double: if !isFlag, let v = value as? NSNumber { layout[key] = v.doubleValue }
            case is String: if let v = value as? String { layout[key] = v }
            default: break
            }
        }
        return layout.isEmpty ? nil : layout
    }

    /// Balloon that came with the ghost's package ("ghostBalloon.<ghost>"), recorded at import
    static func bundledBalloonKey(_ ghost: String) -> String { "ghostBalloon.\(GhostFactory.normalize(ghost))" }

    /// Every layout setting's default (the app's settings start out as these)
    static let defaults: [String: Any] = {
        var values: [String: Any] = [
            "charAx": 10.0, "charAy": 0.0, "charAScale": 1.0, "charBx": 15.0, "charBy": 0.0, "charBScale": 1.0,
            "masterStackOrder": "Bubbles over Characters", "charStackOrder": "A over B", "bubbleStackOrder": "B over A",
            "bubbleAx": 0.0, "bubbleAy": 0.0, "bubbleBx": 0.0, "bubbleBy": 156.0,
            "menuPosition": ChoiceMenuLayout.defaultPosition, "menuX": 0.0, "menuY": 0.0, "menuWidth": ChoiceMenuLayout.defaultWidth,
            "menuFontSize": ChoiceMenuLayout.defaultFontSize, "menuColors": "balloonA", "menuTextColorHex": "#000000",
            "menuButtonColorHex": "#FFFFFF", "menuOpacity": 1.0
        ]
        for c in ["A", "B"] {
            for (key, value) in [("bubbleOpacity", 0.75), ("fontSize", 11.0), ("bubblePadding", 16.0), ("cornerRadius", 20.0),
                                 ("bubbleMaxWidth", 220.0), ("bubbleMaxHeight", 300.0), ("balloonInset", 20.0), ("balloonScale", 0.5)] as [(String, Any)] {
                values[key + c] = value
            }
            for (key, value) in [("fontColorHex", "#000000"), ("bubbleColorHex", "#FFFFFF"), ("activeBalloon", "None")] { values[key + c] = value }
            for (key, value) in [("showTail", true), ("flipBalloon", false), ("balloonFixed", true)] { values[key + c] = value }
            values["textOffsetX_\(c)"] = 0.0; values["textOffsetY_\(c)"] = 0.0
        }
        return values
    }()

    /// The layout a ghost starts with when it has none of its own: the defaults, with the balloon its package came
    /// with (in its own shape and text colour). Without this a ghost picked up whatever the last ghost used, e.g.
    /// Mayura's balloon, or Mr. Beaver's bubble positions.
    static func starting(for ghost: String, defaults store: UserDefaults?) -> [String: Any] {
        var layout = defaults
        let installed = store?.stringArray(forKey: "installedBalloons") ?? []
        if let balloon = store?.string(forKey: bundledBalloonKey(ghost)), installed.contains(balloon) {
            let textColor = BalloonManager.shared.fontColorHex(name: balloon)
            for c in ["A", "B"] {
                layout["activeBalloon" + c] = balloon
                layout["balloonFixed" + c] = true
                if let hex = textColor { layout["fontColorHex" + c] = hex }
            }
        }
        return layout
    }
}

/// A shell's surface aliases (surfaces.txt `sakura.surface.alias`, `kero.surface.alias`, `charN.surface.alias`): a
/// surface a script asks for (\s[5]) shown as one of the surfaces listed for it, picked at random. Read at import
/// into `aliases.json` beside the shell's images.
struct SurfaceAliases: Codable, Equatable {
    static let file = "aliases.json"

    /// For each character ("0" main, "1" partner, …), each alias and the surfaces it stands for
    var characters: [String: [String: [Int]]] = [:]

    var isEmpty: Bool { characters.values.allSatisfy(\.isEmpty) }

    /// The surface to show for `id` asked of `character`: one of its alias's, or `id` itself
    func resolve(_ id: Int, character: Int, random: (Int) -> Int = { Int.random(in: 0..<$0) }) -> Int {
        guard let choices = characters[String(character)]?[String(id)], !choices.isEmpty else { return id }
        return choices[min(max(random(choices.count), 0), choices.count - 1)]
    }

    /// The same for a surface's name ("surface5"), as the widget's lines carry them
    func resolve(name: String, character: Int) -> String {
        guard name.hasPrefix("surface"), let id = Int(name.dropFirst("surface".count)) else { return name }
        return "surface\(resolve(id, character: character))"
    }

    /// A ghost's shell's aliases (none when it has no aliases.json)
    static func load(ghost: String, shell: String, groupURL: URL? = GhostFactory.containerURL) -> SurfaceAliases {
        guard let g = groupURL else { return SurfaceAliases() }
        let url = g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/shells/\(shell)/\(file)")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SurfaceAliases.self, from: $0) } ?? SurfaceAliases()
    }

    /// Reads the alias blocks of a surfaces.txt: a header naming the character, then lines of `id,[a,b,c]`
    static func parse(_ text: String) -> SurfaceAliases {
        var result = SurfaceAliases()
        let header = try! NSRegularExpression(pattern: "^(sakura|kero|char(\\d+))\\.surface\\.alias\\s*(\\{)?$", options: [.caseInsensitive])
        var character: String?
        var opened = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("//") { continue }
            let ns = line as NSString
            if let m = header.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let who = ns.substring(with: m.range(at: 1)).lowercased()
                character = who == "sakura" ? "0" : who == "kero" ? "1" : ns.substring(with: m.range(at: 2))
                opened = m.range(at: 3).location != NSNotFound
                continue
            }
            guard let current = character else { continue }
            if line.hasPrefix("{") { opened = true; continue }
            if line.hasPrefix("}") { character = nil; opened = false; continue }
            guard opened, let comma = line.firstIndex(of: ","),
                  let open = line.firstIndex(of: "["), let close = line.lastIndex(of: "]"), open < close else { continue }
            let key = line[..<comma].trimmingCharacters(in: .whitespaces)
            let ids = line[line.index(after: open)..<close].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if !key.isEmpty, !ids.isEmpty { result.characters[current, default: [:]][key] = ids }
        }
        return result
    }
}

/// A shell's dress-up (MAYUNA): parts a character can wear, each shown by the `bind` animation of the same number,
/// in categories (descript.txt `sakura.bindgroupN.name,category,part`, `.default,1`, and
/// `sakura.bindoption.group,category,mustselect|multiple`). Without `multiple`, a category is worn one part at a time;
/// `mustselect` means one always is.
struct ShellDressUp: Equatable {
    struct Part: Equatable, Hashable {
        var character: Int
        var id: Int
        var category: String
        var name: String
        var isDefault: Bool
    }
    var parts: [Part] = []
    /// Each character's categories' options ("mustselect", "multiple"), by "character.category"
    var options: [String: Set<String>] = [:]

    var isEmpty: Bool { parts.isEmpty }

    func parts(character: Int) -> [Part] { parts.filter { $0.character == character } }

    /// The categories of a character's parts, by their first part's number
    func categories(character: Int) -> [String] {
        var seen = [String]()
        for part in parts(character: character) where !seen.contains(part.category) { seen.append(part.category) }
        return seen
    }

    func options(character: Int, category: String) -> Set<String> { options["\(character).\(category)"] ?? [] }

    /// What a character wears unless the user changes it: the parts marked default
    func defaults(character: Int) -> Set<Int> { Set(parts(character: character).filter(\.isDefault).map(\.id)) }

    /// `worn` with `part` put on (or taken off): one part per category unless it's `multiple`; a `mustselect`
    /// category's last part stays on
    func wearing(_ part: Part, _ on: Bool, in worn: Set<Int>) -> Set<Int> {
        var worn = worn
        let options = options(character: part.character, category: part.category)
        let others = parts(character: part.character).filter { $0.category == part.category && $0.id != part.id }.map(\.id)
        if on {
            if !options.contains("multiple") { worn.subtract(others) }
            worn.insert(part.id)
        } else if !options.contains("mustselect") || others.contains(where: worn.contains) {
            worn.remove(part.id)
        }
        return worn
    }

    /// A shell folder's dress-up, from its descript.txt
    static func load(shellDir: URL) -> ShellDressUp {
        guard let file = ((try? FileManager.default.contentsOfDirectory(at: shellDir, includingPropertiesForKeys: nil)) ?? [])
                .first(where: { $0.lastPathComponent.lowercased() == "descript.txt" }),
              let data = try? Data(contentsOf: file) else { return ShellDressUp() }
        return parse(String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) ?? String(decoding: data, as: UTF8.self))
    }

    static func parse(_ descript: String) -> ShellDressUp {
        var names = [String: (category: String, name: String)]()
        var defaults = [String: Bool]()
        var result = ShellDressUp()
        let regex = try! NSRegularExpression(pattern: "^(sakura|kero|char(\\d+))\\.(bindgroup(\\d+)\\.(name|default)|bindoption\\d*\\.group)\\s*,(.*)$",
                                             options: [.caseInsensitive])
        func character(_ who: String, _ n: String) -> Int { who == "sakura" ? 0 : who == "kero" ? 1 : Int(n) ?? 0 }
        for raw in descript.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let who = ns.substring(with: m.range(at: 1)).lowercased()
            let c = character(who, m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2)))
            let values = ns.substring(with: m.range(at: 6)).split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if m.range(at: 4).location != NSNotFound {
                let key = "\(c).\(ns.substring(with: m.range(at: 4)))"
                if ns.substring(with: m.range(at: 5)).lowercased() == "name", values.count >= 2 {
                    names[key] = (values[0], values[1])
                } else if let first = values.first {
                    defaults[key] = first == "1" || first.lowercased() == "true"
                }
            } else if let category = values.first, !category.isEmpty {
                result.options["\(c).\(category)", default: []].formUnion(values.dropFirst().map { $0.lowercased() }.filter { !$0.isEmpty })
            }
        }
        for (key, named) in names {
            let bits = key.split(separator: ".")
            guard bits.count == 2, let c = Int(bits[0]), let id = Int(bits[1]) else { continue }
            result.parts.append(Part(character: c, id: id, category: named.category, name: named.name, isDefault: defaults[key] ?? false))
        }
        result.parts.sort { ($0.character, $0.id) < ($1.character, $1.id) }
        return result
    }
}

/// The ghosts' behaviour at times of day, for the widget and the stage alike (App Settings > Time of Day): greeting when
/// a conversation starts (or the stage opens), the time signal on the hour, and quiet hours, from `quietStart` up to
/// `quietEnd` (wrapping past midnight), with no time signal and, on the stage, no random talk.
enum TimeOfDay {
    static let greetingKey = "timeGreeting", hourlyKey = "hourlyTalk"
    static let quietKey = "quietHours", quietStartKey = "quietStart", quietEndKey = "quietEnd"
    static var keys: [String] { [greetingKey, hourlyKey, quietKey, quietStartKey, quietEndKey] }

    static func greets(_ defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Bool { defaults?.object(forKey: greetingKey) as? Bool ?? true }
    static func signalsTheHour(_ defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Bool { defaults?.object(forKey: hourlyKey) as? Bool ?? true }

    /// Whether `date` is in the quiet hours (when they're on)
    static func isQuiet(_ date: Date, defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Bool {
        guard defaults?.bool(forKey: quietKey) ?? false else { return false }
        let start = defaults?.object(forKey: quietStartKey) as? Int ?? 23
        let end = defaults?.object(forKey: quietEndKey) as? Int ?? 7
        let hour = Calendar.current.component(.hour, from: date)
        if start == end { return false }
        return start < end ? (hour >= start && hour < end) : (hour >= start || hour < end)
    }
}

/// Day and Night (App Settings > Time of Day): the stage's and the widget's backgrounds follow the light outside.
/// Through the day they show as they are; twilight then a rosy sunrise, a warm morning, golden hour and a red sunset,
/// dusk, and dark blue nights. The light is a colour the background is multiplied by, eased between points set around
/// the day's sunrise and sunset (`sunTimes`), so they follow the seasons.
enum DayCycle {
    static let stageKey = "dayCycleStage", widgetKey = "dayCycleWidget"
    static var keys: [String] { [stageKey, widgetKey] }

    static func onStage(_ defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Bool { defaults?.object(forKey: stageKey) as? Bool ?? true }
    static func onWidget(_ defaults: UserDefaults? = GhostFactory.sharedDefaults) -> Bool { defaults?.object(forKey: widgetKey) as? Bool ?? true }

    struct Light: Equatable {
        var red: Double, green: Double, blue: Double
        static let day = Light(red: 1, green: 1, blue: 1)
        var color: Color { Color(red: red, green: green, blue: blue) }

        /// The light as a colour laid over the background at an opacity, for where multiplying isn't drawn (widgets
        /// ignore colorMultiply and blend modes). White comes out exactly as multiplied; other colours close to it.
        var overlay: (color: Color, opacity: Double) {
            let opacity = 1 - min(red, green, blue)
            guard opacity > 0.001 else { return (.clear, 0) }
            func channel(_ m: Double) -> Double { min(max((m - 1 + opacity) / opacity, 0), 1) }
            return (Color(red: channel(red), green: channel(green), blue: channel(blue)), opacity)
        }
    }

    static let night = Light(red: 0.30, green: 0.34, blue: 0.52)
    /// Before sunrise: the sky lightening, blue and violet
    static let twilight = Light(red: 0.52, green: 0.48, blue: 0.74)
    static let sunrise = Light(red: 1, green: 0.68, blue: 0.58)
    static let morning = Light(red: 1, green: 0.92, blue: 0.82)
    static let goldenHour = Light(red: 1, green: 0.86, blue: 0.64)
    static let sunset = Light(red: 1, green: 0.60, blue: 0.40)
    /// After sunset: purple, then night
    static let dusk = Light(red: 0.66, green: 0.48, blue: 0.68)

    /// (hour of the day, its light) on `date`, around that day's sunrise and sunset; the last point wraps round to the
    /// first
    static func points(on date: Date, calendar: Calendar = .current) -> [(hour: Double, light: Light)] {
        let (rise, set) = sunTimes(on: date, calendar: calendar)
        return [
            (0, night),
            (rise - 1.75, night),
            (rise - 0.75, twilight),
            (rise, sunrise),
            (rise + 1, morning),
            (rise + 2.5, .day),
            (set - 2.5, .day),
            (set - 1, goldenHour),
            (set, sunset),
            (set + 0.6, dusk),
            (set + 1.5, night),
        ]
    }

    /// Sunrise and sunset on `date`, as hours on the clock. Without the device's location: a mid latitude (38°, south
    /// of the equator for a southern time zone), the sun at its highest at noon (an hour later in daylight saving
    /// time). Close enough to follow the seasons: about 7:15 to 16:50 at midwinter, 4:40 to 19:20 (plus an hour of
    /// daylight saving) at midsummer.
    static func sunTimes(on date: Date, calendar: Calendar = .current) -> (sunrise: Double, sunset: Double) {
        let day = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 172)
        let zone = calendar.timeZone
        let latitude = (southernZones.contains { zone.identifier.hasPrefix($0) } ? -38.0 : 38.0) * .pi / 180
        let declination = -23.44 * cos(2 * .pi / 365 * (day + 10)) * .pi / 180
        let halfDay = acos(min(max(-tan(latitude) * tan(declination), -1), 1)) * 180 / .pi / 15
        let noon = 12 + zone.daylightSavingTimeOffset(for: date) / 3600
        return (noon - halfDay, noon + halfDay)
    }
    static let southernZones = ["Australia/", "Pacific/Auckland", "Pacific/Chatham", "Antarctica/", "Africa/Johannesburg",
                                "Africa/Maputo", "Africa/Harare", "Africa/Windhoek", "America/Argentina", "America/Buenos_Aires",
                                "America/Santiago", "America/Montevideo", "America/Asuncion", "America/Sao_Paulo", "America/La_Paz",
                                "America/Lima", "Indian/Mauritius", "Indian/Reunion"]

    /// The light at `date`, in the device's time zone
    static func light(at date: Date, calendar: Calendar = .current) -> Light {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        var hour = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        #if DEBUG
        // Launched with -dayCycleHour 21.5: that time of day, to check the light without waiting for it
        if let forced = UserDefaults.standard.object(forKey: "dayCycleHour") as? Double ?? (UserDefaults.standard.string(forKey: "dayCycleHour")).flatMap(Double.init) { hour = forced }
        #endif
        let points = points(on: date, calendar: calendar)
        let next = points.firstIndex { $0.hour > hour } ?? points.count
        let a = points[next - 1]
        let b = next < points.count ? points[next] : (hour: 24 + points[0].hour, light: points[0].light)
        // Eased, so the light lingers at each point and moves fastest between them
        let t = (hour - a.hour) / max(b.hour - a.hour, 0.001)
        let eased = t * t * (3 - 2 * t)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * eased }
        return Light(red: mix(a.light.red, b.light.red), green: mix(a.light.green, b.light.green), blue: mix(a.light.blue, b.light.blue))
    }
}
