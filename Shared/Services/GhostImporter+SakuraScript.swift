import Foundation

/// Dictionary text turned into lines: each SakuraScript in it read by SakuraScript.conversation (Shared/Engine).
extension GhostImporter {
    func parseTextForDialogues(_ text: String) -> [GhostConversation] {
        var convos = [GhostConversation]()
        // Conditions for everything in the text (a Satori jump's version; see GhostImporter+Variables)
        let (text, outerWhen) = Self.takeConditions(text)
        
        // A script starts at \0/\h/\1/\u and ends at \e, at a Kawari ", " separator before the next script, or at end of line.
        // Dictionaries (Kawari, YAYA, ...) keep one entry per line, so scripts are matched line by line;
        // matching across the whole file let one entry run on into the next entry's name and commands.
        let scriptPattern = "(?:\\\\0|\\\\h|\\\\1|\\\\u)(.*?)(?:\\\\e|\\s*,\\s*(?=\\\\[01hu])|\\s*,\\s*$|$)"
        guard let scriptRegex = try? NSRegularExpression(pattern: scriptPattern, options: []) else { return convos }

        for line in text.components(separatedBy: .newlines) {
            let nsLine = line as NSString
            for match in scriptRegex.matches(in: line, options: [], range: NSRange(location: 0, length: nsLine.length)) {
                // Leading tag + body, without the terminator
                let bodyEnd = match.range(at: 1).location + match.range(at: 1).length
                var whole = nsLine.substring(with: NSRange(location: match.range.location, length: bodyEnd - match.range.location))
                // A YAYA string literal ('\0...' or "\0..."): its closing quote isn't part of the line
                if match.range.location > 0 {
                    let before = nsLine.substring(with: NSRange(location: match.range.location - 1, length: 1))
                    if before == "'" || before == "\"" {
                        whole = whole.replacingOccurrences(of: "\\s*" + NSRegularExpression.escapedPattern(for: before) + "[\\s,;)]*$", with: "", options: .regularExpression)
                    }
                }
                // YAYA's %(…) embeds: those SakuraScript has a %variable for become it; a line with any other (the
                // engine's own variables, %(reference[0]), %(_tmp)) can only be said by the running engine
                whole = Self.yayaEmbedsAsVariables(whole)
                if whole.contains("%(") { continue }
                // A script that runs on into code (a string joined to something: 'Eval Result = ' + JOIN(…))
                if whole.range(of: "['\"]\\s*\\+", options: .regularExpression) != nil { continue }
                // One version per branch of the $(if ...)s the widget can test, each with the conditions it needs
                for version in kawariVersions(whole) {
                    // Setting variables becomes [SET:]/[CALC:] markers; ${entry} and $(? a b c) are kept and filled in
                    // when the line is shown (GhostDictionary); other $(...) commands can't be run here and are dropped
                    var script = Self.convertVariableCommands(version.script)
                    script = protectExpansions(script)
                    script = GhostDictionary.stripCommands(script)
                    script = script.replacingOccurrences(of: "[\\s,]+$", with: "", options: .regularExpression)

                    var parsed = SakuraScript.conversation(script).mapTexts(restoreExpansions)
                    // Skip scripts that are only surface changes / page breaks (e.g. menus whose \q items were stripped)
                    // and scripts with no words in them (a stray quote, a number left from code: "'", "23")
                    if !Self.hasWords(parsed.orderedTurns.map(\.text).joined()) { continue }
                    let when = outerWhen + version.when
                    if !when.isEmpty { parsed.when = when }
                    convos.append(parsed)
                }
            }
        }

        return convos
    }
    
    /// YAYA embeds with a SakuraScript %variable of the same meaning, which the widget fills in when the line shows
    static let yayaEmbedVariables: [String: String] = [
        "username": "%username", "sakuraname": "%selfname", "selfname": "%selfname", "keroname": "%keroname",
        "charname(0)": "%selfname", "charname(1)": "%keroname", "year": "%year", "month": "%month", "day": "%day",
        "hour": "%hour", "hour12": "%hour", "minute": "%minute", "second": "%second"
    ]

    static func yayaEmbedsAsVariables(_ script: String) -> String {
        guard script.contains("%(") else { return script }
        var s = script
        for (embed, variable) in yayaEmbedVariables { s = s.replacingOccurrences(of: "%(" + embed + ")", with: variable) }
        return s
    }

    /// Whether a line says anything: a letter (any script), or the punctuation a reaction can be made of ("……", "！？")
    static func hasWords(_ text: String) -> Bool {
        visibleText(text).range(of: "[\\p{L}…‥！？!?～]", options: .regularExpression) != nil
    }

    /// What a line shows, without the widget's markers and whitespace (SakuraScript.visibleText)
    static func visibleText(_ text: String) -> String { SakuraScript.visibleText(text) }

    // Placeholders for ${...} / $(? ...) while a script is cleaned and parsed. Private-use characters, so neither the
    // $(...) stripping nor the SakuraScript tag regex touches them; a $(...) command that contains one is still dropped whole.
    static let wordOpen = "\u{E000}", wordClose = "\u{E001}", pickOpen = "\u{E002}", pickClose = "\u{E003}"
    /// $(rand n) / $(randrange a b), kept for GhostDictionary to draw when the line plays
    static let randomOpen = "\u{E004}", randomClose = "\u{E005}"
    
    func protectExpansions(_ script: String) -> String {
        var s = script
        while true {
            var t = s.replacingOccurrences(of: "\\$\\{([^${}()]*)\\}", with: Self.wordOpen + "$1" + Self.wordClose, options: .regularExpression)
            t = t.replacingOccurrences(of: "\\$\\(\\?\\s+([^$(){}]*)\\)", with: Self.pickOpen + "$1" + Self.pickClose, options: .regularExpression)
            t = t.replacingOccurrences(of: "\\$\\((rand(?:range)?\\s+-?\\d+(?:\\s+-?\\d+)?\\s*)\\)", with: Self.randomOpen + "$1" + Self.randomClose, options: .regularExpression)
            if t == s { return s }
            s = t
        }
    }
    
    func restoreExpansions(_ text: String) -> String {
        return text.replacingOccurrences(of: Self.wordOpen, with: "${").replacingOccurrences(of: Self.wordClose, with: "}")
            .replacingOccurrences(of: Self.pickOpen, with: "$(? ").replacingOccurrences(of: Self.pickClose, with: ")")
            .replacingOccurrences(of: Self.randomOpen, with: "$(").replacingOccurrences(of: Self.randomClose, with: ")")
    }
    
    /// A choice tag (SakuraScript.choice)
    static func choice(from tag: String) -> GhostChoice? { SakuraScript.choice(from: tag) }
}
