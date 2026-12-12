#!/usr/bin/env python3
"""English editions of Kawari 7 ghosts, translated by hand (Codebase_Documentation.md, "English editions").

A Kawari dictionary line is `entry, entry : word, word, ...`; each word mixes SakuraScript tags (\\0, \\s[4], \\q[...]),
references (${npw}), scripts ($(if ...)) and text. Only the text is translated: everything else must come back as it was.

    kawari_edition.py extract <ghost/master> <out.json>       every word with Japanese in it, by id (file:line:word)
    kawari_edition.py batch <out.json> <batches dir> [chars]   the same, cut into batches of about `chars` Japanese
    kawari_edition.py check <ghost/master> <translations dir>  each translated word against its original
    kawari_edition.py build <ghost/master> <translations dir> <english dir>
                                                                 the translated dictionaries (Shift_JIS, as the originals)

A translations dir holds JSON files of {id: English word}. A word may be "" to drop it (a line nobody should hear in
English), which `build` reports. English text with commas, brackets or quotes is quoted for Kawari by `build`; write it
plainly.
"""
import json, os, re, sys

JAPANESE = re.compile(r"[\u3040-\u30ff\u3400-\u9fff\uff66-\uff9f]")
TAG = re.compile(r"\\(?:_{1,2}[a-zA-Z+]|[!&]|[a-zA-Z0-9*+\-])(?:\[[^\]]*\])?|\\")


def read(path):
    data = open(path, "rb").read()
    for encoding in ("cp932", "utf-8"):
        try:
            return data.decode(encoding)
        except UnicodeDecodeError:
            continue
    return data.decode("cp932", errors="replace")


def dictionaries(master):
    """The dictionaries kawari.ini loads, in order"""
    ini = next((f for f in os.listdir(master) if f.lower() == "kawari.ini"), None)
    out = []
    for line in read(os.path.join(master, ini)).splitlines():
        line = line.strip()
        if line.startswith("#") or ":" not in line:
            continue
        key, value = [s.strip() for s in line.split(":", 1)]
        if key.lower() in ("dict", "include"):
            name = next((f for f in os.listdir(master) if f.lower() == value.lower()), None)
            if name:
                out.append(name)
    return out


def split_words(value):
    """A value's words: split at commas outside quotes, scripts and brackets. Returns [(word, separator after)]"""
    words, current, depth, quoted, i = [], "", 0, False, 0
    while i < len(value):
        c = value[i]
        if quoted:
            if c == "\\" and i + 1 < len(value) and value[i + 1] in "\"\\":
                current += value[i:i + 2]; i += 2; continue
            if c == '"':
                quoted = False
        elif c == '"':
            quoted = True
        elif c == "$" and i + 1 < len(value) and value[i + 1] in "({":
            depth += 1; current += value[i:i + 2]; i += 2; continue
        elif c in "([{" and depth > 0:
            depth += 1
        elif c in ")]}" and depth > 0:
            depth -= 1
        elif c == "\\" and i + 1 < len(value):
            # a tag: \q[...] keeps its commas
            m = TAG.match(value, i)
            if m:
                current += m.group(0); i = m.end(); continue
        elif c == "," and depth == 0:
            words.append(current); current = ""; i += 1; continue
        current += c
        i += 1
    words.append(current)
    return words


def entry_line(line):
    """(names, value) for a dictionary line, else None"""
    if line.lstrip().startswith("#") or ":" not in line:
        return None
    # The first colon outside a script (names have none)
    names, value = line.split(":", 1)
    if not re.fullmatch(r"\s*[\w.\-@]+(?:\s*,\s*[\w.\-@]+)*\s*", names):
        return None
    return names, value


def shown_japanese(word):
    """Whether Japanese shows when the word is said: outside references and scripts, or in a script's quoted text
    (a reference to an entry named in Japanese, ${年月日時分}, is the script's own business)"""
    text = word
    for s in scripts(word):
        pass
    # References go; scripts keep only their quoted strings
    plain, i = "", 0
    while i < len(word):
        if word[i] == "$" and i + 1 < len(word) and word[i + 1] in "({":
            depth, j, quoted, kept = 1, i + 2, False, ""
            while j < len(word) and depth:
                c = word[j]
                if quoted:
                    if c == "\\" and j + 1 < len(word):
                        kept += word[j:j + 2]; j += 2; continue
                    if c == '"':
                        quoted = False
                    else:
                        kept += c
                elif c == '"':
                    quoted = True
                elif c == "$" and j + 1 < len(word) and word[j + 1] in "({":
                    depth += 1; j += 1
                elif c in ")}":
                    depth -= 1
                j += 1
            if word[i + 1] == "(":
                plain += kept
            i = j
        else:
            plain += word[i]; i += 1
    return bool(JAPANESE.search(plain))


