import Foundation

/// SakuraScript (\0 ... \1 ... \s[n] ... \q[...]) turned into a line of turns, surfaces and choices, as the widget
/// plays it. Used for dictionary scripts at import and for what a ghost's engine says at play time.
enum SakuraScript {
    /// Tags with a meaning we use come first; the last two alternatives swallow every other SakuraScript tag
    /// (\t, \_q, \![...], \b[...], ...) and any stray backslash so they don't show up as text.
    static let tagRegex = try! NSRegularExpression(pattern: "(?:\\\\0|\\\\h|\\\\1|\\\\u|\\\\p\\[\\d+\\]|\\\\s\\[-?\\d+\\]|\\\\s\\d|\\\\c|\\\\x|\\\\n(?:\\[[^\\]]*\\])?|\\\\w\\d|\\\\_w\\[\\d+\\]|\\\\q\\d+\\[[^\\]]*\\]\\[[^\\]]*\\]|\\\\q\\[[^\\]]*\\]|\\\\_a\\[.*?\\]|\\\\e|\\\\b\\d|\\\\(?:_{1,2}[a-zA-Z+]|[!&]|[a-zA-Z0-9*+\\-])(?:\\[[^\\]]*\\])?|\\\\)")

    /// One script as a line. With `keepChoiceArguments` (engine output), a choice's id holds everything the engine
    /// needs to answer it, see `engineChoice`.
    static func conversation(_ text: String, keepChoiceArguments: Bool = false) -> GhostConversation {
        var turns = [GhostTurn]()
        var choices = [GhostChoice]()
        var charA_surf = "surface0"
        var charB_surf = "surface10"

        var currentChar = 0
        // Inside \_q (a quick section) text shows at once, so its waits don't count
        var quick = false
        // The anchor (\_a[id]…\_a) being read: its id and the words it covers
        var anchor: (tag: String, text: String)?
        // Characters whose balloon is hidden (\b[-1]): what they say isn't shown until a balloon comes back
        var hidden: Set<Int> = []
        // \* or \![set,choicetimeout,ms]: how long the choices wait (seconds, 0 for no limit)
        var choiceTimeout: Double?

        // Adds to the current character's turn, starting a new turn when the speaker has changed.
        // Whitespace alone doesn't start a turn (spaces and line breaks between tags).
        func add(_ s: String) {
            guard currentChar >= 0 else { return }
            if hidden.contains(currentChar), !s.hasPrefix("[") { return }
            anchor?.text += s
            if let last = turns.last, last.character == currentChar {
                turns[turns.count - 1].text += s
            } else if !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                turns.append(GhostTurn(character: currentChar, text: s))
            }
        }

