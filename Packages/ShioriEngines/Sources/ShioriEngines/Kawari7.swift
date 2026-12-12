import Foundation

/// Kawari 7 ghosts (a `kawari.ini`, no `kawarirc.kis`) made to run on Kawari 8, following Kawari 8's own migration
/// guide (document/convert.html in the Kawari 8 archive):
///
/// *   **kawari.ini** becomes a `kawarirc.kis` that loads the same dictionaries (`dict`, `set`, `adddict`, `text`).
/// *   **Dictionaries** are rewritten where Kawari 8's script language changed: `$([ … ])` tests and `$(expr …)`
///     become `$[ … ]` expressions (strings quoted, `-eq` and the like as `==`), `if` gets its `else`,
///     `get entry N` becomes `get entry[N]`, and commands Kawari 8 dropped (`?`, `NULL`, `split`'s numbered results,
///     `pirocall`, `enumerate`) go to stand-ins in the compatibility script. The originals are kept in `kawari7/`.
/// *   **A compatibility script** does what Kawari 7 did itself: `event.<ID>` entries answer events, `system.*`
///     entries hold the request (`system.Reference0`, `system.Sender`, …), `system.OnLoad`/`OnUnload` run, and
///     `sentence` is the random talk.
///
/// Converting is safe to repeat: rewritten scripts are left as they are.
public enum Kawari7 {
    public struct Report: Sendable, Equatable {
        /// Dictionaries rewritten
        public var files: [String] = []
        /// kawari.ini dictionaries that weren't found
        public var missing: [String] = []
        /// Scripts rewritten
        public var rewrites = 0
    }

    /// The converter's version, written into the kawarirc.kis it makes. A ghost converted by an older one is converted
    /// again from its original dictionaries (`kawari7/`), keeping what its engine saved.
    /// 2: text Kawari 8 reads as script quoted ( ( ) ' $[ ), scripts left open closed, expr index/findpos, lone
    ///    quotes, control characters (every line of the four Kawari 7 test ghosts loads).
    /// 3: quotes and backslashes in quoted text escaped; files the ghost rewrote kept as they are.
    /// 4: ${a&b} left to Kawari 8, which does the same. The stand-in before (K7And) ran every word of the lists to compare
    ///    them, without end when one of them used its own list (Yohko).
    public static let version = 4
    static let marker = "# Kawari 7 conversion "

    /// A Kawari 7 ghost: kawari.ini without a kawarirc.kis, or with one an older version of this converter made
    public static func needsConversion(_ master: URL) -> Bool {
        let names = Set(((try? FileManager.default.contentsOfDirectory(atPath: master.path)) ?? []).map { $0.lowercased() })
        guard names.contains("kawari.ini") else { return false }
        guard names.contains("kawarirc.kis") else { return true }
        guard let rc = read(master.appendingPathComponent("kawarirc.kis")), rc.hasPrefix("# Made by Ukagaka Widget") else { return false }
        let made = rc.range(of: marker).flatMap { Int(rc[$0.upperBound...].prefix { $0.isNumber }) } ?? 1
        return made < version
    }

