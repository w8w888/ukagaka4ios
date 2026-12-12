# The Stage: Running Ghosts Live in the App

Today the app is a settings and import tool for the widget. The widget plays a ghost in rounds: it loads the ghost's
engine, asks it for a few lines, lays them out as timed pictures, and unloads it. It can't animate, can't take
typing, and only reacts when tapped.

This plan adds a **stage**: a screen in the app where a ghost runs live, as it would on a desktop baseware. It covers
the ghost's shell animations (SERIKO: blinking, idle motion, talking mouths), text appearing at the script's own
pace, real choices and input boxes, and the engine running continuously with the clock ticking.

Written 2026-10-23. It builds on `Engine_Plan.md` (the engines and the SHIORI host), `Format_Review.md` (formats and
SakuraScript), and what the code does today. **Read section 3 first:** how the app and the widget share a ghost is the
part that needs your decisions.

---

## 1. Summary

*   **The ghost has one mind, shared by the stage and the widget.** Both run the same engine files, so what the
    ghost learns, counts or remembers on the stage carries over to the widget, and the other way round. Only one of
    them runs the ghost at a time.
*   **The app borrows the ghost while the stage is on screen, and gives it back when you leave.** While the app has
    it, the widget doesn't load that ghost's engine. It holds what it was showing, and starts a fresh round once the
    app lets go. On an iPhone the home screen isn't visible while the app is open, so you won't see the pause.
*   **The widget's code doesn't change in behaviour.** The stage lives in the app target only. Shared code changes
    only by adding things: new data saved at import, and new host features the widget doesn't call. The widget keeps
    its memory limit, its timing and its fallbacks.
*   **The stage only runs while the app is in the foreground.** When you leave, the app closes the ghost cleanly
    (it saves), and the crash guard isn't fooled by iOS suspending or ending the app.
*   **Size: about five medium steps,** roughly in this order: keep the animation data at import, play animations,
    play scripts live, run the engine live, then tie it all together.

---

## 2. What the stage does

### In scope

*   **The ghost's shell animated with SERIKO:**
    *   Animations that loop (`always`), and occasional ones (`sometimes`, `rarely`, `random,n`, `periodic,n`) such as
        blinks and fidgets.
    *   Animations that play once when an expression appears (`runonce`), mouths moving while text is printed
        (`talk,n`), and ones the script starts itself (`never`, run with `\i[n]` and `\![anim,…]`).
    *   Pattern methods: `overlay`, `overlayfast`, `base`, `move`, `replace`, `interpolate`, `asis`, `reduce`, plus
        `start` / `stop` / `alternativestart` / `parallelstart`, `insert`, and `-1` / `-2`.
*   **Scripts played live:**
    *   Text appears character by character at SSP's pace. `\w`, `\_w` and `\__w` really pause, and `\_q` shows
        text at once.
    *   `\c` clears the balloon, and `\x` waits for a tap.
    *   Choices and anchors are tappable in the balloon itself. Fonts, balloon switches (`\b`) and gaps are drawn.
    *   **Input boxes take real typing:** `inputbox`, `passwordinput`, `dateinput`, `timeinput` and `sliderinput`.
        The widget can't do this; it answers or closes them.
    *   `\![open,browser]` opens the page, and balloons time out the way SSP's do.
*   **The engine running continuously:**
    *   OnSecondChange every real second, with "can talk" set when the ghost isn't talking, and OnMinuteChange every
        minute. YAYA's own talk timer then works as designed, so the OnAiTalk shortcut the widget uses isn't needed.
    *   **Taps on the shell's hit regions:** a single tap sends OnMouseClick and a double tap OnMouseDoubleClick.
        Dragging across a region sends OnMouseMove, which Satori ghosts count for petting.
    *   `\![timerraise]` really fires later, and `\![raise]`, `\![embed]` and `\![notify]` work as they do now.
    *   OnClose's goodbye plays when you close the stage.

### Later, or not at all

