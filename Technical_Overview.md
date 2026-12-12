# Ukagaka iOS: Technical Overview

How the app is put together: its parts, how they talk to each other, where data lives, the native engines, and how it's
built and tested. For a file-by-file guide see `Codebase_Documentation.md`. The design history and its decisions are
in `Engine_Plan.md`, `Stage_Plan.md` and `App_Layout_Plan.md`, and open work is in `todo.md`.

---

## 1. What it is

The app brings desktop *ukagaka* ghosts (characters from the Japanese SSP/Materia "baseware" tradition) to iOS in
two places:

*   **The stage** (the app's home screen) runs ghosts live, as a desktop baseware does. Their shells are animated
    (SERIKO), their scripts play at their own pace, and their own dictionary engines run against a ticking clock.
*   **The home-screen widget** (large size only) plays a ghost in timed rounds of conversation. It uses the ghost's
    engine when it can, and otherwise lines extracted from the ghost's dictionaries when it was imported.

Users import standard ghost, shell and balloon packages (`.nar` / `.zip`). The app is meant to cope with any package
it's given.

**Product limits:**

*   No AI-generated conversation: every line comes from the ghost itself.
*   No Network Update.
*   No pre-made translations are shipped. Japanese ghosts can be translated on the device with Apple's Translation
    framework.
*   Only the stage may reach the network, and only for ghosts' own HTTP plugins.

---

## 2. Platform and build targets

| | |
|---|---|
| Minimum OS | iOS 18.0 (Translation, tinted widget rendering). Liquid Glass is used only on iOS 26+, behind `#available` |
| Devices | iPhone and iPad; the app also lists `7` (visionOS family) in its device families |
| Languages | Swift (Swift 5 language mode in the Xcode targets, approachable concurrency; the app target defaults to `MainActor` isolation), and C/C++ for the engines (`gnu11` / `gnu++11`) |
| Bundle ID | `com.joshalbrightpersonalteam.GhostWidgetProject` (widget: `….GhostWidget`) |
| App Group | `group.com.joshalbrightpersonalteam.GhostWidgetProject` |
| Dependencies | ZIPFoundation (SPM, ≥ 0.9.20); the local package `Packages/ShioriEngines` |

**Xcode targets:**

| Target | Folder | Role |
|---|---|---|
| App | `Ghost_Widget_Project/` | The stage, Ghost Library, Widget Editor, Settings, importer UI, translator |
| Widget extension | `GhostWidget/` | The timeline provider and the widget view; reads only |
| Shared sources | `Shared/` | Compiled into **both** the app and the widget (models, importer, engine session, SakuraScript) |
| Unit tests | `GhostWidgetTests/` | Swift Testing, hosted by the app |
| UI tests | `GhostUITests/` | XCUITest: stage, widget, the ghost gallery, stage performance |

`Ghost_Widget_Project/` and `GhostWidget/` are synchronized folders, so new files there are compiled automatically.
`Shared/` is an explicit group: **a new file in `Shared/` isn't compiled until it's added to both targets in Xcode.**

---

## 3. Architecture at a glance

```text
            ┌─────────────────────────── App process ────────────────────────────┐
 .nar/.zip ─► GhostImporter ──► App Group files (Ghosts/<g>/…)                     │
            │      │                    ▲          ▲                               │
            │      ▼                    │          │                               │
            │  BundledGhosts      GhostTranslator  │                               │
            │                                      │                               │
            │  Stage: StageModel ── ScriptPlayer ── StageBalloonView               │
            │           │   └── SerikoPlayer ── StageCharacterView (TimelineView)  │
            │           ▼                                                          │
            │   EngineBrain (actor EngineWorker) ─► ShioriHost ─► C engine         │
            │   LinesBrain  (imported lines)                                       │
            └──────────────────────────────┬────────────────────────────────────────┘
                     App Group UserDefaults│(settings, lease, marks, memory)
            ┌──────────────── Widget extension process ─────────────┐
            │  Provider (TimelineProvider) ─► GhostEngineSession ─► ShioriHost ─► C engine
            │          └► imported lines (dialogues.json …)         │
            │  GhostWidgetEntryView ◄─ AppIntents (tap, choice, next)│
            └────────────────────────────────────────────────────────┘
```

**Two processes share one ghost.** The app and the widget run in separate processes and share only the App Group.
Both can load the same ghost's engine against the same save files ("one mind", Stage_Plan decision S1). Several
things keep them from colliding:

*   **The engine call lock:** all engine calls in a process go through one `NSLock`, because the C engines keep
    global state.
*   **The folder lock:** an `flock` on the ghost's folder stops two processes from running the same ghost at once.
    `ShioriHost` waits up to 5 s for it.
*   **The stage lease:** `stageLease.<ghost>` holds an expiry 30 s ahead, renewed every 10 s while a ghost is on the
    stage. While a live lease exists the widget doesn't try the engine. It keeps showing its last message and asks to
    refresh when the lease runs out.
*   **Crash marks:** `engineRunning.<ghost>` holds the PID while an engine is loaded. If a process finds another
    process's mark left behind, that process died with the engine loaded. The widget then sets
    `engineCrashed.<ghost>` and falls back to imported lines. The stage keeps its own mark and forgives one unclean
    exit; two in a row turn that ghost's engine off.
*   **Clean hand-back:** leaving the stage, or the app going to the background, sends OnClose with nothing shown,
    unloads the engine (which saves), clears the lease and the marks, and reloads the widgets. iOS can kill a
    suspended app without warning, so an engine is never left loaded in the background.

---

## 4. Ghost packages and import

`GhostImporter` (in `Shared/Services`, `@concurrent`) handles every package, both the user's own and the bundled
ones:

1.  **Unpack.** It unzips with ZIPFoundation. LZMA-compressed `.nar` entries go through `NarArchive` and the vendored
    LZMA SDK decoder (`CLzma`).
2.  **Find the package root.** It descends through single wrapper folders. If that doesn't reach a package, it searches
    breadth-first (up to 4 levels) for the shallowest folder holding `install.txt` plus `ghost/` or `shell/`, which
    handles GitHub "repo zip" layouts.
3.  **Classify** by `install.txt` (`type`: ghost, shell, balloon). A shell goes to the ghost named by its `accept`
    line, matched against the ghost's `sakura.name`.
4.  **Shells:**
    *   `.pna` alpha masks are applied, and images without transparency have their top-left colour keyed out.
    *   `surfaces.txt` elements are composed into finished `surfaceN.png` images, and collisions are saved as
        `collisions.json`.
    *   SERIKO animations are parsed (both syntaxes) into `seriko.json`, with plain base images in `stage/` and
        `collisionex` region images in `stage/regions/`.
5.  **Dictionaries:**
    *   Text is decoded from Shift-JIS, EUC-JP or UTF-8.
    *   Kawari, Satori and YAYA dictionaries are scraped into widget lines (`dialogues.json`), words
        (`dictionary.json`), events, tap reactions and choice targets.
    *   Simple variable logic (`$(set)`, `$(if)`, Satori jumps) becomes `[SET:]`/`[CALC:]` markers and `when`
        conditions the widget can evaluate.
    *   YAYA embeds such as `%(username)` become `%variables`. Lines that only the running engine could fill in, code
        fragments and emergency dictionaries are dropped.
6.  **Engine files.** If the ghost's engine is one we run, `ghost/master` is copied to `Ghosts/<g>/master/`. Kawari 7
    ghosts are converted to Kawari 8 there (`Kawari7.convert`), with their originals kept in `master/kawari7/`.
7.  **Package extras:** a bundled balloon, and the project's own `ghost/master/widget_layout.json` default layout.
8.  **Commit.** `dialogues.json` is written last, because its presence marks the ghost as installed. A failed import
    removes the half-written folder.

**Bundled ghosts** (`Ghost_Widget_Project/DefaultNars/`) go through the same path at first launch
(`BundledGhosts`). Bumping `defaultsInstallVersion` reinstalls them, keeping user-added shells and translations.
Debug builds also install `TestGhosts/test_*.nar`, reinstalled when `testGhostsVersion` changes. Release builds ship
only Mr. Beaver: `EXCLUDED_SOURCE_FILE_NAMES = test_*.nar mayura_*.nar ninitan_*.nar` leaves out the test ghosts and
the two bundled ghosts whose licences don't allow it, and a bundled package that isn't there is skipped, not retried.

Packages opened from Files or Safari arrive through the `jp.ukagaka.nar` document type (`App-Info.plist`) and are
installed by `PackageInstaller` (`StageInstall.swift`).

---

## 5. The engines (`Packages/ShioriEngines`)

A Swift package (tools 6.0, iOS 18 / macOS 15) that builds the ghosts' real SHIORI engines from upstream source and
hosts them in Swift.

| Target | Contents |
|---|---|
| `CKawari` | Kawari 8.2.8 (upstream `files.mak` sources), our `bridge/kawari_bridge.cpp` |
| `CSatori` | Satori (satoriya-shiori-unicode, `makefile.posix` sources), `bridge/satori_bridge.cpp` |
| `CYAYA` | YAYA 600 with its submodules (gumbo, parson, sqlite, tinyxml2, deelx), `bridge/yaya_bridge.cpp` |
| `CSaori` | The C interface for plugins (SAORI) built into the app |
| `CLzma` | The LZMA SDK 25.01 decoder, for `.nar` archives |
| `ShioriEngines` | The Swift host: `ShioriHost`, `NativeShioriEngine`, SHIORI/3.0 messages, `Kawari7`, `NarArchive`, `SaoriBuiltins` |

**Building them for iOS:**

*   Every C target is compiled with `UKAGAKA_EMBEDDED`, which turns off what iOS forbids (YAYA's `EXECUTE`, loading
    native plugin `.dll`s). Upstream warnings are silenced with `-w`.
*   Each bridge exposes `<engine>_shiori_load / _request / _unload`, with several instances per engine. Requests are
    copied in, and responses are `malloc`'d and freed by Swift.
*   Every change to vendored code is logged in `PATCHES.md`. There are 11 patches so far: encoding, 64-bit fixes,
    renamed entry points, no subprocesses, AYA5 config, built-in plugins, recursion guards for Kawari and YAYA, an
    unclosed-brace fix, case-insensitive YAYA event lookup, and SPLITPATH's extension dot.
*   Licences are in `THIRD_PARTY_NOTICES.md` and shown in the app (`Licenses.swift`, generated by
    `scripts/licenses/make_licenses.py`).

**Threading.**

*   The engines aren't thread-safe, so `NativeShioriEngine` serializes every call through one process-wide lock.
*   Each call runs on a fresh `Thread` with a 2 MB stack (`EngineThread`), and the caller waits on a semaphore.
    Ghost scripts recurse deeply, and the 512 KB stacks of Swift's concurrency threads overflowed (SIGBUS).
*   On the stage, every host call goes through `actor EngineWorker`, so drawing never waits on a ghost.

**`ShioriHost`** is synchronous, not thread-safe, and owned by one task at a time. It:

*   **detects the engine:** `ShioriKind.detect` looks at the ghost's `descript.txt` `shiori` DLL name and its files;
*   **speaks SHIORI/3.0:** it builds GET and NOTIFY requests in the ghost's charset;
*   **gives the host's information:** the user's name and birthday (sent only when the year is known), installed
    ghosts, the shell, the baseware name;
*   **follows what scripts ask:** `\![raise]`, `\![embed]` and `\![notify]` up to a depth of 8, `%` words, and
    OnTranslate;
*   **answers input boxes:** a name box gets the user's name, and any other box is closed;
*   **offers an event API:** `boot`, `randomTalk`, `timeSignal`, `tap`, `click`, `stroke`, `choose`, `anchor`,
    `secondChange`, `communicate`, `answerInput` / `cancelInput`, `goodbye`, `close`;
*   **creates `profile/`** in the ghost's folder, as SSP always does.

**Plugins (SAORI):** native DLLs can't load on iOS. Plugins are reimplemented in Swift and registered by file name
(`SaoriBuiltins.register`), and the engines look there before they try a file.

*   **App-only plugins** (`StagePlugins`): `textcopy.dll` / `clipcopy.dll` (clipboard), `httpc.dll` (network),
    `mciaudio(r).dll` (music) and `bln.dll` (extra balloons).
*   **In the widget**, these aren't registered, so they fail to load as they would on a desktop without them.

**Engines we don't run** (Misaka, AYA5-era DLLs without a YAYA config): those ghosts stay on their imported lines.

---

## 6. The widget (`GhostWidget/`)

*   **Configuration.** `.systemLarge` only. An `AppIntentConfiguration` lets each widget pick its ghost; with no ghost
    picked, it follows the app's.
*   **Timeline (`Provider`).** The widget plays in **rounds** of 3 topics (`topicsPerBatch`). Each message is a
    `WidgetFrame` timed by reading speed.
    *   A round opens with the first-boot intro, the greeting for the hour, a birthday line or a time signal.
    *   Quiet hours suppress talk.
    *   Between rounds the widget holds until the Topic Turn interval passes. It repeats its last frame every 20
        minutes so the day/night lighting keeps moving.
*   **Engine path.** `GhostEngineSession` loads the engine only to produce a round's lines (greeting, talk, reactions,
    choice answers, time signal), then closes it. Imported lines are used only when the engine says nothing at all,
    has crashed, is turned off, or is leased to the stage.