    /// Converts the Kawari 7 ghost in `master` (its ghost/master folder) in place
    @discardableResult
    public static func convert(_ master: URL) throws -> Report {
        let fm = FileManager.default
        var report = Report()
        let files = (try? fm.contentsOfDirectory(atPath: master.path)) ?? []
        func actualName(_ name: String) -> String? {
            let wanted = name.replacingOccurrences(of: "\\", with: "/").lowercased()
            // Dictionaries live in ghost/master, sometimes in subfolders; iOS file names are case-sensitive
            if !wanted.contains("/") { return files.first { $0.lowercased() == wanted } }
            return fm.subpaths(atPath: master.path)?.first { $0.lowercased() == wanted }
        }
        guard let ini = actualName("kawari.ini"), let iniText = read(master.appendingPathComponent(ini)) else {
            throw CocoaError(.fileNoSuchFile)
        }

        // 1. kawari.ini as KIS, and the dictionaries it loads
        var statements: [String] = []
        var dictionaries: [String] = []
        for raw in iniText.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("#"), let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "dict", "include":
                if let name = actualName(value) {
                    dictionaries.append(name)
                    statements.append("load \(quoted(name))")
                } else {
                    report.missing.append(value)
                }
            case "set", "adddict":
                let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
                if parts.count == 2 { statements.append("\(key == "set" ? "setstr" : "adddictstr") \(parts[0]) \(quoted(parts[1]))") }
            case "text":
                // Kawari 7: text : entry file. Kawari 8's textload takes them the same way round.
                let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
                if parts.count == 2, let name = actualName(parts[1]) { statements.append("textload \(parts[0]) \(quoted(name))") }
            case "randomseed":
                statements.append("srand \(value)")
            default:
                break  // debug, security: not needed
            }
        }

        // 2. The dictionaries, rewritten (originals kept)
        let backup = master.appendingPathComponent("kawari7")
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        for name in dictionaries {
            let url = master.appendingPathComponent(name)
            let saved = backup.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
            // Converted before: from the original again, unless the ghost has written the file since (its saved data,
            // already Kawari 8, which is kept as it is)
            func modified(_ u: URL) -> Date { ((try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date) ?? .distantPast }
            let convertedBefore = fm.fileExists(atPath: saved.path)
            if convertedBefore, modified(url) > modified(master.appendingPathComponent("kawarirc.kis")).addingTimeInterval(60) { continue }
            guard let text = read(convertedBefore ? saved : url) else { continue }
            var count = 0
            let converted = convertDictionary(text, rewrites: &count)
            guard count > 0 else { continue }
            if !fm.fileExists(atPath: saved.path) { try fm.copyItem(at: url, to: saved) }
            try write(converted, to: url)
            report.files.append(name)
            report.rewrites += count
        }

        // 3. kawarirc.kis: the compatibility script, then the ghost's own setup
        let rc = """
            # Made by Ukagaka Widget from kawari.ini (a Kawari 7 ghost) to run on Kawari 8. The original dictionaries
            # are in kawari7/.
            \(marker)\(version)

            \(compatibilityScript)

            =kis
            \(statements.map { $0 + ";" }.joined(separator: "\n"))
            =end

            """
        try write(rc, to: master.appendingPathComponent("kawarirc.kis"))
        return report
    }

    // MARK: The compatibility script

    /// What Kawari 7 did itself, in Kawari 8 script
    static let compatibilityScript = """
        System.Callback.OnGET : $(K7OnGET)
        System.Callback.OnNOTIFY : $(K7Request)
        System.Callback.OnLoad : $(K7Load)
        System.Callback.OnUnload : ${system.OnUnload}

        # Seconds of "can talk" between random talks (OnSecondChange); a ghost can set its own
        K7.TalkInterval : 30

        =kis
        # system.* holds the request, as in Kawari 7
        function K7Request $(
        \t\(["Reference0", "Reference1", "Reference2", "Reference3", "Reference4", "Reference5", "Reference6",
             "Reference7", "Sender", "Charset"].map { "clear system.\($0); copy System.Request.\($0) system.\($0);" }.joined(separator: "\n\t"))
        );

        function K7Load $(
        \tsetstr K7.TalkCount 0;
        \treturn ${system.OnLoad};
        );

        # An event: event.<ID>, else an entry named <ID> (resources such as sakura.recommendsites), else random talk
        # on the timer
        function K7OnGET $(
        \tK7Request;
        \tsetstr @id ${System.Request.ID};
        \tif $[ ${@id} == "OnAITalk" ] $(return ${sentence});
        \tif $(size event.${@id}) $(
        \t\tsetstr @script ${event.${@id}};
        \t\tif $[ ${@script} != "" ] $(return ${@script});
        \t);
        \tif $[ ${@id} == "OnSecondChange" ] $(
        \t\tif $[ ${System.Request.Reference3} != 1 ] $(return);
        \t\tinc K7.TalkCount;
        \t\tif $[ ${K7.TalkCount} < ${K7.TalkInterval} ] $(return);
        \t\tsetstr K7.TalkCount 0;
        \t\treturn ${sentence};
        \t);
        \tif $(match_at ${@id} "On" 0) $(return);
        \tif $(size ${@id}) $(return $(entry ${@id}));
        );

        # Kawari 7 commands Kawari 8 dropped
        # $(? a b c): one of its words
        function K7Choice $(
        \tif $[ $(size @arg) <= 1 ] $(return);
        \treturn $@arg[$[ $(rand $[ $(size @arg) - 1 ]) + 1 ]];
        );
        # ${a&b} as conversions before version 4 wrote it, which a ghost's saved files may still have
        function K7And $(
        \tif $[ $(size @arg) == 3 ] $(return ${$@arg[1]&$@arg[2]});
        \tif $[ $(size @arg) == 4 ] $(return ${$@arg[1]&$@arg[2]&$@arg[3]});
        );
        # expr index text chars: where the first of the chars is in the text, from 1; 0 if none
        function K7Index $(
        \tif $[ $(size @arg) < 3 ] $(return 0);
        \tsetstr @best -1;
        \tsetstr @i 0;
        \twhile $[ ${@i} < $(length $@arg[2]) ] $(
        \t\tsetstr @at $(match $@arg[1] $(char_at $@arg[2] ${@i}));
        \t\tif $[ ${@at} >= 0 && ( ${@best} < 0 || ${@at} < ${@best} ) ] $(setstr @best ${@at});
        \t\tinc @i;
        \t);
        \treturn $[ ${@best} + 1 ];
        );
        # A number as Kawari 7 read it: empty is 0
        function K7Num $(
        \tif $[ $(size @arg) < 2 || $@arg[1] == "" ] $(return 0);
        \treturn $@arg[1];
        );
        # $(split entry text delim): the parts as entry.1, entry.2, ... (Kawari 8 keeps them as entry's words)
        function K7Split $(
        \tif $[ $(size @arg) < 3 ] $(return);
        \tsplit @parts $@arg[2] $@arg[3];
        \tsetstr @i 0;
        \twhile $[ ${@i} < $(size @parts) ] $(
        \t\tsetstr $@arg[1].$[ ${@i} + 1 ] $@parts[${@i}];
        \t\tinc @i;
        \t);
        \tsetstr $@arg[1].size $(size @parts);
        );
        =end
        """

    // MARK: Rewriting dictionaries

    /// A dictionary rewritten for Kawari 8, line by line: `names : words` with names Kawari 8 accepts and scripts
    /// rewritten. Lines Kawari 8 can't read become comments: match entries (`["word"] : …`, Kawari 7's replies to
    /// other ghosts, which Kawari 8 dropped) and stray text that isn't an entry (Kawari 7 skipped it).
    static func convertDictionary(_ text: String, rewrites: inout Int) -> String {
        text.components(separatedBy: "\n").map { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return line }
            // Already Kawari 8 (a script zone): converting again changes nothing
            if trimmed == "=kis" || trimmed == "=end" { return line }
            if trimmed.hasPrefix("[") {
                rewrites += 1
                return "# (Kawari 7 match entry) " + line
            }
            guard let colon = definitionColon(line) else {
                rewrites += 1
                return "# (Kawari 7) " + line
            }
            let names = line[..<colon]
            let fixedNames = names.split(separator: ",", omittingEmptySubsequences: true)
                .map { entryName(String($0).trimmingCharacters(in: .whitespaces)) }
                .filter { !$0.isEmpty }
            guard !fixedNames.isEmpty else {
                rewrites += 1
                return "# (Kawari 7) " + line
            }
            if fixedNames != names.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) { rewrites += 1 }
            var words = String(line[line.index(after: colon)...])
            // Control characters (a stray one in Nini-tan's dictionary) Kawari 8 won't read
            let clean = String(words.unicodeScalars.filter { $0.value >= 0x20 || $0 == "\t" || $0 == "\r" }.map(Character.init))
            if clean != words { words = clean; rewrites += 1 }
            // A lone " (Kawari 7 read it as a character) would start a string that never ends: the last one is made a
            // character
            if let lone = loneQuote(words) {
                words.replaceSubrange(lone...lone, with: "”")
                rewrites += 1
            }
            // A script left open at the end of the line (Kawari 7 closed it there)
            let closed = closingAdded(words)
            if closed != words { words = closed; rewrites += 1 }
            return fixedNames.joined(separator: ",") + " :" + convertText(words, rewrites: &rewrites, plain: true)
        }.joined(separator: "\n")
    }

    /// The " left without a partner, if the line has an odd number of them (escaped ones in strings, \", don't count):
    /// the last one
    static func loneQuote(_ text: String) -> String.Index? {
        var inside = false, count = 0
        var last: String.Index?
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if inside, c == "\\", text.index(after: i) < text.endIndex, "\"\\".contains(text[text.index(after: i)]) {
                i = text.index(i, offsetBy: 2)
                continue
            }
            if c == "\"" { inside.toggle(); count += 1; last = i }
            i = text.index(after: i)
        }
        return count % 2 == 1 ? last : nil
    }

    /// `text` with the scripts it leaves open closed at its end (before a line's \r), and a `${` at the very end (an
    /// unfinished word) dropped
    static func closingAdded(_ text: String) -> String {
        var body = text, tail = ""
        if body.hasSuffix("\r") { body.removeLast(); tail = "\r" }
        if body.hasSuffix("${") { body.removeLast(2) }
        let chars = Array(body)
        var missing: [Character] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "\"" {
                i = (quoteEnd(chars, from: i) ?? chars.count) + 1
                continue
            }
            if chars[i] == "$", i + 1 < chars.count, "({".contains(chars[i + 1]) {
                if let end = closing(chars, from: i + 1) {
                    i = end + 1
                } else {
                    // Open to the end: closed there, with what's open inside it
                    missing = Self.openings(chars, from: i + 1)
                    break
                }
                continue
            }
            i += 1
        }
        return body + String(missing.reversed()) + tail
    }

    /// The closers needed, innermost last, for the scripts open from `open` to the end of `chars`
    static func openings(_ chars: [Character], from open: Int) -> [Character] {
        let pairs: [Character: Character] = ["(": ")", "{": "}", "[": "]"]
        var stack: [Character] = []
        var i = open, quote = false
        while i < chars.count {
            let c = chars[i]
            if quote {
                if c == "\\", i + 1 < chars.count, chars[i + 1] == "\"" || chars[i + 1] == "\\" { i += 2; continue }
                if c == "\"" { quote = false }
            } else if c == "\"" {
                quote = true
            } else if i == open || (i > 0 && chars[i - 1] == "$" && pairs[c] != nil) {
                stack.append(pairs[c]!)
            } else if c == stack.last {
                stack.removeLast()
            }
            i += 1
        }
        return stack
    }

    /// The colon ending an entry's names: the first one outside quotes and scripts, before any script starts
    static func definitionColon(_ line: String) -> String.Index? {
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == ":" { return i }
            if c == "$" || c == "\"" { return nil }
            i = line.index(after: i)
        }
        return nil
    }

    /// An entry name as Kawari 8 accepts it: `system-X` is `system.X`, and characters Kawari 8 doesn't allow in names
    /// (`-` and the like) are `_`, as Kawari 8 itself encodes names
    static func entryName(_ name: String) -> String {
        var n = name
        if n.hasPrefix("system-") { n = "system." + n.dropFirst("system-".count) }
        return String(n.map { c -> Character in
            if !c.isASCII { return c }
            return c.isLetter || c.isNumber || "._?@".contains(c) ? c : "_"
        })
    }

    /// A plain name (no substitutions in it) that may need renaming
    static func isPlainName(_ word: String) -> Bool {
        !word.isEmpty && !word.contains("$") && !word.contains("\"") && word.allSatisfy { !$0.isASCII || $0.isLetter || $0.isNumber || "._?@-&".contains($0) }
    }

    /// Text with every `$( … )` script in it rewritten. `plain`: an entry's words, where Kawari 7 read `(`, `)`, `'` and
    /// `$[` as characters while Kawari 8 reads them as script: they're quoted.
    static func convertText(_ text: String, rewrites: inout Int, plain: Bool = false) -> String {
        let chars = Array(text)
        var out = ""
        var i = 0
        while i < chars.count {
            if plain {
                if chars[i] == "\"", let end = quoteEnd(chars, from: i) {
                    out += String(chars[i...end])
                    i = end + 1
                    continue
                }
                // $[ with a space is an expression this converter wrote (converting again leaves it), else text
                if chars[i] == "$", i + 1 < chars.count, chars[i + 1] == "[",
                   !(i + 2 < chars.count && chars[i + 2] == " "), let end = closing(chars, from: i + 1) {
                    out += Self.literal(String(chars[i...end]))
                    rewrites += 1
                    i = end + 1
                    continue
                }
                // By its first code point: a half-width ﾟ joins the bracket before it into one Character, "(ﾟ"
                if let first = chars[i].unicodeScalars.first, "()'".unicodeScalars.contains(first) {
                    out += Self.literal(String(chars[i]))
                    rewrites += 1
                    i += 1
                    continue
                }
            }
            if chars[i] == "$", i + 1 < chars.count, chars[i + 1] == "(", let end = closing(chars, from: i + 1) {
                let body = String(chars[(i + 2)..<end])
                out += convertScript(body, rewrites: &rewrites)
                i = end + 1
            } else if chars[i] == "$", i + 1 < chars.count, chars[i + 1] == "{", let end = closing(chars, from: i + 1) {
                // ${name}: renamed like the entry it refers to; ${a&b} (a word in both a and b) is the same in Kawari 8
                let body = String(chars[(i + 2)..<end])
                if isPlainName(body) && body.contains("&") {
                    let fixed = body.split(separator: "&").map { entryName(String($0)) }.joined(separator: "&")
                    if fixed != body { rewrites += 1 }
                    out += "${" + fixed + "}"
                } else if isPlainName(body) {
                    let name = entryName(body)
                    if name != body { rewrites += 1 }
                    out += "${" + name + "}"
                } else {
                    out += "${" + convertText(body, rewrites: &rewrites) + "}"
                }
                i = end + 1
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    /// The index of the bracket closing the one at `open` (the `(`, `{` or `[` after a `$`), skipping quoted text and
    /// nested `$(`, `${`, `$[`. A bare `(` doesn't nest: Kawari 7's expr groups with `(` and a quoted `")"`.
    static func closing(_ chars: [Character], from open: Int) -> Int? {
        let pairs: [Character: Character] = ["(": ")", "{": "}", "[": "]"]
        guard pairs[chars[open]] != nil else { return nil }
        var stack: [Character] = []
        var i = open
        var quote = false
        while i < chars.count {
            let c = chars[i]
            if quote {
                if c == "\\", i + 1 < chars.count, chars[i + 1] == "\"" || chars[i + 1] == "\\" { i += 2; continue }
                if c == "\"" { quote = false }
            } else if c == "\"" {
                quote = true
            } else if i == open || (i > 0 && chars[i - 1] == "$" && pairs[c] != nil) {
                stack.append(pairs[c]!)
            } else if c == stack.last {
                stack.removeLast()
                if stack.isEmpty { return i }
            }
            i += 1
        }
        return nil
    }

    /// One `$( … )`: its statements (separated by `;`), each rewritten. Returns the whole replacement, `$(` included.
    static func convertScript(_ body: String, rewrites: inout Int) -> String {
        let statements = split(body, at: ";").map { words($0).map { convertText($0, rewrites: &rewrites) } }
        // A lone test or expression is replaced by the expression itself
        if statements.count == 1, let expression = expression(statements[0]) {
            rewrites += 1
            return "$[ \(expression) ]"
        }
        let converted = statements.map { args -> String in
            // A test or expr among other statements: its value, through echo (a statement's first word is a command)
            if let expression = expression(args) {
                rewrites += 1
                return "echo $[ \(expression) ]"
            }
            guard let rewritten = rewrite(args) else { return args.joined(separator: " ") }
            rewrites += 1
            return rewritten.joined(separator: " ")
        }
        return "$(" + converted.joined(separator: "; ") + ")"
    }

    /// A Kawari 7 test (`[ a -eq b ]`) or `expr` as a Kawari 8 expression, or nil if it's neither
    static func expression(_ args: [String]) -> String? {
        guard let command = args.first else { return nil }
        if command == "[" {
            let inner = Array(args.dropFirst().prefix { $0 != "]" })
            return expressionTokens(inner)
        }
        guard command == "expr", args.count > 1 else { return nil }
        let rest = Array(args.dropFirst())
        // expr's string functions became commands
        switch rest[0] {
        case "substr" where rest.count == 4: return "$(substr \(rest[1]) \(rest[2]) \(rest[3]))"
        case "length" where rest.count == 2: return "$(length \(rest[1]))"
        // expr find text part: the position, 0 if not found (Kawari 8's match gives -1)
        case "find" where rest.count == 3, "findpos" where rest.count == 3: return "$(match \(rest[1]) \(rest[2])) + 1"
        // expr index text chars: where the first of the chars is (from 1), 0 if none
        case "index" where rest.count == 3: return "$(K7Index \(rest[1]) \(rest[2]))"
        default: return expressionTokens(rest)
        }
    }

    /// Kawari 7 test/expr operands and operators as a Kawari 8 expression: operators renamed, bare words quoted
    static func expressionTokens(_ tokens: [String]) -> String {
        let operators: [String: String] = [
            "=": "==", "==": "==", "!=": "!=", "-eq": "==", "-ne": "!=", "-gt": ">", "-ge": ">=", "-lt": "<", "-le": "<=",
            "<": "<", ">": ">", "<=": "<=", ">=": ">=", "-a": "&&", "&": "&&", "&&": "&&", "-o": "||", "|": "||", "||": "||",
            "!": "!", "+": "+", "-": "-", "*": "*", "/": "/", "%": "%", "(": "(", ")": ")", "\\(": "(", "\\)": ")",
            "\")\"": ")", "\"(\"": "(", "=~": "=~", "!~": "!~",
        ]
        var out: [String] = []
        var i = 0
        while i < tokens.count {
            let t = tokens[i]
            // expr's string functions inside an expression
            if t == "length", i + 1 < tokens.count {
                out.append("$(length \(tokens[i + 1]))"); i += 2; continue
            }
            if t == "substr", i + 3 < tokens.count {
                out.append("$(substr \(tokens[i + 1]) \(tokens[i + 2]) \(tokens[i + 3]))"); i += 4; continue
            }
            if t == "index", i + 2 < tokens.count {
                out.append("$(K7Index \(tokens[i + 1]) \(tokens[i + 2]))"); i += 3; continue
            }
            if t == "find" || t == "findpos", i + 2 < tokens.count {
                out.append("( $(match \(tokens[i + 1]) \(tokens[i + 2])) + 1 )"); i += 3; continue
            }
            // Unary string tests
            if (t == "-z" || t == "-n"), i + 1 < tokens.count {
                out.append("\(operand(tokens[i + 1])) \(t == "-z" ? "==" : "!=") \"\"")
                i += 2
                continue
            }
            out.append(operators[t] ?? operand(t))
            i += 1
        }
        // Kawari 7 read an empty value as 0 in numbers (an unset variable -eq 0 was true); Kawari 8 compares it as ""
        let numeric: Set<String> = ["-eq", "-ne", "-gt", "-ge", "-lt", "-le", "+", "-", "*", "/", "%", "<", ">", "<=", ">="]
        if tokens.contains(where: numeric.contains) {
            out = out.map { $0.hasPrefix("$") ? "$(K7Num \($0))" : $0 }
        }
        return out.joined(separator: " ")
    }

    /// An expression operand: substitutions, quoted strings and integers as they are, other words quoted
    static func operand(_ word: String) -> String {
        if word.hasPrefix("\"") || Int(word) != nil { return word }
        guard word.contains("$") else { return "\"" + word.replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        // Substitutions with text joined on (${itemlist}#): the text is quoted, so # isn't a comment
        let chars = Array(word)
        var out = "", text = ""
        func flush() { if !text.isEmpty { out += "\"" + text.replacingOccurrences(of: "\"", with: "\\\"") + "\""; text = "" } }
        var i = 0
        while i < chars.count {
            if chars[i] == "$", i + 1 < chars.count, "({[".contains(chars[i + 1]), let end = closing(chars, from: i + 1) {
                flush()
                out += String(chars[i...end])
                i = end + 1
            } else if chars[i] == "\"", let end = quoteEnd(chars, from: i) {
                flush()
                out += String(chars[i...end])
                i = end + 1
            } else {
                text.append(chars[i])
                i += 1
            }
        }
        flush()
        return out
    }

    /// Commands whose arguments at these positions are entry names (renamed like the entries)
    static let entryArguments: [String: [Int]] = [
        "set": [1], "setstr": [1], "adddict": [1], "adddictstr": [1], "inc": [1], "dec": [1], "clear": [1], "size": [1],
        "entry": [1], "get": [1], "getrandom": [1], "push": [1], "pushstr": [1], "pop": [1], "shift": [1], "unshift": [1],
        "copy": [1, 2], "move": [1, 2], "foreach": [1, 2], "split": [1], "textload": [1], "cleartree": [1],
    ]

    /// One statement rewritten for Kawari 8, or nil if it needs nothing
    static func rewrite(_ original: [String]) -> [String]? {
        guard let command = original.first else { return nil }
        var args = original
        for position in entryArguments[command] ?? [] where position < args.count && isPlainName(args[position]) {
            args[position] = entryName(args[position])
        }
        if command == "save" { for i in args.indices.dropFirst(2) where isPlainName(args[i]) { args[i] = entryName(args[i]) } }
        let renamed = args != original ? args : nil
        switch command {
        case "if":
            // if C T E  ->  if C T else E
            if args.count == 4 && args[3] != "else" { return [args[0], args[1], args[2], "else", args[3]] }
            return renamed
        case "?":
            return ["K7Choice"] + args.dropFirst()
        case "split":
            return ["K7Split"] + args.dropFirst()
        case "get" where args.count == 3:
            // get entry N  ->  get entry[N]
            return ["get", "\(args[1])[\(args[2])]"]
        case "NULL", "pirocall", "enumerate":
            return ["echo", "\"\""]
        default:
            return renamed
        }
    }

    // MARK: Words

    /// `text` split at `separator` outside quotes and brackets
    static func split(_ text: String, at separator: Character) -> [String] {
        let chars = Array(text)
        var parts: [String] = []
        var current = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" || (c == "$" && i + 1 < chars.count && "({[".contains(chars[i + 1])) {
                let start = i
                let end: Int?
                if c == "\"" {
                    end = quoteEnd(chars, from: i)
                } else {
                    end = closing(chars, from: i + 1)
                }
                let stop = end ?? chars.count - 1
                current += String(chars[start...stop])
                i = stop + 1
                continue
            }
            if c == separator {
                parts.append(current)
                current = ""
            } else {
                current.append(c)
            }
            i += 1
        }
        parts.append(current)
        return parts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// A statement's words, split at whitespace outside quotes and brackets
    static func words(_ statement: String) -> [String] {
        let chars = Array(statement)
        var words: [String] = []
        var current = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" || (c == "$" && i + 1 < chars.count && "({[".contains(chars[i + 1])) {
                let end = c == "\"" ? quoteEnd(chars, from: i) : closing(chars, from: i + 1)
                let stop = end ?? chars.count - 1
                current += String(chars[i...stop])
                i = stop + 1
                continue
            }
            if c == " " || c == "\t" || c == "\r" || c == "\n" {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                current.append(c)
            }
            i += 1
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    static func quoteEnd(_ chars: [Character], from open: Int) -> Int? {
        var i = open + 1
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count, chars[i + 1] == "\"" || chars[i + 1] == "\\" { i += 2; continue }
            if chars[i] == "\"" { return i }
            i += 1
        }
        return nil
    }

    // MARK: Files

    /// Text Kawari 8 reads as it is, in a string (its quotes and backslashes escaped)
    static func literal(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func quoted(_ s: String) -> String {
        s.contains(" ") ? "\"" + s + "\"" : s
    }

    /// Kawari 7 dictionaries are Shift_JIS (CP932)
    static func read(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: ShioriCharset.shiftJIS.encoding)
    }

    static func write(_ text: String, to url: URL) throws {
        guard let data = text.data(using: ShioriCharset.shiftJIS.encoding, allowLossyConversion: true) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try data.write(to: url)
    }
}
