import Foundation

/// One step of a script as the stage plays it (Stage_Plan.md phase C). The widget flattens a script into turns
/// (SakuraScript.conversation); the stage needs every step in order, with its timing.
enum ScriptToken: Equatable {
    case text(String)
    /// \0 \h → 0, \1 \u → 1, \p[n] → n
    case speaker(Int)
    /// \s[n]; -1 hides the character
    case surface(Int)
    /// \i[n]: start an animation
    case startAnimation(Int)
    /// \![anim,start|stop|clear|pause|resume,…]: the arguments after "anim"
    case animation([String])
    /// \w1–\w9 (50 ms steps), \_w[ms]: seconds
    case wait(Double)
    /// \__w[ms]: until that long after the script began, in seconds
    case waitSinceStart(Double)
    /// \_q toggles (nil); \![quicksection,true/false] sets
    case quick(Bool?)
    /// \n; \n[half] and \n[percent] give a percentage
    case newline(percent: Int?)
    /// \c: clears the speaker's balloon
    case clear
    /// Clears both balloons: a converted line's page break ([PAGE]), written `\![stage,clearall]`
    case clearAll
    /// \x: waits for a tap
    case waitForClick
    /// \-: the ghost closes once the script has played (as SSP ends it)
    case quit
    /// \q[label,id,…] (or the older \qN[id][label])
    case choice(label: String, id: String, arguments: [String])
    /// \_a[id,…] … \_a
    case anchorStart(id: String, arguments: [String])
    case anchorEnd
    /// \f[…]: the arguments (FontStyle.apply)
    case font(String)
    /// \b[n] / \bN; -1 hides the balloon
    case balloon(Int)
    /// \j[URL] and \![open,browser,URL]
    case link(URL)
    /// \![open,inputbox|passwordinput|dateinput|timeinput|sliderinput|…,id,…]
    case input(kind: String, id: String, arguments: [String])
    /// \![timerraise,ms,repeat,event,references…]
    case timerRaise(delay: Double, repeats: Int, event: String, references: [String])
    /// \![raiseother,ghost,event,references…] / \![notifyother,…]: an event for another ghost on the stage (or all of
    /// them, `__SYSTEM_ALL_GHOST__`)
    case raiseOther(ghost: String, event: String, references: [String], notify: Bool)
    /// \![execute,http-get|http-post|http-head,URL,…]: the command and its arguments (the stage's network, StageNetwork)
    case execute(String, [String])
    /// \![change,shell,name]
    case changeShell(String)
    /// \![change,ghost,name] (another ghost takes this one's place) / \![call,ghost,name] (another ghost joins)
    case changeGhost(String, call: Bool)
    /// \C at the start: add to what's in the balloons instead of starting them afresh
    case appendMode
    /// \![set,choicetimeout,ms] / \![set,balloontimeout,ms] / \![set,otherghosttalk,true|false|before|after] /
    /// \![set,balloonalign,left|right|center|top|bottom|none]: the option and its value
    case option(String, String)
    /// \![set,balloonoffset,x,y]: where the speaker's balloon goes (either relative to the shell's with @)
    case balloonOffset(x: String, y: String)
    /// \_b[file,x,y] / \_b[file,inline]: a picture in the balloon (a file of the ghost's), at a spot or in the text
    case image(file: String, inline: Bool, x: Double, y: Double)
    /// \![bind,category,part,value]: dress-up (value 1 on, 0 off, nil switches)
    case bind(category: String, part: String, value: String?)
    /// \_l[x,y]: moves the text cursor, in balloon pixels (either may be empty, or relative with @)
    case cursor(x: String, y: String)
    /// \_v[file], \8[file], \![sound,play|loop|stop|pause|resume,file]: the command and the file
    case sound(String, String)
    /// \e
    case end

    /// A script as tokens. Tags the stage doesn't act on (\t, \_l, \4, \5, \-, sounds, other \![…] commands) are left out.
    static func tokens(_ script: String) -> [ScriptToken] {
        let prepared = SakuraScript.prepareEngineScript(script)
        let ns = prepared as NSString
        var out = [ScriptToken]()
        var last = 0
        func text(_ s: String) {
            guard !s.isEmpty else { return }
            if case .text(let previous)? = out.last { out[out.count - 1] = .text(previous + s) } else { out.append(.text(s)) }
        }
        for m in SakuraScript.tagRegex.matches(in: prepared, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { text(ns.substring(with: NSRange(location: last, length: m.range.location - last))) }
            last = m.range.location + m.range.length
            let tag = ns.substring(with: m.range)
            if let token = token(for: tag) {
                out.append(token)
                if token == .end { return out }
            }
        }
        if last < ns.length { text(ns.substring(from: last)) }
        return out
    }

