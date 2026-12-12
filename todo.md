# To do

Features planned but not built yet, gathered from `Engine_Plan.md`, `Format_Review.md` and
`Codebase_Documentation.md` (section 7) on 2026-10-22. The effort sizes are `Format_Review.md`'s: **Easy** (a day
or less), **Medium** (a few days), **Hard** (a week or more).

## Device tests still owed

Built and merged, but not yet checked on a phone:

*   [x] Phase 3 (2026-10-23): ghosts playing through their engines in the widget (greeting, talk, taps, choices, time signal).
*   [x] Phase 4 (2026-10-23): the Ghosts page's engine section (switch, crash notice), the preview, About > Licenses.
*   [ ] Phase 5: Kawari 7 ghosts on Kawari 8 (Nini-tan, Mayura, alto, Yohko).
*   [ ] Phase 6: YAYA input boxes (a name box answered with the user's name) and AYA5-era ghosts.
*   [ ] Phase 7: waits, link buttons (does a link open Safari directly, or go through the app?), anchors, fonts,
    balloon variants, hidden balloons, gaps, right-facing balloons.
*   [x] The test ghosts bundled in Debug builds install on first launch (2026-10-23).
*   [ ] The balloons test ghost shows its balloons (drawn with SERIKO animations; fixed 2026-10-23).
*   [ ] Stage fixes from the first stage test (2026-10-23): Toxic Waltz's sways no longer overlap (`exclusive`
    animations) and it's drawn at about twice the size (see-through margins no longer take room); each ghost's
    "Size on the Stage" slider in its menu; a translated ghost's new lines translated before it says them; a stuck
    engine let go of after 3 seconds. Mayura's gizaroku and Nini-tan's 4Dsakura shells animate on the stage.
*   [ ] A ghost's question in the widget (Mallek, Kinger, balloons): asked when the app opens, answered on the
    widget's next reload (2026-10-27).
*   [ ] Moving characters on the stage (press, hold, drag) without petting them by accident (2026-10-27).
*   [ ] Pictures in stage balloons: Kinger's first greeting (`kinger.png` beside the text), the balloons ghost's
    update icons. Not seen drawn yet (2026-10-27).
*   [ ] Dress-up in a ghost's stage menu (Sweet Dreams: bangs, hair, freckles), below its sites (2026-10-27).
*   [ ] Press and hold a line in the Conversation Log, or a balloon on the stage: Copy, Translate (Apple's
    translation sheet) and Share (2026-10-27).

## The app's layout

