import Foundation

/// Reading a ghost's dictionary files (Kawari, or Satori via GhostImporter+Satori): its talk, words, events, tap
/// reactions and what its choices lead to.
extension GhostImporter {
    func decodeFile(data: Data) -> String {
        var str: String? = nil
        if let utf8 = String(data: data, encoding: .utf8) { str = utf8 }
        else {
            if let sjis = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.shiftJIS.rawValue)))) { str = sjis }
            else if let dosJIS = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))) { str = dosJIS }
            else if let euc = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_JP.rawValue)))) { str = euc }
            else if let macJIS = String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.macJapanese.rawValue)))) { str = macJIS }
            else { str = String(decoding: data, as: UTF8.self) }
        }
        return str?.replacingOccurrences(of: "¥", with: "\\") ?? ""
    }

    /// Returns the ghost's talk lines, its dictionary entries (used to fill in ${entry} references later)
    /// and its time-based lines (see buildTimeEvents).
    func processDialogues(in dir: URL) throws -> (dialogues: [GhostConversation], dictionary: [String: [String]], events: [String: [GhostConversation]], touch: [String: [GhostConversation]], choices: [String: [GhostConversation]]) {
        var convos = [GhostConversation]()
        var dictionary = [String: [String]]()
        guard let fileEnumerator = fileManager.enumerator(at: dir, includingPropertiesForKeys: nil) else { return (convos, dictionary, [:], [:], [:]) }
        
        var isSatori = false
        var satoriEvents = [String: [GhostConversation]](), satoriTouch = [String: [GhostConversation]]()
        var satoriTargets = [String: [String]]()
        if fileManager.fileExists(atPath: dir.appendingPathComponent("ghost/master/satori.dll").path) || fileManager.fileExists(atPath: dir.appendingPathComponent("ghost/master/satori_conf.txt").path) { isSatori = true }
        
        var textFiles = [URL]()
        while let fileURL = fileEnumerator.nextObject() as? URL {
            let ext = fileURL.pathExtension.lowercased(), path = fileURL.path.lowercased()
            // YAYA's emergency dictionaries (dic/emerg/, yaya_emerg_dic.dic) speak only when the real ones fail to load
            let emergency = fileURL.pathComponents.contains { $0.lowercased().contains("emerg") }
            if path.contains("ghost") && (ext == "dat" || ext == "txt" || ext == "dic") && !emergency { textFiles.append(fileURL) }
        }
        var texts = [String]()
        // Satori's text replacements: replace.txt before a talk's words are filled in, replace_after.txt after (when
        // the line plays, GhostDictionary). Not dictionaries.
        var replacements = [String: [(before: String, after: String)]]()
        for file in textFiles {
            guard let data = try? Data(contentsOf: file) else { continue }
            let name = file.lastPathComponent.lowercased()
            if isSatori, name == "replace.txt" || name == "replace_after.txt" {
                replacements[name] = decodeFile(data: data).components(separatedBy: .newlines).compactMap { line in
                    let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                    return parts.count == 2 && !parts[0].isEmpty ? (parts[0], parts[1]) : nil
                }
                continue
            }
            // Encrypted Kawari dictionaries (!KAWA0000) are read as the text they hide
            texts.append(decodeFile(data: Self.decryptKawari(data)))
        }
        
        if isSatori {
            knownVariables = Self.satoriVariableNames(texts)
            satoriReplace = replacements["replace.txt"] ?? []
            let satori = convertSatori(texts)
            dictionary = satori.words
            if let after = replacements["replace_after.txt"], !after.isEmpty {
                dictionary[GhostDictionary.replaceAfterEntry] = after.map { $0.before + "\t" + $0.after }
            }
            satoriTargets = satori.targets
            // Blocks a talk continues with later (＄次から（n）回目のトーク): kept as events for the widget to play then
            let laterRegex = try! NSRegularExpression(pattern: "\\[SET:" + NSRegularExpression.escapedPattern(for: GhostDictionary.followUpPrefix) + "([^=\\]]+)=")
            for script in satori.scripts + satori.targets.values.flatMap({ $0 }) + satori.events.values.flatMap({ $0 }) {
                let ns = script as NSString
                for m in laterRegex.matches(in: script, range: NSRange(location: 0, length: ns.length)) {
                    let name = ns.substring(with: m.range(at: 1))
                    let key = GhostDictionary.followUpEvent + name
                    guard satoriEvents[key] == nil, let blocks = satori.targets[name] else { continue }
                    let lines = speakingLines(blocks.flatMap { parseTextForDialogues($0) })
                    if !lines.isEmpty { satoriEvents[key] = lines }
                }
            }
            for script in satori.scripts { convos.append(contentsOf: parseTextForDialogues(script)) }
            for (key, scripts) in satori.events {
                let lines = speakingLines(scripts.flatMap { parseTextForDialogues($0) })
                if lines.isEmpty { continue }
                if key.hasPrefix("touch.") { satoriTouch[key] = lines } else { satoriEvents[key] = lines }
            }
        } else {
            for text in texts {
                for (name, values) in parseDictionaryEntries(text) { dictionary[name, default: []].append(contentsOf: values) }
            }
            knownVariables = Self.kawariVariableNames(dictionary)
            // Kawari keeps random talk in the "sentence" entry; the other entries are event handlers, menus and word
            // lists. Many ghosts use their own names for it (Tea1.sentence1, sentence_n, talk_A), so if "sentence"
            // gives nothing, use those. As a last resort, fall back to every script found in the files.
            for value in dictionary["sentence"] ?? [] { convos.append(contentsOf: parseTextForDialogues(value)) }
            if convos.isEmpty {
                // Ghosts with modes keep a talk pool per mode (BTH4th's Tea1.sentence1, toxic666's talk_A): each plays
                // while the ghost is in its mode ($(setstr Mode X) in its lines), the usual mode's until one is set
                let modes = modeCounts(dictionary), usual = defaultMode(dictionary)
                for name in dictionary.keys.sorted() where Self.isTalkPoolName(name) {
                    let when = Self.modeConditions(pool: name, modes: Set(modes.keys), usual: usual)
                    for value in dictionary[name] ?? [] where value.contains("\\") {
                        convos.append(contentsOf: parseTextForDialogues(Self.withConditions(value, when)))
                    }
                }
            }
            if convos.isEmpty {
                for text in texts { convos.append(contentsOf: parseTextForDialogues(text)) }
            }
        }
        
        // ${sakuraname} / ${keroname} are often supplied by the baseware from descript.txt rather than the dictionary
        let descript = dir.appendingPathComponent("ghost/master/descript.txt")
        if let data = try? Data(contentsOf: descript) {
            for line in decodeFile(data: data).components(separatedBy: .newlines) {
                let parts = line.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, !parts[1].isEmpty else { continue }
                if parts[0] == "sakura.name" && dictionary["sakuraname"] == nil { dictionary["sakuraname"] = [parts[1]] }
                if parts[0] == "kero.name" && dictionary["keroname"] == nil { dictionary["keroname"] = [parts[1]] }
            }
        }
        
        if convos.isEmpty { convos.append(GhostConversation(charA_text: "...", charA_surface: "surface0", charB_text: "", charB_surface: "surface10")) }
        var events = isSatori ? satoriEvents : buildTimeEvents(dictionary)
        var touch = isSatori ? satoriTouch : buildTouchReactions(dictionary)

        // Choices: what each choice id leads to. Kawari runs the entry named by the id, often with a prefix
        // (Select.id, sel_id); Satori jumps to the ＊id block.
        let dict = dictionary
        func target(_ id: String) -> [GhostConversation] {
            if isSatori { return speakingLines((satoriTargets[id] ?? []).flatMap { parseTextForDialogues($0) }) }
            let name = [id, "Select." + id, "select." + id, "sel_" + id].first { dict[$0] != nil }
                ?? dict.keys.sorted().first { $0.hasSuffix(".Select." + id) }
            guard let entry = name, let values = dict[entry] else { return [] }
            return speakingLines(resolveScriptReferences(values, in: dict).flatMap { parseTextForDialogues("\\0" + $0) })
        }
        let choices = resolveChoices(from: [convos] + Array(events.values) + Array(touch.values), target: target)
        // Choices that lead nowhere we can show (settings menus, web links, ...) are removed
        func pruned(_ lines: [GhostConversation]) -> [GhostConversation] {
            lines.map { line in
                var l = line
                l.choices = line.choices?.filter { choices[$0.id] != nil }
                if l.choices?.isEmpty == true { l.choices = nil }
                return l
            }
        }
        convos = pruned(convos)
        events = events.mapValues(pruned)
        touch = touch.mapValues(pruned)
        return (convos, dictionary, events, touch, choices.mapValues(pruned))
    }

    /// Follows every choice in `lines`, and the choices in what they lead to, collecting each id's lines
    /// (up to 1500 ids; ids that lead to nothing are left out).
    func resolveChoices(from lines: [[GhostConversation]], target: (String) -> [GhostConversation]) -> [String: [GhostConversation]] {
        var resolved = [String: [GhostConversation]]()
        var seen = Set<String>()
        var queue = lines.joined().flatMap { $0.choices ?? [] }.map(\.id)
        while let id = queue.popLast(), seen.count < 1500 {
            guard seen.insert(id).inserted else { continue }
            let found = target(id)
            if found.isEmpty { continue }
            resolved[id] = found
            queue += found.flatMap { $0.choices ?? [] }.map(\.id)
        }
        return resolved
    }
    
    /// Reaction lines for tapping a character, keyed "touch.C.part" (Character C, hit region part, lowercased)
    /// or "touch.C" (anywhere on Character C). Kawari conventions recognised:
    ///   Nini-tan: entries Character{C}Doubleclick.{Part} and Character{C}Stroke.{Part}, plus Character{C}Doubleclick
    ///   Mayura:   event.OnMouseDoubleClick written as $(if $([ ${a} == "part" ]) ${entry} ...), with
    ///             $(if $([ ${system.Reference3} -eq 1 ]) ${entry} ...) for Character B
    ///   common templates: [Mode.][xx_]Talk{Double|Single}Click{Part}_{C}[Mode] (BTH4th, toxic666) and
    ///             [Mode.]Talk{Sakura|Kero}{Part}Click (alto); without a part these usually open the menu, so they're skipped
    /// Lines with nothing to say (e.g. a reaction that only opens a menu) are dropped.
    func buildTouchReactions(_ dict: [String: [String]]) -> [String: [GhostConversation]] {
        var sources = [String: [String]]()  // key -> entry names
        let entryRegex = try! NSRegularExpression(pattern: "^Character([01])(Doubleclick|Stroke)(?:\\.(\\w+))?$", options: [.caseInsensitive])
        for name in dict.keys {
            let ns = name as NSString
            guard let m = entryRegex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else { continue }
            let character = ns.substring(with: m.range(at: 1))
            let key = m.range(at: 3).location == NSNotFound ? "touch.\(character)" : "touch.\(character).\(ns.substring(with: m.range(at: 3)).lowercased())"
            sources[key, default: []].append(name)
        }
        if let handler = dict["event.OnMouseDoubleClick"]?.joined(separator: " ") {
            let ns = handler as NSString
            let partRegex = try! NSRegularExpression(pattern: "==\\s*\"(\\w+)\"\\s*\\]\\)\\s*\\$\\{([^}]+)\\}")
            for m in partRegex.matches(in: handler, range: NSRange(location: 0, length: ns.length)) {
                sources["touch.0.\(ns.substring(with: m.range(at: 1)).lowercased())", default: []].append(ns.substring(with: m.range(at: 2)))
            }
            let keroRegex = try! NSRegularExpression(pattern: "Reference3\\}\\s*-eq\\s*1\\s*\\]\\)\\s*\\$\\{([^}]+)\\}")
            if let m = keroRegex.firstMatch(in: handler, range: NSRange(location: 0, length: ns.length)) {
                sources["touch.1", default: []].append(ns.substring(with: m.range(at: 1)))
            }
        }
        if sources.isEmpty {
            var found = [EventEntry]()
            for name in dict.keys {
                let ns = name as NSString, range = NSRange(location: 0, length: ns.length)
                if let m = Self.clickRegex.firstMatch(in: name, range: range) {
                    let modes = [m.range(at: 1), m.range(at: 4)].filter { $0.location != NSNotFound && $0.length > 0 }.map { ns.substring(with: $0) }
                    found.append(EventEntry(key: "touch.\(ns.substring(with: m.range(at: 3))).\(ns.substring(with: m.range(at: 2)).lowercased())", modes: modes, name: name))
                } else if let m = Self.sakuraKeroClickRegex.firstMatch(in: name, range: range) {
                    let character = ns.substring(with: m.range(at: 2)).lowercased() == "sakura" ? 0 : 1
                    let modes = m.range(at: 1).location == NSNotFound ? [] : [ns.substring(with: m.range(at: 1))]
                    found.append(EventEntry(key: "touch.\(character).\(ns.substring(with: m.range(at: 3)).lowercased())", modes: modes, name: name))
                }
            }
            sources = pickByMode(found, defaultMode: defaultMode(dict))
        }
        var reactions = [String: [GhostConversation]]()
        for (key, names) in sources {
            let values = names.flatMap { dict[$0] ?? [] }
            let lines = speakingLines(resolveScriptReferences(values, in: dict).flatMap { parseTextForDialogues("\\0" + $0) })
            if !lines.isEmpty { reactions[key] = lines }
        }
        return reactions
    }
    
    /// Drops lines with nothing to say besides unresolved ${...} (e.g. "${Mainmenu0}", which opens a menu)
    func speakingLines(_ lines: [GhostConversation]) -> [GhostConversation] {
        lines.filter { line in
            let visible = Self.visibleText(line.charA_text + line.charB_text).replacingOccurrences(of: "\\$\\{[^}]*\\}", with: "", options: .regularExpression)
            return !visible.isEmpty
        }
    }
    
    // Event entry names of common Kawari templates. Group 1 is a mode prefix ("Tea1." / "J."), where present.
    /// [Mode.][女_]Talk{Double|Single}Click{Part}_{C}[mode or variant letter]: 2 = part, 3 = character, 4 = mode
    static let clickRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?(?:[^._]+_)?Talk(?:Double|Single)?Click([A-Za-z]+)_([01])([A-Za-z]?)$")
    /// [Mode.]Talk{Sakura|Kero}{Part}Click: 2 = character, 3 = part
    static let sakuraKeroClickRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?Talk(Sakura|Kero)([A-Za-z]+)Click$")
    /// [Mode.]TalkTimeHH / TalkTimeHH00 / ...JihouHH00 (on the hour only): 2 = hour
    static let hourlyRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?(?:TalkTime|[A-Za-z]*Jihou)(\\d{2})(?:00)?$")
    /// [Mode.]TalkBoot[up]{Zone}: 2 = time band
    static let bootZoneRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?TalkBoot(?:up)?(Midnight|Earlymorn[a-z]*|Morning|Day|Evening|Night)$", options: [.caseInsensitive])
    /// [Mode.]TalkBoot[up] (any time)
    static let bootRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?TalkBoot(?:up)?$", options: [.caseInsensitive])
    /// [Mode.]TalkBoot[up][.]MMDD (that date): 2 = MMDD
    static let bootDateRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?TalkBoot(?:up)?\\.?((?:0[1-9]|1[0-2])(?:0[1-9]|[12]\\d|3[01]))$", options: [.caseInsensitive])
    
    /// [Mode.]TalkFirstBoot or event.OnFirstBoot: the ghost's introduction, played once the first time it's on a widget
    static let firstBootRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?(?:TalkFirstBoot|OnFirstBoot)$")
    /// [Mode.]TalkBirthDay[Mode letter] (toxic666): the user's birthday
    static let birthdayRegex = try! NSRegularExpression(pattern: "^(?:(.+)\\.)?TalkBirth[Dd]ay([A-Z]?)$")
    /// [xx.]userBirth[_no|_MMDD] (BTH4th): the user's birthday, or a birthday on that date: 1 = no / MMDD
    static let userBirthRegex = try! NSRegularExpression(pattern: "^(?:.+\\.)?[Uu]ser[Bb]irth(?:[Dd]ay)?(?:_(no|\\d{4}))?$")

    /// An event entry found by name: the event key it feeds, and the ghost modes it belongs to.
    struct EventEntry { let key: String; let modes: [String]; let name: String }
    
    /// Ghosts with several modes (BTH4th's Tea1/Tea2, toxic666's A/B/C) keep one set of event entries per mode,
    /// switched with `setstr Mode X`. The mode set most often is taken as the one the ghost normally runs in.
    func defaultMode(_ dict: [String: [String]]) -> String? {
        modeCounts(dict).max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }

    /// How often each mode is set (`setstr Mode X`)
    func modeCounts(_ dict: [String: [String]]) -> [String: Int] {
        let regex = try! NSRegularExpression(pattern: "(?:setstr|set)\\s+Mode\\s+\"?([A-Za-z0-9]+)", options: [.caseInsensitive])
        var counts = [String: Int]()
        for value in dict.values.joined() where value.contains("ode") {
            let ns = value as NSString
            for m in regex.matches(in: value, range: NSRange(location: 0, length: ns.length)) { counts[ns.substring(with: m.range(at: 1)), default: 0] += 1 }
        }
        return counts
    }

    /// When a talk pool plays, for a ghost with modes: one named for a mode (Tea1.sentence1, talk_A) while ${Mode} is
    /// that mode; the usual mode's also while Mode is none of the others (before the ghost sets it). Pools of no mode
    /// always play.
    static func modeConditions(pool name: String, modes: Set<String>, usual: String?) -> [GhostCondition] {
        guard modes.count > 1 else { return [] }
        let parts = name.split(separator: ".").map(String.init)
        let last = parts.last ?? name
        let suffix = last.split(separator: "_").dropFirst().last.map(String.init)
        guard let mode = (parts.count > 1 ? parts.first : nil).flatMap({ modes.contains($0) ? $0 : nil })
                ?? suffix.flatMap({ modes.contains($0) ? $0 : nil }) else { return [] }
        if mode == usual { return modes.subtracting([mode]).sorted().map { GhostCondition(lhs: "${Mode}", op: "!=", rhs: $0) } }
        return [GhostCondition(lhs: "${Mode}", op: "==", rhs: mode)]
    }

    /// Kawari's encrypted dictionary lines as the text they hide: !KAWA0000 then Base64 of the text with each byte
    /// XOR 0xCC, or !KAWA0001 with the key as the first byte. Other lines as they are.
    static func decryptKawari(_ data: Data) -> Data {
        let marker = Array("!KAWA000".utf8)
        guard data.range(of: Data(marker)) != nil else { return data }
        var out = Data()
        let lines = data.split(separator: 0x0A, omittingEmptySubsequences: false)
        for (i, raw) in lines.enumerated() {
            var line = Data(raw)
            let cr = line.last == 0x0D
            if cr { line.removeLast() }
            let bytes = [UInt8](line)
            if bytes.count > 9, Array(bytes.prefix(8)) == marker, bytes[8] == 0x30 || bytes[8] == 0x31 {
                var encoded = String(decoding: bytes.dropFirst(9), as: UTF8.self)
                while encoded.count % 4 != 0 { encoded += "=" }
                if let decoded = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) {
                    let keyed = bytes[8] == 0x31
                    let key = keyed ? (decoded.first ?? 0xCC) : 0xCC
                    line = Data(decoded.dropFirst(keyed ? 1 : 0).map { $0 ^ key })
                }
            }
            out.append(line)
            if cr { out.append(0x0D) }
            if i < lines.count - 1 { out.append(0x0A) }
        }
        return out
    }
    
    /// Entry names per event key, keeping for each key only the entries of the best mode: the default mode,
    /// then no mode, then entries that include the default mode (Tea1.…_0a), then the rest alphabetically.
    func pickByMode(_ entries: [EventEntry], defaultMode: String?) -> [String: [String]] {
        var best = [String: (rank: Int, mode: String, names: [String])]()
        for e in entries.sorted(by: { $0.name < $1.name }) {
            let rank: Int
            if e.modes.isEmpty { rank = 1 }
            else if let d = defaultMode, e.modes == [d] { rank = 0 }
            else if let d = defaultMode, e.modes.contains(d) { rank = 2 }
            else { rank = 3 }
            let mode = e.modes.joined(separator: ".")
            if let b = best[e.key], (b.rank, b.mode) <= (rank, mode) {
                if (b.rank, b.mode) == (rank, mode) { best[e.key]!.names.append(e.name) }
            } else {
                best[e.key] = (rank, mode, [e.name])
            }
        }
        return best.mapValues { $0.names }
    }
    
    static let talkPoolRegex = try! NSRegularExpression(pattern: "^(sentence|talk)([_\\-][A-Za-z0-9]+|\\d+)?$", options: [.caseInsensitive])

    /// "sentence", "Tea1.sentence1", "sentence_n", "talk_A": the last dot-separated part is sentence/talk with at most a
    /// short suffix (not "TalkBoot", "TalkTime00", "ghosttalk", which are events or other things).
    static func isTalkPoolName(_ name: String) -> Bool {
        let last = name.split(separator: ".").last.map(String.init) ?? name
        return talkPoolRegex.firstMatch(in: last, range: NSRange(location: 0, length: (last as NSString).length)) != nil
    }

    /// Nini-tan-style time bands (from her HourZone entry): upper hour limit -> name used in TalkBootup<Zone>.
    static let bootZones: [(before: Int, zone: String)] = [(5, "Midnight"), (7, "Earlymorning"), (11, "Morning"), (14, "Day"), (19, "Evening"), (23, "Night"), (24, "Midnight")]
    
    /// Per-hour lines for the widget: "hour.HH" (time signal), "greeting.HH" (greeting when a conversation starts)
    /// and "date.MMDD" (greeting on that date, used instead). Ghosts name these differently; recognised are:
    ///   time signal: timemes.HH (Mayura), [Mode.]TalkTimeHH (Nini-tan, alto), [Mode.]TalkTimeHH00 (BTH4th), ...JihouHH00
    ///   greeting:    boottime.HH (Mayura), else [Mode.]TalkBoot[up]<Zone> by time band (Nini-tan, BTH4th, toxic666),
    ///                else [Mode.]TalkBoot[up] (toxic666)
    ///   date:        [Mode.]TalkBoot[up][.]MMDD (BTH4th, toxic666)
    ///   birthday:    [Mode.]TalkBirthDay[Mode] (toxic666), xx.userBirth_no / _MMDD (BTH4th) -> "birthday" / "birthday.MMDD",
    ///                played on the user's birthday (Ghosts > Your Birthday)
    ///   first boot:  [Mode.]TalkFirstBoot / event.OnFirstBoot -> "firstboot", played once, the first time the ghost is on a widget
    func buildTimeEvents(_ dict: [String: [String]]) -> [String: [GhostConversation]] {
        var events = [String: [GhostConversation]]()
        func conversations(_ values: [String]) -> [GhostConversation] {
            // Some of these lines start mid-script (e.g. "\s[5]午前９時だよ～"); "\0" makes them parse as Character A
            speakingLines(resolveScriptReferences(values, in: dict).flatMap { parseTextForDialogues("\\0" + $0) })
        }
        var found = [EventEntry]()
        for name in dict.keys {
            let ns = name as NSString, range = NSRange(location: 0, length: ns.length)
            func modes(_ m: NSTextCheckingResult) -> [String] { m.range(at: 1).location == NSNotFound ? [] : [ns.substring(with: m.range(at: 1))] }
            if let m = Self.hourlyRegex.firstMatch(in: name, range: range) {
                found.append(EventEntry(key: "hour.\(ns.substring(with: m.range(at: 2)))", modes: modes(m), name: name))
            } else if let m = Self.bootZoneRegex.firstMatch(in: name, range: range) {
                // Nini-tan's own dictionary spells one of these "TalkBootupEarlymornig"
                var zone = ns.substring(with: m.range(at: 2)).lowercased()
                if zone.hasPrefix("earlymorn") { zone = "earlymorning" }
                found.append(EventEntry(key: "zone.\(zone)", modes: modes(m), name: name))
            } else if let m = Self.bootRegex.firstMatch(in: name, range: range) {
                found.append(EventEntry(key: "boot", modes: modes(m), name: name))
            } else if let m = Self.bootDateRegex.firstMatch(in: name, range: range) {
                found.append(EventEntry(key: "date.\(ns.substring(with: m.range(at: 2)))", modes: modes(m), name: name))
            } else if let m = Self.firstBootRegex.firstMatch(in: name, range: range) {
                found.append(EventEntry(key: "firstboot", modes: modes(m), name: name))
            } else if let m = Self.birthdayRegex.firstMatch(in: name, range: range) {
                let suffix = m.range(at: 2).length > 0 ? [ns.substring(with: m.range(at: 2))] : []
                found.append(EventEntry(key: "birthday", modes: modes(m) + suffix, name: name))
            } else if let m = Self.userBirthRegex.firstMatch(in: name, range: range) {
                // BU.userBirth_0101: for a birthday on that date (BTH4th's are holiday combinations); _no or none: any day
                let date = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : "no"
                found.append(EventEntry(key: date == "no" ? "birthday" : "birthday.\(date)", modes: [], name: name))
            }
        }
        let picked = pickByMode(found, defaultMode: defaultMode(dict))
        func lines(_ key: String) -> [GhostConversation] { conversations((picked[key] ?? []).flatMap { dict[$0] ?? [] }) }
        let anyTime = lines("boot")
        for hour in 0..<24 {
            let hh = String(format: "%02d", hour)
            let hourly = dict["timemes.\(hh)"].map(conversations) ?? lines("hour.\(hh)")
            if !hourly.isEmpty { events["hour.\(hh)"] = hourly }
            var greeting = dict["boottime.\(hh)"].map(conversations) ?? []
            if greeting.isEmpty, let zone = Self.bootZones.first(where: { hour < $0.before })?.zone.lowercased() {
                greeting = lines("zone." + zone)
            }
            if greeting.isEmpty { greeting = anyTime }
            if !greeting.isEmpty { events["greeting.\(hh)"] = greeting }
        }
        for key in picked.keys where key.hasPrefix("date.") || key.hasPrefix("birthday") || key == "firstboot" {
            let dated = lines(key)
            if !dated.isEmpty { events[key] = dated }
        }
        return events
    }
    
    /// Event lines are often just references to other entries that hold whole scripts ("${bootup.night}${bootmsg}",
    /// "${TalkTimeEtc}\n\nおはよー"). Display-time expansion only inserts plain words, so splice those scripts in here:
    /// a value made only of references becomes the first referenced entry's scripts; a leading reference to a script
    /// is replaced by that entry's first script. Other ${word} references are left for display time.
    func resolveScriptReferences(_ values: [String], in dict: [String: [String]], depth: Int = 0) -> [String] {
        guard depth < 4 else { return values }
        // An entry holds scripts if it has SakuraScript, or (alto's "$(if new year ${Boot_newyear} ${TalkBootupNight01})"
        // chains) refers on to an entry that does
        var known = [String: Bool]()  // remembered answers; also stops reference loops
        func holdsScripts(_ name: String, _ level: Int = 0) -> Bool {
            if let k = known[name] { return k }
            guard let values = dict[name] else { return false }
            if values.contains(where: { $0.contains("\\") }) { known[name] = true; return true }
            guard level < 4 else { return false }
            known[name] = false
            let result = values.contains { v in
                Self.referenceRegex.matches(in: v, range: NSRange(location: 0, length: (v as NSString).length))
                    .contains { holdsScripts((v as NSString).substring(with: $0.range(at: 1)), level + 1) }
            }
            known[name] = result
            return result
        }
        var out = [String]()
        for value in values {
            // $(entry name) is another way of writing ${name}
            let v = value.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "\\$\\(\\s*entry\\s+([^\\s$(){}]+)\\s*\\)", with: "\\${$1}", options: .regularExpression)
            let ns = v as NSString
            let refs = Self.referenceRegex.matches(in: v, range: NSRange(location: 0, length: ns.length))
            let refNames = refs.map { ns.substring(with: $0.range(at: 1)) }
            let refsOnly = !refs.isEmpty && refs.reduce(0) { $0 + $1.range.length } == ns.length
            if refsOnly {
                if let target = refNames.first(where: { holdsScripts($0) }) { out += resolveScriptReferences(dict[target]!, in: dict, depth: depth + 1) }
                continue
            }
            // A line that is one "$(if condition special-case ${normal})" command: take the last reference,
            // which in this common Kawari pattern is the normal (else) branch
            if v.range(of: "^\\$\\(\\s*if\\b", options: .regularExpression) != nil, GhostDictionary.stripCommands(v).trimmingCharacters(in: .whitespaces).isEmpty {
                if let target = refNames.last(where: { holdsScripts($0) }) { out += resolveScriptReferences(dict[target]!, in: dict, depth: depth + 1) }
                continue
            }
            if let first = refs.first, first.range.location == 0, holdsScripts(refNames[0]),
               let script = resolveScriptReferences(dict[refNames[0]]!, in: dict, depth: depth + 1).first {
                out.append(script + ns.substring(from: first.range.length))
                continue
            }
            out.append(v)
        }
        return out
    }
    static let referenceRegex = try! NSRegularExpression(pattern: "\\$\\{([^}]+)\\}")
    
    /// Kawari dictionary lines: `name : value, value, ...` (several names may share a line: `a, b : value`).
    func parseDictionaryEntries(_ text: String) -> [String: [String]] {
        var result = [String: [String]]()
        guard let entryRegex = try? NSRegularExpression(pattern: "^\\s*([\\w.\\-@]+(?:\\s*,\\s*[\\w.\\-@]+)*)\\s*:(.*)$") else { return result }
        func entryMatch(_ line: String) -> NSTextCheckingResult? {
            entryRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
        }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var i = 0
        var inScript = false
        while i < lines.count {
            let line = lines[i]
            i += 1
            // Kawari 8: "=kis" starts a section of script code, which runs until "=dict" or "=end"
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("=kis") { inScript = true; continue }
            if trimmed.hasPrefix("=dict") || trimmed.hasPrefix("=end") { inScript = false; continue }
            if inScript || line.hasPrefix("#") { continue }
            guard let m = entryMatch(line) else { continue }
            let ns = line as NSString
            var raw = ns.substring(with: m.range(at: 2))
            // Kawari 8 writes long entries over several lines:  name : (\n\t...\n),(\n\t...\n)
            // Keep reading while brackets are open, or after a trailing comma in that "(" form. Stop at an unindented
            // line that starts a new entry or a comment, so a malformed entry can't swallow what follows.
            let blockForm = raw.trimmingCharacters(in: .whitespaces).hasPrefix("(")
            var added = 0
            while i < lines.count && added < 500
                    && (Self.openBrackets(raw) > 0 || (blockForm && raw.trimmingCharacters(in: .whitespaces).hasSuffix(","))) {
                let next = lines[i]
                if let first = next.first, !first.isWhitespace, first == "#" || entryMatch(next) != nil { break }
                raw += "\n" + next
                i += 1; added += 1
            }
            let values = splitEntryValues(raw).map(Self.unwrapBlock).map(Self.unquotedKawari)
            for name in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                result[name.trimmingCharacters(in: .whitespaces), default: []].append(contentsOf: values)
            }
        }
        return result
    }

    /// Unclosed brackets, by Kawari's rules: "$(" opens, and so does a "(" that starts a block (at the start of the
    /// value, a line, or after a comma); a bare "(" elsewhere is ordinary text. An unquoted ")" closes (a ")" meant
    /// as text is written quoted, ")").
    static func openBrackets(_ text: String) -> Int {
        var depth = 0, quoted = false
        var previous: Character = ","  // last non-blank character; the value's start counts as a block start
        var last: Character = " "
        for ch in text {
            if ch == "\"" { quoted.toggle() }
            else if !quoted && ch == "(" && (last == "$" || previous == "," || previous == "\n") { depth += 1 }
            else if !quoted && ch == ")" { depth = max(0, depth - 1) }
            if ch == "\n" { previous = "\n" } else if ch != " " && ch != "\t" { previous = ch }
            last = ch
        }
        return depth
    }

    /// A Kawari 8 block value "(\n\tline\n\tline\n)" becomes the lines joined into one script.
    static func unwrapBlock(_ value: String) -> String {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.contains("\n"), v.hasPrefix("("), v.hasSuffix(")") else { return v }
        return v.dropFirst().dropLast().split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined()
    }
    
    /// Splits on commas that aren't inside (), [], {} or quotes, so \q[a,b] and $(...) arguments stay whole.
    /// A value with Kawari's quotes taken off its text, as Kawari shows it: `"Hello, there"` is Hello, there (inside
    /// quotes `\"` is a quote and `\\` a backslash). Quotes inside scripts (`$(…)`, `${…}`) are left for them.
    static func unquotedKawari(_ value: String) -> String {
        guard value.contains("\"") else { return value }
        var out = "", quoted = false, depth = 0
        var chars = Array(value)[...]
        var previous: Character = " "
        while let c = chars.popFirst() {
            if quoted {
                if c == "\\", let next = chars.first, next == "\"" || next == "\\" { out.append(next); chars.removeFirst() }
                else if c == "\"" { quoted = false }
                else { out.append(c) }
            } else if depth == 0, c == "\"" {
                quoted = true
            } else {
                if (previous == "$" || depth > 0), c == "(" || c == "{" { depth += 1 }
                else if depth > 0, c == ")" || c == "}" { depth -= 1 }
                out.append(c)
            }
            previous = c
        }
        return out
    }

    func splitEntryValues(_ raw: String) -> [String] {
        var values = [String](), current = "", depth = 0, quoted = false
        for ch in raw {
            if ch == "\"" { quoted.toggle() }
            if !quoted {
                if "([{".contains(ch) { depth += 1 }
                else if ")]}".contains(ch) { depth = max(0, depth - 1) }
                else if ch == "," && depth == 0 {
                    let v = current.trimmingCharacters(in: .whitespaces)
                    if !v.isEmpty { values.append(v) }
                    current = ""
                    continue
                }
            }
            current.append(ch)
        }
        let v = current.trimmingCharacters(in: .whitespaces)
        if !v.isEmpty { values.append(v) }
        return values
    }
    
    
}
