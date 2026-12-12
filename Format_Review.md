# Ghost Formats and SakuraScript: What the Widget Supports

A review of the ukagaka formats a ghost can come in, and of SakuraScript, the scripting language its lines are
written in. For each feature it says whether the widget supports it today, and whether it could.

Written 2026-10-13, after the ghost-memory and ghost-variables work. Sources: the UKADOC pages in `reference_files/`,
the seven sample ghosts (alto, BTH4th, toxic666, Nini-tan and Mayura in Kawari; 1st-innerport in Satori; Mr. Beaver),
and the importer code in `Shared/Services/`.

**Status:** **Yes** means supported. **Partly** means some of it works or it works differently. **No** means not
supported.
**Feasibility** says how hard adding it would be:

| Feasibility | Meaning |
|---|---|
| Easy | A day or less, inside the current design. |
| Medium | A few days. Some new design, but no new architecture. |
| Hard | A week or more, or a new part of the architecture. |
| Not possible | The iOS widget can't do it, or there's no meaningful equivalent on iOS. |

---

## 1. Why the widget is different from a desktop ghost

A desktop ghost is a live program. The baseware (SSP and similar) runs the ghost's SHIORI (its dictionary engine) and
asks it what to say whenever something happens. The widget can't do that, which explains most of what's missing below:

*   **It's pre-rendered.** WidgetKit asks for a timeline of entries, a round of 3 topics, and then shows each entry at
    its time without running any code. The ghost "speaks" a few minutes after its lines were decided. Anything that
    must happen *while* a line plays (timed waits, animation, sound) can only be approximated by timeline entries.
*   **Reloads are budgeted.** iOS limits how often a widget reloads, roughly every few minutes at best. Taps on buttons
    are the only immediate interaction.
*   **No text input, no free drawing, no sound.** A widget can show buttons and links, but not a text field. It can't
    play audio or run animations beyond SwiftUI transitions between entries.
*   **No Windows code.** SAORI plugins and SHIORI engines ship as Windows DLLs. Anything they do has to be rewritten.
*   **The importer turns scripts into data.** Each ghost is converted once, on import, into lines (`dialogues.json`,
    `events.json`, ...). The widget then plays those lines. Logic that can't be expressed as data is lost on import,
    except what the ghost-variables work now keeps: setting variables and simple conditions.

The biggest possible upgrade is therefore to *run* a real SHIORI engine instead of converting it. That's covered at
the end (section 8).

---

## 2. Kawari (Kawari 7/8)

The most common format among older ghosts. Of the samples, alto, BTH4th, toxic666, Nini-tan and Mayura are Kawari.

### Supported

| Feature | Status | Notes |
|---|---|---|
| Entries `name : value, value` and Kawari 8 blocks `name : ( … )` | Yes | Multi-line blocks, quoted text, several names on one line. |
| `${entry}` words, `$(? a b c)` random picks | Yes | Filled in fresh each time a line plays. |
| Back-references `${0}`, `${-1}` | Yes | |
| `$(entry name)` | Yes | Treated as `${name}`. |
| Random talk (`sentence`, and per-ghost names like `Tea1.sentence1`, `talk_A`) | Yes | |
| Events by naming convention: greetings by time band (`TalkBootup<Zone>`), time signals (`TalkTimeHH`, `timemes.HH`), dates (`TalkBoot.MMDD`), birthday, first boot | Yes | See `buildTimeEvents`. |
| Tap reactions (`Character0Doubleclick.Head`, `event.OnMouseDoubleClick` patterns, `Talk…Click…` templates) | Yes | |
| Choices `\q` and what they lead to (`Select.id`, `sel_id`, …) | Yes | |
| Ghost "modes" (BTH4th Tea1/Tea2, toxic666 A/B/C) | Partly | The import picks the mode set most often (`defaultMode`). Switching modes while playing doesn't change the events used. |
| `$(set)`, `$(setstr)`, `$(inc)`, `$(dec)` with plain values | Yes | Kept as `[SET:]`/`[CALC:]` markers and remembered per ghost. |
| `$(if …)` with testable conditions (`${x}`, `$[ a op b ]`, `-eq`, `-lt`, …) | Yes | Split into one version of the line per branch. |
| `$(if …)` as the whole line, choosing between scripts | Partly | Event chains take the last (else) branch, as before. |
| `=kis` script sections | No | Skipped. They hold the ghost's code, not lines. |

### Missing