*   **Sound** (`\_v`, `\8`, `\![sound,…]`): the app can play audio, unlike the widget. A later step; off by default.
*   **More characters** (`\p[2]` and up): the stage has free layout, so it's easier here than in the widget. A later
    step.
*   **Dress-up** (MAYUNA `bind`): a later step; it needs a way to choose outfits.
*   **Not planned:** SSTP, plugins (SAORI), running several ghosts on one stage, and running in the background.

---

## 3. How the app and the widget share a ghost

### What's shared today

| Thing | Where it lives | Who writes it today |
|---|---|---|
| The ghost's mind: engine variables and save files | `Ghosts/<ghost>/master` in the App Group | the widget, each round; the app's preview, for one talk |
| A lock on that folder | `.engine.lock` in `master`, an `flock` (ShioriHost `FolderLock`) | whoever has the engine loaded |
| The crash guard | `engineRunning.<ghost>` (process id), `engineCrashed.<ghost>` | whoever loads the engine |
| Memory: day met, topics, taps | `GhostMemory` in shared UserDefaults | the widget |
| What was said | `ConversationLog.json` in the App Group | the widget |
| Shell, balloon, layout, user's name and birthday | shared UserDefaults, `Ghosts/<ghost>/` | the app (settings) |
| Widget playback: the current round | `widgetBatch.<ghost>` and related keys | the widget |
| English translation | `TranslationCache.en.json`, `engine_pending.en.json` | the app translates; the widget reads and notes what's missing |

The engines aren't thread-safe and keep their state in memory. A ghost loaded in two processes at once would end up
with two diverging copies of its mind, and whichever saved last would win. The folder lock prevents that today: the
widget waits up to 5 seconds for it, and the app's preview waits 0.3 seconds and then skips the engine.

### Decision S1: one mind, or two?

*   **(a) One mind (recommended).** The stage runs the same engine files as the widget. A ghost that learns your
    name, levels up its affection or advances a story on the stage remembers it in the widget too. This is what
    you'd expect: it's the same ghost.
*   **(b) Two minds.** The stage runs its own copy of the ghost folder. It's simpler and the two never wait on each
    other, but the ghost would have two separate memories that drift apart. It would also double the save files,
    and need a rule for which copy a reimport replaces.

### Decision S2: who has the ghost while the stage is open?

The stage keeps the engine loaded the whole time, because the ghost's clock ticks every second. So the widget can't
load it then. Choices for the widget during that time:

*   **(a) The widget waits for the app (recommended).**
    *   **The lease:** the stage writes a lease, `stageLease.<ghost>`, holding an expiry time about 30 seconds ahead
        and renewed every 10 seconds.
    *   **The widget while leased:** when it sees a live lease, it doesn't try the engine, so it never sits in the
        5-second lock wait. It returns a short timeline that keeps showing its last message, and asks to refresh
        when the lease runs out.
    *   **Letting go:** when the stage closes, the app clears the lease and that ghost's widget round, then reloads
        the widgets. The widget starts fresh from the ghost's new state.
    *   **If the app dies:** the lease lapses within 30 seconds, and the OS releases the `flock` when the process
        ends. Nothing gets stuck.
*   **(b) The app feeds the widget.** While the stage runs, the app also asks the engine for a few extra talks and
    hands them to the widget as its next round. The widget would keep fresh lines even while the app is open. But
    the ghost would "say" things nobody saw (it counts them, moves its stories on, and they go in the log). It's
    more code, and it only matters where the widget is visible beside the app, as on iPad. Possible later, on top
    of (a).
*   **(c) The widget plays its converted lines** while the app has the ghost. It's always available, but out of step
    with the live ghost, and a ghost with no converted lines would go silent.

### Decision S3: when does the stage have the ghost?

*   **(a) Only while the stage screen is open and the app is in the foreground (recommended).** On leaving the screen,
    or when the app goes to the background, the stage:
    1. stops the clock;
    2. sends OnClose without showing its answer (the goodbye only plays when you close the stage yourself);
    3. unloads the engine, which saves, and clears the running mark;
    4. releases the lease and reloads the widgets.

    **Why this matters:** iOS suspends a backgrounded app and may end it later without warning. If the engine were
    still loaded then, the running mark would be left behind, and the next widget round would mistake it for a crash
    and turn the engine off for that ghost. Unloading on the way to the background avoids that.