*   **Imported-line path.**
    *   Lines are picked by `pick`, which skips lines whose `when` conditions don't hold.
    *   `GhostDictionary.play` fills them in: `${words}`, `%variables`, `${memory.*}`, and the
        `[SET:]` / `[CALC:]` markers.
    *   Effects on variables are saved to `GhostMemory`.
*   **Interaction.** Buttons fire AppIntents (`NextTopicIntent`, `ChoiceIntent`, `TouchIntent`). Each one records the
    tap in the App Group and returns, WidgetKit reloads, and the provider plays the reaction.
*   **Rendering.** Each character's surface is decoded once per render. The layers, from the bottom: characters and
    bubbles (in the user's order), the full-widget Next button, tap areas, then choice buttons. The day cycle is laid
    over the background as an overlay, because widgets don't draw `colorMultiply` or blend modes.
*   **Limits.**
    *   The extension has roughly a 30 MB memory budget, can't use the Translation framework, the network or the
        clipboard, and plays no sound.
    *   Stage code is never compiled into it.
    *   Shared code only grows by adding things, so the widget's behaviour stays stable.

---

## 7. The stage (`Ghost_Widget_Project/Stage/`, app only)

| Layer | Files | Role |
|---|---|---|
| Shell data | `Seriko.swift`, `StageAssets.swift` | SERIKO parsing; images decoded once (`preparingForDisplay`) into an `NSCache` capped at 64 MB, plus a cache of known-missing surfaces |
| Animation | `SerikoPlayer.swift` | Pure logic stepped by a given clock: intervals, patterns, `start`/`stop`, talking mouths; testable frame by frame |
| Drawing | `StageCharacterView.swift` | A `TimelineView` advances the player; an `Equatable` `StageCharacterPicture` redraws its `Canvas` only when the layers change |
| Scripts | `ScriptTokens.swift`, `ScriptPlayer.swift`, `StageBalloonView.swift` | SakuraScript into tokens, played over time: text pace, waits, fonts (`StyledText`, shared with the widget), choices, anchors, input boxes, `\p[2+]` |
| Brains | `StageBrain.swift`, `EngineBrain.swift` | Where scripts come from: `EngineBrain` (engine plus clock, holds the lease) or `LinesBrain` (imported lines, as the widget picks them) |
| Model | `StageView.swift` (`StageModel`) | Ties characters, player and brain together; logs to the Conversation Log; English through `StageTranslation` |
| Home | `StageHome.swift` (`AppRoot`, `StageDesk`) | Splash while bundled ghosts install, welcome tour, then a wide stage with up to four ghosts (swipe or pinch) |
| SSP extras | `StageSSTP`, `StageNetwork`, `StageBln`, `StageSound`, `StagePlugins`, `StageGhostMenu`, `StageInstall` | SSTP on loopback port 9801 and `ukagaka://send|notify|communicate` links; HTTP for ghost plugins; extra balloons; sound (off by default); the two-finger ghost menu; `.nar` opening |

**SSP events the stage sends:**

*   **Ghosts coming and going:** OnGhostCalling/Called, OnGhostChanging/Changed, OnClose, OnVanishSelected/Vanished,
    OnInstallComplete, OnOtherGhostBooted/Closed/Changed/Vanished/Talk.
*   **Shell and balloon:** OnShellChanging, OnBalloonChange, OnSurfaceChange, OnSurfaceRestore.
*   **Timeouts:** OnChoiceTimeout, OnBalloonTimeout, OnBalloonClose.
*   **Input:** OnMouseClick (a two-finger tap is button 1), OnCommunicate.
*   **The clock:** OnSecondChange, every second.

**Performance.** The stage is known to lag with several ghosts (todo.md). Images are now decoded once, missing
surfaces are remembered, and characters redraw only on change. `GhostUITests/StagePerformanceUITests` measures CPU
and memory for 0, 1 and 5 ghosts (run with `UKAGAKA_PERF=1`), but no clean measurement has been taken yet.

---

## 8. Data and storage

Everything the widget needs is in the App Group. The widget reads it, and writes only:

*   its playback state, the ghost's memory and the crash marks, in `UserDefaults`;
*   `ConversationLog.json`;
*   its ghost's engine save files, while it runs the engine.

**Files** (`GhostFactory.containerURL`):

| Path | Contents |
|---|---|
| `Ghosts/<g>/dialogues.json`, `dictionary.json`, `events.json`, `touch.json`, `choices.json` | Imported lines, words, events, tap reactions, choice targets |
| `Ghosts/<g>/*.en.json`, `engine_pending.en.json` | English translation; engine pieces still to translate |
| `Ghosts/<g>/master/` | The ghost's engine files and the engine's own save files (`profile/`) |
| `Ghosts/<g>/shells/<s>/surfaceN.png`, `collisions.json`, `seriko.json`, `stage/` | Composed surfaces, hit regions, animations, stage images |
| `Balloons/<b>/…` | Balloon images and `textareas.json` |
| `ConversationLog.json` | Lines shown by the widget and the stage (written through `NSFileCoordinator`) |
| `TranslationCache.en.json`, `customBg.png` | Translation cache; the user's background photo |

**`UserDefaults` (App Group suite), the main keys:**

| Key(s) | Meaning |
|---|---|
| global layout keys (`charAx`, `fontSizeA`, …) | The widget's look, written by Save to Widget |
| `ghostLayout.<g>` → `ghostDefaultLayout.<g>` → `GhostLayout.builtIn` | Per-ghost layout, in order of precedence: the user's, the package's, then a built-in default for popular ghosts (Emily, 翔子, Taromati2) |
| `activeGhost`, `ghostShellMap`, `ghostBalloon.<g>` | The current ghost, each ghost's shell, its packaged balloon |
| `installedGhosts`, `installedBalloons`, `defaultsInstallVersion`, `installedTestGhostsVersion` | What's installed |
| `widgetBatch.<g>`, `widgetTouch.<g>`, `widgetChoice.<g>`, … | Widget playback state per ghost |
| `ghostMemory.<g>` | `GhostMemory`: day met, topics, taps, the ghost's variables |
| `stageLease.<g>`, `engineRunning.<g>`, `engineCrashed.<g>`, `engineOff.<g>` | Coordination and the crash guard (section 3) |
| `firstBootPlayed.<g>`, `widgetBirthday`, `preset.<name>` | Play-once flags; presets |

---

## 9. Translation

`GhostTranslator` (app only) uses Apple's on-device Translation framework.

*   **Templates:** lines are translated once as templates, with fill-ins replaced by placeholder codes.
*   **Words:** fill-in words get an English word bank of their own, so lines still vary.
*   **Cache:** every phrase is cached in `TranslationCache.en.json`, so the work resumes after a stop and is never
    repeated.
*   **Batches:** phrases are sent 50 at a time, most-seen first.
*   **Engine lines** are rebuilt in English from the cache (`EngineTranslation`). In the widget, a line with an
    untranslated piece is dropped and the piece is queued in `engine_pending.en.json`. The stage translates such
    pieces on the spot.

---

## 10. Building and testing

**Machine setup.**

*   Use Xcode through `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`, for `xcodebuild`, `simctl` and
    `devicectl`.
*   Engine tests use the command line tools instead (run `swift test` without `DEVELOPER_DIR`).
*   Don't pipe `xcodebuild` into `head`.

| Command | What it does |
|---|---|
| `scripts/check/check.sh` | Type-checks app and widget for iOS on macOS (with `MacShims.swift` standing in for iOS-only APIs), builds the engines, runs the tests |
| `check.sh engines` | Engine tests only (`swift test` in `Packages/ShioriEngines`, with Swift Testing's macro plugin path added for the command line tools) |
| `check.sh ios` | Builds with Xcode and runs the unit tests on an iPhone simulator |
| `check.sh ui` / `check.sh device` | UI tests on a simulator, or on the connected iPhone |
| `xcodebuild test -scheme GhostWidgetTests -destination id=<udid>` | Unit tests on a device (the test host is the app, so Debug test ghosts are in `Bundle.main`) |

**Test suites:**

*   **Engine tests** (`Packages/ShioriEngines/Tests`, 66 tests):
    *   `HostLogicTests`: the host against a scripted stand-in engine.
    *   `HostEngineTests`, `EngineTests`, `Kawari7Tests`, `EnglishEditionTests`.
    *   `PopularGhostTests`: real popular ghosts boot, greet and talk.
*   **Unit tests** (`GhostWidgetTests`, 179 tests): importer, dictionary and variables, layouts, balloons, memory, log,
    engine session, translator, stage player logic.
*   **UI tests** (`GhostUITests`):
    *   `StageUITests`: drives the app.
    *   `WidgetUITests`: simulator only.
    *   `GhostGalleryUITests`: puts each test ghost on the stage and in the widget and takes screenshots; filter with
        `UKAGAKA_GALLERY_ONLY`.
    *   `StagePerformanceUITests`.
    *   Pass `TEST_RUNNER_*` variables in the environment **before** `xcodebuild`.

**Known tooling issues:**

*   `check.sh test` (the Mac build of the unit tests) can't find SwiftUI's macros with the command line tools.
*   Instruments sees the test iPhone as offline.
*   The simulator can hang.
*   UI automation fails if the phone is locked.

**Debug launch arguments:** `-skipTour YES`, `-openStage "<g>,<g>"`, `-stageZoom`, `-openTour YES`, `-tourStep N`,
`-dayCycleHour 21.5`.

---

## 11. Release notes for later

*   Remove the unlicensed test ghosts before release. They're Debug-only already, but their files are in the repo.
*   Mayura is supported but won't ship, because her licence asks to be asked first. Mr. Beaver installs by default.
    Whether Nini-tan ships is still open.
*   ninix-kagari (GPL) was consulted as a reference only; none of its code is included.
