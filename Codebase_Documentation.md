# Ukagaka iOS Codebase Documentation

An iOS home-screen widget that brings legacy desktop "ukagaka" characters (ghosts) to iOS. Two characters, A (the
"sakura" side, drawn on the right) and B (the "kero" side, on the left), talk to each other in speech balloons. Users
can import their own ghosts, shells and balloons as `.nar`/`.zip` packages and lay the widget out in the app.

The app writes everything to a shared App Group (`group.com.joshalbrightpersonalteam.GhostWidgetProject`): files in its
container and settings in its `UserDefaults` suite (`GhostFactory.containerURL` and `GhostFactory.sharedDefaults`;
the ID itself is written only in `GhostFactory.appGroupID` and the two `.entitlements` files). The widget only reads from
there. It can't import, translate or decode packages itself.

The app needs iOS 18 (Translation, and tinted widget rendering). Liquid Glass needs iOS 26, so it's only offered and
drawn there (`if #available(iOS 26, *)`); a glass background shows the picture on older iOS.

---

## 1. Directory Structure

```text
ukagaka_ios/
├── Ghost_Widget_Project/            # App target (synchronized folder: new files are compiled automatically)
│   ├── MyApp.swift                  # App entry, ukagaka:// links
│   ├── WidgetEditor.swift           # The Widget Editor: the widget's ghost, look and playback, presets, preview
│   ├── GhostTranslator.swift        # On-device Japanese -> English translation of a ghost
│   ├── Models/Settings.swift        # LayoutSettings, BehaviorSettings, BackgroundSettings
│   ├── Views/
│   │   ├── GhostLibrary.swift       # Ghosts: the library, each ghost's page, translation/engine/memory sections
│   │   ├── AppSettings.swift        # Settings: you, language, time of day, the stage; Reset All
│   │   ├── PreviewWidget.swift      # Live, editable preview of the widget
│   │   └── ConversationLogView.swift
│   └── DefaultNars/                 # Bundled ghost packages (installed on first launch)
├── GhostWidget/                     # Widget extension target (synchronized folder)
│   ├── GhostWidgetBundle.swift
│   ├── GhostWidget.swift            # Widget, Edit Widget ghost picker, tap intents
│   ├── Provider.swift               # Timeline: rounds of topics, events, taps, playback state
│   ├── Models/GhostDialogueStore.swift
│   ├── Views/GhostWidgetEntryView.swift
│   └── Assets.xcassets              # meadow background (the default picture)
├── Shared/                          # Compiled into both targets. An explicit group: a NEW file here is not
│   │                                #   compiled until added to both targets in Xcode, so prefer existing files
│   ├── Engine/
│   │   ├── SakuraScript.swift       # SakuraScript -> a line (turns, surfaces, choices); for import and engines
│   │   ├── GhostEngineSession.swift # A ghost on its own engine for one widget round; crash guard; install
│   │   └── EngineTranslation.swift  # Engine lines in English from the translation cache; pending pieces
│   ├── Models/
│   │   ├── Ghost.swift              # Ghost protocol, GhostFactory, GhostLayout
│   │   ├── GhostConversation.swift  # Lines, turns, choices; ConversationLog
│   │   ├── GhostDictionary.swift    # ${entry} words, %variables, events/hit regions loading
│   │   ├── GhostMemory.swift        # What each ghost remembers: day met, topics, taps
│   │   └── Balloon.swift            # BalloonManager, BalloonLayout, BalloonColors, ChoiceMenuLayout
│   ├── Services/
│   │   ├── GhostImporter.swift      # Ghost/shell import: the import itself and its files
│   │   ├── GhostImporter+Images.swift, +Satori, +SakuraScript, +Dictionary, +Variables   # the readers (extensions)
│   │   └── BalloonImporter.swift
│   └── Views/PreviewTail.swift      # Drawn bubble tail
├── Packages/ShioriEngines/          # The ghosts' real engines (Kawari, Satori, YAYA): vendored sources, licences,
│                                    #   patch log, and ShioriHost, the Swift host that runs ghosts on them
│                                    #   (Engine_Plan.md phases 1–2; the widget plays it from phase 3)
├── GhostWidgetTests/                # Unit tests (Swift Testing), hosted by the app (synchronized folder)
├── scripts/check/check.sh           # Type-checks both targets and runs the tests on a Mac (see below)
├── scripts/beaver_ghost/            # Builds the Mr. Beaver tutorial ghost (see section 6)
├── art/                             # Source art (PSDs) for bundled ghosts
└── reference_files/                 # UKADOC docs, sample ghosts for testing (private: not published)
```

### Checking changes

*   **In Xcode:** choose the **GhostWidgetTests** scheme and press Cmd+U. It runs the unit tests on a simulator.
*   **From the command line:** run `scripts/check/check.sh`. It type-checks the app and the widget the way the compiler
    would for iOS 18, and runs the same unit tests on macOS. It copies the sources to a temporary folder first and
    stands in for the iOS-only APIs with `scripts/check/MacShims.swift`.
    *   When the code starts using another iOS-only API, the check reports it as missing: add a stand-in there.
    *   An iOS 26 API used without `if #available(iOS 26, *)` fails the check, as it would in Xcode.
    *   It only checks types and logic. Drawing, images and the App Group do nothing on the Mac, so test those on a
        device.
    *   It also builds the ghost engines (`Packages/ShioriEngines`) and runs their tests against the sample ghosts.
        `check.sh engines` runs only those. The first build takes about a minute; later ones reuse a cache. The
        type-checks and the unit tests compile against the same build, since the app and widget import
        `ShioriEngines`.
    *   With Xcode installed, it also builds the app and widget for the iOS simulator with Xcode and runs the unit
        tests on an iPhone simulator (`check.sh ios` runs only those). It uses Xcode even when `xcode-select` points
        at the command line tools, builds unsigned into its own folder, and leaves an open Xcode alone. This catches
        what the macOS type-check can't, such as Swift 6.2 isolation and iOS-only APIs.