    /// The token a tag stands for, or nil for one the stage ignores
    static func token(for tag: String) -> ScriptToken? {
        switch tag {
        case "\\0", "\\h": return .speaker(0)
        case "\\1", "\\u": return .speaker(1)
        case "\\c": return .clear
        case "\\x": return .waitForClick
        case "\\-": return .quit
        case "\\e": return .end
        case "\\_q": return .quick(nil)
        case "\\_a": return .anchorEnd
        case "\\C": return .appendMode
        default: break
        }
        if let n = bracketed(tag, "\\p[").flatMap(Int.init) { return .speaker(n) }
        if tag.hasPrefix("\\s") {
            if let n = bracketed(tag, "\\s[").flatMap(Int.init) { return .surface(n) }
            if tag.count == 3, let n = Int(tag.dropFirst(2)) { return .surface(n) }
        }
        if let n = bracketed(tag, "\\i[").flatMap(Int.init) { return .startAnimation(n) }
        if tag.hasPrefix("\\n") { return .newline(percent: SakuraScript.gapPercent(tag)) }
        if let ms = SakuraScript.waitMilliseconds(tag) {
            return tag.hasPrefix("\\__w") ? .waitSinceStart(Double(ms) / 1000) : .wait(Double(ms) / 1000)
        }
        if tag.hasPrefix("\\q") {
            let parts = SakuraScript.choiceParts(from: tag)
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            return .choice(label: parts[0], id: parts[1], arguments: Array(parts.dropFirst(2)))
        }
        if let inner = bracketed(tag, "\\_a[") {
            let parts = arguments(inner)
            guard let id = parts.first, !id.isEmpty else { return nil }
            return .anchorStart(id: id, arguments: Array(parts.dropFirst()))
        }
        if let inner = bracketed(tag, "\\f[") { return .font(inner) }
        if let inner = bracketed(tag, "\\_b[") {
            let parts = arguments(inner)
            guard let file = parts.first, !file.isEmpty else { return nil }
            let inline = parts.dropFirst().contains { $0.lowercased() == "inline" }
            return .image(file: file, inline: inline, x: parts.count > 1 ? Double(parts[1]) ?? 0 : 0, y: parts.count > 2 ? Double(parts[2]) ?? 0 : 0)
        }
        if let inner = bracketed(tag, "\\_l[") {
            let parts = arguments(inner)
            return .cursor(x: parts.first ?? "", y: parts.count > 1 ? parts[1] : "")
        }
        if let file = bracketed(tag, "\\_v[") ?? bracketed(tag, "\\8[") { return .sound("play", file) }
        if tag.hasPrefix("\\b") {
            if tag == "\\b[-1]" { return .balloon(-1) }
            if let id = SakuraScript.balloonID(tag) { return .balloon(id) }
        }
        if let inner = bracketed(tag, "\\j["), let url = URL(string: inner.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))),
           url.scheme == "http" || url.scheme == "https" {
            return .link(url)
        }
        if let inner = bracketed(tag, "\\![") {
            let args = arguments(inner)
            let name = args.first?.lowercased() ?? ""
            let rest = Array(args.dropFirst())
            switch name {
            case "open" where rest.first?.lowercased() == "browser":
                return rest.count > 1 ? URL(string: rest[1]).map(ScriptToken.link) : nil
            case "open" where (rest.first.map { $0.lowercased() == "inputbox" || $0.lowercased().hasSuffix("input") } ?? false) && rest.count > 1:
                return .input(kind: rest[0].lowercased(), id: rest[1], arguments: Array(rest.dropFirst(2)))
            case "bind" where rest.count >= 1:
                return .bind(category: rest[0], part: rest.count > 1 ? rest[1] : "", value: rest.count > 2 && !rest[2].isEmpty ? rest[2] : nil)
            case "timerraise" where rest.count >= 3:
                return .timerRaise(delay: (Double(rest[0]) ?? 0) / 1000, repeats: Int(rest[1]) ?? 1, event: rest[2], references: Array(rest.dropFirst(3)))
            case "raiseother" where rest.count >= 2, "notifyother" where rest.count >= 2:
                return .raiseOther(ghost: rest[0], event: rest[1], references: Array(rest.dropFirst(2)), notify: name == "notifyother")
            case "execute" where rest.count > 1 && ["http-get", "http-post", "http-head"].contains(rest[0].lowercased()):
                return .execute(rest[0].lowercased(), Array(rest.dropFirst()))
            case "change" where rest.first?.lowercased() == "shell" && rest.count > 1:
                return .changeShell(rest[1])
            case "change" where rest.first?.lowercased() == "ghost" && rest.count > 1:
                return .changeGhost(rest[1], call: false)
            case "call" where rest.first?.lowercased() == "ghost" && rest.count > 1:
                return .changeGhost(rest[1], call: true)
            case "anim":
                return .animation(rest)
            case "set" where rest.count > 2 && rest[0].lowercased() == "balloonoffset":
                return .balloonOffset(x: rest[1], y: rest[2])
            case "set" where rest.count > 1 && ["choicetimeout", "balloontimeout", "otherghosttalk", "balloonalign"].contains(rest[0].lowercased()):
                return .option(rest[0].lowercased(), rest[1])
            case "sound" where !rest.isEmpty:
                return .sound(rest[0].lowercased(), rest.count > 1 ? rest[1] : "")
            case "stage" where rest.first == "clearall":
                return .clearAll
            case "quicksection":
                let value = rest.first?.lowercased() ?? "true"
                return .quick(value == "1" || value == "true")
            default:
                return nil
            }
        }
        return nil
    }

    /// What's inside a tag's brackets, if the tag starts with `prefix` (which ends in "[")
    static func bracketed(_ tag: String, _ prefix: String) -> String? {
        guard tag.hasPrefix(prefix), tag.hasSuffix("]") else { return nil }
        return String(tag.dropFirst(prefix.count).dropLast())
    }

    /// A command's arguments: split at commas outside double quotes, quotes removed ("" is a quote inside them)
    static func arguments(_ inner: String) -> [String] {
        var out = [String](), current = "", quoted = false
        var chars = Array(inner)[...]
        while let c = chars.popFirst() {
            if c == "\"" {
                if quoted, chars.first == "\"" { current.append("\""); chars.removeFirst() } else { quoted.toggle() }
            } else if c == ",", !quoted {
                out.append(current.trimmingCharacters(in: .whitespaces)); current = ""
            } else {
                current.append(c)
            }
        }
        out.append(current.trimmingCharacters(in: .whitespaces))
        return out
    }
}

