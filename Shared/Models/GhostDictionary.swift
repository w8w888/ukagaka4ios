import Foundation

/// A ghost's dictionary entries (Kawari-style `name : value, value, ...`), saved by GhostImporter as dictionary.json.
/// Dialogue lines keep `${entry}` references and `$(? a b c)` random picks; `expand` fills them in when a line is
/// shown, so the same line comes out differently each time, as it would in the original baseware.
struct GhostDictionary {
    var entries: [String: [String]] = [:]
    /// The ghost these entries belong to (so %friendname picks one of the others)
    var ghostName = ""
    /// Words from what the ghost remembers (GhostMemory.words): ${memory.days}, ... Looked up before the ghost's own entries.
    var memory: [String: String] = [:]
    /// The ghost's own variables (GhostMemory.variables), read before its entries as Kawari does. Lines change them
    /// with [SET:]/[CALC:] markers when played (`play`).
    var variables: [String: String] = [:]

    /// - Parameter original: load the ghost's own dictionary even when English is applied (the translator reads it);
    ///   otherwise the English word bank (dictionary.en.json) is used when English is applied and it exists.
    static func load(ghostName: String, groupURL: URL?, original: Bool = false) -> GhostDictionary {
        let dir = groupURL?.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))")
        guard let dir = dir,
              let data = try? Data(contentsOf: original ? dir.appendingPathComponent("dictionary.json") : localizedFile("dictionary.json", in: dir)),
              let entries = try? JSONDecoder().decode([String: [String]].self, from: data) else { return GhostDictionary(ghostName: GhostFactory.normalize(ghostName)) }
        return GhostDictionary(entries: entries, ghostName: GhostFactory.normalize(ghostName))
    }

    /// - Parameters:
    ///   - userName: overrides the ghost's own `username` entry when not empty. Passing "%username" keeps the
    ///     token in the text (used when translating, so the real name can be filled in afterwards).
    ///   - random: false picks the first value of everything, so the settings preview doesn't change on every redraw.
    ///   - date: the time %hour, %minute, ... refer to.
    func expand(_ conversation: GhostConversation, userName: String, random: Bool = true, date: Date = Date()) -> GhostConversation {
        var copy = self
        return copy.play(conversation, userName: userName, random: random, date: date)
    }

    /// `expand`, also keeping what the line does to the ghost's variables: its [SET:]/[CALC:] markers are carried out
    /// in speaking order (so a ${name} after one reads the new value), and `variables` ends up as the line left them.
    mutating func play(_ conversation: GhostConversation, userName: String, random: Bool = true, date: Date = Date()) -> GhostConversation {
        // One history for the whole line, in speaking order, so ${0} in B's reply can refer to a word A just said
        var history = [String]()
        return conversation.mapTexts { text in
            run(text, userName: userName, random: random, date: date, history: &history)
        }
    }

    /// - Parameter keepMarkers: leave [SET:]/[CALC:] markers in the text as they are, instead of carrying them out
    ///   (the translator, which only fills a line in)
    func expand(_ text: String, userName: String, random: Bool = true, date: Date = Date(), keepMarkers: Bool = false) -> String {
        var copy = self
        var history = [String]()
        return copy.run(text, userName: userName, random: random, date: date, keepMarkers: keepMarkers, history: &history)
    }

    /// [SET:name=value] sets a variable; [CALC:name=expression] sets it to the sum, difference, ... (see `calculate`).
    /// Both values may contain ${name} fill-ins.
    static let variableMarker = try! NSRegularExpression(pattern: "\\[(SET|CALC):([^=\\]]+)=([^\\]]*)\\]")

    /// Fills in the text between markers, carrying out each marker where it stands
    private mutating func run(_ text: String, userName: String, random: Bool, date: Date, keepMarkers: Bool = false, history: inout [String]) -> String {
        func fill(_ s: String, _ history: inout [String]) -> String {
            replacedAfter(fillEnvironmentVariables(expand(s, userName: userName, random: random, depth: 0, history: &history), userName: userName, random: random, date: date))
        }
        guard text.contains("[SET:") || text.contains("[CALC:") else { return fill(text, &history) }
        let ns = text as NSString
        var out = "", last = 0
        for m in Self.variableMarker.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += fill(ns.substring(with: NSRange(location: last, length: m.range.location - last)), &history)
            last = m.range.location + m.range.length
            if keepMarkers { out += ns.substring(with: m.range); continue }
            // A value's own words aren't part of what the line says, so they get their own history
            var own = [String]()
            let name = ns.substring(with: m.range(at: 2)), value = fill(ns.substring(with: m.range(at: 3)), &own)
            if ns.substring(with: m.range(at: 1)) == "SET" {
                variables[name] = value
            } else if let result = Self.calculate(value) {
                variables[name] = result
            }
        }
        return out + fill(ns.substring(from: last), &history)
    }

    /// Whether the line's conditions (`when`) hold now, with the ghost's variables as they are
    func holds(_ line: GhostConversation, date: Date = Date()) -> Bool {
        (line.when ?? []).allSatisfy { condition in
            let lhs = expand(condition.lhs, userName: "", random: false, date: date).trimmingCharacters(in: .whitespaces)
            let rhs = expand(condition.rhs, userName: "", random: false, date: date).trimmingCharacters(in: .whitespaces)
            return Self.compare(lhs, condition.op, rhs)
        }
    }

    static func compare(_ lhs: String, _ op: String, _ rhs: String) -> Bool {
        if op == "true" || op == "false" {
            let truthy = !(lhs.isEmpty || lhs == "0" || lhs.lowercased() == "false")
            return truthy == (op == "true")
        }
        // Numbers compare as numbers (an unset variable, empty, counts as 0 against a number); anything else as text
        let a = number(lhs) ?? (lhs.isEmpty ? 0 : nil), b = number(rhs) ?? (rhs.isEmpty ? 0 : nil)
        if let a, let b, number(lhs) != nil || number(rhs) != nil {
            switch op {
            case "==": return a == b
            case "!=": return a != b
            case "<": return a < b
            case ">": return a > b
            case "<=": return a <= b
            case ">=": return a >= b
            default: return false
            }
        }
        switch op {
        case "==": return lhs == rhs
        case "!=": return lhs != rhs
        case "<": return lhs < rhs
        case ">": return lhs > rhs
        case "<=": return lhs <= rhs
        case ">=": return lhs >= rhs
        default: return false
        }
    }

    /// Full-width digits and signs (Satori writes ５, －, ＋) as ASCII
    static func halfWidth(_ s: String) -> String {
        let map: [Character: String] = ["＋": "+", "－": "-", "−": "-", "＊": "*", "×": "*", "／": "/", "÷": "/", "％": "%", "．": ".", "　": " "]
        return String(s.flatMap { ch -> String in
            if ("０"..."９").contains(ch), let v = ch.wholeNumberValue { return String(v) }
            return map[ch] ?? String(ch)
        })
    }

    static func number(_ s: String) -> Double? { Double(halfWidth(s).trimmingCharacters(in: .whitespaces)) }

    /// Arithmetic as Kawari's expr and Satori's ＝ do it: + - * / % on numbers, * / % first, left to right.
    /// An empty operand (an unset variable) counts as 0. nil if it isn't arithmetic.
    static func calculate(_ expression: String) -> String? {
        var tokens = [String]()
        var number = ""
        for ch in halfWidth(expression) where !ch.isWhitespace {
            if ch.isASCII && (ch.isNumber || ch == ".") { number.append(ch); continue }
            guard "+-*/%".contains(ch) else { return nil }
            tokens.append(number); number = ""
            tokens.append(String(ch))
        }
        tokens.append(number)
        // tokens alternate operand, operator, operand, ...; an empty operand is 0 (so "-3" is 0 - 3)
        var values = [Double](), ops = [Character]()
        for (i, token) in tokens.enumerated() {
            if i % 2 == 1 { ops.append(Character(token)); continue }
            guard let v = token.isEmpty ? 0 : Double(token) else { return nil }
            values.append(v)
        }
        // * / % first
        var sums = [values[0]], signs = [Character]()
        for (op, v) in zip(ops, values.dropFirst()) {
            switch op {
            case "*": sums[sums.count - 1] *= v
            case "/": guard v != 0 else { return nil }; sums[sums.count - 1] /= v
            case "%": guard v != 0 else { return nil }; sums[sums.count - 1] = sums[sums.count - 1].truncatingRemainder(dividingBy: v)
            default: signs.append(op); sums.append(v)
            }
        }
        var result = sums[0]
        for (op, v) in zip(signs, sums.dropFirst()) { result = op == "+" ? result + v : result - v }
        guard result.isFinite else { return nil }
        // Kawari and Satori count in whole numbers
        return result == result.rounded() && abs(result) < 1e15 ? String(Int(result)) : String(result)
    }

    private static let environmentVariable = try! NSRegularExpression(pattern: "%(selfname2|selfname|keroname|username|friendname|year|month|day|hour|minute|second)")

    /// SakuraScript's own %variables (%selfname, %keroname, %username, %hour, ...), which desktop baseware fills in
    /// when a line is spoken. Dates/times use the moment the line is prepared, which for the widget is when its
    /// 3-topic round is built, so they can be a few minutes behind by the time the line shows.
    private func fillEnvironmentVariables(_ text: String, userName: String, random: Bool, date: Date) -> String {
        guard text.contains("%") else { return text }
        let now = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func name(_ entry: String) -> String { entries[entry]?.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) ?? "" }
        return Self.replace(Self.environmentVariable, in: text) { variable in
            switch variable {
            case "selfname", "selfname2": return name("sakuraname")
            case "keroname": return name("keroname")
            case "username": return !userName.isEmpty ? userName : (entries["username"] != nil ? name("username") : Self.defaultUserName)
            case "friendname": return friendName(random: random)
            case "year": return String(now.year ?? 0)
            case "month": return String(now.month ?? 0)
            case "day": return String(now.day ?? 0)
            case "hour": return String(now.hour ?? 0)
            case "minute": return String(now.minute ?? 0)
            case "second": return String(now.second ?? 0)
            default: return ""
            }
        }
    }

    /// %friendname: on the desktop, another ghost running alongside this one. Here it's one of the other installed
    /// ghosts, so ghosts can still talk about their friends.
    private func friendName(random: Bool) -> String {
        let others = GhostFactory.installedGhostNames().filter { $0 != ghostName }
        return (random ? others.randomElement() : others.first) ?? (Self.dialogueLanguage == "en" ? "a friend" : "友達")
    }

    private static let wordRef = try! NSRegularExpression(pattern: "\\$\\{([^${}()]*)\\}")
    private static let randomPick = try! NSRegularExpression(pattern: "\\$\\(\\?\\s+([^$(){}]*)\\)")
    /// $(randrange a b): a number from a to b (Satori's （乱数a～b）); $(rand n): from 0 to n - 1 (Kawari)
    private static let randomNumber = try! NSRegularExpression(pattern: "\\$\\(rand(?:range)?\\s+(-?\\d+)(?:\\s+(-?\\d+))?\\s*\\)")
    private static let tag = try! NSRegularExpression(pattern: "\\\\(?:_{1,2}[a-zA-Z+]|[!&]|[a-zA-Z0-9*+\\-])(?:\\[[^\\]]*\\])?|\\\\")

    private func expand(_ text: String, userName: String, random: Bool, depth: Int, history: inout [String]) -> String {
        guard text.contains("$") else { return text }
        var s = text
        // Repeat so references produced by an expansion are filled in too (innermost first)
        for _ in 0..<8 {
            let before = s
            s = Self.replace(Self.randomPick, in: s) { args in
                let options = Self.pickOptions(args)
                return (random ? options.randomElement() : options.first) ?? ""
            }
            s = Self.replaceNumbers(in: s, random: random)
            s = Self.replace(Self.wordRef, in: s) { name in
                // ${0}, ${1}, ${-1}: Kawari back-references to words already chosen in this line
                if let n = Int(name) {
                    let i = n < 0 ? history.count + n : n
                    return history.indices.contains(i) ? history[i] : ""
                }
                let word = self.word(name, userName: userName, random: random, depth: depth, history: &history)
                // "§pick.N" entries stand in for translated $(? ...) picks, which aren't part of the history
                if !name.hasPrefix(Self.pickPrefix) { history.append(word) }
                return word
            }
            if s == before { break }
        }
        return s
    }

    /// Satori's replace_after.txt, kept as an entry of "before<tab>after" values: applied to a line once it's filled in
    static let replaceAfterEntry = "§replace_after"

    /// A talk to come back to later (Satori's ＄次から（n）回目のトーク): the variable `followUpPrefix` + the block's name
    /// holds how many talks from now, and the block's lines are the event `followUpEvent` + its name
    static let followUpPrefix = "§later."
    static let followUpEvent = "later."

    /// One talk is about to be picked: each talk waiting comes a talk nearer, and the name of the one whose turn it is
    /// (if any) is returned and forgotten. Two due at once: the other waits for the next talk.
    static func dueFollowUp(_ variables: inout [String: String]) -> String? {
        var due: String?
        for key in variables.keys.sorted() where key.hasPrefix(followUpPrefix) {
            let left = Int(halfWidth(variables[key] ?? "").trimmingCharacters(in: .whitespaces)) ?? 1
            if left <= 1, due == nil {
                due = String(key.dropFirst(followUpPrefix.count))
                variables[key] = nil
            } else {
                variables[key] = String(max(left - 1, 1))
            }
        }
        return due
    }

    /// The line with the ghost's replace_after replacements made
    func replacedAfter(_ text: String) -> String {
        guard let pairs = entries[Self.replaceAfterEntry] else { return text }
        var s = text
        for pair in pairs {
            let parts = pair.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if parts.count == 2, !parts[0].isEmpty { s = s.replacingOccurrences(of: parts[0], with: parts[1]) }
        }
        return s
    }

    /// Fills in $(randrange a b) and $(rand n); not `random`, the lowest number
    static func replaceNumbers(in text: String, random: Bool) -> String {
        guard text.contains("$(rand") else { return text }
        let ns = text as NSString
        var out = "", last = 0
        for m in randomNumber.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            last = m.range.location + m.range.length
            let first = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let range = m.range(at: 2).location == NSNotFound
                ? 0...max(first - 1, 0)
                : min(first, Int(ns.substring(with: m.range(at: 2))) ?? first)...max(first, Int(ns.substring(with: m.range(at: 2))) ?? first)
            out += String(random ? Int.random(in: range) : range.lowerBound)
        }
        return out + ns.substring(from: last)
    }

    /// What the ghost calls the user: "Your Name in English" when this ghost's lines are shown in English and one is set,
    /// else "Your Name" (empty = the ghost's own default).
    static func userName(ghostName: String, groupURL: URL?) -> String {
        let defaults = GhostFactory.sharedDefaults
        let name = defaults?.string(forKey: "userName") ?? ""
        let english = (defaults?.string(forKey: "userNameEnglish") ?? "").trimmingCharacters(in: .whitespaces)
        guard !english.isEmpty, dialogueLanguage == "en", let g = groupURL,
              FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))/dialogues.en.json").path)
        else { return name }
        return english
    }

    /// What a ghost calls the user when neither the user nor the ghost has set a name
    static var defaultUserName: String { dialogueLanguage == "en" ? "you" : "あなた" }

    /// Entry-name prefix the translator uses for $(? ...) picks turned into word lists
    static let pickPrefix = "§pick."

    private func word(_ name: String, userName: String, random: Bool, depth: Int, history: inout [String]) -> String {
        if name == "username" && !userName.isEmpty { return userName }
        if name == "username" && entries["username"] == nil { return Self.defaultUserName }
        if let remembered = memory[name] { return remembered }
        if let value = variables[name] { return value }
        guard depth < 4, let values = entries[name], let picked = random ? values.randomElement() : values.first else { return "" }
        return clean(picked, userName: userName, random: random, depth: depth)
    }

    /// Every value of an entry as it would be inserted (nested references filled in once, tags and commands removed);
    /// the translator builds the English word bank from these.
    /// - Parameter userName: what ${username} inside a value becomes (the translator's stand-in name)
    func insertableValues(of name: String, userName: String = "%username") -> [String] {
        // random: false so every run yields the same words (the translator's cache matches them across runs)
        (entries[name] ?? []).map { clean($0, userName: userName, random: false, depth: 0) }
    }

    private func clean(_ value: String, userName: String, random: Bool, depth: Int) -> String {
        var v = value.trimmingCharacters(in: .whitespaces)
        // Kawari string literals are quoted
        if v.count >= 2 && v.hasPrefix("\"") && v.hasSuffix("\"") { v = String(v.dropFirst().dropLast()) }
        var inner = [String]()
        v = expand(v, userName: userName, random: random, depth: depth + 1, history: &inner)
        // A word is inserted into the middle of a line, so drop any script commands and SakuraScript tags it carries
        v = Self.stripCommands(v)
        return Self.tag.stringByReplacingMatches(in: v, range: NSRange(location: 0, length: (v as NSString).length), withTemplate: "")
    }

    /// The options of a $(? a b c) pick: separated by whitespace, except inside quotes ("two words" is one option);
    /// the quotes themselves are removed.
    static func pickOptions(_ args: String) -> [String] {
        var options = [String](), current = "", quoted = false
        for ch in args {
            if ch == "\"" { quoted.toggle(); continue }
            if ch.isWhitespace && !quoted {
                if !current.isEmpty { options.append(current); current = "" }
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty { options.append(current) }
        return options
    }

    /// Removes Kawari script commands — $(...), $[...] and any ${...} still left — matching nested commands and
    /// skipping quoted text inside them (Mayura's scripts contain things like ")" in quotes, which a regex can't handle).
    static func stripCommands(_ text: String) -> String {
        guard text.contains("$") else { return text }
        let chars = Array(text)
        let closers: [Character: Character] = ["(": ")", "[": "]", "{": "}"]
        var out = ""
        var i = 0
        while i < chars.count {
            if chars[i] == "$", i + 1 < chars.count, let close = closers[chars[i + 1]] {
                // In Kawari only "$(" opens a nested command; a bare "(" is ordinary text, and a ")" meant as text
                // is quoted (")"). So count "$" + opener as opening, and any unquoted closer as closing.
                let open = chars[i + 1]
                var depth = 1, quoted = false, j = i + 2
                while j < chars.count {
                    let c = chars[j]
                    if c == "\"" { quoted.toggle() }
                    else if !quoted && c == "$" && j + 1 < chars.count && chars[j + 1] == open { depth += 1; j += 2; continue }
                    else if !quoted && c == close { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                // Unclosed: drop just the "$(" so the rest of the line survives
                i = j < chars.count ? j + 1 : i + 2
                continue
            }
            out.append(chars[i])
            i += 1
        }
        return out
    }

    /// Event lines saved by the importer, keyed by event:
    ///   events.json: "hour.HH" (time signal, spoken on the hour), "greeting.HH" (when a conversation starts in that hour),
    ///                "date.MMDD" (when a conversation starts on that date; used instead of greeting.HH)
    ///   touch.json:  "touch.C.part" (Character C tapped on a hit region named part), "touch.C" (anywhere on Character C)
    static func loadEvents(_ file: String, ghostName: String, groupURL: URL?) -> [String: [GhostConversation]] {
        guard let g = groupURL,
              let data = try? Data(contentsOf: localizedFile(file, in: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))"))),
              let events = try? JSONDecoder().decode([String: [GhostConversation]].self, from: data) else { return [:] }
        return events
    }

    /// Dialogue language applied in the app: "original" or "en" (lines translated ahead of time by GhostTranslator).
    static var dialogueLanguage: String {
        GhostFactory.sharedDefaults?.string(forKey: "dialogueLanguage") ?? "original"
    }

    /// The translated copy of a ghost file ("dialogues.json" -> "dialogues.en.json") when English is applied and the
    /// ghost has been translated; otherwise the original file.
    static func localizedFile(_ file: String, in dir: URL) -> URL {
        let original = dir.appendingPathComponent(file)
        guard dialogueLanguage == "en" else { return original }
        let translated = dir.appendingPathComponent((file as NSString).deletingPathExtension + ".en.json")
        return FileManager.default.fileExists(atPath: translated.path) ? translated : original
    }

    /// A shell's hit regions per surface, from its surfaces.txt collision lines (saved as collisions.json).
    static func loadHitRegions(ghostName: String, shell: String, groupURL: URL?) -> [String: [HitRegion]] {
        guard let g = groupURL,
              let data = try? Data(contentsOf: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))/shells/\(shell)/collisions.json")),
              let regions = try? JSONDecoder().decode([String: [HitRegion]].self, from: data) else { return [:] }
        return regions
    }

    /// Replaces each match, left to right, with `transform(capture group 1)`.
    private static func replace(_ regex: NSRegularExpression, in s: String, _ transform: (String) -> String) -> String {
        let ns = s as NSString
        let matches = regex.matches(in: s, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return s }
        var out = ""
        var last = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += transform(ns.substring(with: m.range(at: 1)))
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}

/// A named rectangle on a surface image, in the image's pixels (surfaces.txt: collisionN,left,top,right,bottom,part).
struct HitRegion: Codable, Hashable {
    let left: Int, top: Int, right: Int, bottom: Int
    let part: String
}
