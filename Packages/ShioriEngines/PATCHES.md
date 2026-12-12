# Changes to the Upstream Sources

Every change made to anything under a `vendor/` folder, so the engines can be updated from upstream later. Each entry says
what changed, where, and why.

## Applied

### 1. Source encoding: Satori and YAYA converted from Shift-JIS to UTF-8

*   **Files:**
    *   Satori: every `.cpp` and `.h` in `Sources/CSatori/vendor/satori/` and `vendor/_/` (112 converted, 19 already
        ASCII);
    *   YAYA: every `.cpp` in `Sources/CYAYA/vendor/` (33 converted, 1 already ASCII). Headers aren't converted,
        because their non-ASCII text is only in comments, as upstream notes.
*   **Change:** encoding only, from CP932 to UTF-8. Line endings and content are unchanged. Each converted file matches
    `iconv -f CP932 -t UTF-8` of the original byte for byte (checked when converting).
*   **Why:** clang can't compile Shift-JIS wide-string literals. Both upstream POSIX makefiles do exactly this
    conversion at build time (YAYA through `*.tmp.cpp`, Satori through `utf8src/`). Xcode and Swift packages can't, so
    it's done once here.
*   **Not Kawari:** its Japanese text is in narrow strings that are compared against Shift-JIS dictionary data. It
    compiles and runs correctly unconverted.
*   **Updating from upstream:** convert the new files the same way.

### 2. Kawari: modern C++ and 64-bit fixes

| File | Change | Why |
|---|---|---|
| `src/misc/mmap.h` | `this->` before `lower_bound`, `upper_bound` and `insert` (3 lines) | Modern C++ doesn't look up members of a dependent base class without it, so the file didn't compile. |
| `src/misc/misc.cpp` (3), `src/misc/phttp.cpp` (1), `src/kis/kis_saori.cpp` (2), `src/kis/kis_string.cpp` (1), `src/libkawari/kawari_code.cpp` (1) | `size_t` instead of `int`/`unsigned int` for string search results (8 places, in the files that are compiled) | On 64-bit systems the "not found" value no longer fits, so the check for it never matched. Kawari crashed loading BTH4th and toxic666. |
| `src/shiori/kawari_shiori.cpp` | A space between string literals and the macros `KAWARI_MAJOR`, `KAWARI_MINOR`, `KAWARI_SUBMINOR`, `SHIORIVER`, `SAORIVER` (4 lines) | C++11 reads `"x"MACRO` as a user-defined literal, which is an error. |

The same `size_t` pattern is in 5 more places, in plugin hosts that aren't compiled (`saori_java.cpp`,
`saori_python.cpp`, `saori_native.cpp`, `saori_libdl.cpp`, `tool/kosui.cpp`). Fix them too if those are ever built.

### 3. Satori and YAYA: renamed plain entry points

| File | Renamed |
|---|---|
| `CSatori/vendor/satori/SakuraDLLHost.cpp` (POSIX branch) | `load`, `request`, `unload`, `Set_loghandler` → `satori_plain_load`, `satori_plain_request`, `satori_plain_unload`, `satori_Set_loghandler` |
| `CYAYA/vendor/aya5.cpp` | `load`, `request`, `unload`, `Set_loghandler` → `yaya_plain_load`, `yaya_plain_request`, `yaya_plain_unload`, `yaya_Set_loghandler` |

*   **Why:** all three engines define these names, which clash when linked into one app.
*   **What we call instead:** each engine's multi-instance entry points (`satori_load`/`satori_request`/`satori_unload`,
    and YAYA's `multi_load`/`multi_request`/`multi_unload`), through our bridges.
*   **Side effect:** YAYA's standalone-executable build (`AYA_MAKE_EXE`), which calls the plain names, no longer
    builds. We don't use it.
*   **Kawari isn't patched for this:** its `shiori/shiori.cpp` isn't compiled; `CKawari/bridge/` replaces it.

### 4. YAYA: no starting other programs