*   [x] App_Layout_Plan.md (2026-10-29): the stage as home; ☰ > Ghosts (the Ghost Library), Widget (the Widget Editor,
    with Save to Widget), Settings (you, language, time of day for the stage too, the stage's background and sounds).
    The stage's background and each ghost's stage balloon can follow the widget's or differ.
*   [ ] Device test: import a ghost from Ghosts and put it on the stage; change a shell there and see the stage
    follow; change the widget's balloon, Save to Widget, and see a ghost with its own stage balloon keep it; switch
    Language; Quiet Hours on and the stage stays quiet; a photo as the stage's background; the Widget Editor on iPad.
*   [x] Day and Night (2026-10-30): the stage's and the widget's backgrounds follow the light of the time of day
    (Settings > Time of Day, a toggle for each, both on by default). Not in the Widget Editor's preview.
*   [x] Sunrise and sunset in Day and Night (2026-11-18): twilight, a rosy sunrise, golden hour, a red sunset and dusk,
    around the day's estimated sunrise and sunset (they follow the seasons and daylight saving time).
*   [x] The stage's background from the stage itself (2026-11-18): ☰ > Background… opens its settings in a half-height
    sheet, the stage showing above it (also in Settings > Stage Background).
*   [x] **Day and Night didn't reach the widget** (fixed 2026-11-18): widgets draw neither `colorMultiply` nor blend
    modes, so the widget lays the light over its background instead (`DayCycle.Light.overlay`), in a view of its own
    (`WidgetBackground`) so it reads the real rendering mode. Seen on a simulator's home screen at 1:30 AM.
*   [ ] Seen once on the iPhone (2026-11-18, 12:20 AM): Toxic Waltz's main character drawn pale and see-through, the
    other character in a red outfit. Not reproduced on the simulator (its boot and talk look right). Catch it with
    `devicectl device capture screenshot` if it shows again.
*   [x] Toxic Waltz's third character hung over the stage's top bar, its balloon over the Ghosts button (fixed
    2026-11-18): characters are never taller than the room below the top bar, and stacked balloons overlap the
    characters rather than go up under it.
*   [ ] Device test: the widget's background darkens through the evening and stays lit right while it holds a message
    (it repeats its last frame every 20 minutes); the Clear/Tinted home screen looks are left alone.

## SakuraScript in the widget

*   [x] **`\p[2]` and up in the widget** (2026-10-28): their lines are kept (engine output and converted lines), and the
    widget shows one extra character at a time beside Character B (a little smaller, from its surface or the shell's
    `char2.seriko.defaultsurface`), with a balloon in B's style above it. The log names it "Character 2". Not yet: its
    own layout settings and tap areas.
*   [ ] Device test: a ghost that speaks with `\p[2]` on a large widget.
*   [x] `\b[-1]`: hide the speaker's balloon. What they say isn't shown until a `\b[n]` brings it back (2026-10-22).
*   [x] Right-facing balloon variants (odd `balloons1`, `balloons3`, …): a flipped balloon draws its own right-facing
    image when it has one, else mirrors (2026-10-22).
*   [x] `\f[align,…]` (line by line), `\f[sup]` / `\f[sub]`, and fonts by name (`\f[name,…]`, Windows fonts mapped to
    iOS's nearest), in the widget and on the stage (2026-10-27).
*   [x] `\n[half]` and `\n[percent]`: shorter (or taller) line breaks, as `[GAP:%]` markers (2026-10-22).
*   [x] `\![quicksection,true/false]`, the long form of `\_q` (2026-10-22).
*   [x] `\![set,choicetimeout]` and `\*` in the widget: past its timeout a question gives the ghost OnChoiceTimeout
    and a new round starts (as soon as WidgetKit reloads); with `\*` it stays until answered (2026-10-27).
*   [x] `\![timerraise,…]` in the widget: noted per ghost, and raised in a later round once due (a minute at the
    soonest, at most 10 repeats); a delay of 0 stops it (2026-10-27).
*   [x] `\![change,shell]` and `\![change,ghost]` in the widget, at the next round: the ghost's shell setting changes;
    a widget showing the app's ghost hands over to the other one (the app's selection changes too). `\![call,ghost]`
    is ignored, as a widget shows one ghost (2026-10-27).
*   [x] `\_b[file,x,y]` / `\_b[file,inline]`: pictures in the balloon, on the stage (2026-10-27). The widget leaves them
    out: its text can't hold pictures well.
*   [ ] `\i[n]` / `\![anim,…]` and SERIKO animations such as blinking and talking (Hard). Widgets don't animate;
    at most a still frame or an extra timeline entry, at a battery cost. Animations that play `always` or `runonce`
    are already drawn as their first overlay frame (2026-10-23). `base` frames (whole-picture swaps) too since
    2026-10-28: a loop's first frame, a `runonce`'s last (where it rests; Toxic Waltz's pixelated intros now show the
    finished pose), a loop deciding over a `runonce`.

## The stage (live ghosts in the app)

*   [x] Phases A–E of `Stage_Plan.md`, with the recommended decisions, and the welcome tour (2026-10-23).
*   [ ] Device test: the welcome tour on a fresh install (it waits for Mr. Beaver to install), and from the menu's Help >
    Welcome Tour.
*   [ ] Device test: the stage (Debug builds, top of Settings) with Toxic Waltz, Quiet conversation over tea,
    balloons and Sora. Look for animations, taps and petting, menus, the name box, and closing. Then the widget
    picks up afterwards.
*   [x] The app opens to a splash and then the stage; Settings and the rest are in the menu at the top. Several
    ghosts side by side (Ghosts menu, swipe, pinch) (2026-10-23).
*   [x] Two fingers on a ghost is a right click: the ghost's answer, else its menu (recommended and portal sites,
    shells, talking to it, taking it off) (2026-10-23).
