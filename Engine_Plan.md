# Running the Real Ghost Engines: Findings and Implementation Plan

Today the app converts each ghost's dictionary into fixed lines when it's imported, and the widget plays those lines.
This plan replaces that with the ghosts' real SHIORI engines (Kawari, Satori, YAYA), built into the app and the
widget, so ghosts run their own logic as they do on a desktop.

Written 2026-10-14. It builds on `Format_Review.md` (what each format and SakuraScript feature needs) and on hands-on
tests of the engine sources in `reference_files/`:

*   `kawari8_8.2.8.orig.tar.gz`: Kawari 8.2.8
*   `satoriya-shiori-unicode.zip`: Satori
*   `yaya-shiori-600.zip`: YAYA
*   `ninix-kagari-master.zip`: a Ruby desktop baseware

---

## 1. Verdict

**Running the real engines is possible, and the main technical risks are already ruled out.** All three engines
build on this Mac with Apple's clang, the same compiler that targets iOS. Each one runs real ghosts through the
standard SHIORI interface, uses under 9 MB of memory, and answers within 0.05 to 0.6 seconds, including loading the
ghost. All three can be linked into one program once their 4 shared entry-point names are renamed.

**Three limits remain:**

| Limit | Effect |
|---|---|
| Plugins (SAORI) and running other programs | Not possible on iOS. Must be switched off. |
| Engines without source here (Misaka, AYA 4 and older, Aosora) | Can't run. Stay on the current converter. |
| Old Kawari 7 ghosts, including Nini-tan | Need a compatibility layer, which we'd write. |

## 2. What was tested

All tests ran on copies in the scratch folder. Nothing in the repository was changed.

| Test | Kawari 8.2.8 | Satori | YAYA |
|---|---|---|---|
| Licence | BSD-style | BSD 2-Clause | BSD 3-Clause |
| Builds with clang on macOS | Yes, with 2 small fixes (below) | Yes, with its own POSIX makefile | Yes, with its own macOS makefile |
| Library size | 1.3 MB | 0.7 MB | 2.7 MB |
| Its own tests | No test suite | Not run | Smoke test passes (load, requests, unload, Japanese file names, several instances) |
| Real ghost, boot greeting | BTH4th, toxic666: correct | 1st-innerport: correct, and it fits the time of day | No YAYA ghost available |
| Real ghost, tap reaction | BTH4th, toxic666: their real menus | Not run | — |
| Real ghost, random talk | toxic666: yes (through `\![raise]`). BTH4th: none within 20,000 simulated seconds | 3 talks in 0.33 s, including loading | — |
| Memory (whole test process) | 4.5–8.5 MB | 7.9 MB | — |
| Time (load plus 2 talks) | 0.16–0.63 s | 0.05 s | — |
| Calls not allowed on iOS | Native SAORI loader only (`saori_native.cpp`) | SAORI/plugin client only | `EXECUTE` and SAORI loading (`lib1.cpp`, `sysfunc.cpp`) |

**Fixes Kawari needed:**

1.  `misc/mmap.h`: 3 lines need `this->`, which modern C++ requires.
2.  13 places store string search results in a 32-bit `int`. On 64-bit systems the "not found" check then never
    matches, and Kawari crashed loading BTH4th and toxic666. Using `size_t` fixed it. Kawari dates from 2008 and was
    built for 32-bit Windows, so other 64-bit bugs may remain. Phase 1 adds checks for them.

**Linking all three into one program:** only the four SHIORI entry points collide (`load`, `request`, `unload`,
`Set_loghandler`). Everything else links together.

**YAYA's bundled libraries:** YAYA's zip doesn't include its five git submodules (deelx, gumbo, parson, sqlite,
tinyxml2). I fetched them from GitHub to build. Satori also needs deelx. Their licences need checking when they're
added to the repo:

| Library | Licence |
|---|---|
| SQLite | Public domain |
| parson | MIT |
| tinyxml2 | zlib |
| gumbo | Apache 2.0 |
| deelx | Free for personal and commercial use, per its author RegExLab (checked in Phase 0) |