        let nsString = text as NSString
        let matches = tagRegex.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length))

        var lastLocation = 0

        for match in matches {
            // Text before the tag
            let range = match.range
            if range.location > lastLocation {
                add(nsString.substring(with: NSRange(location: lastLocation, length: range.location - lastLocation)))
            }

            let tag = nsString.substring(with: range)

            if tag == "\\0" || tag == "\\h" { currentChar = 0 }
            else if tag == "\\1" || tag == "\\u" { currentChar = 1 }
            // \p[n]: character n (\p[0], \p[1] are A and B; 2 and up have their own turns)
            else if tag.hasPrefix("\\p[") { currentChar = Int(tag.dropFirst(3).dropLast()) ?? -1 }
            else if tag.hasPrefix("\\s") && tag.count > 2 {
                // \s[12] or the short form \s5; negative ids (\s[-1] = hide) are ignored
                let numStr = tag.hasPrefix("\\s[") ? tag.dropFirst(3).dropLast(1) : tag.dropFirst(2)
                if let num = Int(numStr), num >= 0 {
                    let surf = "surface\(num)"
                    add("[SURF:\(surf)]")
                    if currentChar == 0 && charA_surf == "surface0" { charA_surf = surf }
                    else if currentChar == 1 && charB_surf == "surface10" { charB_surf = surf }
                }
            }
            else if tag == "\\c" || tag == "\\x" {
                // Clears the balloons: marked on the turn in progress, so the next turn starts on empty balloons
                if let last = turns.indices.last { turns[last].text += "[PAGE]" }
            }
            else if tag.hasPrefix("\\n") {
                // \n[half] / \n[percent]: a line break that moves down less (or more) than a line
                add(gapPercent(tag).map { "[GAP:\($0)]" } ?? "\n")
            }
            else if tag.hasPrefix("\\b"), let id = balloonID(tag) {
                // The speaker's balloon changes (\b[2] a bigger one, …); kept as a marker for the balloon drawn
                hidden.remove(currentChar)
                add("[BALLOON:\(id)]")
            }
            else if tag == "\\b[-1]" { hidden.insert(currentChar) }
            else if tag == "\\*" { choiceTimeout = 0 }
            else if tag.lowercased().hasPrefix("\\![set,choicetimeout,") {
                let value = tag.dropFirst("\\![set,choicetimeout,".count).dropLast().trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                if let ms = Double(value) { choiceTimeout = max(ms, 0) / 1000 }
            }
            else if tag.lowercased().hasPrefix("\\![quicksection") {
                // The long form of \_q: \![quicksection,true] / ,1 starts it, false / 0 ends it
                let value = tag.lowercased().dropFirst("\\![quicksection".count).trimmingCharacters(in: CharacterSet(charactersIn: ",]\" "))
                quick = value == "1" || value == "true"
            }
            else if tag.hasPrefix("\\f["), tag.hasSuffix("]") {
                // Font changes travel as markers the balloon draws (FontStyle); the tag's own text is kept as is
                add("[FONT:\(tag.dropFirst(3).dropLast())]")
            }
            else if let ms = waitMilliseconds(tag) {
                if !quick, ms > 0 { add("[WAIT:\(ms)]") }
            }
            else if tag == "\\_q" { quick.toggle() }
            else if tag.hasPrefix("\\_a[") {
                anchor = (tag, "")
            }
            else if tag == "\\_a" {
                // The words stay in the balloon; the link becomes a choice
                if let (open, words) = anchor, let choice = anchorChoice(open, words: words, keepArguments: keepChoiceArguments) {
                    choices.append(choice)
                }
                anchor = nil
            }
            else if let link = link(from: tag) {
                choices.append(link)
            }
            else if tag.hasPrefix("\\q"), let choice = keepChoiceArguments ? engineChoice(from: tag) : choice(from: tag) {
                choices.append(choice)
            }
            else if tag == "\\e" {
                lastLocation = range.location + range.length
                break
            }

            lastLocation = range.location + range.length
        }

        // Remaining text after last tag
        if lastLocation < nsString.length {
            add(nsString.substring(from: lastLocation))
        }

        turns = turns.map { GhostTurn(character: $0.character, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        var line = GhostConversation(turns: turns, charA_surface: charA_surf, charB_surface: charB_surf, choices: choices.isEmpty ? nil : choices)
        if !choices.isEmpty { line.choiceTimeout = choiceTimeout }
        return line
    }

    /// What a line shows, without the widget's markers ([SURF:], [PAGE], [SET:], [CALC:], [WAIT:], [FONT:],
    /// [BALLOON:], [GAP:]) and whitespace
    static func visibleText(_ text: String) -> String {
        text.replacingOccurrences(of: "\\[(?:SURF|SET|CALC|WAIT|FONT|BALLOON|GAP):[^\\]]*\\]|\\[PAGE\\]|\\s", with: "", options: .regularExpression)
    }

    /// `\n[half]` → 50, `\n[150]` → 150 (how far down the next line starts, in percent of a line); nil for a plain
    /// `\n` and anything unreadable
    static func gapPercent(_ tag: String) -> Int? {
        guard tag.hasPrefix("\\n["), tag.hasSuffix("]") else { return nil }
        let value = tag.dropFirst(3).dropLast().trimmingCharacters(in: .whitespaces).lowercased()
        if value == "half" { return 50 }
        guard let percent = Int(value), percent > 0 else { return nil }
        return min(percent, 300)
    }

    // MARK: Balloons

    /// `\b[n]`, `\bN` or `\b[n,--fallback=m]`: the balloon number asked for (the first one; a balloon without it
    /// shows its usual one). Nil for `\b[-1]` (hide), which the widget doesn't do, and anything else.
    static func balloonID(_ tag: String) -> Int? {
        let body = tag.hasPrefix("\\b[") ? String(tag.dropFirst(3).dropLast()) : String(tag.dropFirst(2))
        guard let id = Int(body.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) ?? ""), id >= 0 else { return nil }
        return id
    }

    static let balloonRegex = try! NSRegularExpression(pattern: "\\[BALLOON:(\\d+)\\]")

    /// The last balloon number a text asks for (nil if none), and the text without the markers
    static func balloon(in text: String) -> (id: Int?, text: String) {
        let ns = text as NSString
        let matches = balloonRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return (nil, text) }
        let id = Int(ns.substring(with: last.range(at: 1)))
        return (id, balloonRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: ""))
    }

    // MARK: Timing and links

    /// A wait tag's length: `\w1`–`\w9` (50 ms steps), `\_w[ms]`, and `\__w[ms]` (wait until that long after the
    /// script began, taken as a plain wait). Nil for other tags.
    static func waitMilliseconds(_ tag: String) -> Int? {
        if tag.count == 3, tag.hasPrefix("\\w"), let n = Int(tag.dropFirst(2)) { return n * 50 }
        for prefix in ["\\_w[", "\\__w["] where tag.hasPrefix(prefix) && tag.hasSuffix("]") {
            return Int(tag.dropFirst(prefix.count).dropLast()) ?? 0  // \__w[clear], \__w[animation,…]: no time
        }
        return nil
    }

    /// The total of a text's [WAIT:ms] markers in seconds, and the text without them
    static func waits(in text: String) -> (seconds: Double, text: String) {
        var total = 0
        var rest = text
        while let range = rest.range(of: "\\[WAIT:(\\d+)\\]", options: .regularExpression) {
            total += Int(rest[range].dropFirst(6).dropLast()) ?? 0
            rest.removeSubrange(range)
        }
        return (Double(total) / 1000, rest)
    }

    /// A page's text in beats, split at its long pauses ([WAIT:ms] markers of at least `beatPause` seconds): each
    /// beat's text so far (without the pause markers), what it adds (plain, for reading time) and the pause after it
    /// (short pauses added in, at most `maxPause` in all). One beat for a page without long pauses.
    static func beats(_ text: String, beatPause: TimeInterval, maxPause: TimeInterval) -> [(shown: String, added: String, wait: TimeInterval)] {
        let ns = text as NSString
        let markers = waitMarker.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var out = [(shown: String, added: String, wait: TimeInterval)]()
        var shown = "", added = "", wait = 0.0, budget = maxPause, last = 0
        for m in markers {
            let piece = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            shown += piece; added += piece
            last = m.range.location + m.range.length
            let seconds = min((Double(ns.substring(with: m.range(at: 1))) ?? 0) / 1000, budget)
            budget -= seconds
            wait += seconds
            // A beat ends here when there's something shown before it and more to come after it
            let rest = ns.substring(from: last)
            if wait >= beatPause, !SakuraScript.visibleText(added).isEmpty,
               !SakuraScript.visibleText(rest.replacingOccurrences(of: "\\[WAIT:\\d+\\]", with: "", options: .regularExpression)).isEmpty {
                out.append((shown, FontStyle.plain(added), wait))
                added = ""; wait = 0
            }
        }
        let tail = ns.substring(from: last)
        shown += tail; added += tail
        out.append((shown, FontStyle.plain(added), wait))
        return out
    }
    private static let waitMarker = try! NSRegularExpression(pattern: "\\[WAIT:(\\d+)\\]")

    /// Whether a choice opens a web page (its id is the address) rather than asking the ghost
    static func isLink(_ choice: GhostChoice) -> Bool {
        choice.id.hasPrefix("https://") || choice.id.hasPrefix("http://")
    }

    /// `\j[URL]` and `\![open,browser,URL]` as a choice that opens the page. A widget can't open pages on its own,
    /// so the ghost's link waits for a tap.
    static func link(from tag: String) -> GhostChoice? {
        let address: String
        if tag.hasPrefix("\\j[") { address = String(tag.dropFirst(3).dropLast()) }
        else if tag.lowercased().hasPrefix("\\![open,browser,") { address = String(tag.dropFirst(16).dropLast()) }
        else { return nil }
        let url = address.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).components(separatedBy: ",")[0]
        guard url.hasPrefix("https://") || url.hasPrefix("http://"), let host = URL(string: url)?.host else { return nil }
        return GhostChoice(label: "🔗 " + host.replacingOccurrences(of: "www.", with: ""), id: url)
    }

    /// Marks an engine choice made from an anchor (`\_a`), whose answer comes from OnAnchorSelect
    static let anchorPrefix = "\u{2}"

    /// An anchor (`\_a[id,…]words\_a`) as a choice labelled with its words. An anchor whose id is a web address
    /// opens it.
    static func anchorChoice(_ tag: String, words: String, keepArguments: Bool) -> GhostChoice? {
        let label = visibleText(words).isEmpty ? "" : words.replacingOccurrences(of: "\\[[A-Z]+:[^\\]]*\\]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = String(tag.dropFirst(4).dropLast()).replacingOccurrences(of: "\"", with: "")
            .split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !label.isEmpty, let id = parts.first, !id.isEmpty else { return nil }
        if id.hasPrefix("http://") || id.hasPrefix("https://") { return GhostChoice(label: "🔗 " + label, id: id) }
        guard keepArguments else { return GhostChoice(label: label, id: id) }
        return GhostChoice(label: label, id: anchorPrefix + ([label] + parts).joined(separator: choiceSeparator))
    }

    static let oldChoiceRegex = try! NSRegularExpression(pattern: "^\\\\q\\d+\\[([^\\]]*)\\]\\[([^\\]]*)\\]$")

    /// A choice tag's parts: \q[label,id,...] (quotes removed) or the older \qN[id][label], as [label, id, ...]
    static func choiceParts(from tag: String) -> [String] {
        let ns = tag as NSString
        if let m = oldChoiceRegex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) {
            return [ns.substring(with: m.range(at: 2)), ns.substring(with: m.range(at: 1))]
        }
        guard let open = tag.firstIndex(of: "["), let close = tag.lastIndex(of: "]"), open < close else { return [] }
        return tag[tag.index(after: open)..<close].replacingOccurrences(of: "\"", with: "")
            .split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// A choice tag: \q[label,id] (either part may be quoted, extra arguments are ignored) or the older \qN[id][label]
    static func choice(from tag: String) -> GhostChoice? {
        let parts = choiceParts(from: tag)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return GhostChoice(label: parts[0], id: parts[1])
    }

    // MARK: Engine output

    /// Separates the parts of an engine choice's id
    static let choiceSeparator = "\u{1}"

    /// A choice from engine output. Its id is the label, the id and any extra arguments joined by `choiceSeparator`:
    /// the engine is told all of them when it's picked (GhostEngineSession.choose).
    static func engineChoice(from tag: String) -> GhostChoice? {
        let parts = choiceParts(from: tag)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return GhostChoice(label: parts[0], id: parts.joined(separator: choiceSeparator))
    }

    /// An engine script made ready for `conversation`: `\_u[0x2764]` becomes its character, and menu items written as
    /// `\__q[id,...]label\__q` become ordinary choices
    static func prepareEngineScript(_ script: String) -> String {
        var s = script
        let ns = { (t: String) in NSRange(location: 0, length: (t as NSString).length) }
        let unicode = try! NSRegularExpression(pattern: "\\\\_u\\[0[xX]([0-9a-fA-F]{1,6})\\]")
        for m in unicode.matches(in: s, range: ns(s)).reversed() {
            let hex = (s as NSString).substring(with: m.range(at: 1))
            let char = UInt32(hex, radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            s = (s as NSString).replacingCharacters(in: m.range, with: char)
        }
        let menuItem = try! NSRegularExpression(pattern: "\\\\__q\\[([^\\]]*)\\](.*?)\\\\__q")
        for m in menuItem.matches(in: s, range: ns(s)).reversed() {
            let id = (s as NSString).substring(with: m.range(at: 1))
            // The label without its own tags (a label may hold \_w[] and the like)
            let label = tagRegex.stringByReplacingMatches(in: (s as NSString).substring(with: m.range(at: 2)), range: ns((s as NSString).substring(with: m.range(at: 2))), withTemplate: "")
                .replacingOccurrences(of: ",", with: " ").replacingOccurrences(of: "]", with: " ")
            s = (s as NSString).replacingCharacters(in: m.range, with: "\\q[\(label),\(id)]")
        }
        return s
    }
}