*   **UI tests** (`GhostUITests/`, its own scheme; minutes, so only on request): `check.sh ui` on an iPhone simulator,
    `check.sh device` on the iPhone plugged in (signed with the project's team; unlocked, the developer trusted,
    Settings > Developer > Enable UI Automation on). They drive the app as a person would and save screenshots, named
    by test, to `$TMPDIR/ukagaka-ui/<ui|device>/`.
    *   `StageUITests`: the stage, tapping a ghost, its menu (a two-finger tap), the Ghost Library and a ghost's page,
        Settings, the Widget Editor, the log and the tour. They launch with `-skipTour YES` (Debug), so the stage
        opens as it was left: on the iPhone they look at the user's own app and change nothing.
    *   `WidgetUITests` (simulator only): finds the widget on the home screen, or puts one there with Edit > Add
        Widget, and takes screenshots of it as it shows and 20 seconds later.
    *   Characters on the stage are accessibility elements (`character.<ghost>.<n>`, a tap as the default action,
        the ghost's menu as a named one), and the ☰ menu's items have identifiers (`menu`, `menu.ghosts`, …).
    *   Without UI tests, `xcrun devicectl device process launch|capture screenshot` also work on the iPhone, and
        `device info files --domain-type appGroupDataContainer` reaches the App Group's preferences.

The tests cover dictionary fill-ins, layouts and the settings model, choice menu placement, widget sizes, balloon page
splitting and colours, the conversation log, and reading Kawari and Satori ghosts. They don't install anything.

---

## 2. Shared Module (`Shared/`)

### `Engine/SakuraScript.swift` and `Engine/GhostEngineSession.swift`
*   **`SakuraScript.conversation`** turns one script into a `GhostConversation`: turns per character, `[SURF:]` and
    `[PAGE]` markers, choices. The importer uses it for dictionary scripts. The widget uses it for what an engine
    says, after `prepareEngineScript` (`\_u[0x…]` characters, `\__q[…]…\__q` menu items as choices). An engine
    choice's id carries its label, id and arguments, joined by `choiceSeparator`, so the engine can be told all of
    them when it's tapped.
*   **`GhostEngineSession`** runs a ghost on its own engine (`ShioriHost`, see `Packages/ShioriEngines`) for one
    widget round: `greeting`, `talk`, `reaction(to:)`, `answer`, `timeSignal`, then `close()`.
    *   **Which ghosts:** `isActive` is true when the importer kept the ghost's engine files
        (`install(from:ghost:)`, into `Ghosts/<ghost>/master`), the engine hasn't crashed on it, and it isn't shown
        in English.
    *   **Kawari 7 ghosts** (`kawari.ini`) are converted to run on Kawari 8 when they're installed
        (`Kawari7.convert` in the engines package; Engine_Plan phase 5). Their original dictionaries are kept in
        `master/kawari7/`.
    *   **Turned off** by the user on the Ghosts page (`engineOff.<ghost>`).
    *   **In English:** a translated ghost's engine lines are rebuilt from the translation cache by
        `EngineTranslation`. A line with an untranslated piece is dropped (the widget plays a translated imported
        line) and the piece goes into `Ghosts/<ghost>/engine_pending.en.json`, which the translator works through on
        Update Translation.
    *   **Crash guard:** `engineRunning.<ghost>` holds the process id while the engine is loaded. A mark left by
        another process means that process died with the engine loaded, so `engineCrashed.<ghost>` is set and the
        ghost plays its converted lines. Importing it again clears that.

### `Models/Ghost.swift`
*   **`protocol Ghost`**: `getSurface(name:shell:groupURL:bundle:)` returns a character image and
    `getConversations(groupURL:bundle:)` returns the ghost's lines.
    *   **`ImportedGhost`**, the only kind, reads `Ghosts/<name>/` in the App Group. It uses `dialogues.en.json` when
        English is applied. Bundled ghosts are installed there on first launch, and have no lines or images until then.
*   **`GhostFactory`**
    *   `bundledGhostNames` (`Mr. Beaver`, `Nini-tan`, `Mayura`), `defaultGhostNames` (the bundled ghosts this build
        has: Mr. Beaver, plus the others once installed; Release builds leave out Nini-tan's and Mayura's packages) and
        `defaultGhostName` (`Mr. Beaver`).
    *   `getGhost(name:)` returns the ghost's `ImportedGhost`.
    *   `installedGhostNames()` lists every ghost, bundled ones first. It's used by the Edit Widget picker,
        `%friendname` and the widget's check that a configured ghost still exists.
    *   `normalize(_:)` reads the old saved name "Sakura" as "Nini-tan", unless an imported ghost really is called
        Sakura.
    *   `folderSafeName(_:)` makes an `install.txt` name usable as a folder name.
    *   `isInstalled(_:)` says whether a ghost's files are in the App Group yet.
*   **`GhostLayout`**: each ghost's own layout, its 54 `keys` (character placement, balloon/bubble/text settings,
    choice menu). These are the same names as the global settings.
    *   It's saved as `ghostLayout.<ghost>`. `load` merges it over the ghost package's default layout,
        `ghostDefaultLayout.<ghost>`, which is read from the package's `widget_layout.json` at install.
    *   `bundledBalloonKey`, `ghostBalloon.<ghost>`, holds the balloon that came in the ghost's package.
    *   `json(_:)` and `parse(_:)` write and read a layout as `widget_layout.json`. Parsing keeps only known settings
        whose value has the right type (number, text, true/false). It's used for packages, and for Export/Import Layout.

