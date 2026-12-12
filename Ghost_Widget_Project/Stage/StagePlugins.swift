import Foundation
import UIKit
import ShioriEngines

/// Plugins (SAORI) only the app can offer, on top of those built into the engines (SaoriBuiltins): copying text to
/// the clipboard (`textcopy.dll`, Toxic Waltz; `clipcopy.dll`, Ukatranslator), the network (`httpc.dll`,
/// StageNetwork), music (`mciaudio.dll`, `mciaudior.dll`, StageMusic) and extra balloons (`bln.dll`, StageBln). The widget can't use the clipboard and keeps ghosts off the network, so there they still fail to load.
enum StagePlugins {
    static func register() {
        let copy: SaoriBuiltins.Plugin = { arguments in
            guard let text = arguments.first, !text.isEmpty else { return nil }
            DispatchQueue.main.async { UIPasteboard.general.string = text }
            return ("1", [])
        }
        SaoriBuiltins.register("textcopy.dll", copy)
        SaoriBuiltins.register("clipcopy.dll", copy)
        SaoriBuiltins.register("httpc.dll", StageNetwork.httpc)
        SaoriBuiltins.register("mciaudio.dll", StageMusic.plugin)
        SaoriBuiltins.register("mciaudior.dll", StageMusic.plugin)
        SaoriBuiltins.register("bln.dll", StageBln.plugin)
    }
}