def shared_files(master):
    """Files the edition shares with the original (english.txt beside the translations, `shared,<file>`): not
    translated"""
    path = os.path.join(os.path.dirname(os.path.abspath(sys.argv[3] if len(sys.argv) > 3 else ".")), "english.txt")
    if not os.path.exists(path):
        return set()
    return {line.split(",", 1)[1].strip().lower() for line in open(path, encoding="utf-8") if line.lower().startswith("shared,")}


def extract(master):
    out = []
    shared = shared_files(master)
    for name in dictionaries(master):
        if name.lower() in shared:
            continue
        for n, line in enumerate(read(os.path.join(master, name)).splitlines(), 1):
            parsed = entry_line(line)
            if not parsed:
                continue
            names, value = parsed
            for w, word in enumerate(split_words(value)):
                if shown_japanese(word):
                    out.append({"id": f"{name}:{n}:{w}", "entry": names.strip(), "ja": word.strip()})
    return out


# --- checking ---------------------------------------------------------------------------------------------------

def scripts(text):
    """The $(...) and ${...} in text, in order, each with its quoted strings blanked"""
    found, i = [], 0
    while i < len(text):
        if text[i] == "$" and i + 1 < len(text) and text[i + 1] in "({":
            close = {"(": ")", "{": "}"}[text[i + 1]]
            depth, j, quoted = 1, i + 2, False
            while j < len(text) and depth:
                c = text[j]
                if quoted:
                    if c == "\\" and j + 1 < len(text):
                        j += 1
                    elif c == '"':
                        quoted = False
                elif c == '"':
                    quoted = True
                elif c == "$" and j + 1 < len(text) and text[j + 1] in "({":
                    depth += 1; j += 1
                elif c in ")}":
                    depth -= 1
                j += 1
            found.append(re.sub(r'"(?:[^"\\]|\\.)*"', '""', text[i:j]))
            i = j
        else:
            i += 1
    return found


def tags(text):
    """The SakuraScript tags in text (outside scripts), choices and anchors by their ids only"""
    without = text
    for s in scripts(text):
        without = without.replace(s, "")
    out = []
    for t in TAG.findall(re.sub(r'"', "", without)):
        m = re.match(r"\\(q|_a|__q)\[(.*)\]$", t)
        if m:
            out.append(f"\\{m.group(1)}[…,{m.group(2).split(',')[-1].strip()}]")
        elif re.match(r"\\_?[!]\[", t) or t.startswith("\\!["):
            out.append(t)
        else:
            out.append(t)
    return out


def problems(ja, en):
    if en == "":
        return []
    # The ghost's saved name for the user may be read as the baseware's in what's said (%username: the host gives the
    # user's English name in place of a Japanese default)
    as_written = word_problems(ja, en)
    return [] if not as_written or not word_problems(ja.replace("${username}", "%username"), en) else as_written


def word_problems(ja, en):
    found = []
    if JAPANESE.search(re.sub(r"\$\{[^}]*\}", "", re.sub(r"\$\([^)]*\)", "", en))):
        found.append("Japanese left in the text")
    # Commands run in their order; references (${...}) may move, as English word order needs
    commands = lambda t: [s for s in scripts(t) if s.startswith("$(")]
    references = lambda t: sorted(s for s in scripts(t) if s.startswith("${"))
    if commands(ja) != commands(en):
        found.append(f"commands differ: {commands(ja)} → {commands(en)}")
    if references(ja) != references(en):
        found.append(f"references differ: {references(ja)} → {references(en)}")
    if tags(ja) != tags(en):
        found.append(f"tags differ: {tags(ja)} → {tags(en)}")
    try:
        quote_text(en).encode("cp932")
    except UnicodeEncodeError as e:
        found.append(f"not in Shift_JIS: {en[e.start:e.end]!r}")
    except ValueError as e:
        found.append(str(e))
    return found


# --- building ---------------------------------------------------------------------------------------------------