*   [x] Closer to SSP on the stage (2026-10-23):
    *   OnTranslate for every script (widget too), OnSurfaceChange, OnCommunicate, OnOtherGhostTalk.
    *   Choice and balloon timeouts with their events, and OnBalloonClose.
    *   `collisionex` hit areas (rect, ellipse, circle, polygon, region images, also on animations).
    *   `\_l` cursor moves (approximated), `\f[align]`, `\p[2]` and up.
    *   Sound (off unless turned on in the menu), and `\![change,ghost]` / `\![call,ghost]`.
*   [ ] Device test: two-finger taps, the ghost menu, several ghosts, sound, and the balloons ghost's tappable
    balloons.
*   [x] The app feeding the widget while the stage is open (Stage_Plan.md S2b, 2026-10-28): what a ghost on its engine
    says on the stage is kept (`stageLine.<ghost>`), and a widget showing it plays that line message by message instead
    of holding its own (choices stay on the stage). Cleared when the stage lets go; the widget then starts fresh.
*   [ ] Device test (iPad, widget beside the app or in Slide Over): the widget follows what the ghost says on the stage.
*   [x] SERIKO blend methods on the stage: `overlayfast`, `interpolate`, `reduce`, `replace` (2026-10-27).
*   [x] Dragging characters around on the stage: press, hold and drag; each ghost's characters keep their spots, and
    its menu puts them back (2026-10-27).
*   [x] Balloon offsets (2026-10-27): on a wide stage (640 points and up: iPad, landscape) each balloon goes beside its
    character as SSP places it, by the shell's `sakura.balloon.offsetx/y` (descript.txt, and each surface's in
    surfaces.txt) and `\![set,balloonoffset]` / `\![set,balloonalign]`. Narrower, balloons stay stacked above.
*   [x] Balloon scroll arrows (2026-10-27): the balloon's `arrow0` / `arrow1` where it puts them (chevrons for the
    plain balloon), shown while there's more text that way; tapping one scrolls a page.
*   [ ] Device test: balloons beside the characters on iPad or in landscape; the arrows on a long balloon.
*   [x] Keyboard and wheel (2026-10-27): a hardware keyboard's keys go to the ghost on screen (OnKeyPress: the key's
    name and Windows key code); a mouse wheel or trackpad scrolling over a character gives OnMouseWheel (120 a notch).
*   [ ] Device test (iPad with a keyboard and a mouse or trackpad): keys reach the ghost; scrolling over a character;
    taps and strokes still work with the stage taking keys.
*   [x] SSTP (2026-10-27): while the stage is open the app takes SSTP on this device's port 9801 (loopback only: the
    app on a Mac, the simulator, tools on the device): SEND (with IfGhost scripts), NOTIFY, COMMUNICATE, EXECUTE
    GetName/GetVersion, ReceiverGhostName. Ghosts on the stage reach each other with `\![raiseother]` /
    `\![notifyother]` (`__SYSTEM_ALL_GHOST__` for all). Not yet: SSTP from other devices (would ask for Local Network
    access).
*   [x] SSTP links (2026-10-28), for Shortcuts and other apps: `ukagaka://send?script=…`, `ukagaka://notify?event=…&
    reference0=…`, `ukagaka://communicate?sentence=…`, `ukagaka://execute?command=getname` (query items are the
    headers). They open the app; the stage takes them once its ghosts are out. As with SSTP, network calls in the
    scripts are left out. The scheme is in `App-Info.plist` (merged with the generated one).
    Since 2026-11-18 a link (which any app or web page can open) is limited more than SSTP: its scripts can't switch,
    call or change ghosts or shells, open pages or boxes, or raise events (`harmless(_:fromLink:)`), and it can't
    raise events that act for the user (choices, anchors, input, the mouse, closing: `actsForTheUser`, 403).
