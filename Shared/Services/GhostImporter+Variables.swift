import Foundation

/// The part of a ghost's own logic the widget can follow: variables it sets, and simple conditions on them.
///   Setting: Kawari $(set name value), $(setstr name value), $(inc name [n]), $(dec name [n]) and Satori ＄name<tab>value,
///            ＄name＝expression become [SET:name=value] / [CALC:name=expression] markers in the line's text, carried
///            out when the widget plays the line (GhostDictionary.play) and remembered (GhostMemory.variables).
///   Testing: a Kawari $(if condition then [condition then ...] [else]) whose conditions can be tested splits the line
///            into one version per branch, each with the conditions it needs (GhostConversation.when); Satori jumps
///            (＞target<tab>condition) do the same (see followJumps). The widget plays the version whose conditions hold.
/// Conditions that can be tested compare the ghost's own variables (`knownVariables`), the time and plain values.
/// Anything else (system.* values, $(expr ...), loops, ...) is dropped, as before.
extension GhostImporter {
    // MARK: Known variables

    // A variable can be tested only if the widget can set it: a ghost that works a value out from what the user typed
    // in (their age from their birth year, say) would otherwise always be tested against 0.

    /// Kawari: names the ghost sets in a way the widget keeps (see variableMarker), plus every entry name (entries and
    /// variables are the same thing there)
    static func kawariVariableNames(_ dictionary: [String: [String]]) -> Set<String> {
        var names = Set(dictionary.keys)
        for value in dictionary.values.joined() where value.contains("$(") {
            for statement in allStatements(in: value) where variableMarker(statement) != nil { names.insert(statement[1]) }
        }
        return names.filter(isVariableName)
    }

    /// Every statement in a text's $(...) commands, including those nested in other commands' words
    static func allStatements(in text: String, depth: Int = 0) -> [[String]] {
        guard depth < 8, text.contains("$(") else { return [] }
        let chars = Array(text)
        return commandSpans(chars).flatMap { span -> [[String]] in
            let statements = kawariStatements(String(chars[span.lowerBound + 2 ..< span.upperBound - 1]))
            return statements + statements.joined().flatMap { allStatements(in: $0, depth: depth + 1) }
        }
    }

    /// Satori: names set with ＄ to a value (anything), or to a sum the widget can work out (see isArithmetic)
    static func satoriVariableNames(_ texts: [String]) -> Set<String> {
        var assignments = [String: [(value: String, calculated: Bool)]]()
        for text in texts {
            for line in text.components(separatedBy: .newlines) where line.hasPrefix("＄") || line.hasPrefix("$") {
                if let set = satoriAssignment(line) { assignments[set.name, default: []].append((set.value, set.calculated)) }
            }
        }
        let assigned = Set(assignments.keys)
        return Set(assignments.filter { $0.value.contains { !$0.calculated || isArithmetic(satoriFillIns($0.value), over: assigned) } }.keys)
    }

    /// Whether an expression is numbers and + - * / % over the given variables and the date and time
    static func isArithmetic(_ expression: String, over names: Set<String>) -> Bool {
        let ns = expression as NSString
        var rest = expression
        for m in referenceRegex.matches(in: expression, range: NSRange(location: 0, length: ns.length)) where names.contains(ns.substring(with: m.range(at: 1))) {
            rest = rest.replacingOccurrences(of: ns.substring(with: m.range), with: "")
        }
        rest = rest.replacingOccurrences(of: "%(?:year|month|day|hour|minute|second)", with: "", options: .regularExpression)
        return rest.allSatisfy { "0123456789０１２３４５６７８９+-*/%＋－−＊×／÷％. 　".contains($0) }
    }