extension SakuraScript {
    /// An imported line back as a script, so the stage plays converted ghosts (and Mr. Beaver) the same way as
    /// engine output: [SURF:surfaceN] → \s[N], [PAGE] → both balloons cleared, [WAIT:ms] → \_w, [FONT:…] → \f, [BALLOON:n] → \b,
    /// [GAP:%] → \n[%], choices → \q. Variables ([SET:], [CALC:]) are applied when the line is played, not here.
    static func script(from line: GhostConversation) -> String {
        var out = ""
        for turn in line.orderedTurns where !turn.text.isEmpty {
            out += turn.character == 0 ? "\\0" : turn.character == 1 ? "\\1" : "\\p[\(turn.character)]"
            var text = turn.text
            let replacements: [(String, (String) -> String)] = [
                ("\\[SURF:surface(-?\\d+)\\]", { "\\s[\($0)]" }),
                ("\\[WAIT:(\\d+)\\]", { "\\_w[\($0)]" }),
                ("\\[FONT:([^\\]]*)\\]", { "\\f[\($0)]" }),
                ("\\[BALLOON:(\\d+)\\]", { "\\b[\($0)]" }),
                ("\\[GAP:(\\d+)\\]", { "\\n[\($0)]" }),
                ("\\[(?:SET|CALC):[^\\]]*\\]", { _ in "" }),
            ]
            for (pattern, make) in replacements {
                let regex = try! NSRegularExpression(pattern: pattern)
                for m in regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).reversed() {
                    let ns = text as NSString
                    let group = m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
                    text = ns.replacingCharacters(in: m.range, with: make(group))
                }
            }
            out += text.replacingOccurrences(of: "[PAGE]", with: "\\![stage,clearall]").replacingOccurrences(of: "\n", with: "\\n")
        }
        for choice in line.choices ?? [] { out += "\\n\\q[\(choice.label.replacingOccurrences(of: ",", with: " ")),\(choice.id)]" }
        return out + "\\e"
    }
}