| Feature | Feasibility | How |
|---|---|---|
| Mode switching (`$(setstr Mode B)` changing which talk pool plays) | Done (2026-10-27) for talk pools | The markers are already kept (BTH4th and toxic666 set `Mode` about 230 times each). Tag each mode's talk pool and events with `when: ${Mode} == X`. |
| `$(expr …)`, `$(rand n)`, `$[ … ]` arithmetic in text | Medium | Evaluate at play time like `[CALC:]`. Most uses compute values for other commands, so it pays off together with loops and lists. |
| `$(size)`, `$(get)`, `$(foreach)`, `$(loop)`, `$(adddict)`, `$(clear)` (lists and dictionary editing) | Hard | Needs the dictionary itself to be mutable at play time. In practice this means running Kawari (section 8). Mayura's shop and money system is built on these. |
| `$(save)` / `$(load)` persistence | Easy | Already covered: variables persist in `GhostMemory`. Nothing to do beyond ignoring the command. |
| Encrypted dictionaries (`.kis` / `!KAWA0000` files) | Done (2026-10-27) | Kawari's encryption is a fixed, simple transformation (Base64 plus a single-byte XOR). None of the samples are encrypted, but released ghosts sometimes are. |
| `system.*` values (`system.Reference0`, `system.OtherGhost`, …) | Partly possible | Event parameters from the baseware. Some have equivalents (the tapped part, the hour, other installed ghosts); most don't. |
| `$(callsaori …)` SAORI plugins | Not possible | Windows DLLs. Common ones (date maths, random numbers) could be rewritten case by case. |

---

## 3. Satori

Satori is compact and reads almost like a play script. 1st-innerport is the Satori sample.

### Supported

| Feature | Status | Notes |
|---|---|---|
| `＊` random talks, `＊name` named blocks, `＠name` word lists | Yes | |
| `：` speaker switching, `（12）` expressions, `（word）` fill-ins | Yes | |
| Date and time words (`（現在時）`, …) | Yes | As `%hour` and friends. |
| `＄name<tab>value`, `＄name＝expression` | Yes | Kept as markers and remembered. Only variables the widget can actually set are tested. |
| `＞target<tab>condition` jumps | Yes | One version of the line per jump, with its condition. Hour conditions are fixed per hour for greetings. |
| `＿label<tab>target` choices | Yes | |
| Tap reactions (`0Headつつかれ`, `なでられ`), `OnBoot`, `OnFirstBoot`, birthday (`ユーザ誕生日…`) | Yes | |

### Missing

| Feature | Feasibility | How |
|---|---|---|
| Conditions on the talk header (`＊<tab>condition`) | Done (2026-10-27) | Today such a talk is mistaken for a named block and never plays. It should become a talk with `when`. |
| `（乱数１～３）` random numbers | Done (2026-10-27) | A new fill-in, done at play time. |
| `replace.txt` / `replace_after.txt` (text substitution) | Done (2026-10-27) | 1st-innerport has both. Apply them on import (`replace`) or at play time (`replace_after`). |
| `＄次から（n）回目のトーク<tab>target` (a follow-up talk n talks later) | Medium | Reserve the target in `GhostMemory` and play it as an opening after n more topics. This is how 1st-innerport continues its stories. |
| `（Ｒ０）` event references, `（バイト値、…）` and other functions | Partly possible | As with Kawari's `system.*`: only those with a widget equivalent. |
| Jumps whose target is built from variables (`＞（現在月）月（現在日）日`) | Done for the date and time (2026-10-27) | Resolve the target at play time instead of on import. Needs the target lines saved under their names. |

---

## 4. YAYA and AYA

YAYA (and its predecessor AYA) is today's most common SHIORI, used by most new ghosts and by templates like Emily. It
reads like C: functions `Name { … }` with `if`/`else`, `switch`, loops, arrays and string functions.

| Feature | Status | Feasibility |
|---|---|---|
| Any YAYA or AYA ghost | No | Medium for a reader in the current design (step 5 of the plan); Hard to run YAYA itself (section 8). |

A reader in the current design would treat each plain string in a function as a possible line, count every
`if`/`switch` branch as an option (testable conditions as `when`, as with Kawari), turn `%(name)` into `${name}`, and
map `RandomTalk`, `OnBoot`, `OnMouseDoubleClick`, the time events and `\q` targets as the Kawari reader does.

