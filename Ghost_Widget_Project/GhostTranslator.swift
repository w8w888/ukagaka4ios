import Foundation
import Combine
import NaturalLanguage
import Translation
import UIKit
import WidgetKit

/// Translates a ghost's lines into English with Apple's on-device Translation framework. This runs in the app, ahead
/// of time: the widget can't translate, so it reads the saved results (dialogues/events/touch/choices.en.json plus the
/// English word bank dictionary.en.json), which Ghost / GhostDictionary prefer when English is applied.
///
/// Each line is translated once, as a template: every fill-in (${entry}, $(? a b c), %keroname, ...) is swapped for a
/// placeholder code (XQ1, XQ2, ...) that the translator passes through, and swapped back afterwards. The words the
/// fill-ins draw from are translated separately into an English word bank, so the widget still picks a fresh word
/// each time, as it does in Japanese. A line whose codes don't survive translation falls back to one fixed version
/// with the words already filled in.
///
/// The user's name is the exception: it's translated as a stand-in name (ロバート -> "Robert"), because a translator
/// keeps a name, and the grammar around it, far more reliably than a code. The stand-in is swapped back to %username,
/// which the widget fills with the user's name when the line is shown.
///
/// Lines are split at expression/page markers and line breaks, and only the Japanese pieces are translated. Every
/// translated piece goes into a cache (TranslationCache, saved every few seconds and whenever it stops), so leaving the
/// app or closing Settings only pauses the work: translating again picks up where it stopped, and phrases are never
/// translated twice. The random talk goes first, and is saved
/// for the widget as soon as it's done, so a long ghost starts speaking English well before it's finished.
@MainActor
final class GhostTranslator: ObservableObject {
    @Published var isTranslating = false
    @Published var progress = 0.0
    @Published var status = ""
    /// The ghost being translated (or last translated)
    @Published private(set) var ghostName = ""
    /// Set by stop(); checked between batches
    private var stopRequested = false

    /// A translation was started for this ghost and hasn't finished (it was stopped, or the app was closed).
    static func isInProgress(ghostName: String) -> Bool {
        UserDefaults.standard.bool(forKey: inProgressKey(ghostName))
    }
    private static func inProgressKey(_ ghostName: String) -> String { "translationInProgress.\(GhostFactory.normalize(ghostName))" }

    /// The ghost's dialogue was replaced (a bundled ghost reinstalled) and its translation kept: shown as unfinished, so
    /// Resume Translation brings it up to date (quickly, since every phrase already translated is in the cache)
    static func markOutdated(ghostName: String) {
        UserDefaults.standard.set(true, forKey: inProgressKey(ghostName))
    }

    /// The ghost was deleted
    static func forget(ghostName: String) {
        UserDefaults.standard.removeObject(forKey: inProgressKey(ghostName))
    }

    /// Stops after the current batch; everything translated so far stays in the cache.
    func stop() {
        stopRequested = true
        status = "Stopping after the current batch..."
    }