### `Models/GhostConversation.swift`
*   **`GhostConversation`**: one line (topic).
    *   `turns` holds the line in speaking order, as `GhostTurn` (character 0/1 plus text).
    *   `charA_text`/`charB_text` and `charA_surface`/`charB_surface` hold each side joined, for previews and older data.
    *   `choices` holds the `GhostChoice` buttons (`\q`) the line ends with.
    *   Text may contain `[SURF:surfaceN]` (expression change) and `[PAGE]` (clear both balloons) markers, and
        `[SET:name=value]` / `[CALC:name=expression]` (the ghost changing one of its variables).
    *   `when` lists `GhostCondition`s that must all hold for the line to be played: it's one branch of the ghost's own
        logic. A condition compares two sides (`==`, `!=`, `<`, `>`, `<=`, `>=`) or tests one (`true`/`false`); the sides
        hold `${name}` fill-ins and `%variables`.
*   **`ConversationLog`**: lines the widget showed, in `ConversationLog.json`. The widget logs a round ahead of time
    with the times each line is due, and only lines whose time has come count as shown. `record(_:ghost:now:)` replaces
    only that ghost's upcoming lines, so widgets showing different ghosts don't erase each other's. The merge itself
    is `merged(_:upcoming:ghost:now:)`, which doesn't touch the file.

### `Models/GhostDictionary.swift`
*   Loads a ghost's `dictionary.json`, or `dictionary.en.json`, the English word bank.
*   `expand` fills a line in when it's shown:
    *   `${entry}` words and `$(? a b c)` random picks;
    *   Kawari back-references (`${0}`, `${-1}`);
    *   SakuraScript `%variables`: `%selfname`, `%keroname`, `%username`, date and time values, and `%friendname`
        (one of the other installed ghosts);
    *   `memory` words (from `GhostMemory.words`), then the ghost's `variables`, both looked up before its entries.
*   `play` is `expand` that also carries out the line's `[SET:]`/`[CALC:]` markers in speaking order, so a `${name}`
    after a marker reads the new value, and `variables` ends up as the line left them. `expand` does the same on a copy.
    `calculate` does the arithmetic (+ - * / %, full-width digits allowed; an unset variable counts as 0).
*   `holds(line)` checks a line's `when` against the variables. Numbers compare as numbers (an unset variable counts as
    0 against a number), anything else as text.
*   `userName(ghostName:groupURL:)` returns the user's name, using the English name for English lines.
*   `dialogueLanguage` is the language applied in the app.
*   `loadEvents`, `loadHitRegions` and `localizedFile` read the ghost's other files, preferring `*.en.json` when
    English is applied.

### `Models/GhostMemory.swift`
*   **`GhostMemory`**: what a ghost remembers between conversations, saved per ghost as `ghostMemory.<ghost>` by the
    widget. It holds the day it met the user (`firstMet`), the topics played (`topics`) and taps per spot (`touches`,
    keyed `C.part` or `C` like tap reactions).
*   Lines read it as words:
    *   `${memory.days}` is the day of knowing the user (1 on the first day);
    *   `${memory.talks}` is the topics so far, the current one included;
    *   `${memory.touches}` is all taps so far;
    *   `${memory.touch}` is, in a tap reaction only, the taps on that spot including this one.
*   It also keeps the ghost's own `variables` (see the importer's `+Variables`).
*   The words are fixed when a round is prepared, so they're as of the round's start. Apply and Reset to Defaults
    keep the memory; deleting the ghost or Ghosts > Memory > Make <ghost> Forget clears it.

### `Models/Balloon.swift`
*   **`BalloonManager`**: balloon images (`Balloons/<name>/balloonsakura.png`, `balloonkero.png`), their text areas
    and design text colour (`textareas.json`), and colour keying of images with a solid background.
*   **`BalloonLayout`**: the text box a balloon leaves for text, and `pages(_:in:cap:)`, which splits long lines into
    pages that fit.
*   **`BalloonColors`**: average fill colour of a balloon image, and contrast checks for readable text.
*   **`ChoiceMenuLayout`**: places and colours a choice menu for both the widget and the preview.
    *   Placement: over Character B by default, or over A, or centred. It's moved by `menuX`/`menuY` and always kept on
        the widget.
    *   Colours: taken from balloon A, balloon B, or custom colours.

