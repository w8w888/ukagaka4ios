import Testing
import Foundation
import ShioriEngines

/// The engines, built from the vendored sources, running real ghosts from reference_files/ through their C bridges:
/// load the ghost folder, send raw SHIORI/3.0 requests, unload. (HostEngineTests runs them as the app will.)
/// Serialized: the engines keep global state and aren't thread-safe (the app makes one engine call at a time).
@Suite(.serialized)
struct EngineTests {
    /// One engine, through the host's wrapper (which serializes every call), sending raw text
    struct Engine {
        let native: NativeShioriEngine

        static let kawari = Engine(native: NativeShioriEngine(.kawari))
        static let satori = Engine(native: NativeShioriEngine(.satori))
        static let yaya = Engine(native: NativeShioriEngine(.yaya))

        func load(_ dir: URL) -> Int { native.load(dir) ?? 0 }
        func unload(_ id: Int) { native.unload(id) }

        /// The raw response to `text` (UTF-8 request), decoded as UTF-8 or else Shift_JIS (Kawari answers in Shift_JIS)
        func send(_ id: Int, _ text: String) -> String? {
            guard let data = native.request(id, Data(text.utf8)) else { return nil }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS)
        }

        /// A SHIORI/3.0 GET for `event`
        func get(_ id: Int, _ event: String, references: [String] = []) -> String? {
            var lines = ["GET SHIORI/3.0", "Charset: UTF-8", "Sender: UkagakaWidget", "ID: \(event)"]
            for (i, r) in references.enumerated() { lines.append("Reference\(i): \(r)") }
            return send(id, lines.joined(separator: "\r\n") + "\r\n\r\n")
        }

        /// Ticks OnSecondChange (with "can talk" set) until the ghost talks, as the widget will for random talk
        func randomTalk(_ id: Int, maxTicks: Int = 3000) -> String? {
            for _ in 0..<maxTicks {
                if let res = get(id, "OnSecondChange", references: ["0", "0", "0", "1"]), res.contains("200 OK"), let value = Self.value(res) {
                    return value
                }
            }
            return nil
        }

        static func value(_ response: String) -> String? {
            response.components(separatedBy: "\r\n").first { $0.hasPrefix("Value: ") }.map { String($0.dropFirst(7)) }
        }
    }

    static func ghost(_ nar: String) throws -> URL { try SampleGhosts.master(nar) }

    /// A line of SakuraScript: it says something with a speaker tag
    func isScript(_ value: String?) -> Bool {
        guard let value else { return false }
        return value.contains("\\0") || value.contains("\\1") || value.contains("\\h") || value.contains("\\u")
    }

    // MARK: Satori

    @Test func satoriGreetsAndTalksAsFirstInnerport() throws {
        let engine = Engine.satori
        let id = engine.load(try Self.ghost("1st-innerport"))
        #expect(id > 0)
        let boot = try #require(engine.get(id, "OnBoot"))
        #expect(boot.hasPrefix("SHIORI/3.0 200 OK"))
        #expect(isScript(Engine.value(boot)))
        #expect(isScript(engine.randomTalk(id)))
        engine.unload(id)
    }

    // MARK: Kawari

    @Test func kawariGreetsReactsAndTalksAsToxic666() throws {
        let engine = Engine.kawari
        let id = engine.load(try Self.ghost("toxic666"))
        #expect(id > 0)
        #expect(isScript(engine.get(id, "OnBoot").flatMap(Engine.value)))
        // Double-clicking the main character opens its menu
        let click = engine.get(id, "OnMouseDoubleClick", references: ["0", "0", "0", "0", "Head"]).flatMap(Engine.value)
        #expect(click?.contains("\\q[") == true)
        // toxic666 talks through \![raise,...]: the host will follow it, here it's enough that something comes back
        #expect(engine.randomTalk(id) != nil)
        engine.unload(id)
    }

    @Test func kawariGreetsAndReactsAsBTH4th() throws {
        // Kawari crashed loading this ghost before the 64-bit fixes in PATCHES.md
        let engine = Engine.kawari
        let id = engine.load(try Self.ghost("BTH4th_last"))
        #expect(id > 0)
        #expect(isScript(engine.get(id, "OnBoot").flatMap(Engine.value)))
        // Double-clicking her head (Reference4, the hit region) gets a reaction: "痛っ!! やめてよ！" ("Ouch! Stop it!")
        #expect(isScript(engine.get(id, "OnMouseDoubleClick", references: ["0", "0", "0", "0", "Head"]).flatMap(Engine.value)))
        engine.unload(id)
    }

    // MARK: YAYA

    @Test func yayaRunsItsLanguage() throws {
        // No YAYA ghost to test with yet: an empty folder starts YAYA in shell mode, where a request is evaluated as code
        let engine = Engine.yaya
        let dir = try SampleGhosts.emptyFolder()
        let id = engine.load(dir)
        #expect(id > 0)
        #expect(engine.send(id, "1+2*3") == "7")
        #expect(engine.send(id, "_s = 0\n_i = 0\nwhile _i < 5 {\n _s += _i\n _i++\n}\n_s") == "10")
        // Japanese text and Shift_JIS conversion, which the UTF-8 source conversion (PATCHES.md) must not break
        #expect(engine.send(id, "STRLEN(\"あいう\")") == "3")
        #expect(engine.send(id, "STRENCODE(\"日本\",\"Shift_JIS\")") == "%93%FA%96%7B")
        engine.unload(id)
    }

    @Test func yayaCantStartPrograms() throws {
        // EXECUTE is stubbed out (UKAGAKA_EMBEDDED), as iOS requires
        let engine = Engine.yaya
        let dir = try SampleGhosts.emptyFolder()
        let id = engine.load(dir)
        #expect(engine.send(id, "EXECUTE_WAIT(\"/bin/echo\",\"hi\")") == "-1")
        engine.unload(id)
    }

    // MARK: All together

    @Test func allThreeEnginesAndSeveralGhostsAtOnce() throws {
        let satoriA = Engine.satori.load(try Self.ghost("1st-innerport"))
        let satoriB = Engine.satori.load(try Self.ghost("1st-innerport"))
        let kawari = Engine.kawari.load(try Self.ghost("toxic666"))
        let yaya = Engine.yaya.load(try SampleGhosts.emptyFolder())
        #expect(satoriA > 0 && satoriB > 0 && satoriA != satoriB && kawari > 0 && yaya > 0)
        // Interleaved requests each reach their own ghost
        #expect(isScript(Engine.satori.get(satoriA, "OnBoot").flatMap(Engine.value)))
        #expect(isScript(Engine.kawari.get(kawari, "OnBoot").flatMap(Engine.value)))
        #expect(Engine.yaya.send(yaya, "40+2") == "42")
        #expect(isScript(Engine.satori.get(satoriB, "OnBoot").flatMap(Engine.value)))
        Engine.satori.unload(satoriA)
        // The other Satori ghost is still loaded after the first one is unloaded
        #expect(isScript(Engine.satori.get(satoriB, "OnBoot").flatMap(Engine.value)))
        Engine.satori.unload(satoriB); Engine.kawari.unload(kawari); Engine.yaya.unload(yaya)
    }
}