**Blocked on:** two or three real YAYA ghosts to build against; there are none in `reference_files`. YAYA ghosts
lean much harder on code than Kawari or Satori ones, so a reader will recover less from them. That makes YAYA the
strongest case for running the engine itself.

## 5. Other SHIORIs

| Format | Status | Feasibility | Notes |
|---|---|---|---|
| Misaka | No | Medium | Rare today. Its syntax is close to Kawari's. |
| Kawari 7 (older syntax) | Partly | Easy | Mostly read by the Kawari reader. Not checked against a real Kawari 7 ghost. |
| MAKOTO (text filter modules) | No | Not possible | Windows DLLs, rare. |
| SAORI (plugins) | No | Not possible | See Kawari. |

---

## 6. SakuraScript

The tags inside a line. The UKADOC list has about 450 forms. They're grouped here by what they do.

### Supported

| Tags | Status | Notes |
|---|---|---|
| `\0` `\h` `\1` `\u` (speaker) | Yes | Character A and Character B. |
| `\s[n]` `\s0`–`\s9` (expression) | Yes | `\s[-1]` (hide) is ignored. |
| `\n`, `\n[half]`, `\n[percent]` (line break) | Yes (2026-10-22) | `\n[half]` and `\n[percent]` are drawn as shorter (or taller) line breaks. |
| `\c`, `\x` (clear / wait for click) | Yes | Become a page break. |
| `\q[label,id]`, `\q0[id][label]`, `\q[label,id,r0…]` (choices) | Yes | Choices with `script:` or `On…` events, or leading to nothing found, are dropped. |
| `\e` (end) | Yes | |
| `%selfname`, `%selfname2`, `%keroname`, `%username`, `%friendname`, `%year` … `%second` | Yes | `%friendname` picks one of your other installed ghosts. |
| Everything else | Removed | Removed cleanly, so it never shows up as text. |

### Missing