// MARK: Fonts

/// The text style a script's `\f[...]` tags set, as the balloon draws it: bold, italic, underline, strike-through,
/// colour, size, and (on the stage) alignment. In a line each change is a `[FONT:…]` marker holding the tag's
/// arguments; fonts by name, sub/superscript and the cursor/anchor styles are left out.
struct FontStyle: Equatable {
    var bold = false, italic = false, underline = false, strike = false
    /// "#RRGGBB", or nil for the balloon's own colour
    var color: String?
    /// Size relative to the balloon's, or nil for its own
    var scale: Double?
    /// "center" or "right" (\f[align,…]); nil is the left. Each line is laid out by the style it starts with.
    var align: String?
    /// The font asked for (\f[name,…]), as one iOS has (`fontName`); nil for the balloon's
    var face: String?
    /// 1 raised (\f[sup,true]), -1 lowered (\f[sub,true]), 0 on the line
    var position = 0

    /// SSP's balloon font height, which `\f[height,n]` is measured against
    static let baseHeight = 12.0

    static let markerRegex = try! NSRegularExpression(pattern: "\\[FONT:([^\\]]*)\\]")
    /// Font changes and gaps ([GAP:%], SakuraScript `\n[half]`): what `runs` reads
    static let runMarkerRegex = try! NSRegularExpression(pattern: "\\[(FONT|GAP):([^\\]]*)\\]")