    /// A name that can be kept as a variable: no spaces or syntax, and not a Kawari @local (those last one script)
    static func isVariableName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("@") && name.rangeOfCharacter(from: CharacterSet(charactersIn: "[]=$(){}\"（）;").union(.whitespacesAndNewlines)) == nil
    }

    /// A test can be followed if every ${name} in it is one of the ghost's variables or one of the widget's memory words
    func isTestable(_ text: String) -> Bool {
        let ns = text as NSString
        return Self.referenceRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)).allSatisfy {
            let name = ns.substring(with: $0.range(at: 1))
            return knownVariables.contains(name) || name.hasPrefix("memory.")
        }
    }

    // MARK: Lines with conditions

    // A script carrying conditions for every line made from it (Satori's jumps): the conditions as JSON between two
    // private-use characters at the very start. parseTextForDialogues takes them off again.
    static let conditionsOpen = "\u{E010}", conditionsClose = "\u{E011}"

    static func withConditions(_ script: String, _ when: [GhostCondition]) -> String {
        guard !when.isEmpty, let data = try? JSONEncoder().encode(when), let json = String(data: data, encoding: .utf8) else { return script }
        return conditionsOpen + json + conditionsClose + script
    }

    static func takeConditions(_ text: String) -> (text: String, when: [GhostCondition]) {
        guard text.hasPrefix(conditionsOpen), let close = text.range(of: conditionsClose),
              let when = try? JSONDecoder().decode([GhostCondition].self, from: Data(text[text.index(after: text.startIndex)..<close.lowerBound].utf8))
        else { return (text, []) }
        return (String(text[close.upperBound...]), when)
    }

    /// Conditions that can never all hold (x and not x), from nested $(if ...)s testing the same thing
    static func contradicts(_ when: [GhostCondition]) -> Bool {
        when.contains { when.contains($0.negated) }
    }

    // MARK: Kawari

    /// The top-level $(...) commands in a script, as ranges of `chars` (end exclusive). Quoted text inside a command is
    /// skipped, as in GhostDictionary.stripCommands.
    static func commandSpans(_ chars: [Character]) -> [Range<Int>] {
        var spans = [Range<Int>]()
        var i = 0
        while i < chars.count {
            guard chars[i] == "$", i + 1 < chars.count, chars[i + 1] == "(" else { i += 1; continue }
            var depth = 1, quoted = false, j = i + 2
            while j < chars.count {
                let c = chars[j]
                if c == "\"" { quoted.toggle() }
                else if !quoted && c == "$" && j + 1 < chars.count && chars[j + 1] == "(" { depth += 1; j += 2; continue }
                else if !quoted && c == ")" { depth -= 1; if depth == 0 { break } }
                j += 1
            }
            guard j < chars.count else { break }
            spans.append(i ..< j + 1)
            i = j + 1
        }
        return spans
    }

    static let closerFor: [Character: Character] = ["(": ")", "{": "}", "[": "]"]

    /// A command's inside split into statements (at ;) and each into words (at spaces), keeping quoted text and nested
    /// $(...), ${...}, $[...] whole: "set a 1 ; inc b" -> [["set", "a", "1"], ["inc", "b"]]
    static func kawariStatements(_ inner: String) -> [[String]] {
        var statements = [[String]](), words = [String](), word = ""
        var closers = [Character](), quoted = false
        let chars = Array(inner)
        var i = 0
        func endWord() { if !word.isEmpty { words.append(word); word = "" } }
        while i < chars.count {
            let c = chars[i]
            if c == "\"" { quoted.toggle() }
            else if !quoted, c == "$", i + 1 < chars.count, let closer = closerFor[chars[i + 1]] {
                closers.append(closer); word.append(c); word.append(chars[i + 1]); i += 2; continue
            }
            else if !quoted, let last = closers.last, c == last { closers.removeLast() }
            else if !quoted && closers.isEmpty && (c.isWhitespace || c == ";") {
                endWord()
                if c == ";" && !words.isEmpty { statements.append(words); words = [] }
                i += 1; continue
            }
            word.append(c)
            i += 1
        }
        endWord()
        if !words.isEmpty { statements.append(words) }
        return statements
    }

    /// A word with its quotes taken off (outside nested commands): "\"見切れ\"" -> 見切れ; $(set x 0)"text" -> $(set x 0)text
    static func unquote(_ word: String) -> String {
        var out = "", depth = 0, quoted = false
        let chars = Array(word)
        for (i, c) in chars.enumerated() {
            if c == "\"" && depth == 0 { continue }
            if c == "\"" { quoted.toggle() }
            else if !quoted && c == "$" && i + 1 < chars.count && "({[".contains(chars[i + 1]) { depth += 1 }
            else if !quoted && depth > 0 && ")}]".contains(c) { depth -= 1 }
            out.append(c)
        }
        return out
    }

    static let wordOnlyRegex = try! NSRegularExpression(pattern: "^\\$\\{([^${}()]+)\\}$")

    /// One side of a comparison: a ${name}, or a plain value (quotes removed); nil for anything computed
    func comparisonSide(_ word: String) -> String? {
        let ns = word as NSString
        if Self.wordOnlyRegex.firstMatch(in: word, range: NSRange(location: 0, length: ns.length)) != nil { return word }
        let value = Self.unquote(word)
        return value.contains("$") ? nil : value
    }

    /// A Kawari condition the widget can test: ${name} (true when set to something other than "", 0 or false), or
    /// $[ a op b ] / $([ a op b ]) with == != < > <= >= or -eq -ne -lt -gt -le -ge
    func kawariCondition(_ word: String) -> GhostCondition? {
        let ns = word as NSString
        if Self.wordOnlyRegex.firstMatch(in: word, range: NSRange(location: 0, length: ns.length)) != nil {
            return isTestable(word) ? GhostCondition(lhs: word, op: "true") : nil
        }
        var inner: Substring
        if word.hasPrefix("$([") && word.hasSuffix("])") { inner = word.dropFirst(3).dropLast(2) }
        else if word.hasPrefix("$[") && word.hasSuffix("]") { inner = word.dropFirst(2).dropLast(1) }
        else { return nil }
        let parts = Self.kawariStatements(String(inner))
        let ops = ["==": "==", "!=": "!=", "<": "<", ">": ">", "<=": "<=", ">=": ">=",
                   "-eq": "==", "-ne": "!=", "-lt": "<", "-gt": ">", "-le": "<=", "-ge": ">="]
        guard parts.count == 1, parts[0].count == 3, let op = ops[parts[0][1]],
              let lhs = comparisonSide(parts[0][0]), let rhs = comparisonSide(parts[0][2]), isTestable(lhs + rhs) else { return nil }
        return GhostCondition(lhs: lhs, op: op, rhs: rhs)
    }

    /// The branches of a $(if ...) command whose conditions can all be tested: each branch's text with the conditions
    /// it needs (the earlier conditions failing, its own holding). `if c then` without an else gets an empty else.
    func ifBranches(_ words: [String]) -> [(text: String, when: [GhostCondition])]? {
        guard words.first == "if", words.count >= 3 else { return nil }
        let args = Array(words.dropFirst())
        var branches = [(text: String, when: [GhostCondition])](), failed = [GhostCondition]()
        var i = 0
        while i + 1 < args.count {
            guard let condition = kawariCondition(args[i]) else { return nil }
            branches.append((Self.unquote(args[i + 1]), failed + [condition]))
            failed.append(condition.negated)
            i += 2
        }
        branches.append((i < args.count ? Self.unquote(args[i]) : "", failed))
        return branches
    }

    /// The versions of a Kawari script, one per branch of each $(if ...) that can be tested (up to `limit` versions;
    /// past that, and for conditions that can't be tested, the command is left to be dropped as before).
    func kawariVersions(_ script: String, limit: Int = 8) -> [(script: String, when: [GhostCondition])] {
        guard script.contains("$(") else { return [(script, [])] }
        var done = [(script: String, when: [GhostCondition])](), queue = [(script: script, when: [GhostCondition]())]
        while !queue.isEmpty {
            let (s, when) = queue.removeFirst()
            let chars = Array(s)
            var split: (span: Range<Int>, branches: [(text: String, when: [GhostCondition])])?
            for span in Self.commandSpans(chars) {
                let words = Self.kawariStatements(String(chars[span.lowerBound + 2 ..< span.upperBound - 1]))
                if words.count == 1, let branches = ifBranches(words[0]) { split = (span, branches); break }
            }
            guard let split, done.count + queue.count + split.branches.count <= limit else { done.append((s, when)); continue }
            for branch in split.branches {
                let combined = when + branch.when
                if Self.contradicts(combined) { continue }
                queue.append((String(chars[..<split.span.lowerBound]) + branch.text + String(chars[split.span.upperBound...]), combined))
            }
        }
        return done
    }

    /// A Kawari statement as a marker: set/setstr with a plain value, inc/dec by a whole number. nil for anything else.
    static func variableMarker(_ words: [String]) -> String? {
        guard words.count >= 2, isVariableName(words[1]) else { return nil }
        let name = words[1]
        switch words[0] {
        case "set", "setstr":
            guard words.count == 3 else { return nil }
            let value = unquote(words[2])
            guard !value.contains("$"), !value.contains("]") else { return nil }
            return "[SET:\(name)=\(value)]"
        case "inc", "dec":
            guard words.count <= 3 else { return nil }
            let amount = words.count == 3 ? Int(unquote(words[2])) : 1
            guard let amount else { return nil }
            return "[CALC:\(name)=${\(name)}\(words[0] == "inc" ? "+" : "-")\(amount)]"
        default:
            return nil
        }
    }

    /// Replaces each top-level $(...) made of statements that set variables with their markers. Statements in it that
    /// can't be kept are dropped; a command with none that can be kept is left as it is (to be dropped as before).
    static func convertVariableCommands(_ script: String) -> String {
        guard script.contains("$(") else { return script }
        let chars = Array(script)
        var out = "", last = 0
        for span in commandSpans(chars) {
            let statements = kawariStatements(String(chars[span.lowerBound + 2 ..< span.upperBound - 1]))
            let markers = statements.compactMap(variableMarker)
            guard !markers.isEmpty else { continue }
            out += String(chars[last ..< span.lowerBound]) + markers.joined()
            last = span.upperBound
        }
        return out + String(chars[last...])
    }

    // MARK: Satori

    /// ＄name<tab>value (a string) or ＄name＝expression (calculated): the name, the value or expression, and which
    static func satoriAssignment(_ line: String) -> (name: String, value: String, calculated: Bool)? {
        let body = String(line.dropFirst()).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        let separator = body.firstIndex { $0 == "\t" || $0 == "　" || $0 == " " }
        let equals = body.firstIndex { $0 == "＝" || $0 == "=" }
        if let equals, separator.map({ equals < $0 }) ?? true {
            let name = String(body[..<equals]).trimmingCharacters(in: .whitespaces)
            return isVariableName(name) ? (name, String(body[body.index(after: equals)...]).trimmingCharacters(in: .whitespaces), true) : nil
        }
        guard let separator else { return nil }
        let name = String(body[..<separator])
        return isVariableName(name) ? (name, String(body[body.index(after: separator)...]).trimmingCharacters(in: .whitespaces), false) : nil
    }

    /// A Satori jump condition the widget can test: "（name）＜５", "２＜（count）", "（flag）==１", "（更新）==通常", or a
    /// bare "（flag）". [] for no condition (always); nil when it can't be tested.
    func satoriCondition(_ condition: String) -> [GhostCondition]? {
        let c = condition.trimmingCharacters(in: .whitespaces)
        if c.isEmpty { return [] }
        let ops = [("＜＝", "<="), ("＞＝", ">="), ("！＝", "!="), ("＝＝", "=="), ("<=", "<="), (">=", ">="), ("!=", "!="), ("==", "=="),
                   ("＜", "<"), ("＞", ">"), ("<", "<"), (">", ">"), ("＝", "=="), ("=", "==")]
        // The first operator in the text; at the same place, the longer one
        let found = ops.compactMap { op -> (range: Range<String.Index>, op: String)? in c.range(of: op.0).map { ($0, op.1) } }
            .min { $0.range.lowerBound < $1.range.lowerBound }
        let condition: GhostCondition
        if let found {
            let lhs = Self.satoriFillIns(String(c[..<found.range.lowerBound])).trimmingCharacters(in: .whitespaces)
            let rhs = Self.satoriFillIns(String(c[found.range.upperBound...])).trimmingCharacters(in: .whitespaces)
            guard !lhs.isEmpty, !rhs.isEmpty else { return nil }
            condition = GhostCondition(lhs: lhs, op: found.op, rhs: rhs)
        } else {
            condition = GhostCondition(lhs: Self.satoriFillIns(c), op: "true")
        }
        // Expression changes ((5) -> \s[5]) or anything else that isn't a fill-in or a value can't be tested
        guard !(condition.lhs + condition.rhs).contains("\\"), isTestable(condition.lhs + condition.rhs) else { return nil }
        return [condition]
    }

    /// A Satori block played as Satori would: on through its jumps (＞target<tab>condition), taking the first whose
    /// condition holds, and playing alone when none does. Each way through is a version with the conditions it needs.
    /// Hour conditions are decided here when `hour` is given (greetings are kept per hour); conditions that can't be
    /// tested count as not holding. `maxTargets` limits how many of a target's alternatives (blocks with the same
    /// name) are followed.
    func followJumps(_ block: [String], named: [String: [[String]]], hour: Int?, depth: Int = 0, maxTargets: Int = .max) -> [(lines: [String], when: [GhostCondition])] {
        let jumps = block.filter { $0.hasPrefix("＞") || $0.hasPrefix(">") }
        if jumps.isEmpty || depth >= 4 { return [(block, [])] }
        // The ways every jump so far can have not been taken (each a set of conditions that all hold)
        var versions = [(lines: [String], when: [GhostCondition])](), failed: [[GhostCondition]] = [[]]
        for jump in jumps {
            let parts = jump.dropFirst().replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
                .split(separator: "\t", maxSplits: 1).map(String.init)
            guard let target = parts.first?.trimmingCharacters(in: .whitespaces), !target.isEmpty else { continue }
            let text = parts.count > 1 ? parts[1] : ""
            // A target built from the date or time (＞（現在月）月（現在日）日): each block it can name, when it's that date
            let targets: [(name: String, when: [GhostCondition])]
            if target.contains("（") {
                guard let built = Self.builtTargets(target, among: named.keys) else { continue }
                targets = built
            } else {
                targets = [(target, [])]
            }
            let tested: [GhostCondition]
            if let hour, let limit = Self.hourLimit(text) {
                guard hour < limit else { continue }
                tested = []
            } else if let condition = satoriCondition(text) {
                tested = condition
            } else {
                continue
            }
            let followed = targets.flatMap { target in
                // Its blocks (and their own header conditions, ＊name<tab>condition)
                (named[target.name] ?? []).prefix(maxTargets).compactMap(headerCondition).flatMap { lines, header in
                    followJumps(lines, named: named, hour: hour, depth: depth + 1).map { (lines: $0.lines, when: target.when + header + $0.when) }
                }
            }
            if followed.isEmpty { continue }
            versions += failed.flatMap { notTaken in
                followed.map { (block + $0.lines, notTaken + tested + $0.when) }
            }.filter { !Self.contradicts($0.when) }
            // Always taken (to a block of its own): nothing after it plays
            let takenWhen = targets.map { tested + $0.when }
            if takenWhen.contains(where: \.isEmpty) { return versions }
            // Not taken: for each target, one of its conditions doesn't hold
            for when in takenWhen {
                failed = failed.flatMap { notTaken in Self.notAll(when).map { notTaken + $0 } }.filter { !Self.contradicts($0) }
                if failed.count > Self.maxFallThroughs { failed = Array(failed.prefix(Self.maxFallThroughs)) }
            }
        }
        versions += failed.map { (block, $0) }
        return versions
    }

    /// How many ways of not taking a block's jumps are kept (date-built targets multiply them)
    static let maxFallThroughs = 64

    /// The ways `conditions` can fail to all hold, without overlapping: the first doesn't, or the first does and the
    /// second doesn't, …
    static func notAll(_ conditions: [GhostCondition]) -> [[GhostCondition]] {
        conditions.indices.map { i in Array(conditions[..<i]) + [conditions[i].negated] }
    }

    /// The blocks a jump target built from the date and time or the ghost's own variables can name
    /// (＞（現在月）月（現在日）日 → 12月25日 when it's 25 December; ＞（季節）の話 → 春の話 when ${季節} is 春): each with the
    /// conditions on %month, %day, ${name}, … it needs. Nil for targets built from anything else.
    static func builtTargets(_ target: String, among names: Dictionary<String, [[String]]>.Keys) -> [(name: String, when: [GhostCondition])]? {
        let builtIns = ["（現在年）": "%year", "（現在月）": "%month", "（現在日）": "%day", "（現在時）": "%hour", "（現在分）": "%minute"]
        var pattern = "^", variables = [String]()
        var numeric = [Bool]()
        var rest = Substring(target)
        while let open = rest.firstIndex(of: "（") {
            pattern += NSRegularExpression.escapedPattern(for: String(rest[..<open]))
            guard let close = rest[open...].firstIndex(of: "）") else { return nil }
            let word = String(rest[open...close])
            if let variable = builtIns[word] {
                pattern += "([0-9０-９]+)"
                variables.append(variable)
                numeric.append(true)
            } else {
                // A variable of the ghost's (a name, not a number, a random number or another expression)
                let filled = satoriFillIns(word)
                guard filled.hasPrefix("${"), filled.hasSuffix("}"), filled.dropFirst(2).dropLast().allSatisfy({ $0 != "{" && $0 != "}" }) else { return nil }
                pattern += "(.+?)"
                variables.append(filled)
                numeric.append(false)
            }
            rest = rest[rest.index(after: close)...]
        }
        pattern += NSRegularExpression.escapedPattern(for: String(rest)) + "$"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return names.sorted().compactMap { name in
            let ns = name as NSString
            guard let m = regex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let when = variables.enumerated().map { i, variable in
                let value = ns.substring(with: m.range(at: i + 1))
                return GhostCondition(lhs: variable, op: "==", rhs: numeric[i] ? String(value.compactMap { $0.wholeNumberValue }.map(String.init).joined()) : value)
            }
            return (name, when)
        }
    }

    /// N in an hour condition, （現在時）＜N
    static func hourLimit(_ condition: String) -> Int? {
        let c = condition.trimmingCharacters(in: .whitespaces)
        guard c.hasPrefix("（現在時）＜") || c.hasPrefix("（現在時）<") else { return nil }
        return Int(c.dropFirst(6).compactMap { $0.wholeNumberValue }.map(String.init).joined())
    }
}
