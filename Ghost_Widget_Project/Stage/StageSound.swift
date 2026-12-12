import Foundation
import AVFoundation
import ShioriEngines

/// A ghost's sounds on the stage (\_v, \8, \![sound,…]), from its own folder. Off unless the user turns sound on in
/// the stage's menu (`enabledKey`); the widget never plays sound.
@MainActor
final class StageSound {
    static let enabledKey = "stageSound"

    private let ghost: String
    private var player: AVAudioPlayer?

    init(ghost: String) { self.ghost = GhostFactory.normalize(ghost) }

    static var isEnabled: Bool { GhostFactory.sharedDefaults?.bool(forKey: enabledKey) ?? false }

    func handle(_ command: String, _ file: String) {
        switch command {
        case "stop": player?.stop(); player = nil
        case "pause": player?.pause()
        case "resume": if Self.isEnabled { player?.play() }
        case "play", "loop":
            guard Self.isEnabled, let url = Self.find(file, ghost: ghost) else { return }
            player?.stop()
            player = try? AVAudioPlayer(contentsOf: url)
            player?.numberOfLoops = command == "loop" ? -1 : 0
            player?.play()
        default:
            break
        }
    }

    func stop() {
        player?.stop(); player = nil
        StageMusic.stop(ghost: ghost)
    }

    /// The file in the ghost's engine folder (ghost/master), matched without regard to case or slash direction
    static func find(_ file: String, ghost: String) -> URL? {
        guard !file.isEmpty, let master = GhostEngineSession.folder(for: ghost) else { return nil }
        let wanted = file.replacingOccurrences(of: "\\", with: "/").lowercased()
        let base = master.standardizedFileURL.path
        guard let walker = FileManager.default.enumerator(at: master, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in walker {
            let relative = String(url.standardizedFileURL.path.dropFirst(base.count + 1)).lowercased()
            if relative == wanted || url.lastPathComponent.lowercased() == wanted { return url }
        }
        return nil
    }
}

/// Music a ghost plays through a plugin (`mciaudio.dll`, `mciaudior.dll`: Toxic Waltz's `load` a file, `play`, `stop`,
/// `pause`, `resume`), one piece per ghost, under the stage's sound setting like its other sounds
@MainActor
enum StageMusic {
    private static var loaded: [String: URL] = [:]
    private static var players: [String: AVAudioPlayer] = [:]

    /// The plugin: answers at once, and the music follows on the main thread
    static let plugin: SaoriBuiltins.Plugin = { arguments in
        guard let master = SaoriBuiltins.callingGhost, let command = arguments.first?.lowercased() else { return nil }
        // Ghosts/<ghost>/master
        let ghost = master.deletingLastPathComponent().lastPathComponent
        let file = arguments.count > 1 ? arguments[1] : ""
        DispatchQueue.main.async { handle(command, file, ghost: ghost) }
        // Nothing to say: Toxic Waltz's snd function would print it
        return ("", [])
    }

    static func handle(_ command: String, _ file: String, ghost: String) {
        switch command {
        case "load", "open":
            stop(ghost: ghost)
            // Relative to the plugin's folder (..\throat\x.mp3): found by where it is under the ghost's folder
            let relative = file.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").filter { $0 != ".." && $0 != "." }
            loaded[ghost] = StageSound.find(relative.joined(separator: "/"), ghost: ghost) ?? StageSound.find(relative.last ?? "", ghost: ghost)
        case "play", "loop":
            guard StageSound.isEnabled, let url = loaded[ghost] else { return }
            if players[ghost]?.url != url { players[ghost] = try? AVAudioPlayer(contentsOf: url) }
            players[ghost]?.numberOfLoops = command == "loop" ? -1 : 0
            players[ghost]?.play()
        case "pause":
            players[ghost]?.pause()
        case "resume":
            if StageSound.isEnabled { players[ghost]?.play() }
        case "stop", "close", "unload":
            players[ghost]?.stop()
            players[ghost] = nil
        default:
            break
        }
    }

    static func stop(ghost: String) {
        players[ghost]?.stop()
        players[ghost] = nil
    }
}
