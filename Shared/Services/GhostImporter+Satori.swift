import Foundation

/// Satori dictionaries, turned into the same scripts and word lists the Kawari reader produces.
extension GhostImporter {
    /// Satori dictionaries: "＊" starts a random talk ("＊name" a named block, e.g. a punchline), "＠name" a word list.
    /// In a talk, "：" at the start of a line switches speaker (the first one gives the line to Character A), "（12）"
    /// changes expression, "（name）" inserts a word or variable, "＄name<tab>value" sets a variable, and "＞name"
    /// continues with that named block. Each talk becomes SakuraScript with ${name} fill-ins, so it goes through the
    /// same parsing, word filling and translation as Kawari ghosts.
    func convertSatori(_ texts: [String]) -> (scripts: [String], words: [String: [String]], events: [String: [String]], targets: [String: [String]]) {
        enum Section { case none, talk, named(String), words(String) }
        var talks = [[String]](), named = [String: [[String]]](), words = [String: [String]]()
        var section = Section.none, current = [String]()
        func flush() {
            switch section {
            case .talk: talks.append(current)
            case .named(let name): named[name, default: []].append(current)
            case .words(let name):
                let list = current.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(Self.satoriFillIns)
                words[name, default: []].append(contentsOf: list)
            case .none: break
            }
            current = []
        }
        for text in texts {
            for line in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") {
                if line.hasPrefix("＊") || line.hasPrefix("*") {
                    flush()
                    // ＊name<tab>condition: the block plays only when its condition holds (a talk, with no name)
                    let header = String(line.dropFirst()).split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                    let name = (header.first ?? "").trimmingCharacters(in: .whitespaces)
                    section = name.isEmpty ? .talk : .named(name)
                    if header.count > 1, !header[1].trimmingCharacters(in: .whitespaces).isEmpty {
                        // Kept as a jump line, so it's tested as jumps are (followJumps); untestable: never plays
                        current.append(Self.headerConditionPrefix + header[1])
                    }
                } else if line.hasPrefix("＠") || line.hasPrefix("@") {
                    flush()
                    section = .words(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                } else if !(line.hasPrefix("＃") || line.hasPrefix("#")) {
                    current.append(line)
                }
            }
            flush()
            section = .none
        }

        var scripts = [String]()
        for talk in talks {
            // A talk with a condition on its header: its versions need it to hold too
            guard let (talk, header) = headerCondition(talk) else { continue }
            // A talk that jumps to a named block (typically a choice of punchlines): one version per target, up to 4,
            // and per condition on the jump (see followJumps)
            for version in followJumps(talk, named: named, hour: nil, maxTargets: 4) where !Self.contradicts(header + version.when) {
                scripts.append(Self.withConditions(satoriScript(version.lines), header + version.when))
            }
        }
        let events = satoriEvents(named)
        return (scripts, words, events.events, events.targets)
    }

    /// Event scripts from Satori's named blocks, keyed like the Kawari ones (see buildTimeEvents / buildTouchReactions):
    ///   {C}{Part}つつかれ / {C}{Part}なでられ (poked / stroked) -> "touch.C.part"; {C}つつかれ -> "touch.C"
    ///   OnBoot -> "greeting.HH"; OnFirstBoot -> "firstboot"; ユーザ誕生日… -> "birthday"
    /// A block that jumps on (＞target<tab>condition) is followed as Satori would (see followJumps): the hour is decided
    /// for greetings, and conditions on the ghost's variables become versions the widget picks from when it plays.
    /// `targets` has every named block's scripts, for choices (＿label<tab>target) to lead to.
    func satoriEvents(_ named: [String: [[String]]]) -> (events: [String: [String]], targets: [String: [String]]) {
        func blocks(_ name: String, hour: Int?) -> [String] {
            (named[name] ?? []).compactMap(headerCondition).flatMap { block, header in
                followJumps(block, named: named, hour: hour).map { (lines: $0.lines, when: header + $0.when) }
            }
            .filter { !Self.contradicts($0.when) }
            .map { Self.withConditions(satoriScript($0.lines), $0.when) }
        }
        var events = [String: [String]]()
        let touchRegex = try! NSRegularExpression(pattern: "^([01])([A-Za-z]*)(つつかれ|なでられ)$")
        for name in named.keys {
            let ns = name as NSString
            guard let m = touchRegex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else { continue }
            let part = ns.substring(with: m.range(at: 2)).lowercased()
            let key = "touch.\(ns.substring(with: m.range(at: 1)))" + (part.isEmpty ? "" : ".\(part)")
            events[key, default: []] += blocks(name, hour: nil)
        }
        // The user's birthday: ユーザ誕生日１回目, ２回目, ... (which one plays depends on a count we don't keep, so all of them)
        for name in named.keys where name.hasPrefix("ユーザ誕生日") || name.hasPrefix("ユーザー誕生日") {
            events["birthday", default: []] += blocks(name, hour: nil)
        }
        // The ghost's introduction, played once the first time it appears on a widget
        let firstBoot = blocks("OnFirstBoot", hour: nil)
        if !firstBoot.isEmpty { events["firstboot"] = firstBoot }
        for hour in 0..<24 {
            let scripts = blocks("OnBoot", hour: hour)
            if !scripts.isEmpty { events[String(format: "greeting.%02d", hour)] = scripts }
        }
        var targets = [String: [String]]()
        for name in named.keys { targets[name] = blocks(name, hour: nil) }
        return (events, targets)
    }

