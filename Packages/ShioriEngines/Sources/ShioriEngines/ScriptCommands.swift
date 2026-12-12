import Foundation

/// The parts of SakuraScript the host acts on before a script is played: `\![...]` commands (raise, embed, notify)
/// and `%` words. Everything else is left for the player.
enum ScriptCommands {
    /// One bracketed tag and where it sits in the script: `\![name,arg,...]`, `\q[title,id]`
    struct Command: Equatable {
        let range: Range<String.Index>
        /// What's inside the brackets, unquoted (for `\![...]`, the command's name first)
        let arguments: [String]

        /// The command's name, for `\![...]`
        var name: String { arguments.first?.lowercased() ?? "" }
    }

    /// Every `\![...]` command in `script`, in order
    static func commands(in script: String) -> [Command] { tags("!", in: script) }

    /// Every choice (`\q[title,id,...]`) in `script`, in order
    static func choices(in script: String) -> [(title: String, id: String)] {
        tags("q", in: script).compactMap { $0.arguments.count >= 2 ? ($0.arguments[0], $0.arguments[1]) : nil }
    }

    /// Every `\name[...]` tag in `script`, in order, with its arguments. An escaped backslash (`\\`) isn't a tag start,
    /// a quoted argument can hold commas (`""` is a quote inside it), and `\]` is a literal bracket.
    static func tags(_ name: String, in script: String) -> [Command] {
        var result: [Command] = []
        var i = script.startIndex
        while i < script.endIndex {
            guard script[i] == "\\" else { i = script.index(after: i); continue }
            let next = script.index(after: i)
            guard next < script.endIndex else { break }
            if script[next] == "\\" { i = script.index(after: next); continue }
            guard script[next...].hasPrefix(name + "[") else { i = next; continue }
            var j = script.index(next, offsetBy: name.count + 1)
            var arguments: [String] = []
            var current = ""
            var quoted = false
            var atStart = true
            var closed = false
            while j < script.endIndex {
                let c = script[j]
                if quoted {
                    if c == "\"" {
                        let after = script.index(after: j)
                        if after < script.endIndex, script[after] == "\"" { current.append("\""); j = script.index(after: after); continue }
                        quoted = false
                    } else {
                        current.append(c)
                    }
                } else if c == "\\", script.index(after: j) < script.endIndex, script[script.index(after: j)] == "]" {
                    current.append("]")
                    j = script.index(after: j)
                } else if c == "\"", atStart {
                    quoted = true
                } else if c == "," {
                    arguments.append(current)
                    current = ""
                    atStart = true
                    j = script.index(after: j)
                    continue
                } else if c == "]" {
                    arguments.append(current)
                    closed = true
                    break
                } else {
                    current.append(c)
                }
                atStart = false
                j = script.index(after: j)
            }
            guard closed else { break }  // unterminated: nothing more to find
            let end = script.index(after: j)
            result.append(Command(range: i..<end, arguments: arguments))
            i = end
        }
        return result
    }

    /// A tag: `\` with a name (`\n`, `\_w`, `\__q`, `\s0`, `\0`, `\!`, `\*`) and an optional `[argument]`
    private static var tag: Regex<Substring> { /\\(?:_{0,2}[A-Za-z](?:[0-9](?![0-9]))?|[0-9!*&+\-])(?:\[(?:\\.|[^\]\\])*\])?/}

    /// Whether a script shows anything: text or a choice, not only surface changes, waits and commands
    static func showsText(_ script: String) -> Bool {
        if script.contains("\\q[") { return true }
        let text = script.replacingOccurrences(of: "\\\\", with: "\u{1}").replacing(tag, with: "")
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The `%` words SakuraScript players fill in (`%username`, `%selfname`, `%month`, …). Longer names are listed
    /// first, so `%selfname2` isn't read as `%selfname` and a 2. `\%` is a literal percent sign and is left alone.
    static func expandWords(in script: String, _ words: [(String, String)]) -> String {
        guard script.contains("%") else { return script }
        let sorted = words.sorted { $0.0.count > $1.0.count }
        var result = ""
        var i = script.startIndex
        while i < script.endIndex {
            let c = script[i]
            if c == "\\" {
                // Copy the escape and the character after it unchanged (\\ and \%)
                let next = script.index(after: i)
                result.append(c)
                if next < script.endIndex, script[next] == "\\" || script[next] == "%" {
                    result.append(script[next])
                    i = script.index(after: next)
                } else {
                    i = next
                }
                continue
            }
            if c == "%", let (word, value) = sorted.first(where: { script[script.index(after: i)...].hasPrefix($0.0) }) {
                result += value
                i = script.index(i, offsetBy: word.count + 1)
                continue
            }
            result.append(c)
            i = script.index(after: i)
        }
        return result
    }
}