### `Services/GhostImporter.swift` (and its extensions)
`importFile(url:targetGhost:overrideName:skipIfExists:)` (`@concurrent`) unzips a package. Its `install.txt` decides
whether it's a ghost or a shell. The readers are split into extensions:

*   `+Images`: shell images.
*   `+Dictionary`: `processDialogues(in:)` (reads a ghost folder into talk, words, events, tap reactions and choices)
    and the Kawari reader.
*   `+Satori`: Satori dictionaries.
*   `+SakuraScript`: scripts into turns.
*   `+Variables`: the part of a ghost's own logic the widget can follow (below).

The readers are internal rather than private, so the tests can call them on a ghost folder without installing it.

*   **Images**:
    *   `.pna` alpha masks are applied.
    *   Images without transparency have their top-left colour keyed out. Images whose corner is already see-through
        are left alone.
    *   `surfaces.txt` elements are composed into finished surfaces, and collisions are saved as hit regions
        (`collisions.json`).
    *   Each `shell/<folder>` becomes a shell under `Ghosts/<ghost>/shells/`.
*   **Dialogue**: Kawari and Satori dictionaries are decoded (Shift-JIS, EUC-JP, UTF-8...), and SakuraScript is
    parsed into turns. The importer saves:
    *   `dialogues.json` (random talk)
    *   `dictionary.json` (words)
    *   `events.json` (greetings, time signals, dates, birthday, first boot)
    *   `touch.json` (tap reactions)
    *   `choices.json` (what each `\q` choice leads to)