    /// One Satori talk's lines as SakuraScript. Setting a variable (＄name<tab>value, ＄name＝expression) becomes a
    /// [SET:]/[CALC:] marker in the turn being spoken, for the widget to carry out when it plays the line.
    func satoriScript(_ lines: [String]) -> String {
        var out = "", speaker = -1
        var variables = [String: String]()
        // Markers wait for the first speaker tag, since a script starts with one
        var markers = ""
        for raw in lines {
            var line = raw.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            guard let first = line.first, !line.hasPrefix(Self.headerConditionPrefix) else { continue }
            if first == "＄" || first == "$" {
                // ＄次から（n）回目のトーク<tab>target: the nth talk from now is the ＊target block (a story continued later)
                if let later = Self.satoriFollowUp(line) {
                    markers += "[SET:\(GhostDictionary.followUpPrefix)\(later.target)=\(later.count)]"
                    if speaker >= 0 { out += markers; markers = "" }
                    continue
                }
                if let set = Self.satoriAssignment(line) {
                    if !set.calculated { variables[set.name] = set.value }
                    let value = Self.satoriFillIns(set.value)
                    if !value.contains("]") { markers += "[\(set.calculated ? "CALC" : "SET"):\(set.name)=\(value)]" }
                }
                if speaker >= 0 { out += markers; markers = "" }
                continue
            }
            if first == "＿" || first == "_" {
                // ＿label<tab>target: a choice leading to the ＊target block (the label's own block when there's no target)
                let parts = line.dropFirst().split(separator: "\t", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "、") }
                if let label = parts.first, !label.isEmpty { out += "\\q[\(label),\(parts.count > 1 && !parts[1].isEmpty ? parts[1] : label)]" }
                continue
            }
            if "＞>".contains(first) { continue }
            if first == "：" || first == ":" {
                speaker = speaker == 0 ? 1 : 0
                out += speaker == 0 ? "\\0" : "\\1"
                line.removeFirst()
            } else if speaker == -1 {
                speaker = 0
                out += "\\0"
            } else {
                out += "\\n"
            }
            out += markers
            markers = ""
            for (name, value) in variables { line = line.replacingOccurrences(of: "（\(name)）", with: value) }
            // replace.txt, before the words are filled in
            for (before, after) in satoriReplace where !before.isEmpty { line = line.replacingOccurrences(of: before, with: after) }
            out += Self.satoriFillIns(line)
        }
        return out.isEmpty ? out : out + markers
    }

    static let satoriFollowUpRegex = try! NSRegularExpression(pattern: "^[＄$]次から(.+)回目のトーク[\t　 ]+(.+)$")

    /// ＄次から（n）回目のトーク<tab>target: how many talks from now (a number, or a fill-in such as a random one) and the
    /// block then
    static func satoriFollowUp(_ line: String) -> (count: String, target: String)? {
        let ns = line as NSString
        guard let m = satoriFollowUpRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let target = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let count = satoriFillIns(ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces))
        guard !target.isEmpty, !count.isEmpty, !count.contains("]") else { return nil }
        return (count, target)
    }

    static let satoriSurfaceRegex = try! NSRegularExpression(pattern: "（([0-9０-９]+)）")
    static let satoriWordRegex = try! NSRegularExpression(pattern: "（([^（）]+)）")

    /// Satori's built-in date/time words, as the SakuraScript variables the widget fills in
    static let satoriBuiltIns = ["（現在年）": "%year", "（現在月）": "%month", "（現在日）": "%day", "（現在時）": "%hour", "（現在分）": "%minute", "（現在秒）": "%second"]

    static let satoriRandomRegex = try! NSRegularExpression(pattern: "（乱数([0-9０-９]+)[～〜~]([0-9０-９]+)）")

    /// What a block's header condition (＊name<tab>condition) is kept as among its lines until it's tested
    static let headerConditionPrefix = "\u{1}header\t"

    /// A block without the condition on its header, and the condition (none: []); nil when it can't be tested (Satori
    /// would sometimes play it, but the widget can't tell when, so it's left out)
    func headerCondition(_ block: [String]) -> (block: [String], when: [GhostCondition])? {
        guard let first = block.first, first.hasPrefix(Self.headerConditionPrefix) else { return (block, []) }
        guard let when = satoriCondition(String(first.dropFirst(Self.headerConditionPrefix.count))) else { return nil }
        return (Array(block.dropFirst()), when)
    }

    /// "（12）" -> \s[12] (expression change); "（name）" -> ${name} (word or variable fill-in); "（乱数１～３）" -> a random
    /// number from 1 to 3 when the line plays ($(randrange 1 3)).
    static func satoriFillIns(_ text: String) -> String {
        var s = text
        for (word, variable) in satoriBuiltIns { s = s.replacingOccurrences(of: word, with: variable) }
        if s.contains("（乱数") {
            let ns = s as NSString
            var out = "", last = 0
            for m in satoriRandomRegex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                func number(_ i: Int) -> String { String(ns.substring(with: m.range(at: i)).compactMap { $0.wholeNumberValue }.map(String.init).joined()) }
                out += "$(randrange \(number(1)) \(number(2)))"
                last = m.range.location + m.range.length
            }
            s = out + ns.substring(from: last)
        }
        for (regex, isSurface) in [(satoriSurfaceRegex, true), (satoriWordRegex, false)] {
            let ns = s as NSString
            var out = "", last = 0
            for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let inner = ns.substring(with: m.range(at: 1))
                if isSurface {
                    let digits = inner.map { ch -> Character in
                        guard let v = ch.wholeNumberValue else { return ch }
                        return Character(String(v))
                    }
                    out += "\\s[" + String(digits) + "]"
                } else {
                    out += "${" + inner + "}"
                }
                last = m.range.location + m.range.length
            }
            s = out + ns.substring(from: last)
        }
        return s
    }
}