*   [x] `\-` (2026-11-18): a ghost that closes itself leaves the stage once its goodbye has played; the last one's
    place goes to the widget's ghost (else Mr. Beaver), as an app on iOS can't close itself as SSP does.
*   [ ] Device test: a Shortcut with Open URL `ukagaka://send?script=%5C0Hello%5Ce`.

## Closer to SSP (2026-11-18)

*   [x] **Opening a .nar** from Files, Safari, Mail or AirDrop (the app declares `jp.ukagaka.nar`): installed from the
    stage (`PackageInstaller`: a balloon by the balloon importer, a ghost or shell by the ghost importer), the ghosts out
    hear OnInstallComplete, and the user is asked to bring a new ghost out, switch to it, or change into a new shell.
*   [x] **Ghosts coming and going**: Bring Out is SSP's Call (OnGhostCalling to the caller, OnGhostCalled to the one
    called); the Ghosts menu's Switch To and a script's `\![change,ghost]` are its Change (OnGhostChanging, then
    OnGhostChanged); Take Off the Stage says the ghost's goodbye (OnClose); the others hear OnOtherGhostBooted,
    OnOtherGhostClosed, OnOtherGhostChanged and OnOtherGhostVanished. A ghost that doesn't answer its boot event greets
    as usual; the first run is always OnFirstBoot.
*   [x] **Deleting a ghost on the stage** is SSP's vanish: its farewell (OnVanishSelected), then it's removed; a ghost
    taking its place comes on with OnVanished. Not done: OnVanishSelecting and OnVanishCancel (the confirmation is in the
    Ghost Library, over the stage).
*   [x] **OnShellChanging** before a shell change (its answer played first), **OnBalloonChange** when a ghost's stage
    balloon is changed.
*   [x] **OnSurfaceRestore** after 20 idle seconds in another expression; without an answer, the characters go back to
    their usual surfaces.
*   [ ] Device test: open a .nar from Files and Safari; Switch To and Bring Out with ghosts that answer the events
    (walk_with_unyu and mancala-player-amethyst answer the OnOtherGhost… events); delete a test ghost on the stage.

## Shells

*   [x] Surface aliases (`sakura.surface.alias`, `kero.`, `charN.`): read at import into aliases.json; the widget and the
    stage show one of an alias's surfaces (2026-10-27).
*   [x] MAYUNA dress-up (2026-10-27): the parts worn by default are drawn into the widget's surfaces at import; on the
    stage the ghost's menu changes outfits (per ghost and shell) and scripts can too (`\![bind,…]`).
*   [x] `option,background` animations drawn behind the surface, in the widget and on the stage (Sweet Dreams' hair
    at the back and wings were drawn over her) (2026-10-27).
*   [ ] Yohko's supplement shell `tokino_h.zip` shows her invisible. It only has surfaces 21 and 1012–1019, so it
    seems meant to be layered over another shell. Set aside on 2026-10-14.

## Engines

