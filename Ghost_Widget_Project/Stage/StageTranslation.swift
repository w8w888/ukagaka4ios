import Foundation
import Combine
import Translation

/// A translated ghost's words in English on the stage (Stage_Plan.md phase E): each piece from the translation cache
/// the widget uses (`TranslationCache.en.json`), and pieces it doesn't have translated on the spot with Apple's
/// Translation framework, then added to that cache (so the widget has them too). The stage's view lends it a
/// translation session (`serve`), and the stage waits for a script's new pieces (`prepare`) before playing it. Pieces
/// that can't be translated then show as written.
@MainActor
final class StageTranslation: ObservableObject {
    let ghost: String
    private let cacheURL: URL
    private let pendingURL: URL
    private var cache: [String: String]
    /// Pieces seen that aren't in the cache yet, oldest first
    @Published private(set) var pending: [String] = []
    /// Set while a view lends a translation session
    private(set) var isServing = false
    private var wake: AsyncStream<Void>.Continuation?
    /// Scripts waiting for their pieces
    private var waiting: [UUID: (pieces: [String], continuation: CheckedContinuation<Void, Never>)] = [:]

    /// Only for a translated ghost (it has dialogues.en.json) when English is applied
    init?(ghost: String, groupURL: URL? = GhostFactory.containerURL, language: String = GhostDictionary.dialogueLanguage) {
        let ghost = GhostFactory.normalize(ghost)
        guard language == "en", let g = groupURL,
              FileManager.default.fileExists(atPath: g.appendingPathComponent("Ghosts/\(ghost)/dialogues.en.json").path) else { return nil }
        self.ghost = ghost
        cacheURL = g.appendingPathComponent(EngineTranslation.cacheFile)
        pendingURL = g.appendingPathComponent("Ghosts/\(ghost)/\(EngineTranslation.pendingFile)")
        cache = TranslationCache.load(g)
    }

    /// The pieces of `texts` that need translating and aren't in the cache
    func missing(_ texts: [String]) -> [String] {
        texts.flatMap(TranslationPieces.split).filter { TranslationPieces.needsTranslation($0) && cache[$0] == nil }
    }

    /// Translates the pieces of `texts` not translated yet, waiting up to `patience` seconds (no language pack, no
    /// connection: they show as written, and the app's translator gets them later). Straight back without a session.
    func prepare(_ texts: [String], patience: Double = 5) async {
        let new = missing(texts)
        guard !new.isEmpty, isServing else { return }
        for piece in new where !pending.contains(piece) { pending.append(piece) }
        let id = UUID()
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(patience))
            if !Task.isCancelled { self?.resume(id) }
        }
        await withCheckedContinuation { waiting[id] = (new, $0); wake?.yield() }
        timeout.cancel()
    }

    /// Lends the stage a translation session (the view's .translationTask): translates what `prepare` asks for, for
    /// as long as the view is there
    func serve(_ session: TranslationSession) async {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        wake = continuation
        isServing = true
        if !pending.isEmpty { continuation.yield() }
        await withTaskCancellationHandler {
            for await _ in stream {
                await translatePending(with: session)
                // Those whose pieces are done (translated, or put aside)
                for (id, wait) in waiting where !wait.pieces.contains(where: pending.contains) { resume(id) }
            }
        } onCancel: {
            continuation.finish()
        }
        isServing = false
        wake = nil
        for id in waiting.keys { resume(id) }
    }

    private func resume(_ id: UUID) { waiting.removeValue(forKey: id)?.continuation.resume() }

    /// `text` in English, piece by piece; pieces not translated yet stay as they are and are noted
    func english(_ text: String) -> String {
        TranslationPieces.split(text).map { piece in
            guard TranslationPieces.needsTranslation(piece) else { return piece }
            if let english = cache[piece] { return english }
            if !pending.contains(piece) { pending.append(piece) }
            return piece
        }.joined()
    }

    /// Translates the pending pieces and adds them to the shared cache. Pieces that can't be translated now go on the
    /// ghost's pending list, for the app's translator.
    func translatePending(with session: TranslationSession) async {
        let pieces = pending
        guard !pieces.isEmpty else { return }
        var done = [String: String]()
        do {
            let requests = pieces.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
            for try await response in session.translate(batch: requests) {
                guard let i = response.clientIdentifier.flatMap(Int.init), pieces.indices.contains(i) else { continue }
                done[pieces[i]] = GhostTranslator.looksEnglish(response.targetText) ? response.targetText : pieces[i]
            }
        } catch {
            // No language pack or no connection: left for the app's translator
        }
        // Merged into the file as it is now (the app's translator may have added to it meanwhile)
        if !done.isEmpty, let merged = try? TranslationCache.merge(done, into: cacheURL.deletingLastPathComponent()) { cache = merged }
        else { cache.merge(done) { _, new in new } }
        // Pieces noted meanwhile wait for the next round
        let failed = pieces.filter { done[$0] == nil }
        pending.removeAll { pieces.contains($0) }
        if !failed.isEmpty {
            var saved = Self.read([String].self, pendingURL) ?? []
            for piece in failed where !saved.contains(piece) { saved.append(piece) }
            if let data = try? JSONEncoder().encode(Array(saved.suffix(EngineTranslation.pendingLimit))) { try? data.write(to: pendingURL, options: .atomic) }
        }
        if !pending.isEmpty { wake?.yield() }
    }

    private static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