    static func isTranslated(ghostName: String, groupURL: URL?) -> Bool {
        guard let g = groupURL else { return false }
        return FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))/dialogues.en.json").path)
    }

    /// A line with its fill-ins replaced by XQ1, XQ2, ...; `replacements[k-1]` is what XQk turns back into
    /// (in English-dictionary syntax) once translated.
    private struct Template {
        var text: String
        var replacements: [String]
        var original: String
    }

    func translate(ghostName: String, groupURL: URL?, session: TranslationSession) async {
        guard let g = groupURL else { return }
        let dir = g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghostName))")
        isTranslating = true; progress = 0; status = "Preparing translation..."; stopRequested = false
        self.ghostName = GhostFactory.normalize(ghostName)
        // Leaving the app: a little more time to finish the batch under way and save it (then it stops, to resume later)
        let background = UIApplication.shared.beginBackgroundTask(withName: "Translation") { [weak self] in self?.stopRequested = true }
        defer {
            isTranslating = false
            UIApplication.shared.endBackgroundTask(background)
        }
        UserDefaults.standard.set(true, forKey: Self.inProgressKey(ghostName))
        do {
            // Asks iOS to download the Japanese -> English language pack if it isn't on the device yet
            try await session.prepareTranslation()

            let dictionary = GhostDictionary.load(ghostName: ghostName, groupURL: groupURL, original: true)
            let dialogues = load([GhostConversation].self, from: dir.appendingPathComponent("dialogues.json")) ?? []
            let events = load([String: [GhostConversation]].self, from: dir.appendingPathComponent("events.json")) ?? [:]
            let touch = load([String: [GhostConversation]].self, from: dir.appendingPathComponent("touch.json")) ?? [:]
            let choices = load([String: [GhostConversation]].self, from: dir.appendingPathComponent("choices.json")) ?? [:]
            var cache = TranslationCache.load(g)

            // Safeguard: translation is set up as Japanese -> English, so check the ghost really is Japanese
            // (a Chinese ghost's kanji would otherwise be sent as Japanese and mistranslated)
            let detected = Self.dominantLanguage(of: dialogues.prefix(300).flatMap { [$0.charA_text, $0.charB_text] })
            if let detected = detected, detected != .japanese {
                let name = Locale.current.localizedString(forLanguageCode: detected.rawValue) ?? detected.rawValue
                status = "This ghost's dialogue looks like \(name), not Japanese, so it wasn't translated (translation here is Japanese → English only)."
                return
            }

            // 1. Templates, plus the word lists and picks they use
            var usedEntries = Set<String>()
            var picks = [String: [String]]()
            func template(_ text: String) -> Template { templatize(text, dictionary: dictionary, usedEntries: &usedEntries, picks: &picks) }
            // A line's texts: its turns in speaking order, or (lines saved before turns existed) A's text and B's text
            // ...followed by its choice labels
            func templates(_ line: GhostConversation) -> [Template] {
                ((line.turns?.map(\.text) ?? [line.charA_text, line.charB_text]) + (line.choices?.map(\.label) ?? [])).map(template)
            }
            let dialogueTemplates = dialogues.map(templates)
            let eventTemplates = events.mapValues { $0.map(templates) }
            let touchTemplates = touch.mapValues { $0.map(templates) }
            let choiceTemplates = choices.mapValues { $0.map(templates) }
            // Names are also used through %selfname / %keroname / %username, which the widget fills from the word bank
            for name in ["sakuraname", "keroname", "username"] where dictionary.entries[name] != nil { usedEntries.insert(name) }
            let wordBank = Dictionary(uniqueKeysWithValues: usedEntries.map { ($0, dictionary.insertableValues(of: $0, userName: Self.standInName)) })
            let allTemplates = dialogueTemplates + eventTemplates.values.flatMap { $0 } + touchTemplates.values.flatMap { $0 } + choiceTemplates.values.flatMap { $0 }

            // 2. Translate, most-seen first: the random talk, then the words its fill-ins use, then events, tap
            //    reactions and menus. The English talk is saved after the first two, so the widget can use it while the
            //    rest is translated.
            let started = Date()
            let talkTexts = dialogueTemplates.joined().map(\.text)
            let wordTexts = wordBank.values.flatMap { $0 } + picks.values.flatMap { $0 }
            // ...and what the ghost's engine has said that wasn't translated yet (EngineTranslation)
            let engineTexts = EngineTranslation.pending(ghost: ghostName, groupURL: groupURL)
            let otherTemplates: [[Template]] = eventTemplates.values.flatMap { $0 } + touchTemplates.values.flatMap { $0 } + choiceTemplates.values.flatMap { $0 }
            let otherTexts: [String] = otherTemplates.joined().map(\.text) + engineTexts
            // Resuming: the bar starts at what's already done
            let stages = [talkTexts, wordTexts, otherTexts]
            let pendingCounts = stages.map { Self.pendingPieces(of: $0, cache: cache).count }
            let allCount = Self.pendingPieces(of: stages.flatMap { $0 }, cache: [:]).count
            let done = Self.doneFraction(all: allCount, pending: pendingCounts.reduce(0, +)) * 0.95
            progress = done
            let stageRanges = Self.progressRanges(for: pendingCounts, from: done, upTo: 0.95)
            var newPieces = try await translatePieces(of: talkTexts, cache: &cache, groupURL: g, session: session, label: "Translating talk", progress: stageRanges[0])
            newPieces += try await translatePieces(of: wordTexts, cache: &cache, groupURL: g, session: session, label: "Translating words", progress: stageRanges[1])

            // 3. Swap the codes back; lines that lost a code get a fixed fallback version (translated in a second pass)
            var fallbackSources = [String: String]()  // original line -> one filled-in Japanese version
            func englishText(_ t: Template) -> String {
                let translated = Self.rebuild(t.text, with: cache)
                if t.replacements.isEmpty { return translated }
                if let restored = Self.restorePlaceholders(translated, t.replacements) { return restored }
                return Self.rebuild(fallbackSources[t.original] ?? t.original, with: cache)
            }
            /// Translated, with its fill-ins intact (so it doesn't need a fallback)
            func isComplete(_ t: Template) -> Bool {
                Self.pendingPieces(of: [t.text], cache: cache).isEmpty
                    && (t.replacements.isEmpty || Self.restorePlaceholders(Self.rebuild(t.text, with: cache), t.replacements) != nil)
            }
            func englishLine(_ texts: [Template], surfaces line: GhostConversation) -> GhostConversation {
                // The choice labels are the last texts
                let labelCount = line.choices?.count ?? 0
                let lineTexts = Array(texts.dropLast(labelCount)), labelTexts = Array(texts.suffix(labelCount))
                var english: GhostConversation
                if let turns = line.turns {
                    english = GhostConversation(turns: zip(turns, lineTexts).map { GhostTurn(character: $0.character, text: englishText($1)) },
                                                charA_surface: line.charA_surface, charB_surface: line.charB_surface)
                } else {
                    english = GhostConversation(charA_text: englishText(lineTexts[0]), charA_surface: line.charA_surface, charB_text: englishText(lineTexts[1]), charB_surface: line.charB_surface)
                }
                english.choices = line.choices.map { zip($0, labelTexts).map { GhostChoice(label: englishText($1), id: $0.id) } }
                english.when = line.when
                return english
            }
            func englishGroups(_ groups: [String: [[Template]]], _ lines: [String: [GhostConversation]]) -> [String: [GhostConversation]] {
                var out = [String: [GhostConversation]]()
                for (key, pairs) in groups { out[key] = zip(pairs, lines[key] ?? []).map { englishLine($0, surfaces: $1) } }
                return out
            }
            func saveWordBank() throws {
                // Picks become "§pick.N" entries
                var englishWords = wordBank.mapValues { $0.map { Self.rebuild($0, with: cache) } }
                for (id, options) in picks { englishWords[id] = options.map { Self.rebuild($0, with: cache) } }
                try save(englishWords, to: dir.appendingPathComponent("dictionary.en.json"))
            }

            // The talk so far, for the widget: lines that are fully translated (lines that need a fallback come at the
            // end). Events, tap reactions and menus stay in Japanese until then.
            let partialTalk = zip(dialogueTemplates, dialogues).filter { $0.0.allSatisfy(isComplete) }.map { englishLine($0.0, surfaces: $0.1) }
            if !partialTalk.isEmpty && !Self.isTranslated(ghostName: ghostName, groupURL: groupURL) {
                try saveWordBank()
            if !engineTexts.isEmpty { EngineTranslation.clearPending(ghost: ghostName, groupURL: groupURL) }
                try save(partialTalk, to: dir.appendingPathComponent("dialogues.en.json"))
                WidgetCenter.shared.reloadAllTimelines()
            }

            newPieces += try await translatePieces(of: otherTexts, cache: &cache, groupURL: g, session: session, label: "Translating events and menus", progress: stageRanges[2])

            var keptFillIns = 0, linesWithFillIns = 0
            var seen = Set<String>()
            for t in allTemplates.joined() where seen.insert(t.original).inserted && !t.replacements.isEmpty {
                linesWithFillIns += 1
                if Self.restorePlaceholders(Self.rebuild(t.text, with: cache), t.replacements) != nil {
                    keptFillIns += 1
                } else {
                    fallbackSources[t.original] = dictionary.expand(t.original, userName: Self.standInName, random: false)
                }
            }
            newPieces += try await translatePieces(of: Array(fallbackSources.values), cache: &cache, groupURL: g, session: session, label: "Translating fallbacks", progress: 0.95...0.99)

            // 4. Save: lines, and the English word bank
            try save(zip(dialogueTemplates, dialogues).map { englishLine($0, surfaces: $1) }, to: dir.appendingPathComponent("dialogues.en.json"))
            try save(englishGroups(eventTemplates, events), to: dir.appendingPathComponent("events.en.json"))
            try save(englishGroups(touchTemplates, touch), to: dir.appendingPathComponent("touch.en.json"))
            try save(englishGroups(choiceTemplates, choices), to: dir.appendingPathComponent("choices.en.json"))
            try saveWordBank()

            progress = 1
            UserDefaults.standard.removeObject(forKey: Self.inProgressKey(ghostName))
            let minutes = Date().timeIntervalSince(started) / 60
            status = "Done in \(minutes < 1 ? "under a minute" : "\(Int(minutes.rounded())) min"): \(newPieces) new phrases translated (\(cache.count) cached). Fill-ins kept in \(keptFillIns) of \(linesWithFillIns) lines."
        } catch is CancellationError {
            status = "Stopped. Progress is saved; tap Resume Translation to continue."
        } catch {
            status = "Translation paused or failed: \(error.localizedDescription). Tap Resume Translation to continue where it stopped."
        }
    }

    // MARK: Templates

    /// What the user's name is translated as (see the type's description)
    static let standInName = "ロバート"
    /// The stand-in as it comes back in English, with any title the translator added for さん etc. ("Mr. Robert", "Robert-san")
    private static let standInEnglish = try! NSRegularExpression(pattern: "(?:\\b(?:Mr|Mrs|Ms|Miss|Mx)\\.?\\s+)?\\bRobert(?:-(?:san|kun|chan|sama|dono))?\\b", options: [.caseInsensitive])

    /// $(? a b c) picks (options may contain ${...}), ${entry} / ${0} references, and %variables
    private static let fillInRegex = try! NSRegularExpression(pattern: "\\$\\(\\?\\s+((?:[^$(){}]|\\$\\{[^${}()]*\\})*)\\)|\\$\\{([^${}()]*)\\}|%(?:selfname2|selfname|keroname|username|friendname|year|month|day|hour|minute|second)")

    private func templatize(_ text: String, dictionary: GhostDictionary, usedEntries: inout Set<String>, picks: inout [String: [String]]) -> Template {
        let ns = text as NSString
        var out = "", replacements = [String](), last = 0
        // A line that already says the stand-in name itself keeps a code for the user's name instead
        let nameAsStandIn = !text.contains(Self.standInName)
        for m in Self.fillInRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let token = ns.substring(with: m.range)
            if nameAsStandIn && (token == "${username}" || token == "%username") {
                out += Self.standInName
                last = m.range.location + m.range.length
                continue
            }
            if m.range(at: 1).location != NSNotFound {
                // A pick becomes its own little word list; options with references are filled in once
                // (random: false here and below: each run must produce the same pieces, or the cache can't resume them)
                let options = GhostDictionary.pickOptions(ns.substring(with: m.range(at: 1)))
                    .map { dictionary.expand($0, userName: Self.standInName, random: false) }
                let id = GhostDictionary.pickPrefix + String(picks.count)
                picks[id] = options
                replacements.append("${\(id)}")
            } else if m.range(at: 2).location != NSNotFound {
                let name = ns.substring(with: m.range(at: 2))
                if Int(name) == nil { usedEntries.insert(name) }
                replacements.append("${\(name)}")
            } else {
                replacements.append(ns.substring(with: m.range))  // %keroname etc., filled in by the widget
            }
            out += "XQ\(replacements.count)"
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        // Nested fill-ins (a pick inside a pick, ${${digit}}) can't be templated: translate one filled-in version instead
        if out.contains("${") || out.contains("$(?") {
            return Template(text: dictionary.expand(text, userName: Self.standInName, random: false, keepMarkers: true), replacements: [], original: text)
        }
        return Template(text: out, replacements: replacements, original: text)
    }

    /// Codes as they may come back: "XQ1", "xq1", "XQ 1", "X Q1"
    private static let placeholderRegex = try! NSRegularExpression(pattern: "X\\s?Q\\s?(\\d+)", options: [.caseInsensitive])

    /// Swaps XQk back to replacements[k-1]; nil if any code went missing in translation.
    static func restorePlaceholders(_ text: String, _ replacements: [String]) -> String? {
        let ns = text as NSString
        let matches = placeholderRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        let found = Set(matches.compactMap { Int(ns.substring(with: $0.range(at: 1))) })
        guard found == Set(1...replacements.count) else { return nil }
        var out = "", last = 0
        for m in matches {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += replacements[Int(ns.substring(with: m.range(at: 1)))! - 1]
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    // MARK: Translating pieces

    /// Phrases sent to the translator at a time. Results stream back as each is done, so a bigger batch costs nothing
    /// in responsiveness; stopping waits for the current batch.
    static let batchSize = 50
    /// How often the cache is saved while translating (it's a single file that grows, so saving after every batch
    /// took longer and longer). It's also saved when a stage ends, is stopped, or fails.
    static let saveInterval: TimeInterval = 10

    /// The Japanese pieces of `texts` not in the cache yet, each once
    static func pendingPieces(of texts: [String], cache: [String: String]) -> [String] {
        var pending = [String](), seen = Set<String>()
        for text in texts {
            for piece in split(text) where needsTranslation(piece) && cache[piece] == nil && seen.insert(piece).inserted { pending.append(piece) }
        }
        return pending
    }

    /// Splits start...end into consecutive ranges sized by each stage's amount of work
    static func progressRanges(for counts: [Int], from start: Double = 0, upTo end: Double) -> [ClosedRange<Double>] {
        let total = Double(max(counts.reduce(0, +), 1))
        var at = start
        return counts.map { count in
            let from = at
            at += Double(count) / total * (end - start)
            return from...at
        }
    }

    /// How much of the work is already done (translated pieces in the cache), 0 to 1
    static func doneFraction(all: Int, pending: Int) -> Double {
        all == 0 ? 0 : Double(max(all - pending, 0)) / Double(all)
    }

    /// Translates the pieces of `texts` that aren't cached yet, moving the progress bar across `range`. Returns how
    /// many pieces were translated.
    private func translatePieces(of texts: [String], cache: inout [String: String], groupURL: URL, session: TranslationSession,
                                 label: String, progress range: ClosedRange<Double>) async throws -> Int {
        let pieces = Self.pendingPieces(of: texts, cache: cache)
        guard !pieces.isEmpty else { return 0 }
        let started = Date()
        var lastSave = started, translated = 0
        var saveError: String?
        func saveCache() {
            // Merged with the file (the stage may have added to it), written whole or not at all
            do { cache = try TranslationCache.merge(cache, into: groupURL); lastSave = Date(); saveError = nil } catch { saveError = error.localizedDescription }
        }
        // Also when stopped or failed, so no finished batch is lost
        defer { saveCache() }
        for start in stride(from: 0, to: pieces.count, by: Self.batchSize) {
            if stopRequested { throw CancellationError() }
            let end = min(start + Self.batchSize, pieces.count)
            let requests = (start..<end).map { TranslationSession.Request(sourceText: pieces[$0], clientIdentifier: String($0)) }
            for try await response in session.translate(batch: requests) {
                guard let id = response.clientIdentifier, let i = Int(id) else { continue }
                // Safeguard: a result that isn't English keeps the original piece (cached as-is, so it isn't retried)
                cache[pieces[i]] = Self.looksEnglish(response.targetText) ? response.targetText : pieces[i]
                translated += 1
                progress = range.lowerBound + (range.upperBound - range.lowerBound) * Double(translated) / Double(pieces.count)
            }
            if Date().timeIntervalSince(lastSave) >= Self.saveInterval { saveCache() }
            let perSecond = Double(translated) / max(Date().timeIntervalSince(started), 0.001)
            status = "\(label)... \(translated)/\(pieces.count) (\(Int(perSecond.rounded())) a second)"
                + (saveError.map { " (couldn't save progress: \($0))" } ?? "")
        }
        return pieces.count
    }

    /// The main language of some lines, with markers and fill-ins removed (nil if there's too little text to tell).
    static func dominantLanguage(of texts: [String]) -> NLLanguage? {
        let sample = texts.joined(separator: "\n")
            .replacingOccurrences(of: "\\[(?:SURF|SET|CALC|WAIT|FONT|BALLOON|GAP):[^\\]]*\\]|\\[PAGE\\]|\\$\\{[^}]*\\}|%[a-z]+", with: " ", options: .regularExpression)
        guard sample.count >= 20 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        return recognizer.dominantLanguage
    }

    /// Whether a translation result reads as English. Anything still containing hiragana wasn't translated (katakana
    /// alone is allowed: unknown names and titles can come back in katakana). Longer results must also be recognised
    /// as English; short ones (single words, names) are too short to judge reliably, so they pass.
    static func looksEnglish(_ text: String) -> Bool {
        if text.range(of: "\\p{Hiragana}", options: .regularExpression) != nil { return false }
        let letters = text.replacingOccurrences(of: "X\\s?Q\\s?\\d+|%[a-z]+", with: "", options: [.regularExpression, .caseInsensitive])
        guard letters.count >= 20 else { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(letters)
        let english = recognizer.languageHypotheses(withMaximum: 5)[.english] ?? 0
        return recognizer.dominantLanguage == .english || english >= 0.3
    }

    /// Splits a line into pieces of text and the markers between them (TranslationPieces, shared with the widget)
    static func split(_ text: String) -> [String] { TranslationPieces.split(text) }

    /// Text pieces with Japanese in them
    static func needsTranslation(_ piece: String) -> Bool { TranslationPieces.needsTranslation(piece) }

    /// Swaps each translated piece in, turning the stand-in name back into %username. A piece whose name didn't
    /// survive translation stays in Japanese, rather than losing the name.
    static func rebuild(_ text: String, with translated: [String: String]) -> String {
        split(text).map { piece in
            let japanese = piece.replacingOccurrences(of: standInName, with: "%username")
            guard let t = translated[piece] else { return japanese }
            if piece.contains("%username") && !t.contains("%username") { return piece }
            guard piece.contains(standInName) else { return t }
            // The translator may also leave the name in katakana
            let kept = t.replacingOccurrences(of: standInName, with: "%username")
            let english = standInEnglish.stringByReplacingMatches(in: kept, range: NSRange(location: 0, length: (kept as NSString).length), withTemplate: "%username")
            return english.contains("%username") ? english : japanese
        }.joined()
    }

    // MARK: Files

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, to url: URL) throws {
        // Whole or not at all, if the app is closed while it's being written
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