*   **(b) While the app is open anywhere,** so that the settings preview and other screens use the live ghost. It's
    more convenient, but it holds the ghost longer, and settings screens don't need a ticking clock.

### Decision S4: greetings across the two

Each run starts with OnBoot (or OnFirstBoot) and ends with OnClose. Opening the stage after the widget has been
playing makes the ghost greet you again, and so does the widget's next round after you close the stage. That's
SSP's behaviour too: each start of the baseware is a boot. Choices:

*   **(a) Keep it (recommended to start).** Simple and true to the ghost.
*   **(b) Skip the widget's greeting** if the stage closed within the last few minutes, and the stage's if the widget
    played very recently, so you don't get "welcome back" twice in a row.

### Everything else that's linked

*   **Memory (`GhostMemory`):** the stage counts taps and topics the same way. Only the side that has the ghost
    writes its memory, so the two can't overwrite each other.
*   **The Conversation Log:** the stage adds its lines as they're shown, marked as coming from the stage. The log
    file is written by both processes, so writes go through `NSFileCoordinator`. That also closes an existing small
    race between widgets showing different ghosts.
*   **Shell and balloon:** the stage uses the ghost's chosen shell and balloon. A ghost that changes its shell
    (`\![change,shell]`) changes it for the widget too, as the same setting.
*   **Crash guard:** unchanged. If the engine crashes on the stage, the app is gone, and the widget's next round finds
    the app's running mark and turns the engine off for that ghost. On relaunch the app shows its usual notice with
    "Try the Engine Again".
*   **English:**
    *   **Lines:** the stage uses the translation cache as the widget does.
    *   **New pieces:** the app has the Translation framework at hand, so the stage can translate them on the spot
        instead of noting them for later. That also fills the cache the widget reads.
    *   **Fallback:** until a piece is translated, the stage shows the Japanese line. The widget's fallback to
        imported lines doesn't fit a live stage.
*   **The settings preview:** while the stage has the ghost, the preview asks the stage's engine instead of its own.
    Otherwise it would hit the lock.

---

## 4. Keeping the widget safe while the app "runs wild"

The stage can do far more than the widget: it runs continuously, uses more memory, plays audio and keeps timers. It
must never cost the widget anything.

*   **Separate code:**
    *   The stage is app-only (`Ghost_Widget_Project/Stage/`). The widget extension doesn't compile it, so its binary,
        launch time and memory stay as they are. Widget extensions get a small memory limit, around 30 MB; the app
        doesn't have that limit.
    *   Shared code (`Shared/`, `Packages/ShioriEngines`) changes only by adding things. That means new data saved at
        import, a new parser model, and host features such as a ticking API, timers and mouse events. The widget's
        calls and their results stay the same, and the existing tests keep checking that.
*   **Additive data:** import keeps saving the composed `surfaceN.png` images the widget draws. The animation data
    (section 5) goes in new files beside them, and the widget never reads those.
*   **No waiting on the app:** with the lease (S2a) the widget never waits on the stage's lock. Its round stays as
    fast as now, or faster.
*   **Clean hand-back:** closing the stage always unloads, saves, clears the marks and reloads the widgets, on every
    exit path: closing, switching ghosts, the app going to the background, and deleting or reimporting the ghost.
*   **Caps inside the app:**
    *   The clock and animations run only while the stage is on screen.
    *   Decoded frames are cached up to a size limit and dropped when memory runs low.
    *   Engine calls run off the main thread on one queue, so a slow engine answer never freezes the UI.
    *   A watchdog stops the ghost if a single event takes more than a few seconds.
*   **A switch:** at first the stage is behind a setting, or in Debug builds only, until it's been tried on a
    device.