**ninix-kagari** is GPLv2. Building it into the app would make the whole app GPL. It's also Ruby, which can't run in
an iOS widget. Its Ruby versions of Kawari 7, Misaka, AYA and Satori are useful as a **reference for how things
behave**, but we must not copy its code.

**Kawari 7 ghosts:**

*   Nini-tan (and probably Mayura and alto) use the older Kawari 7 setup (`kawari.ini`). Kawari 8 doesn't read it.
*   Turning `kawari.ini` into a `kawarirc.kis` that loads the same files works.
*   Kawari 8 has no built-in event handling: the ghost must define `System.Callback.OnGET`. Routing it to the ghost's
    `event.<ID>` entries makes Nini-tan answer her boot event, but only with an empty line. Her 2002 template reads
    Kawari 7's names for event details (`system.Reference0`, `system.Hour`, …).
*   So Kawari 7 ghosts need a compatibility layer, written by us, that recreates what Kawari 7 did itself.

---

## 3. What becomes possible

This updates `Format_Review.md`. Running the engine solves everything that is the *ghost's* logic. Everything that
is the *desktop program's* job is still ours to build, as before.

### Solved by the engines

| From the format review | With the engine |
|---|---|
| Kawari lists, loops, `$(expr)`, `$(rand)`, `adddict`, `foreach`, … | Yes (Kawari runs them) |
| Kawari mode switching | Yes |
| Encrypted Kawari dictionaries | Yes (Kawari decrypts them itself) |
| Satori `（乱数）`, talk-header conditions, `replace.txt`, follow-up talks (`＄次から…`), `（Rn）` references | Yes |
| YAYA and AYA 5 ghosts | Yes (YAYA reads AYA 5 dictionaries) |
| Variables, conditions, saved data | Yes, natively, in each engine's own save files |
| The ghost's own talk timing and events | Yes, given the events we send |

### Still the host's job (our Swift code)

These were in `Format_Review.md` sections 6 and 7. The engines produce SakuraScript; showing it is the host's work:

*   **Rendering SakuraScript:** speakers, expressions, page breaks, choices (done today), plus `\w` pauses, `\b`
    balloons, `\f` fonts, `\_a` anchors, `\j` links and `\p[2+]` characters.
*   **Sending events:** boot, random-talk ticks, taps, choices, time, and NOTIFY information such as the ghost's name.
*   **Following `\![raise]` / `\![embed]`:** toxic666's random talk depends on this.
*   **Filling in `%` variables:** `%username`, `%selfname`, … are the baseware's job.
*   **Shells:** SERIKO animation and dress-up.

### Not possible, or out of scope

| Item | Why | What happens instead |
|---|---|---|
| SAORI plugins | Windows DLLs, and iOS forbids loading code at run time | Each engine gets a stub that returns "not available". Common plugins could be rewritten in Swift later. |
| `EXECUTE` and other ways of running programs | iOS forbids it | Stubbed. |
| Misaka, AYA 4 and older, Aosora, NiseShiori | No native source in the reference folder. ninix's Ruby versions are GPL and can't run on iOS. | These ghosts keep using today's converter. Misaka and old AYA are rare. |
| Network calls from scripts (Kawari `phttp`, YAYA HTTP) | Possible in the app, unreliable in a widget | Off in the widget. Could be allowed in the app later. |
| Real-time timing | The widget is pre-rendered | Random talk is driven by a burst of simulated `OnSecondChange` ticks when a round is built. It's quick (195 ticks took milliseconds). |
| Translating live engine output in advance | The engine writes new text each time; Apple's Translation framework needs the app's UI | See decision D3. |

---

## 4. Architecture

```text
           Ghost_Widget_Project (app)                       GhostWidget (extension)
                 │                                                │
                 └──────────────┬───────────────────────────────┘
                                ▼
                 Shared/ (Swift, both targets)
                   SakuraScript player: script -> turns, surfaces, choices
                     (today's parser, moved from the importer in Phase 3)
                                ▼
                 Packages/ShioriEngines (local Swift package)
                   ShioriEngines (Swift): ShioriHost builds SHIORI/3.0 requests,
                     reads responses, sends NOTIFY info, follows \![raise]/\![embed],
                     fills %words, times random talk; ShioriEngine protocol
                   CKawari  CSatori  CYAYA (C/C++)   each with renamed entry points:
                     kawari_shiori_load/request/unload, satori_…, yaya_…
                   iOS stubs for SAORI and EXECUTE
```