*   **Files and change:** `ExecutePosix` in `sysfunc.cpp` (YAYA's `EXECUTE` / `EXECUTE_WAIT`) and `RunBasic` in
    `lib1.cpp` now fail straight away when `UKAGAKA_EMBEDDED` is defined, which `Package.swift` does on every platform.
    They return -1 and "cannot start programs on this platform." respectively.
*   **Why:** iOS doesn't let apps start other programs.

### 5. YAYA: finding an AYA5-era ghost's config

*   **File and change:** `CBasis::SetPath` in `CYAYA/vendor/basis.cpp` (POSIX branch). YAYA names its config file
    after its own dll, which it finds by looking for a `.dll` in the ghost's folder that contains the text "yaya.dll"
    and has a `.txt` beside it. When none does and there's no `yaya.txt`, the patch (inside `UKAGAKA_EMBEDDED`) uses
    the `.txt` of any `.dll` that has one, the first by name.
*   **Why:** ghosts written for AYA5 (`aya5.dll` with `aya5.txt`) run on YAYA, but the original `aya5.dll` doesn't
    contain "yaya.dll", so YAYA looked for `yaya.txt` and failed to load them. Keeping the dll's own name, rather than
    renaming the config, keeps the ghost's save file names (`aya5_variable.cfg`).

### 6. YAYA, Kawari and Satori: plugins built into the app

*   **Where:** YAYA `lib.h` (an `isBuiltin` member) and `lib1.cpp` (the POSIX `LoadLib`, `Load`, `Unload` and
    `Request`); Kawari `src/saori/saori_module.cpp` (a factory put first in `TModuleFactoryMaster`); Satori
    `SakuraDLLClient.h`/`.cpp` (an `m_builtin` flag: `load` loads nothing, `request` goes to CSaori) and
    `shiori_plugin.cpp` (`load_a_plugin` skips its file check and its POSIX `dlopen` test and fallback search for a
    built-in plugin; added 2026-10-27). All inside `UKAGAKA_EMBEDDED`.
*   **What:** before loading a plugin file, the engine asks `CSaori` (`ukagaka_saori_supports`) whether the app has its
    own version of a plugin of that name; if so, nothing is loaded and each request goes to `ukagaka_saori_request`,
    which the Swift `SaoriBuiltins` answers (YAYA's in UTF-8).
*   **Why:** iOS can't load a ghost's plugin DLLs, and ghosts' system menus ask `saori_cpuid` and `gomi`, and some
    copy to the clipboard (`textcopy`, `clipcopy`). Satori ghosts (1st-innerport) ask `saori_cpuid` too.

### 7. Kawari: scripts nested too deeply are given up on

*   **Where:** `kawari_vm.h`/`.cpp` (`overflowed`, `IsStackLow`, `IsOnException`, `IsOnWeakException`,
    `RunWithNewContext`) and `kawari_code.cpp` (`TKVMCodeScriptStatement::Run`), marked `ukagaka_ios`.
*   **What:** with less than 128 KB of the thread's stack left, the script running ends: everything it has open returns
    what it has so far, its loops stop, and an error is logged. The next script starts afresh.
*   **Why:** Kawari has no limit on scripts calling themselves, and running off the stack crashes the app. Scripts that
    nest deeply but do end have room: the host runs every engine on a thread with a 2 MB stack (`EngineThread`).

### 8. YAYA: calls nested too deeply are given up on

*   **Where:** `misc.h` (`CCallLimit::overflowed`, reset by `InitCall` at each request) and `function.cpp`
    (`yaya_stack_low`, the top of `CFunction::Execute`), marked `ukagaka_ios`.
*   **What:** with less than 256 KB of the thread's stack left, a function call returns nothing and logs the call
    limit's error (E97), and so does every call after it until the request ends. `shiori.OnCallLimit` isn't run.
*   **Why:** YAYA's own limit (`fncdepth`) can be switched off (Taromati2 sets `fncdepth,0`), and on Windows a stack
    overflow is then caught (`Execute_SEHbody`'s `__except`). Here it would crash the app.

### 9. YAYA: a dictionary left with a brace open is closed

*   **File and change:** the end of a dictionary file in `CParser0::LoadDictionary1` (`CYAYA/vendor/parser0.cpp`,
    inside `UKAGAKA_EMBEDDED`). A file that ends with `{` still open is closed (the error is logged) instead of
    stopping the whole ghost.
*   **Why:** Elsen's `e_quiz.dic` is one `}` short. The AYA5 it ships with loads it; YAYA refused every dictionary,
    so the ghost said nothing at all.

### 10. YAYA: an event handler is found in other letter case

*   **File and change:** `CFunctionDef::GetFunctionIndexFromName` (`CYAYA/vendor/function.cpp`, inside
    `UKAGAKA_EMBEDDED`). When a name starting `On` has no exact match, a function whose name differs only in letter
    case is used. Not while a dictionary file is being read (`yaya_reading_dictionary`, counted in
    `CParser0::LoadDictionary1`): there a call can come before the function it names is defined, and Emily's
    `OnAITalk`, which calls her `OnAiTalk` defined just below it, was taken for a call to itself.
*   **Why:** the AYA-era template in SSP's 翔子 and in このみ (K3R) raises `'OnAiTalk'` (via `ISFUNC` and `EVAL`)
    while their talk function is named `OnAITalk`, so they never talked by themselves.

### 11. YAYA: SPLITPATH's extension keeps its dot

*   **File and change:** the POSIX `CSystemFunction::SPLITPATH` (`CYAYA/vendor/sysfunc.cpp`, inside
    `UKAGAKA_EMBEDDED`). The extension is returned with its dot (`.base`), as Windows' `_wsplitpath` returns it; the
    POSIX version dropped it.
*   **Why:** Taromati2 rebuilds a file's name as name + extension to copy its database into `profile/`
    (`FULLNAMEFCOPY`), and tries again until the copy is there. Without the dot the name was wrong (`debeso.dbbase`),
    the copy never appeared and the ghost called itself until the stack guard (patch 8) stopped every request. The
    host also makes `ghost/master/profile/`, which SSP always has.

### Not patched

Plugin (SAORI) loading in Satori and YAYA for plugins the app doesn't have (patch 6) still uses `dlopen`.
It compiles for iOS and fails at run time, because an app can't load code it didn't ship with, so a ghost asking for a
plugin gets an error, as it would on a desktop missing that plugin. Kawari's native plugin loader isn't compiled.