*   **Tests:** `check.sh` keeps running the widget's tests unchanged, plus new stage tests on macOS and the
    simulator. The iOS build step catches anything the widget target can't compile.

---

## 5. Architecture

### Data kept at import (Shared, additive)

Today `GhostImporter+Images` flattens each surface into one picture. The stage needs the parts instead:

*   **`Ghosts/<ghost>/shells/<shell>/seriko.json`:** the shell's surfaces as data. Each surface has its elements
    (layers and offsets), its animations (interval, patterns, each pattern's method, surface, wait range and offset)
    and its hit regions. Read from `surfaces.txt` in both its old and new syntax, including `surface.append` blocks
    and ranges.
*   **`Ghosts/<ghost>/shells/<shell>/parts/`:** every image the animations and elements use, masked (`.pna`, colour
    key) once at import, so the stage only draws.
*   **The model:** `SerikoShell` (Codable) in `Shared/Models`, so the importer can write it. The widget never reads it.
*   **Reimporting:** ghosts imported before this need importing again for animations. Until then the stage shows the
    still pictures. The Debug test ghosts reinstall when `testGhostsVersion` goes up; bundled ghosts when
    `defaultsInstallVersion` does.

### The animation player (app)

*   **`SerikoPlayer`:** one per character. It holds the current base surface and each running animation's position
    and timer, and works out, for a given time, the list of layers to draw (image, offset, blend). It's pure logic,
    driven by a clock, so it can be unit-tested frame by frame.
*   **How intervals trigger:**
    *   `sometimes`, `rarely` and `random,n` roll once a second (SSP's odds: about 1/2, 1/4 and 1/n).
    *   `periodic,n` runs every n seconds. `always` loops, and `runonce` starts when the surface appears.
    *   `talk,n` advances every n characters printed, and `yen-e` plays at the script's `\e`.
    *   `never` starts only on `\i[n]`, `\![anim,start,n]` or `start` / `alternativestart` from another
        animation.
    *   Combined intervals (`runonce+always`) are both.
*   **Drawing:** a SwiftUI `TimelineView(.animation)` with a `Canvas` draws the layers each frame. Images are decoded
    once and cached.

### The live script player (app)

*   **`SakuraScriptTokens` (Shared):** the script as a stream of tokens: text, speaker, surface, wait, clear, choice,
    anchor, font, balloon, input box, animation command, link, end.
    *   **Why a new form:** the widget's `SakuraScript.conversation` flattens a script into turns. The stage needs
        every step, in order.
    *   **What's reused:** it uses the same tag table, so both read scripts the same way.
    *   **Who uses it:** at first only the stage; later the widget could build its lines from it too.
*   **`ScriptPlayer`:**
    *   **Playback:** it plays tokens over time into each character's balloon, at SSP's default pace with the ghost's
        own waits. It tells the `SerikoPlayer` when a character is talking, so `talk` animations run, and when a
        surface changes.
    *   **Waiting for you:** it stops at choices, `\x` and input boxes until you answer.
    *   **Interruptions:** a new script replaces the one playing, as in SSP.
*   **Balloon views:** the same balloon images and text areas as the widget (`BalloonManager`), drawn with styled
    text that's revealed as it's printed. Choices and anchors are buttons inside the text.

### The engine on stage (Shared host, app session)

*   **`ShioriHost` additions** (the widget doesn't call any of these):
    *   `tick(second:)` sends OnSecondChange with real references: uptime, whether it's overlapping or off screen,
        "can talk", and seconds idle. It also sends OnMinuteChange.
    *   OnMouseMove, and timers for `\![timerraise]`.
    *   OnSurfaceChange notifies, and a way to answer input boxes with what was typed rather than the automatic
        answers.
*   **`StageSession` (app):**
    *   **Ownership:** it owns the `ShioriHost` for the stage's lifetime, on its own serial queue (an actor), and holds
        the lease.
    *   **The clock:** it runs the 1-second clock, and only asks for talk when the script player is idle.
    *   **Routing:** taps, choices and inputs from the views go to the engine, and its scripts go to the
        `ScriptPlayer`.
    *   **Logging:** it writes the log and memory the same way the widget does.
*   **`GhostEngineSession` (widget):** unchanged, apart from checking the lease before loading (S2a).

### Where the stage appears

*   **(Decision S5)** A new **Stage** tab or button on the Ghosts page opens the selected ghost full-screen, with a
    close button and a small menu: change ghost, shell or balloon, and mute. The widget preview in Settings stays a
    still preview. Alternatively, the preview could become a small live stage.

---

## 6. Phases

Each phase ends with tests passing (`check.sh`, including the simulator) and something to try on a device.

### Phase A: Keep the animation data at import (Small to Medium): built 2026-10-23

*   Built as `Ghost_Widget_Project/Stage/Seriko.swift` (the model and parser) and `StageAssets.swift` (images,
    animations and hit regions for the stage). The importer writes `seriko.json` per shell, and the plain copy of
    each surface that gets still frames goes in `stage/`. The widget's still frames now come from the same parser.
    The real shells parse: toxic666 has 310 animations over 102 surfaces, and Quiet conversation over tea and
    balloons parse too.

The plan as written:

*   Parse `surfaces.txt` fully into `SerikoShell`: elements, animations, patterns and collisions, in both syntaxes,
    with appends and ranges. Save the masked parts alongside.
*   Keep the widget's flattened surfaces exactly as now. The still frames added for the balloons ghost come from the
    same parser.
*   **Tests:** parsing of toxic666, Quiet conversation over tea and balloons (counts and sample patterns), and
    unchanged widget surfaces.
*   **On a device:** nothing visible yet; the test ghosts reinstall.

### Phase B: Animations on a stage, no engine (Medium): built 2026-10-23

*   Built as `SerikoPlayer.swift` (the player, tested frame by frame), `StageCharacterView.swift` (a `Canvas` in a
    `TimelineView` at 30 frames a second, paused when the app isn't active) and `StageView.swift` (the stage, with
    an expression picker). "Open the Stage" is at the top of Settings in Debug builds. `-openStage <ghost>` opens it
    at launch, for trying it in the simulator. Toxic Waltz animates on the simulator.

The plan as written:

*   `SerikoPlayer` and a Stage screen showing the selected ghost's characters idle: blinking, `always` and
    occasional animations, and `runonce` on surface changes. Pick a surface from a list to try each one.
*   **Tests:** player logic frame by frame (each interval and pattern method), and the screen on the simulator.
*   **On a device:** toxic666 blinks, fidgets and floats; balloons sways; Quiet conversation over tea blinks.

### Phase C: Scripts played live (Medium): built 2026-10-23

*   Built as `ScriptTokens.swift` (scripts as tokens, and imported lines back as scripts), `ScriptPlayer.swift`
    (playback over time), `StageBalloonView.swift` (balloons with the widget's balloon images, styled and tappable
    text) and `StageBrain.swift` (`LinesBrain`: a ghost's imported lines on the stage, Mr. Beaver among them).
    Input boxes open a sheet that takes real typing (text, password, date, time).

The plan as written:

*   `SakuraScriptTokens`, `ScriptPlayer` and balloon views: typing, waits, clears, choices, anchors, fonts, balloon
    switches, links, real input boxes, and `talk` animations while printing. To start with, it plays a ghost's
    imported lines, so it can be tested without the engine.
*   **Tests:** token stream for every tag the widget already understands (the same scripts as its tests), and
    playback timing with a fixed clock.

### Phase D: The engine on stage (Medium): built 2026-10-23

*   Built as `EngineBrain.swift`: the host on its own actor (`EngineWorker`), the lease (`stageLease.<ghost>`, 30
    seconds and renewed every 10), the running mark, the real clock (`ShioriHost.secondChange`), the time signal as
    the hour turns, taps, strokes (OnMouseMove), choices, anchors, input boxes (`answerInput` / `cancelInput`, with
    `Environment.answersInputBoxes` off), timers, and the goodbye (`goodbye()`). The widget holds its message while
    leased (`Provider.heldTimeline`). Toxic Waltz runs on Kawari on the simulator; the tiny Satori test ghost goes
    through boot, taps, choices, the clock and handing back in the tests.

The plan as written:

*   `StageSession`: a long-lived host, the real clock, taps to mouse events (click, double click, petting by drag),
    choices, input boxes, timers, and OnClose on closing.
*   The lease and the widget's check (S2), unloading on the way to the background (S3), and handing back to the widget.
*   **Tests:**
    *   **Clock and talk:** the stage's ticking and talk with the sample ghosts, as the engine tests do now, with a
        fixed clock.
    *   **The lease:** the widget's round skips the engine while leased, and resumes after.
    *   **Handing back:** the running mark is cleared on every exit path.
*   **On a device:** Toxic Waltz talks on its own, reacts to taps and petting, and its choices answer. Then close the
    stage: the widget picks up with what the ghost remembers.

### Phase E: Tying it together (Small to Medium): built 2026-10-23

*   **The log:** stage lines are marked `source: "stage"`, and writes are coordinated between app and widget
    (`ConversationLog.append`).
*   **Memory:** taps and talk are counted in `GhostMemory`.
*   **Shells:** a script's `\![change,shell]` changes the ghost's shell setting.
*   **English:** translated ghosts show English from the cache, with missing pieces translated on the spot
    (`StageTranslation`).
*   **Greetings:** each start is a boot (S4).
*   **The settings preview:** not routed through the stage, since it isn't on screen while the stage covers it.
*   **The welcome tour** (`WelcomeTour.swift`): Mr. Beaver on a stage walks through the app on first launch.

The plan as written:

*   The log, marked by source, with coordinated writes. Memory. Shell changes from scripts. Translation on the spot
    in English. The settings preview through the live session. The greeting rule (S4). The switch, or turning it on
    by default.
*   **Tests:** the log merge with both sources, and English pieces translated and cached.

### Later

Sound (`\_v`, `\8`), `\p[2]` and up on the stage, dress-up (`bind`), and the app feeding the widget (S2b).

---

## 7. Decisions needed from you

*   **S1. One mind or two?** Recommended: one, shared by the stage and the widget.
*   **S2. The widget while the app has the ghost?** Recommended: it holds its last message, then starts fresh when the
    app lets go (the lease).
*   **S3. When does the app have the ghost?** Recommended: only while the stage is on screen and the app is in the
    foreground.
*   **S4. Greetings across the two?** Recommended: keep them (each start is a boot), and revisit after trying it.
*   **S5. Where's the stage?** Recommended: its own screen, opened from the Ghosts page, with the settings preview
    left still.
*   **S6. Behind a switch at first?** Recommended: yes, Debug builds only until it's been tried on a device.

---

## 8. Risks

*   **Large animated shells:** toxic666 has over 300 animations and many parts. Decoding every frame up front could
    use a lot of memory. Mitigation: decode parts on demand, cache them with a size limit, and downsample images
    larger than the screen needs.
*   **SERIKO's edge cases:** the format grew over many basewares (`alternativestart`, `insert`, `bind`, negative
    surfaces, wait ranges, `-2`). Unknown methods are skipped. The test ghosts cover the common ones, and
    `Format_Review.md` gets a SERIKO table.
*   **Engines on a timer:** the engines have only been driven in short rounds. A clock ticking every second for an
    hour is new: a slow memory leak or a slow event would show up here first. Mitigation: a soak test on the
    simulator (an hour of ticks with each sample ghost, watching memory and answer times), and the watchdog.
*   **Ghosts that expect a desktop:** some scripts move windows, read the clipboard, or call SSTP. These are ignored,
    as in the widget.
*   **Battery:** animations at 30 frames a second cost power. Mitigation: they run only while the stage is visible,
    with a lower frame rate (15) in Low Power Mode.
*   **App Review:** an app that runs downloaded scripts is fine as long as they're interpreted, as they are (no
    downloaded native code). The test ghosts without clear licences must be gone before release (`todo.md`).