*   **A local Swift package** (`Packages/ShioriEngines`) holds the vendored sources. It has one C/C++ target per
    engine and a tiny C header each. Xcode builds Swift packages for iOS natively. `scripts/check/check.sh` can build
    the *same* package on this Mac, so the engines are compiled and tested here before every device test. Adding a
    local package to the Xcode project is a one-time step in Xcode: File > Add Package Dependencies > Add Local. It's
    safer done there than by hand-editing the project file.
*   **The ghost's files stay in the App Group.** The engines read and write there, including their save files. The
    app and widget can both run a ghost, so each engine call holds a file lock on the ghost's folder.
*   **The widget runs the engine when it builds a timeline.** It loads the ghost, sends the events for one round (a
    boot greeting, or random-talk ticks until 3 talks, a tap, a choice), saves, and unloads. Measured, that's well
    within a widget's time and memory.
*   **A crash guard.** A crash in C++ code can't be caught. The widget sets a "running engine" flag before calling
    the engine and clears it afterwards. If the flag is still set on the next run, the last call crashed. That ghost
    then falls back to its converted lines and the app shows a notice.
*   **The converter stays.** It still handles shells and images. It also provides fallback lines for ghosts without
    an engine, after a crash, for the app's preview when the engine is off, and for translation.

---

## 5. Implementation phases

Each phase is its own branch with tests passing in `check.sh`, and stops for a debrief and a device test, as before.

### Phase 0: Vendor the sources (Small): done 2026-10-14

See `Packages/ShioriEngines/README.md`. DEELX's licence was checked: RegExLab states it's free for personal and
commercial use (details in `THIRD_PARTY_NOTICES.md`).


*   Unpack Kawari 8.2.8, Satori and YAYA 600 into `Packages/ShioriEngines/Sources/…`, plus YAYA's and Satori's
    libraries (deelx, gumbo, parson, sqlite, tinyxml2) at fixed versions.
*   Keep every licence file. Add `THIRD_PARTY_NOTICES.md`, which the app must also show for BSD/MIT/Apache compliance,
    for example in an About page.
*   Add `Packages/ShioriEngines/PATCHES.md`, listing every change we make to engine code.
*   Confirm deelx's licence. Done: free for personal and commercial use, per RegExLab.

### Phase 1: Build all three as one package on macOS (Medium): done 2026-10-14

All three engines build as one Swift package (`Packages/ShioriEngines`). Six tests run real sample ghosts through
it in `check.sh`. Changes to upstream code are listed in `Packages/ShioriEngines/PATCHES.md`. The Satori and YAYA
sources had to be converted to UTF-8, as their own makefiles do at build time.


*   **Package setup:** C/C++ targets with each engine's own build flags (`-DPOSIX`, `-DSATORI_DLL`, the C++ standard
    each needs).
*   **Kawari patches:** `this->` and the 64-bit `size_t` fixes. Also compile Kawari with 64-bit warnings switched on
    and fix what they find.
*   **Entry points:** rename them to `kawari_shiori_*`, `satori_shiori_*`, `yaya_shiori_*` (Satori already has
    `satori_*`), and hide all other symbols.
*   **iOS stubs:** stub SAORI loading and `EXECUTE` under `#if TARGET_OS_IPHONE`, and on macOS too, so tests behave
    like the device.
*   **`check.sh`:** builds the package and runs engine tests through Swift. These load BTH4th, toxic666 and
    1st-innerport and check that boot, tap and random talk produce scripts.
*   **Done when:** the three engines link into one test binary and the sample-ghost tests pass.

### Phase 2: The SHIORI host in Swift (Medium): done 2026-10-14

The host is `ShioriHost`, a Swift target in the same package (`import ShioriEngines`), not `Shared/Engine` as first
planned. That way it's built and tested here with the engines, and the app and widget need no extra file entries.
All six sample ghosts with an engine boot, talk twice and react through it in under 0.3 s each; 31 package tests
cover it. What it does:

