import Foundation

/// The pieces the translator works on: a line split at its markers ([SURF:], [SET:], [CALC:], [WAIT:], [FONT:], [BALLOON:], [GAP:], [PAGE]) and line
/// breaks. Each Japanese piece is translated once and kept in the translation cache.
enum TranslationPieces {
    // [SET:]/[CALC:] too: a ghost's variable values are compared with values in its conditions, so they stay as they are
    static let markerRegex = try! NSRegularExpression(pattern: "\\[(?:SURF|SET|CALC|WAIT|FONT|BALLOON|GAP):[^\\]]*\\]|\\[PAGE\\]|\\n")

    /// Splits a line into pieces of text and the markers between them, in order
    static func split(_ text: String) -> [String] {
        let ns = text as NSString
        var pieces = [String]()
        var last = 0
        for m in markerRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { pieces.append(ns.substring(with: NSRange(location: last, length: m.range.location - last))) }
            pieces.append(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        if last < ns.length { pieces.append(ns.substring(from: last)) }
        return pieces
    }

    /// Text pieces with Japanese in them (markers, "‥‥", romaji titles and the like are left as they are)
    static func needsTranslation(_ piece: String) -> Bool {
        piece.range(of: "[\\p{Hiragana}\\p{Katakana}\\p{Han}]", options: .regularExpression) != nil
    }
}

/// The translation cache (`TranslationCache.en.json`), shared by every ghost and written by both the app's translator
/// and the stage. It's written whole each time and grows large, so it's written atomically (a write cut short, by the
/// app being closed or suspended, can't leave half a file), and merged into what's on disk rather than replacing it
/// (so neither writer drops what the other added). A file that can't be read is set aside rather than overwritten.
enum TranslationCache {
    static func url(_ groupURL: URL) -> URL { groupURL.appendingPathComponent(EngineTranslation.cacheFile) }

    /// What's cached; empty when there's nothing yet. A file that's there but unreadable is moved aside
    /// (`TranslationCache.en.json.unreadable`), so starting over doesn't overwrite it.
    static func load(_ groupURL: URL) -> [String: String] {
        let file = url(groupURL)
        guard let data = try? Data(contentsOf: file) else { return [:] }
        if let cache = try? JSONDecoder().decode([String: String].self, from: data) { return cache }
        let aside = file.appendingPathExtension("unreadable")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: file, to: aside)
        return [:]
    }

    /// Adds `entries` to the cache on disk (they win over what's there) and returns the cache as saved
    @discardableResult
    static func merge(_ entries: [String: String], into groupURL: URL) throws -> [String: String] {
        var merged = load(groupURL)
        merged.merge(entries) { _, new in new }
        try JSONEncoder().encode(merged).write(to: url(groupURL), options: .atomic)
        return merged
    }
}

/// What a ghost's engine says, in English (decision D3 in Engine_Plan.md). The engine's lines can't be translated
/// ahead of time, so each is put together from the translation cache, piece by piece. A line with a piece the cache
/// doesn't have yet isn't shown (the widget plays a translated converted line instead), and the piece is noted as
/// pending; the app translates pending pieces the next time the ghost's translation is updated.
struct EngineTranslation {
    static let cacheFile = "TranslationCache.en.json"
    static let pendingFile = "engine_pending.en.json"
    /// Pending pieces kept per ghost at most (oldest dropped first)
    static let pendingLimit = 5000

    private let cache: [String: String]
    private let pendingURL: URL
    private var missing: [String] = []

    /// Only when English is applied (`language`)
    init?(ghost: String, groupURL: URL?, language: String = GhostDictionary.dialogueLanguage) {
        guard language == "en", let g = groupURL else { return nil }
        cache = (try? Data(contentsOf: g.appendingPathComponent(Self.cacheFile)))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]  // the widget only reads it
        pendingURL = g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/\(Self.pendingFile)")
    }

    /// The line in English, or nil if part of it hasn't been translated yet (noted as pending)
    mutating func english(_ line: GhostConversation) -> GhostConversation? {
        var complete = true
        func translate(_ text: String) -> String {
            TranslationPieces.split(text).map { piece in
                guard TranslationPieces.needsTranslation(piece) else { return piece }
                if let english = cache[piece] { return english }
                complete = false
                if !missing.contains(piece) { missing.append(piece) }
                return piece
            }.joined()
        }
        let turns = line.orderedTurns.map { GhostTurn(character: $0.character, text: translate($0.text)) }
        // Labels change; ids keep what the engine needs to answer the choice
        let choices = line.choices?.map { GhostChoice(label: translate($0.label), id: $0.id) }
        guard complete else { return nil }
        return GhostConversation(turns: turns, charA_surface: line.charA_surface, charB_surface: line.charB_surface, choices: choices)
    }

    /// Adds the pieces this round found missing to the ghost's pending list
    func savePending() {
        guard !missing.isEmpty else { return }
        var pending = Self.load(pendingURL)
        for piece in missing where !pending.contains(piece) { pending.append(piece) }
        try? JSONEncoder().encode(Array(pending.suffix(Self.pendingLimit))).write(to: pendingURL, options: .atomic)
    }

    /// The ghost's pending pieces, oldest first
    static func pending(ghost: String, groupURL: URL?) -> [String] {
        guard let g = groupURL else { return [] }
        return load(g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/\(pendingFile)"))
    }

    /// Forgets pending pieces once they're translated
    static func clearPending(ghost: String, groupURL: URL?) {
        guard let g = groupURL else { return }
        try? FileManager.default.removeItem(at: g.appendingPathComponent("Ghosts/\(GhostFactory.normalize(ghost))/\(pendingFile)"))
    }

    private static func load(_ url: URL) -> [String] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? []
    }
}