| Tags | Feasibility | How or why not |
|---|---|---|
| `\p[n]` (characters 2 and up) | Medium | The widget draws two characters. Their lines are dropped today. A third character would need layout work in the app and widget. |
| `\w1`–`\w9`, `\_w[ms]`, `\__w[ms]` (timed pauses) | Yes (2026-10-22) | A message stays up longer by its pauses (at most 8 s more per page). |
| `\_q`, `\![quicksection,true/false]` (quick section) | Yes (2026-10-22) | Waits inside it don't count. |
| `\b[n]`, `\bN`, `\b[n,--fallback=m]` (balloon type) | Yes (2026-10-22) | Imported balloons keep their even-numbered variants up to 20 (`balloons2`, `balloonk4`, …). A message is drawn, and cut into pages, in the balloon it asks for, else the usual one. `\b[-1]` hides what the character says until a `\b[n]`. A flipped balloon uses its right-facing image (odd numbers) when it has one. Balloons imported before this need importing again. |
| `\f[bold]`, `\f[italic]`, `\f[underline]`, `\f[strike]`, `\f[color,…]`, `\f[height,…]`, `\f[default]` (font) | Yes (2026-10-22) | Drawn over the balloon's font. Sizes are relative to SSP's 12. Font names, `align`, `sub`/`sup` and cursor styles are ignored. |
| `\_a[id]…\_a` (anchor words) | Yes (2026-10-22) | The words stay in the balloon and also become a choice button. On its engine the ghost gets OnAnchorSelectEx / OnAnchorSelect; an anchor to a web address opens it. |
| `\j[URL]`, `\![open,browser,URL]` (open a web page) | Yes (2026-10-22) | A link button (🔗 and the site's name) that opens the page; a widget can't open one by itself. |
| `\i[n]`, `\![anim,…]` (animations) | Hard | No animation in widgets. Could show one still frame. |
| `\![set,scaling]`, `\![set,alpha]`, `\![move]`, `\4` `\5` (window moves) | Not possible / not meaningful | |
| `\![bind,…]` (dress-up) | Medium | Apply the dress-up when composing surfaces. See section 7. |
| `\8[file]`, `\_v`, `\![sound,…]` (sound) | Not possible | Widgets can't play sound. |
| `\![raise,event]`, `\![embed,…]`, `\![timerraise,…]` (run another event) | Medium | `raise` and `embed` could splice that event's line in on import. Timers have no widget equivalent beyond the next round. |
| `\![open,inputbox]`, `\![open,teachbox]`, date/slider inputs | Partly possible | No text input in a widget. The app could ask and store the answer as a variable. This would also make variables like 1st-innerport's age work. |
| `\![change,ghost]`, `\![call,ghost]`, `\![change,shell]` | Medium | Possible as choice actions that switch the widget's ghost or shell. |
| `\-` (quit), `\![vanishbymyself]`, `\![update…]`, `\![execute,…]`, `\![open,…dialog]`, `\![reload,…]`, `\m`, `\&` | Not meaningful | Baseware and desktop operations. |
| `\![set,choicetimeout]`, `\*` (choice timeout) | Easy | The widget already moves on after Topic Turn. Could honour the ghost's timeout. |

---

## 7. Shells and balloons

| Feature | Status | Feasibility | Notes |
|---|---|---|---|
| `surfaceN.png`, `.pna` alpha masks, colour keying | Yes | — | |
| `surfaces.txt` `element` (composing surfaces from parts) | Yes | — | Done on import. |
| `collision` (hit regions) | Yes | — | Tap areas. |
| Shells per ghost, `install.txt` `accept` | Yes | — | |
| SERIKO animations (`animation0.interval,talk`, blinking, …) | No | Hard | Could add a slow blink or talk frame as extra timeline entries, at a battery cost. |
| MAYUNA / dress-up (`bind` groups, `default` items) | No | Medium | Compose the default outfit on import. Changing outfits would be a new setting. |
| Surface aliases (`sakura.surface.alias`) | No | Easy | Map the ghost's expression numbers to the shell's images on import. |
| Balloon images and text areas | Yes | — | |
| Balloon `font.color` | Yes | — | |
| Balloon variants (`balloons2`, `balloonk2`, …) used by `\b[n]` | Yes (2026-10-22) | — | Even numbers up to 20; odd ones (the same balloon facing the other way) aren't kept. |
| Balloon arrows, scroll marks, online marks | No | Not meaningful | |

---

## 8. Running the real engine instead

**Update 2026-10-14:** the engines were built and tested on real ghosts; see `Engine_Plan.md` for the
findings and the implementation plan. It supersedes this section.

Converting dictionaries into lines will always lose logic. That covers loops, lists, computed text, and most of what
YAYA ghosts do. The alternative is to compile the real SHIORI engines into the app and widget extension and ask them
for lines, as the baseware does.

*   **YAYA** is open-source C++ and builds on Linux and macOS, so an iOS build is realistic.
*   **Kawari 8** has had non-Windows builds (used by ninix).
*   **Satori** is tied more closely to Windows.
*   **ninix-aya** is a Python reimplementation of the baseware with Kawari, Satori, YAYA/AYA and Misaka modules. It's a
    useful reference for behaviour, though its licence needs checking before reusing code.
*   **The widget would then:**
    *   ask the engine for a round of lines (`OnSecondChange`/random talk, `OnMouseDoubleClick`, `OnChoiceSelect`, …)
        when it builds a timeline;
    *   save the engine's state between reloads;
    *   feed it the event references it can supply (the tapped part, the time, the user's name and birthday).
*   **Feasibility: Hard.** It needs C++ in an Xcode target, the engines' file I/O pointed at the App Group, a SHIORI
    request/response layer, and staying within the widget extension's memory and time limits. The result is far more
    faithful ghosts, YAYA ones especially. It's the right long-term direction if supporting many real ghosts matters.
*   **Licences:** check each engine's licence before building it in.

---

## 9. Suggested order

Ordered by value for the effort. The first five are small, self-contained improvements to the current design:

1.  **Satori talk-header conditions, `（乱数）`, `replace.txt`** (Easy): recovers lines 1st-innerport loses today.
2.  **Kawari mode switching** (Easy): the variables are already kept, so BTH4th and toxic666 can change modes.
3.  **`\w` pauses as message timing** (Easy): conversations feel closer to the original pacing.
4.  **`\j` / browser links as `Link` buttons** (Easy): many ghosts' site menus start working.
5.  **Encrypted Kawari dictionaries, surface aliases** (Easy): more ghosts import at all, or look right.
6.  **App-side answers to `inputbox`/`teachbox`** (Medium): the user's name, age and the like, stored as variables.
7.  **Satori follow-up talks (`＄次から…`), `\![raise]`/`\![embed]` splicing** (Medium).
8.  **YAYA reader** (Medium): once there are sample ghosts to build against.
9.  **Font tags, balloon variants, dress-up, a third character** (Medium).
10. **Running real SHIORI engines** (Hard): the long-term answer to fidelity, YAYA first.