*   [x] Kawari 7 (2026-10-27): every line of Nini-tan, Mayura, alto and Yohko now loads in Kawari 8 (a test reads
    Kawari's error log). Text Kawari 8 reads as script is quoted (`(`, `)`, `'`, a literal `$[`), scripts left open
    at a line's end are closed, `expr index` / `findpos` converted, lone quotes and control characters fixed.
    Ghosts converted before are converted again from their originals when next loaded (their saved data kept).
*   [x] Input boxes answered for real (2026-10-27): in the widget a question other than the user's name stays open
    ("Open the app to answer."); the app asks it when next opened, and the answer reaches the ghost on the widget's
    next reload (or straight away when the ghost is on the stage). One per ghost, kept 3 days.
*   [x] A ghost with no random talk isn't asked again for 15 minutes, or until a choice is answered (2026-10-22).
*   [x] SAORI plugins built into the app (2026-10-27): YAYA and Kawari ask `CSaori` before loading a plugin file, and
    `SaoriBuiltins` answers `saori_cpuid` (system name and version, the device; no clock speed) and `gomi` (an empty
    Recycle Bin); the app adds `textcopy` / `clipcopy` (the clipboard). Others still fail to load.
*   [x] More plugins (2026-10-27, app only): `mciaudio` / `mciaudior` (a ghost's music, under the stage's sound
    setting), `httpc` (see the network item), `bln` (extra balloons from the ghost's bln.txt: Toxic Waltz's items, time
    signals and asides, at the stage's corners or beside a character, with life, tap to dismiss, slide and bob).
*   [ ] Device test: Toxic Waltz's extra balloons (bln) and music (sound on); verified on the simulator through SSTP.
*   [x] Satori's plugin loader (2026-10-27): Satori ghosts reach the app's plugins too (patch 6; 1st-innerport's
    `（cpuid,os.name）` answers).
*   [x] Network calls from scripts (2026-10-27), in the app only: SSP's `\![execute,http-get|http-post|http-head]`
    (the answer saved in the ghost's var folder, then OnExecuteHTTPComplete / OnExecuteHTTPFailure, or the
    `--async` ID's own event) and the `httpc.dll` plugin (Toxic Waltz: `bg` requests end in OnHttpcNotify). Plain
    `http://` addresses are refused by iOS (App Transport Security) and fail. The widget keeps ghosts off the network.
*   [x] Kawari's plugin hook tested (2026-10-27): `saoriregist` / `callsaori` reach the app's plugins, which know the
    ghost calling them (for answers that come later).
*   [x] The intermittent crash (SIGBUS) in the engine tests (2026-12-06): Yohko's scripts calling themselves without end
    and running off the thread's 512 KB stack, which could crash the app too.
    *   The converter's stand-in for `${a&b}` ran every word of both lists, including words that use their own list. It's
        now left to Kawari 8's own `&` (conversion 4; installed ghosts are converted again when loaded).
    *   Engine calls run on a thread with a 2 MB stack (`EngineThread`), and Kawari gives up on a script that uses it up
        (`PATCHES.md` 7).
    *   Yohko still has an endless script of her own: until a network update (which the app doesn't do) refills them, the
        talk queues of the modes she didn't start in are empty. It's given up on, and she says one of her usual talks.
*   [ ] Ghosts with no engine we run (Misaka, old AYA) stay on converted lines (decision D2). A Misaka reader
    would be Medium; it's rare.

## Converted lines (ghosts without an engine, and the English fallback)

Lower priority now that ghosts run on their engines. Details are in `Format_Review.md`, sections 3 and 4.

*   [x] Kawari (2026-10-27): encrypted dictionaries (`!KAWA0000`/`0001`) are read (Toxic Waltz: 602 lines, none
    before); each mode's talk pool plays in its mode (`${Mode}`), the usual mode's until another is set (BTH4th's
    Tea1/Tea2/…, Toxic's talk_A/B/C/F/X). `$(rand n)` is drawn when the line plays.
*   [x] Satori (2026-10-27): conditions on a talk's header (`＊<tab>condition`), `（乱数１～３）` random numbers (drawn
    when the line plays), `replace.txt` (on import) and `replace_after.txt` (after the words are filled in), jumps
    built from the date or time (`＞（現在月）月（現在日）日`: one version per block it can name, for that date).
*   [x] Satori (2026-10-28): follow-up talks (`＄次から（n）回目のトーク<tab>target`, n may be random): the widget counts
    talks down and plays the block when its turn comes (1st-innerport's stories continue). Jumps built from the ghost's
    own variables (`＞（季節）の話`): one version per block they can name, when the variable has that value.

## Other ideas

*   [x] `%property[…]` in scripts: the baseware, the ghost and its shell, the date and time; others empty, as SSP leaves an
    unknown one (2026-10-27).

*   [x] The battery on the stage: OnBatteryLow (20%) and OnBatteryCritical (10%), once each, not while charging
    (2026-10-27).
*   [x] More system events on the stage (2026-10-28): OnNetworkStatusChange (`online` / `offline`), OnDisplayChange
    (rotating, or resizing the window on iPad: depth, width, height in pixels). More `%property[system.*]`: millisecond,
    os.type / os.name / os.version, cpu.num, memory.phyt. Not done: the widget's battery (WidgetKit gives none), and
    OnScreenSaverStart (locking the device puts the stage in the background, which closes the ghosts).
*   [x] Pausing within a page, in the widget (2026-10-28): a long pause (`\w`, `\_w`, 0.6 s or more) shows the words
    before it, and the rest follows in the same balloon after the pause, as on a desktop; a page that fills up goes on
    to the next. Pauses add at most 8 s to a page. (Long text was already cut into pages; the stage scrolls.)
*   [x] Fading between messages in the widget (2026-10-28): balloons and expressions fade from one timeline entry to
    the next (Behavior > Fade Between Messages, on by default; off switches at once).
*   [ ] Device test: the fade on the home screen (WidgetKit decides how much of it plays).
*   [-] AI-generated conversation: not wanted (2026-11-18).

## Ghosts that ship (decided 2026-11-18)

*   [ ] **Mayura is left out of the release**: her readme (夢蛍, 2012) asks to be asked before her files are reused,
    changed or redistributed, and the author won't be contacted. She stays installed for now, for debugging, and fully
    supported (she's one of the most popular ghosts): the app must run anything a user imports, so every ghost we can
    test against keeps being tested.
*   [ ] **Which ghosts ship is decided later** (2026-11-18). Mr. Beaver installs by default; whether Nini-tan is
    bundled is still open (her readme allows redistribution "at your own responsibility", a caution about the shell;
    her dictionaries have crude, sexual and real-crime jokes). Every ghost stays for now, for debugging.
*   [ ] Not shipped (test ghosts only): balloons, the Homestuck ghost, Quiet conversation over tea, the star template,
    and the others without clear licences below.
*   **Blank slate**: the user can start from nothing and build up; beyond Mr. Beaver nothing is required.
*   **No pre-made translations ship** (2026-11-18). Ghosts are translated on the device; an English edition comes
    only from a package the user installs (`english/` beside `ghost/`), which the app still supports (English mode,
    live translation skipped). `scripts/english/` keeps the tools for making one, unused for now; the hand-made
    Nini-tan edition was removed (it's in git history, commit 5426be6).
*   Not wanted: Network Update (a ghost downloading its own updates), AI-generated conversation.

## Test ghosts

Debug builds install every `Ghost_Widget_Project/TestGhosts/test_*.nar` once, on launch. Raising
`testGhostsVersion` (ContentView) installs them all again over the old copies. Release builds leave the files out
(`EXCLUDED_SOURCE_FILE_NAMES`).

| Ghost | Engine | Source | Tests |
|---|---|---|---|
| 1st-innerport, Sweet Dreams | Satori | `reference_files/` | talk, choices |
| toxic666, BTH4th | Kawari 8 | `reference_files/` | menus, `\![raise]`, Japanese |
| alto, Yohko | Kawari 7 (converted) | `reference_files/` | Phase 5 |
| balloons, Quiet conversation over tea | YAYA | `reference_files/` | talk, menus, the user's name, bundled balloons, Windows paths |
| Sora | YAYA | github.com/Senka07/sora-ukagaka-ghost | a name input box on first boot |
| Simplicity template | YAYA | github.com/Zichqec/simplicity_template | menus, `\b[2]`, talk rate |
| Mallek | YAYA | github.com/KuroHane1216/MallekGhost | fonts (`\f[height]`), menus, input boxes |
| Kinger | YAYA | github.com/NestorVBS/Kinger_TADC_Ukagaka | fonts, balloons, menus |
| walk_with_unyu | YAYA | github.com/lost-nd-xxx/walk_with_unyu | Japanese, gaps (`\n[half]`), `\__q` menus |
| mancala-player-amethyst | YAYA | github.com/lost-nd-xxx/mancala-player-amethyst | link buttons |
| Emily/Phase4.5, 翔子, MobileMaster | YAYA | SSP's own ghosts (`reference_files/`) | Windows paths; Emily is CC BY-NC 3.0 |
| このみ3rd/Reloaded (K3R), Elsen | aya5.dll on YAYA | `reference_files/` | AYA5 ghosts; Elsen's archive nests the ghost two folders deep |
| ぽにゃづま, はろーYAYAワールド (Yayame) | YAYA | `reference_files/` | UTF-8 Japanese; Yayame's shell is CC BY-NC-ND |
| Taromati2 | YAYA as `shiori/aya.dll` | `reference_files/` | LZMA-packed .nar, engine in a subfolder, unbounded recursion |
| SSP Angel, Needle, The Garden of Lost Souls | YAYA | Zichqec (`reference_files/`) | English; Needle's own balloon |

*   Popular ghosts, seen on the iPhone on 2026-12-10 (GhostGalleryUITests: stage, tapped, Widget Editor):
    *   [x] Elsen doesn't install: its package (a GitHub zip) has the ghost under `Elsen-main/Updates/Elsen/`. Its
        engine now loads (PATCHES.md 9), and the importer now looks a few folders down for a package (PackageRootTests).
        Seen on the iPhone 2026-12-11: greets, answers a tap, shows in the widget (test ghosts version 16). The old
        attempt left a shell pack named "Elsen-main" on that phone (harmless; delete by hand).
    *   [x] 翔子 and このみ never talk on their own: their timer raises `OnAiTalk` for a function named `OnAITalk`.
        Fixed by an other-case lookup for "On" names, off while dictionaries are read (PATCHES.md 10).
    *   [x] Taromati2 runs in the app but answers nothing in the engine tests. It asks to sync a birthday shown as
        "0,10,13" (the user's birthday property looks wrong). Fixed: YAYA's SPLITPATH (PATCHES.md 11) and a
        `profile/` folder (she looped on boot, in the app too); a birthday without its year is no longer sent.
    *   [x] Widget lines: このみ shows a raw `%(reference[1])`; ぽにゃづま's pool includes "致命的エラー発生!"; Emily's
        includes lines that are just "'" and "23". Fixed in the importer (YayaLineTests): YAYA's closing quotes, %(…)
        embeds (as %variables where SakuraScript has one, else the line is left out), emergency dictionaries, lines
        with no words or that run into code.
    *   [ ] check.sh test (the Mac build of the unit tests) fails: SwiftUI's macros (`@State`) aren't found with the
        command line tools, as Swift Testing's weren't. The unit tests run on the iPhone meanwhile.
    *   [x] Default widget layouts for the common ghosts: Emily is drawn too big (fills the widget, Teddy cut off);
        翔子's partner is hidden behind the balloons. The stage looked right for all of them. Built-in layouts
        (`GhostLayout.builtIn`) for Emily, 翔子 and Taromati2, seen on the iPhone 2026-12-11; the rest are left as is.
    *   Claudia was considered and rejected: her dialogue and art are AI-made.
*   [ ] **The stage lags with several ghosts** (reported 2026-12-11). Started: stage images are decoded once and
    missing ones remembered (StageAssets), and a character's picture is drawn again only when its frame changes
    (StageCharacterPicture). Not yet measured: StagePerformanceUITests (TEST_RUNNER_UKAGAKA_PERF=1) gave a full core
    busy even with no ghost, but every launch was reinstalling the test ghosts (testGhostsVersion 17 never got
    recorded, the test quit the app first). Run it again with test0Settle first, then compare one and five ghosts.
    Profiling the iPhone from here fails (Instruments sees it offline).
*   [ ] Stage: a toggle to show the ghost's tappable areas, as the widget editor can; and generally match the widget
    and the stage as closely as possible (asked 2026-12-11).
*   [ ] **Before release, remove the test ghosts that have no clear licence:** Sora, Mallek, Kinger (a fan
    character), walk_with_unyu (asks to be asked before redistribution) and mancala-player-amethyst. Release builds
    already leave out every `test_*.nar`, but these must not ship or be published with the source either.
    Simplicity says it's free to use.