    /// The style after one `\f[...]`'s arguments
    mutating func apply(_ arguments: String) {
        let args = arguments.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\"", with: "") }
        guard let name = args.first?.lowercased() else { return }
        let value = args.count > 1 ? args[1].lowercased() : ""
        let on = value == "1" || value == "true"
        switch name {
        case "default": self = FontStyle()
        case "bold": bold = on
        case "italic": italic = on
        case "underline": underline = on
        case "strike": strike = on
        case "color": color = Self.color(Array(args.dropFirst()))
        case "height": scale = Self.scale(value)
        case "align": align = value == "center" || value == "right" ? value : nil
        case "name", "face": face = Self.fontName(Array(args.dropFirst()))
        case "sup": position = on ? 1 : (position == 1 ? 0 : position)
        case "sub": position = on ? -1 : (position == -1 ? 0 : position)
        case "set":  // our own: a whole style at once (`marker`), b,i,u,s,colour,scale,align,face,position
            guard args.count >= 7 else { return }
            bold = args[1] == "1"; italic = args[2] == "1"; underline = args[3] == "1"; strike = args[4] == "1"
            color = args[5].isEmpty ? nil : args[5]; scale = Double(args[6])
            align = args.count > 7 && !args[7].isEmpty ? args[7] : nil
            face = args.count > 8 && !args[8].isEmpty ? args[8] : nil
            position = args.count > 9 ? Int(args[9]) ?? 0 : 0
        default: break
        }
    }

    /// This style as one marker, to start a page that continues a styled text
    var marker: String {
        let flags = [bold, italic, underline, strike].map { $0 ? "1" : "0" }.joined(separator: ",")
        return "[FONT:set,\(flags),\(color ?? ""),\(scale.map { String($0) } ?? ""),\(align ?? ""),\(face ?? ""),\(position)]"
    }

    /// The first of `\f[name,…]`'s fonts that iOS has, or its nearest one: Windows' Japanese and common fonts are
    /// mapped to iOS's. `default` (or nothing known) is the balloon's font.
    static func fontName(_ names: [String]) -> String? {
        let known: [String: String] = [
            "ms gothic": "Hiragino Sans", "ｍｓ ゴシック": "Hiragino Sans", "ms pgothic": "Hiragino Sans", "ｍｓ ｐゴシック": "Hiragino Sans",
            "ms ui gothic": "Hiragino Sans", "meiryo": "Hiragino Sans", "メイリオ": "Hiragino Sans", "meiryo ui": "Hiragino Sans",
            "yu gothic": "Hiragino Sans", "游ゴシック": "Hiragino Sans", "yu gothic ui": "Hiragino Sans",
            "ms mincho": "Hiragino Mincho ProN", "ｍｓ 明朝": "Hiragino Mincho ProN", "ms pmincho": "Hiragino Mincho ProN",
            "ｍｓ ｐ明朝": "Hiragino Mincho ProN", "yu mincho": "Hiragino Mincho ProN", "游明朝": "Hiragino Mincho ProN",
            "arial": "Arial", "helvetica": "Helvetica", "verdana": "Verdana", "tahoma": "Verdana", "trebuchet ms": "Trebuchet MS",
            "georgia": "Georgia", "times new roman": "Times New Roman", "times": "Times New Roman", "palatino linotype": "Palatino",
            "courier new": "Courier New", "courier": "Courier New", "consolas": "Menlo", "lucida console": "Menlo",
            "comic sans ms": "Chalkboard SE", "impact": "Impact", "papyrus": "Papyrus", "segoe ui": "", "default": ""]
        for name in names.map({ $0.trimmingCharacters(in: .whitespaces) }) where !name.isEmpty {
            if let mapped = known[name.lowercased()] { return mapped.isEmpty ? nil : mapped }
        }
        return nil
    }

    /// `\f[color,r,g,b]`, `\f[color,#rrggbb]` or a colour name; `default` is the balloon's, `disable` grey
    static func color(_ args: [String]) -> String? {
        guard let first = args.first?.lowercased() else { return nil }
        if args.count >= 3, let r = Int(args[0]), let g = Int(args[1]), let b = Int(args[2]) {
            return String(format: "#%02X%02X%02X", min(max(r, 0), 255), min(max(g, 0), 255), min(max(b, 0), 255))
        }
        if first.hasPrefix("#"), first.count == 7, Int(first.dropFirst(), radix: 16) != nil { return first.uppercased() }
        let names = ["black": "#000000", "white": "#FFFFFF", "red": "#FF0000", "green": "#008000", "blue": "#0000FF",
                     "yellow": "#FFFF00", "orange": "#FFA500", "purple": "#800080", "pink": "#FFC0CB", "gray": "#808080",
                     "grey": "#808080", "brown": "#A52A2A", "navy": "#000080", "cyan": "#00FFFF", "magenta": "#FF00FF",
                     "lime": "#00FF00", "maroon": "#800000", "olive": "#808000", "teal": "#008080", "silver": "#C0C0C0",
                     "disable": "#808080"]
        return names[first]
    }

    /// `\f[height,n]` (n of SSP's 12), `+n` / `-n` from it, or `n%`; nil for `default`
    static func scale(_ value: String) -> Double? {
        let ratio: Double?
        if value.hasSuffix("%") { ratio = Double(value.dropLast()).map { $0 / 100 } }
        else if value.hasPrefix("+") || value.hasPrefix("-") { ratio = Double(value).map { (baseHeight + $0) / baseHeight } }
        else { ratio = Double(value).map { $0 / baseHeight } }
        return ratio.map { min(max($0, 0.5), 2.5) }
    }

    /// A text split into runs of one style each, markers removed, starting from `style`. A gap is a run of one line
    /// break at that percentage of the size: the empty line it ends is that much shorter.
    static func runs(_ text: String, from style: FontStyle = FontStyle()) -> [(text: String, style: FontStyle)] {
        let ns = text as NSString
        var runs = [(text: String, style: FontStyle)]()
        var style = style
        var last = 0
        for m in runMarkerRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { runs.append((ns.substring(with: NSRange(location: last, length: m.range.location - last)), style)) }
            let value = ns.substring(with: m.range(at: 2))
            if ns.substring(with: m.range(at: 1)) == "GAP" {
                var gap = style
                gap.scale = (style.scale ?? 1) * Double(Int(value) ?? 100) / 100
                runs.append(("\n", gap))
            } else {
                style.apply(value)
            }
            last = m.range.location + m.range.length
        }
        if last < ns.length { runs.append((ns.substring(from: last), style)) }
        return runs
    }

    /// The style in force at the end of `text`
    static func after(_ text: String, from style: FontStyle = FontStyle()) -> FontStyle {
        var style = style
        let ns = text as NSString
        for m in markerRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) { style.apply(ns.substring(with: m.range(at: 1))) }
        return style
    }

    /// The text without its font markers, gaps as plain line breaks
    static func plain(_ text: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return markerRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            .replacingOccurrences(of: "\\[GAP:\\d+\\]", with: "\n", options: .regularExpression)
    }
}