*   **A ghost's own logic** (`+Variables`):
    *   **Setting:** Kawari `$(set name value)`, `$(setstr …)`, `$(inc name [n])`, `$(dec …)` and Satori `＄name<tab>value`,
        `＄name＝expression` become `[SET:]`/`[CALC:]` markers where they stand. Values worked out by the ghost's own
        code (`$(set a ${system.Reference0})`) and Kawari `@local` variables are dropped, as before.
    *   **Testing:** a Kawari `$(if c then [c2 then2 …] [else])` whose conditions can be tested splits the line into one
        version per branch (up to 8 versions), each with its `when`. Testable conditions are `${name}` and
        `$[ a op b ]` / `$([ a op b ])` (including `-eq`, `-lt`, ...). Satori jumps (`＞target<tab>condition`) are
        followed the same way by `followJumps`: the first jump whose condition holds is taken, else the block plays
        alone. Hour conditions are decided at import for greetings (kept per hour) and at play time elsewhere.
    *   **What can be tested:** only the ghost's own variables that the widget can set (`knownVariables`): a plain value,
        a whole-number step, or arithmetic over other variables and the date. A variable worked out from what the user
        typed in (1st-innerport's age, from a birth year) would otherwise always be 0. Conditions on anything else
        (`system.*`, Satori `（Ｒ０）`) count as not holding, and the commands are dropped as before.
    *   Satori scripts carry their versions' conditions as a JSON prefix (`withConditions`), which
        `parseTextForDialogues` takes off again.
*   **Package extras**: a bundled balloon (installed and recorded per ghost) and `ghost/master/widget_layout.json` (the
    ghost's default layout).
*   **Shells go to their ghost**: a shell's `install.txt` `accept` line names the ghost's main character (its
    `descript.txt` `sakura.name`, kept as the ghost's `sakuraname` word).
    *   The shell is installed into the ghost that matches: the selected ghost if it does, since many ghosts share a
        name like さくら; otherwise another installed ghost. If none matches, it goes to the selected ghost.
    *   The result says which ghost (`ImportResponse.ghost`), and the app switches to it with the new shell selected.
    *   The app's own bundled shell packs don't follow `accept` (`followAccept: false`).
*   The ghost is added to `installedGhosts` once its files are written. `dialogues.json` is written last, because its
    presence marks the ghost as installed. A failed import removes the half-written folder.

### `Services/BalloonImporter.swift`
`install(from:name:)` finds the balloon's sakura and kero images (`balloons0`/`balloonk0` and friends) and their text
areas, replacing any balloon of the same name completely.

---

## 3. App Target (`Ghost_Widget_Project/`)

### The app's screens (`App_Layout_Plan.md`)
The stage is the home. Its menu at the top left opens three screens, each with one job:

*   **Ghosts** (`Views/GhostLibrary.swift`, `GhostLibraryView`): every installed ghost (its picture, engine, and
    whether it's on the stage, on the widget, translated) and importing more. A ghost's page (`GhostDetailView`): on
    the stage / on the widget, its shell (the shared `ghostShellMap`, as the stage's menu writes it), its balloon on
    the stage (`StageBalloonStyle.choiceKey`; follows the widget's unless chosen), its English translation
    (`TranslationControls`; the translator lives on the library, so leaving a ghost's page doesn't stop it), its
    engine (`GhostEngineSection`), memory (`GhostMemorySection`), its widget layout (reset, export) and deleting it
    (`GhostLibrary.delete`). Everything saves at once.
*   **Settings** (`Views/AppSettings.swift`, `AppSettingsView`): your name and birthday, the language, Time of Day
    (`TimeOfDay` in `Shared/Models/Ghost.swift`: greetings, the time signal and quiet hours, obeyed by the widget and
    the stage; and Day and Night, `DayCycle`: the stage's and the widget's backgrounds lit for the time of day, each
    with its own toggle (night, twilight, sunrise, morning, day, golden hour, sunset, dusk, placed around the day's
    sunrise and sunset, `DayCycle.sunTimes`, estimated for a mid latitude so they follow the seasons; the stage
    multiplies its background by the light, the widget lays `Light.overlay` over it, since widgets draw neither
    `colorMultiply` nor blend modes); the widget repeats its last frame every 20 minutes (`GhostEntry.lit`) so the light
    moves while it holds; Debug `-dayCycleHour 21.5` forces a time), the stage's background (`StageBackground`: a meadow photo by default, or a gradient, colour or photo, or the
    same as the widget's; `StageBackgroundControls`, also in a half-height sheet from the stage's ☰ > Background…) and sounds, About, and Reset All Settings (`AppReset`). Everything saves at once.
*   **Widget** (`WidgetEditor.swift`, `WidgetEditor`): only the widget. Its settings are a draft in three `@State`
    models, written to the App Group by **Save to Widget** (`saveSettings`); Done asks before discarding changes. The
    preview shows edits immediately (beside the settings on iPad, above them on iPhone).
    *   **`LayoutSettings`** (`layoutSettings`): the per-ghost layout settings. It converts to and from a `GhostLayout`
        dictionary (`dictionary`, `apply(_:)`), and loads and saves the global copy, including migrations from older
        setting names.
    *   **`BehaviorSettings`** (`behavior`): timing, fade, tap areas, pages, the topic interval.
    *   **`BackgroundSettings`** (`backgroundSettings`): the widget's background, including the iOS 26 check for glass.
    *   **Pages** (`SettingsPage`, all pushed by value through `navPath`): the Main Character and Partner, Balloons
        (each character's balloon and the Choice Menu), Layers, Background, Timing and Topics, Presets. The root has the
        widget's ghost, Import/Export Layout and Reset Widget (the widget's settings only).
*   **Per-ghost layouts**:
    *   `currentLayout()` and `applyLayout(_:)` convert between the settings and a `GhostLayout` dictionary.
    *   `switchGhost(to:)` keeps the layout of the ghost being left (in `pendingLayouts`, saved with the rest) and brings back
        the new ghost's own layout, or its bundled balloon if it has no layout.
*   **Default ghosts**: `installDefaultGhosts()` installs `defaultPackages` from `DefaultNars/` through the importer.
    *   Bumping `defaultsInstallVersion` reinstalls them so importer fixes take effect.
    *   The old copy is set aside rather than deleted. Shells the user imported into it and its English translation are
        brought back (`restoreUserAdditions`), and the translation is marked to resume, which is quick from the cache.
*   **Export/Import Layout** (Ghosts page):
    *   Export shares the layout on screen as `widget_layout.json`. The file is rewritten in a temporary folder whenever
        the layout changes, for the share sheet.
    *   Import (the same button as ghosts and shells) applies a `.json` layout to the selected ghost. It's kept on Apply.
*   **Presets**: `preset.<name>` holds the ghost, shell and whole layout. Older `preset_<name>_<key>` presets are
    converted when loaded.
*   **Deleting a ghost** (imported ghosts only) removes its folder and everything stored under its name: layouts,
    bundled balloon, shell choice, playback state and translation progress. It then switches to the default ghost and
    its layout.
*   **Reset to Defaults** clears settings but keeps:
    *   installed ghosts and balloons, and presets;
    *   the user's name and birthday;
    *   package layouts and balloons;
    *   the play-once flags (`firstBootPlayed.<ghost>`, `widgetBirthday`).
*   **`updatePreview()`** reloads the preview's background, line and character images only when their sources change.
    Sources are the settings that pick them and the files' modification times. Sliders only change layout, which the
    preview draws directly.

### `GhostTranslator.swift`
Translates a ghost with Apple's on-device Translation framework, in the app only (the widget can't).

*   Each line is translated once as a template. Fill-ins become placeholder codes (`XQ1`...), and the user's name
    becomes a stand-in name.
*   Fill-in words are translated separately into an English word bank, so the widget still varies them.
*   It writes `dialogues/events/touch/choices.en.json` and `dictionary.en.json`.
*   Every translated phrase goes into `TranslationCache.en.json`, so translating can stop and resume and never repeats
    work. The cache is saved every 10 seconds and whenever a stage ends or is stopped (not after every batch, which got
    slower as the file grew).
*   Order of work, most-seen first:
    1.  the random talk;
    2.  the words its fill-ins use;
    3.  events, tap reactions and menus;
    4.  fallbacks for lines whose fill-ins didn't survive.
*   After the first two stages, the fully translated talk is saved as `dialogues.en.json`, so the widget speaks English
    while the rest is translated. That's only done if the ghost had no translation yet.
*   Phrases go to the translator in batches of 50, with results streamed back as each is done (`translate(batch:)`).
    The status line shows phrases per second, and the final status shows the total time.

### `Views/PreviewWidget.swift`
The widget drawn at the real widget's size, then scaled down.

*   `largeWidgetSize(screen:)` uses Apple's published large-widget sizes: iPhone sizes, and the square iPad "canvas"
    sizes.
*   Characters, bubbles and the choice menu can be tapped (to open their settings), dragged and resized.
*   While a drag is under way, only the preview moves; the result is reported when it ends.
*   Characters may go past the edges, keeping at least a quarter on the widget, and snap flush to the edges within
    8pt.

### `Views/ConversationLogView.swift`
Lists `ConversationLog.shown()`, newest first, with a Clear button.

### `Views/AboutView.swift` and `Views/Licenses.swift`
Settings > About (and the stage's menu > Help > About): the app's version and every included library (the engines, their libraries, ZIPFoundation) with
its full licence text, as their licences require. `Licenses.swift` is generated: run
`scripts/licenses/make_licenses.py` after changing a library.

A ghost's page in Ghosts also has an **Engine** section (`GhostEngineSection` in GhostLibrary.swift): which engine the
ghost runs on, the switch to turn it off, and the crash guard's notice. The Widget Editor's preview shows one of the
engine's talks for a ghost on its engine.

---

### `Stage/`: ghosts running live in the app

*   **SSP's events for ghosts coming and going** (`StageDesk` in `StageHome.swift`): `call` (Bring Out, `\![call,ghost]`:
    OnGhostCalling, OnGhostCalled), `switchGhost` (Switch To, `\![change,ghost]`: OnGhostChanging, OnGhostChanged),
    `close` (Take Off the Stage: OnClose's goodbye), `vanish` (deleting a ghost that's out: OnVanishSelected, OnVanished),
    `takeOff` (`\-`), `installed` (OnInstallComplete), and the others told (`tellOthers`: OnOtherGhostBooted, Closed,
    Changed, Vanished). A ghost boots with `StageBoot` in place of OnBoot (`ShioriHost.boot(firstTime:instead:)`), falling
    back to OnBoot. `StageModel` adds OnShellChanging, OnBalloonChange and OnSurfaceRestore, and `finishedPlaying` /
    `answerAndWait` so one ghost's line is read before the next thing happens.
*   **Packages opened in the app** (`StageInstall.swift`): `OpenedPackages` holds .nar files iOS hands the app
    (`App-Info.plist` declares `jp.ukagaka.nar`), and `PackageInstaller` installs one by its install.txt type.

The stage plays ghosts live, as a desktop baseware would: their shells animated, their scripts played at their own
pace, and their engines running with the clock (`Stage_Plan.md`). It's app-only; the widget never compiles it. It's
the app's home screen. `AppRoot` (in `StageHome.swift`) shows a splash while `BundledGhosts` installs the bundled
ghosts (and the Debug test ghosts), then the welcome tour the first time, then `StageHome`. That's a wide stage with
up to four ghosts side by side (`StageDesk`): swipe to visit, pinch to see several. The menu at the top left opens
Ghosts, Widget and Settings (above), the Conversation Log, sounds, and Help (the tour, About). The Ghosts button at
the top right lists the ghosts out (each with its menu, its page, and taking it off), those that can come out, and
Manage Ghosts…. `StageBackground` draws what's behind them (App Settings > Stage).

*   **`Seriko.swift`** reads a shell's SERIKO animations (both syntaxes, `surface.append` included). The importer
    saves them per shell as `seriko.json`, with the plain copy of any surface the widget gets still frames drawn into
    in `stage/`. **`StageAssets.swift`** loads a shell's images, animations and hit regions for the stage.
*   **`SerikoPlayer.swift`** works out what a character shows at any moment (intervals, patterns, `start`/`stop`,
    talking mouths). **`StageCharacterView.swift`** draws it at 30 frames a second while the app is active.
*   **`ScriptTokens.swift`** reads a script as tokens, and turns an imported line back into a script.
    **`ScriptPlayer.swift`** plays tokens over time into balloons (`StageBalloonView.swift`): text at SSP's pace,
    waits, fonts, balloon changes, tappable choices, anchors and links, and real input boxes.
*   **The brains (`StageBrain.swift`, `EngineBrain.swift`)** are where scripts come from. `EngineBrain` runs the
    ghost's engine on its own actor with the real clock, and leases the ghost so the widget leaves it alone
    (`GhostEngineSession.leaseKey`; the widget holds its message meanwhile). `LinesBrain` plays imported lines, for
    ghosts without an engine. Closing the stage, or the app going to the background, unloads the ghost (it saves),
    clears the lease and the running mark, and starts the widget afresh.
*   **`StageView.swift`** holds `StageModel`, which ties a ghost's characters, player and brain together, logs what
    it says (the Conversation Log, marked as the stage's) and shows translated ghosts in English
    (`StageTranslation.swift`, translating missing pieces on the spot).
*   **`WelcomeTour.swift`** is the first-launch tour: Mr. Beaver and Beaver Baby on a stage, with a card per step
    about the part of the app they mean, ending with a real input box for your name. It's shown once
    (`welcomeTourDone`), and the menu's Help > Welcome Tour replays it.
*   **The ghost menu** (`StageGhostMenu.swift`): two fingers on a ghost send a right click (OnMouseClick, button 1).
    If the ghost doesn't answer, this menu opens: its sites (resources `sakura.recommendsites` and others), its
    size and dress-up, its balloon on the stage, its shells, talking to it (OnCommunicate), About This Ghost… (its
    page in Ghosts) and taking it off the stage.
*   **More of SSP:**
    *   Scripts go through OnTranslate (in `ShioriHost`, so the widget too).
    *   Expression changes send OnSurfaceChange; timeouts send OnChoiceTimeout and OnBalloonTimeout, and tapping a
        balloon away sends OnBalloonClose.
    *   Other ghosts' talk reaches ghosts that ask for it (OnOtherGhostTalk).
    *   `collisionex` hit areas are kept in `seriko.json`, with region images in `stage/regions/`.
    *   `\_l`, `\f[align]` and `\p[2]` and up are drawn.
    *   Sounds play from the ghost's folder (`StageSound`, off unless turned on).
*   **Crash guard:** the stage keeps a running mark of its own (`EngineBrain.runningKey`). The app ending with an
    engine loaded once (Xcode's Stop, iOS) is forgiven; twice in a row turns that ghost's engine off.
*   **Debug launch arguments** for the simulator: `-openStage "<ghost>,<ghost>"`, `-stageZoom 0.34`, `-openTour YES` and
    `-tourStep N`.

## 4. Widget Extension (`GhostWidget/`)

### `GhostWidget.swift`
*   **`GhostWidget`**: large size only (`.systemLarge`), configured by `GhostWidgetConfiguration`. Its optional `ghost`
    parameter (Edit Widget) is chosen from `GhostQuery.suggestedEntities()` (installed ghosts).
*   **Intents** (buttons on the widget): each records what was tapped in the App Group and returns. WidgetKit then
    reloads the timeline, and `Provider` acts on it.
    *   `NextTopicIntent`: tapping anywhere skips to the next message.
    *   `ChoiceIntent`: a choice button.
    *   `TouchIntent`: a character's hit region, such as the head.

### `Provider.swift`
*   `ghostName(for:)` returns the ghost chosen in Edit Widget. If none was chosen, or that ghost was deleted, it uses
    the app's ghost.
*   **Before the app has been opened**, the ghost isn't installed yet (`GhostFactory.isInstalled`). The widget then shows
    a set-up card ("Open Ukagaka Widget once to finish setting up") instead of playing (`GhostEntry.setup`,
    `needsSetup`). The card has no buttons, so tapping it opens the app. The app reloads every widget once it has
    installed the ghosts, and the widget also checks again every 30 minutes.
*   `makeTimeline(ghost:)` plays the ghost in **rounds**. A round is `topicsPerBatch` (3) topics, laid out as
    `WidgetFrame` messages with durations based on reading speed, saved as the batch.
    *   A fresh round opens with the intro (`firstboot`, once per ghost), a greeting for the hour, the user's birthday
        line, or a due time signal.
    *   Taps and choices interrupt the round with their reaction.
    *   Each tap and each topic played is counted in the ghost's `GhostMemory`, which fills in the round's
        `${memory.…}` words.
    *   Lines are picked with `pick`, which passes over lines whose `when` doesn't hold. The topics of a round are
        played with `GhostDictionary.play`, and what they do to the ghost's variables is saved in its memory, so a
        later topic in the round already sees it. Like the memory words, it happens when the round is prepared, a few
        minutes before a line shows.
    *   **A ghost on its engine** (`GhostEngineSession.isActive`) gets its greeting, random talk, tap reactions,
        choice answers and time signal from the engine instead. The engine is loaded only when a line is needed
        and closed when the timeline is built. If the engine has nothing to say, the round is shorter; converted
        lines are used only when it says nothing at all.
    *   After a round, the widget holds until the Topic Turn interval passes.
    *   Quiet hours suppress talk.
*   **Playback state** is per ghost (`WidgetPlayback.key(base, ghost)` gives `widgetBatch.<ghost>` and so on), since
    each widget can show its own ghost. The app clears it on Apply.
*   Every timeline is logged to `ConversationLog`.

### `Models/GhostDialogueStore.swift`
`ghostName` (the app's ghost), `conversations(for:)`, `randomConversation(ghost:)`, and `installedGhosts`.

### `Views/GhostWidgetEntryView.swift`
Draws one entry.

*   Settings are read with `layoutValue(key, fallback)`, which checks the ghost's `GhostLayout` first, then the global
    setting, then the default.
*   Each character's surface is decoded once per render (`shownA`/`shownB`). The characters, tap areas and menu
    placement all use it.
*   If the shell has no image for an expression, the character falls back to their default pose.
*   Layers from bottom to top:
    1.  characters and bubbles, in the order set on the Layers page;
    2.  the full-widget Next button;
    3.  tap areas, placed with `.position` because a button's tap area follows layout, not `.offset`;
    4.  choice buttons.
*   Background: the user's photo, the bundled `meadow` photo, a colour, none, or glass (experimental, iOS 26 only).

---

## 5. Storage

**App Group container**:

| Path | Contents |
|------|----------|
| `Ghosts/<ghost>/dialogues.json`, `dictionary.json`, `events.json`, `touch.json`, `choices.json` | From the importer |
| `Ghosts/<ghost>/*.en.json` | English translation |
| `Ghosts/<ghost>/engine_pending.en.json` | Pieces the ghost's engine said that aren't translated yet |
| `Ghosts/<ghost>/master/` | The ghost's own engine files (its `ghost/master` folder), for ghosts that run on their engine; the engine keeps its save files here |
| `Ghosts/<ghost>/shells/<shell>/surface<N>.png`, `collisions.json` | Shell images and hit regions |
| `Balloons/<balloon>/balloonsakura.png`, `balloonkero.png`, `textareas.json` | Imported balloons |
| `customBg.png` | The user's background photo |
| `ConversationLog.json`, `TranslationCache.en.json` | Log and translation cache |

**App Group `UserDefaults`** (the widget reads these):

| Key | Meaning |
|-----|---------|
| Global settings (`charAx`, `fontSizeA`, `menuPosition`, `readingSpeed`, ...) | Written on Apply |
| `activeGhost`, `ghostShellMap` | The app's ghost; each ghost's shell |
| `ghostLayout.<ghost>`, `ghostDefaultLayout.<ghost>`, `ghostBalloon.<ghost>` | Per-ghost layout, package layout, package balloon |
| `installedGhosts`, `installedBalloons`, `defaultsInstallVersion` | What's installed |
| `preset.<name>`, `savedPresetsList` | Presets |
| `widgetBatch.<ghost>`, `widgetBatchStart.<ghost>`, `widgetTouch.<ghost>`, `widgetChoice.<ghost>`, ... | Widget playback state |
| `firstBootPlayed.<ghost>`, `widgetBirthday` | Lines that play once |
| `ghostMemory.<ghost>` | What the ghost remembers (`GhostMemory`); kept by Apply and Reset to Defaults |
| `engineRunning.<ghost>`, `engineCrashed.<ghost>`, `engineOff.<ghost>` | The engine crash guard, and the Ghosts page's engine switch (`GhostEngineSession`) |

Translation progress (`translationInProgress.<ghost>`) is app-only, in `UserDefaults.standard`.

---

## 6. Bundled Ghosts and the Tutorial Ghost

*   **Default packages** (`Ghost_Widget_Project/DefaultNars/*.nar`) are installed on first launch by
    `BundledGhosts.installIfNeeded()`, through the same `GhostImporter` path as a user's own ghosts. Bumping
    `defaultsInstallVersion` reinstalls them, keeping shells and translations the user added.
*   **Mr. Beaver** (`beaver_ghost.nar`) is the default ghost and the tutorial: Mr. Beaver (Character A) and Beaver Baby
    (Character B). Nini-tan and Mayura are bundled in Debug builds only (Release leaves their packages out). Mayura won't ship (her readme asks to be asked before her files
    are redistributed or changed); which ghosts ship is being decided (todo.md, "Ghosts that ship").
    *   **Build:** `scripts/beaver_ghost/build.py` builds it from two sources:
        *   the PSDs in `art/beavers/`: a base layer plus expression/prop overlays, combined with `surfaces.txt`
            elements;
        *   the lines in `scripts/beaver_ghost/dialogue.py`, which are turned into a Kawari dictionary.
    *   **Editing:** edit `dialogue.py` and rebuild; don't edit the `.nar`.
    *   **Checks:** the build checks that the lines read back correctly through a port of the importer's dictionary
        reader. `--preview` writes a contact sheet of every surface to `art/beavers/build/`.
    *   **Default layout:** its `LAYOUT` (written as `widget_layout.json`) gives him a two-column layout, cream bubbles
        with brown text, and the menu over Beaver Baby.
    *   **Memory lines:** a few talk lines and Beaver Baby's head-pat reactions use `${memory.…}` words (see
        `GhostMemory`). They're the only `$`/`{}` the build lets through.
    *   **Tutorial menu:** tapping Mr. Beaver's head (`Character0Doubleclick.Head`, giving `touch.0.head`) puts on his
        hard hat and opens the tutorial menu. Each answer offers the menu again, and "All done" takes the hat off.
*   **Ghost layouts in packages**: any ghost can include `ghost/master/widget_layout.json`, a JSON object with
    `GhostLayout.keys` keys in widget points. It's this project's own addition, not part of the ukagaka format. The
    user's saved layout always wins over it, and Ghosts > Reset to <ghost>'s Layout goes back to it.
*   **Events the widget plays** (`events.json`, built by the importer):
    *   `greeting.HH`, `hour.HH`, `date.MMDD` and `birthday`;
    *   `firstboot`, an introduction played once per ghost the first time it appears on a widget (Kawari
        `TalkFirstBoot` / `event.OnFirstBoot`, Satori `＊OnFirstBoot`). The "played" flag is `firstBootPlayed.<ghost>`;
        Apply and Reset to Defaults don't clear it.
*   **Choice menus** (a ghost's `\q` questions, shown as buttons): placed and coloured by the Balloons > Choice Menu
    settings, saved per ghost (`menuPosition`, `menuX`/`menuY`, `menuWidth`, `menuFontSize`, `menuColors`,
    `menuTextColorHex`, `menuButtonColorHex`, `menuOpacity`). `ChoiceMenuLayout` does the placement for both the widget
    and the preview. While the Choice Menu page is open, the preview shows the ghost's first menu, which can be dragged.

---

## 7. Ideas Not Yet Done

`todo.md` lists everything planned but not built, including the device tests still owed. `Format_Review.md` reviews
every ghost format and SakuraScript feature (what's supported, what's missing, how hard each would be), and
`Engine_Plan.md` covers running the ghosts' real engines (Kawari, Satori, YAYA), with test results.

**Test ghosts:** Debug builds install every `Ghost_Widget_Project/TestGhosts/test_*.nar` once, on launch
(`BundledGhosts.installTestGhosts`). Release builds leave the files out (`EXCLUDED_SOURCE_FILE_NAMES` in the app
target's Release settings).