def quote_text(word):
    """English as a Kawari word: runs of plain text with commas or brackets quoted ("a, b") (Kawari 7 and 8 read quoted
    text as it is); tags, scripts, references and text already in Kawari's quotes left as they are"""
    out, run, i = "", "", 0

    def flush():
        nonlocal out, run
        if run:
            if re.search(r'[,()\[\]{}"]', run) or run != run.strip():
                out += '"' + run.replace("\\", "\\\\").replace('"', '\\"') + '"'
            else:
                out += run
            run = ""

    while i < len(word):
        c = word[i]
        if c == "$" and i + 1 < len(word) and word[i + 1] in "({":
            flush()
            s = scripts(word[i:])[0]
            # the script as written (scripts() blanks strings, so measure on the original)
            depth, j, quoted = 1, i + 2, False
            while j < len(word) and depth:
                ch = word[j]
                if quoted:
                    if ch == "\\":
                        j += 1
                    elif ch == '"':
                        quoted = False
                elif ch == '"':
                    quoted = True
                elif ch == "$" and j + 1 < len(word) and word[j + 1] in "({":
                    depth += 1; j += 1
                elif ch in ")}":
                    depth -= 1
                j += 1
            out += word[i:j]; i = j; continue
        if c == '"':
            # Kawari's own quotes (a quoted word, or quoted pieces among scripts): left as written. Quotation marks to
            # show are written “ ”.
            flush()
            j = i + 1
            while j < len(word) and word[j] != '"':
                j += 2 if word[j] == "\\" else 1
            out += word[i:j + 1]; i = j + 1; continue
        if c == "\\":
            m = TAG.match(word, i)
            if m:
                flush()
                tag = m.group(0)
                # A choice's or anchor's label with a comma would split it from its id: quoted for Kawari
                q = re.match(r"\\(q|_a|__q)\[(.*)\]$", tag)
                if q and "," in q.group(2).replace('"', "").rsplit(",", 1)[0] and tag[:3] == "\\q[":
                    raise ValueError(f"a comma in a choice's label: {tag}")
                out += tag; i = m.end(); continue
        run += c
        i += 1
    flush()
    return out


def load_translations(folder):
    done = {}
    for f in sorted(os.listdir(folder)):
        if f.endswith(".json"):
            done.update(json.load(open(os.path.join(folder, f), encoding="utf-8")))
    return done


def build(master, folder, out_dir):
    done = load_translations(folder)
    os.makedirs(out_dir, exist_ok=True)
    dropped, missing = [], 0
    for name in dictionaries(master):
        lines = read(os.path.join(master, name)).splitlines()
        changed = False
        for n, line in enumerate(lines, 1):
            parsed = entry_line(line)
            if not parsed:
                continue
            names, value = parsed
            words = split_words(value)
            new = []
            for w, word in enumerate(words):
                key = f"{name}:{n}:{w}"
                if not JAPANESE.search(word):
                    new.append(word); continue
                if key not in done:
                    missing += 1; new.append(word); continue
                if done[key] == "":
                    dropped.append(key); continue
                lead = word[:len(word) - len(word.lstrip())]
                new.append(lead + quote_text(done[key]))
                changed = True
            if not new:
                # every word dropped: the entry stays, empty (other entries may refer to it)
                new = ['""']
            lines[n - 1] = names + ":" + ",".join(new)
        if changed:
            with open(os.path.join(out_dir, name), "wb") as f:
                f.write(("\r\n".join(lines) + "\r\n").encode("cp932"))
    print(f"built {out_dir}: {missing} words not translated yet, {len(dropped)} dropped")
    for d in dropped:
        print("  dropped", d)


def main():
    cmd = sys.argv[1]
    if cmd == "extract":
        words = extract(sys.argv[2])
        json.dump(words, open(sys.argv[3], "w", encoding="utf-8"), ensure_ascii=False, indent=0)
        print(f"{len(words)} words, {sum(len(JAPANESE.findall(w['ja'])) for w in words)} Japanese characters")
    elif cmd == "batch":
        words = json.load(open(sys.argv[2], encoding="utf-8"))
        size = int(sys.argv[4]) if len(sys.argv) > 4 else 2500
        os.makedirs(sys.argv[3], exist_ok=True)
        batch, count, n = [], 0, 1
        for w in words:
            batch.append(w); count += len(JAPANESE.findall(w["ja"]))
            if count >= size:
                json.dump(batch, open(os.path.join(sys.argv[3], f"{n:03}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=0)
                batch, count, n = [], 0, n + 1
        if batch:
            json.dump(batch, open(os.path.join(sys.argv[3], f"{n:03}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=0)
        print(f"{n} batches")
    elif cmd == "check":
        originals = {w["id"]: w["ja"] for w in extract(sys.argv[2])}
        done = load_translations(sys.argv[3])
        bad = 0
        for key, en in done.items():
            if key not in originals:
                print(f"{key}: no such word"); bad += 1; continue
            for p in problems(originals[key], en):
                print(f"{key}: {p}\n    ja: {originals[key]}\n    en: {en}"); bad += 1
        print(f"{len(done)} of {len(originals)} words translated, {bad} problems")
        sys.exit(1 if bad else 0)
    elif cmd == "build":
        build(sys.argv[2], sys.argv[3], sys.argv[4])


if __name__ == "__main__":
    main()