*   **`ShioriEngine` protocol** and `NativeShioriEngine`, which wraps each engine's C calls. One lock serializes
    every engine call in the process. The engines free the request; we free the response.
*   **Charsets:** Kawari gets Shift_JIS (as Windows writes it, CP932), Satori UTF-8, and YAYA its `charset.output`
    from `yaya.txt`. After that, the charset the ghost answers in is used for the next request.
*   **`ShioriHost`:**
    *   detects the engine from descript.txt's `shiori,` line or the engine's files (`ShioriKind.detect`);
    *   sends SSP's NOTIFYs after loading: `basewarename`, `basewareversion`, `ownerghostname`,
        `installedghostname`, `OnNotifySelfInfo`, and `OnNotifyUserInfo` (the user's name and birthday, which YAYA
        templates use for the user's name);
    *   follows `\![raise]` (a raised event that answers replaces the rest of the script, as on SSP), `\![embed]` and
        `\![notify]`, at most 8 levels deep, so a ghost that raises itself can't hang the widget;
    *   fills in `%username`, `%selfname`, `%selfname2`, `%keroname` and the date and time words;
    *   holds a file lock on the ghost's folder while it's loaded, so the app and widget never run one ghost at once.
*   **Events:** `boot()`, `randomTalk()`, `tap(character:part:)`, `choose(title:id:)`, and `script(for:)` for anything
    else.
*   **Found while testing:**
    *   **Ghosts must be booted.** BTH4th ignores taps until it has had OnBoot. So events boot the ghost silently
        if nothing has, and `close()` sends OnClose before unloading, as SSP runs a ghost from boot to close.
    *   **YAYA's random talk follows the real clock.** Its standard template (`yaya_base`) times talk with the real
        clock, so simulated ticks can't reach its interval. For YAYA, `randomTalk()` asks for `OnAiTalk` directly,
        which the template routes through its own talk handling.
    *   **Random talk skips answers that show nothing.** Some answers only change a surface; ticking continues
        past them.
    *   **BTH4th's random talk now works.** It needed the NOTIFYs and References the Phase 1 test didn't send.
    *   **Kawari 7 ghosts say nothing.** alto loads but stays silent, as expected until Phase 5.

### Phase 3: Play engine output in the widget (Medium): built 2026-10-14, awaiting a device test

*   **The parser moved:** `Shared/Engine/SakuraScript.swift` turns a script into a line. The importer and the widget
    both use it.
*   **`GhostEngineSession`** (`Shared/Engine`) runs a ghost on its engine for one round, with the crash guard.
*   **Provider:** a ghost on its engine gets its greeting (OnFirstBoot or OnBoot), random talk, tap reactions,
    choice answers and time signal (OnHourTimeSignal) from the engine. Everything else stays as before: rounds,
    pages, timing, the log, memory counts. Tap areas cover every part of a ghost on its engine, and parts keep the
    shell's capitalization ("Head").
*   **Import:** keeps `ghost/master` as `Ghosts/<ghost>/master` when the ghost is written for one of the engines
    (not yet for Kawari 7). Ghosts imported before this need importing again.
*   **Translation:** a ghost shown in English keeps its translated lines (decision D3's fallback; the cache lookup
    is phase 4).
*   **Xcode:** the new `Shared/Engine` files and the widget's link to the package were added to the project file by
    hand.
*   **Known trade-off:** each round loads the ghost fresh, so the ghost sees a boot (silently) every round. Ghosts
    that count boots will count more than on a desktop.
*   **Done when:** BTH4th, toxic666 and 1st-innerport play on a device through their engines, with taps and choices
    working.

### Phase 4: App integration (Small to Medium): built 2026-10-14, awaiting a device test

*   **Preview:** a ghost on its engine shows one of its real talks, a new one for each Next Line. Longest Line stays
    on the imported lines, since it's for checking the layout.
*   **Ghosts page:** an Engine section names the engine and has a "Use <ghost>'s Own Engine" switch (on by
    default). When the crash guard has turned the engine off, it says so and offers "Try the Engine Again".
*   **Translation (D3, option b):** a translated ghost shown in English has its engine's lines put together from the
    translation cache (`Shared/Engine/EngineTranslation.swift`). A line with an untranslated piece plays a
    translated imported line instead, and the piece is noted. Update Translation translates the noted pieces too,
    and the Ghosts page shows how many are waiting.
*   **About page (D4):** Settings > About lists every included library with its full licence text, Apache 2.0
    included. `scripts/licenses/make_licenses.py` generates the list from the licence files.
*   **Not needed yet:** bundled ghosts reinstalling with their engine detected. Mr. Beaver has no engine, and
    Nini-tan and Mayura are Kawari 7, so this comes with Phase 5.
*   `GhostMemory` keeps counting taps and topics; the ghost-variables markers only matter on the imported-lines path.

### Phase 5: Kawari 7 compatibility (Medium): built 2026-10-14, awaiting a device test

`Packages/ShioriEngines/Sources/ShioriEngines/Kawari7.swift` converts a Kawari 7 ghost when it's imported, following
Kawari 8's own migration guide (`document/convert.html` in the Kawari 8 archive). Nini-tan, Mayura, alto and Yohko
all greet, talk and react on Kawari 8 in the tests.

*   **kawari.ini** becomes a `kawarirc.kis` that loads the same files. Names are matched regardless of case, since
    iOS file names are case-sensitive and the ghosts' `kawari.ini` files aren't always exact. Files it lists that
    don't exist are skipped.
*   **The dictionaries are rewritten** where Kawari 8 changed (the originals are kept in `kawari7/`):
    *   `$([ … ])` tests and `$(expr …)` become `$[ … ]` expressions: operators renamed, bare words quoted, `expr`'s
        `( … ")"` grouping and `substr`/`length`/`find` converted. In numbers an empty value counts as 0, as in
        Kawari 7; without that, unset variables (`${freeze}`) made every check fail.
    *   `if C T E` gets its `else`, and `get entry N` becomes `get entry[N]`.
    *   Entry names with characters Kawari 8 doesn't allow (`n-magazine`) are renamed (`n_magazine`) wherever
        they're used, and `system-X` becomes `system.X`.
    *   Match entries (`["word"] : …`, replies to other ghosts, which Kawari 8 dropped) and stray text lines become
        comments. A lone `"` in text becomes `”`.
*   **The compatibility script** does what Kawari 7 did itself:
    *   `event.<ID>` answers events, and other IDs answer as resources;
    *   `system.Reference0`–`7`, `system.Sender` and `system.Charset` are filled from each request;
    *   `system.OnLoad`/`OnUnload` run;
    *   `sentence` is the random talk, every 30 seconds of "can talk", or on OnAITalk.

    It also provides stand-ins for the commands Kawari 8 dropped: `?` (`K7Choice`), `split`'s numbered results
    (`K7Split`), and `NULL`/`pirocall`/`enumerate`.
*   **Import:** `GhostEngineSession.install` converts Kawari 7 ghosts. The bundled ghosts reinstall (install version
    16), so Nini-tan and Mayura run on their engine.
*   **Known gaps:** none left in the four test ghosts (2026-10-27: conversion 2 quotes text Kawari 8 reads as
    script, closes scripts left open, converts `expr index`/`findpos`; a test checks Kawari's error log is empty).
    Ghosts converted by an older version are converted again from `kawari7/` when loaded.

### Phase 6: YAYA ghosts (Small): built 2026-10-22, awaiting a device test

Nine more YAYA ghosts and templates from GitHub were run through the host (downloaded for testing only, not kept in
the repo): Sora, Kinger, Mallek, walk_with_unyu, mancala-player-amethyst, ghostbook, and the Simplicity, horror and
ambergon sample templates. All load and boot. Six greet, talk, react and answer their menus; the other three
have nothing more to say by design (an empty template's talk pool, a mancala player, a ghost-list utility).

*   **Input boxes** (`\![open,inputbox,…]` and the other `…input` boxes): nobody can type in the widget, so the host
    answers each box once the script has shown it. A box asking what to call the user (OnNameTeach, OnInputUserName,
    OnSoraName, …) is answered with the name set in the app, if there is one. Any other box is closed, as if
    dismissed (OnUserInputCancel). Either way the ghost's reply plays on after the question, so Sora's first boot
    asks your name and answers it. A box opened again in the same script is closed, so a ghost can't keep asking.
*   **AYA5-era ghosts** (`aya5.dll` with `aya5.txt`) and renamed YAYAs (`shiori.dll` with a YAYA-style `shiori.txt`)
    are detected as YAYA. YAYA itself only found its config through a dll containing "yaya.dll", so it's patched to
    use the `.txt` beside the ghost's dll when there's no `yaya.txt` (PATCHES.md 5). The host reads the charset
    from the same file. Tested by repackaging Quiet conversation over tea the AYA5 way.
*   **Left for Phase 7:** what these ghosts' menus use: `\_a` anchors, `\f` fonts, `\b` balloons, `\_l`
    positions, `\i` animations.

### Phase 7: Host-side SakuraScript (Medium, ongoing)

*   The rendering items from `Format_Review.md` section 6, in its suggested order: `\w` timing, `\j` links, `\b`
    balloons, `\f` fonts, `\_a` anchors, `\p[2+]`.
*   These now matter more, because engine output uses the full tag set.
*   **Step 1, built 2026-10-22 (awaiting a device test):**
    *   **Waits:** `\w`, `\_w` and `\__w` keep a message up longer, at most 8 s more per page. Waits inside a `\_q`
        quick section don't count. They travel as `[WAIT:ms]` markers, like `[SURF:]`.
    *   **Links:** `\j[URL]` and `\![open,browser,URL]` become link buttons that open the page.
    *   **Anchors:** `\_a[id]words\_a` keeps its words in the balloon and adds them as a choice button. A ghost on
        its engine gets OnAnchorSelectEx / OnAnchorSelect, and an anchor to a web address opens it.
*   **Step 2, built 2026-10-22 (awaiting a device test):** `\f` fonts. Bold, italic, underline, strike-through,
    colour and size are drawn in the balloon. They travel as `[FONT:…]` markers that take no room when a line is
    split into pages, and a style carries on to the next message of the same turn.
*   **Step 3, built 2026-10-22 (awaiting a device test):** `\b` balloons. Imported balloons keep their numbered
    variants, and a message is drawn and cut into pages in the balloon it asks for. Each character's balloon holds
    through the line. The number travels as a `[BALLOON:n]` marker at the start of a message's text.
*   **Left:** `\p[2+]`.

---

## 6. Decisions needed from you

*   **D1. Kawari 7 ghosts (Nini-tan, Mayura, alto).** Write the compatibility layer (Phase 5), or keep them on the
    converter? Recommended: write it. It's where Kawari 8 most needs help, and two bundled ghosts depend on it.
*   **D2. Ghosts with no engine** (Misaka, old AYA). Keep them on the converter? Recommended: yes. They're rare.
*   **D3. English translation.** Live output can't all be translated in advance. Options:
    *   (a) Translated ghosts keep playing their converted lines (simple, but they lose the engine's logic);
    *   (b) the widget looks up each engine line in the translation cache, translating new pieces next time the app
        is open (lines show in Japanese until then);
    *   (c) the app runs the engine many times to collect lines and translates those ahead of time.
    *   Recommended: (b), with (a) as the fallback.
*   **D4. Licences shown in the app.** BSD and Apache licences require the notices to ship with the app. Recommended:
    an About/Licenses page.
*   **D5. The Xcode step.** Adding the local package is a one-time step in Xcode on your machine. I'd give exact
    instructions, or I can try editing the project file directly; the first is safer.

## 7. Risks

| Risk | Mitigation |
|---|---|
| More 64-bit bugs in Kawari | 64-bit warnings, the sample-ghost tests, and the crash guard. |
| A ghost that loops forever on an event | A time budget around each engine call. SHIORI calls are synchronous, so a stuck call can't be interrupted. The crash guard then turns the engine off for that ghost on the next run. |
| Widget memory with very large ghosts | Measured under 9 MB for the samples. Add a check on dictionary size before loading in the widget. |
| App size grows by about 5 MB | Shared between the app and the extension through the package. |
| BTH4th's random talk didn't appear in the test | Solved in Phase 2: it needed the host's NOTIFYs and References. |
| No YAYA ghost has been tested yet | Solved: two real YAYA ghosts pass the host tests. |
