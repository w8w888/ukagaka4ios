"""Mr. Beaver's dialogue: written here as data, turned into a Kawari dictionary (dict-beaver.txt) by build.py.

A line is a list of turns, a(surface, text) for Mr. Beaver (Character A, right) and b(surface, text) for Beaver Baby
(Character B, left), optionally ending in a menu (a list of (label, choice id)). Each choice id needs a
TARGETS entry: the line it leads to.

Writing rules (checked by validate(), since the importer's Kawari reader depends on them): no ( ) [ ] { } " \\ $ %
in the text, and no comma at the end of a turn. The one exception is what the ghost remembers (GhostMemory), filled in
by the widget: ${memory.days} (day of knowing the user, 1 on the first), ${memory.talks} (topics so far),
${memory.touches} (taps so far) and, in tap reactions only, ${memory.touch} (taps on that spot, this one included).
"""
import re

# Surface id -> overlay layers on top of the base (layer names in the PSDs)
SURFACES_A = {
    0: [],                                  # normal
    1: ["furrowed_brows"],                  # stern
    2: ["spiral_eyes"],                     # flustered
    3: ["holding_mug"],                     # coffee
    4: ["holding_mug", "furrowed_brows"],   # coffee, stern
    5: ["construction"],                    # tutorial: hard hat
    6: ["construction", "furrowed_brows"],  # tutorial, stern
    7: ["construction", "spiral_eyes"],     # tutorial, flustered
}
SURFACES_B = {
    10: [],                                 # normal
    11: ["sad"],
    12: ["sleepy_or_content"],
    13: ["propeller_hat"],
    14: ["lollipop"],
    15: ["propeller_hat", "lollipop"],
    16: ["lollipop", "sleepy_or_content"],
    17: ["propeller_hat", "sad"],
}

SAKURA_NAME, KERO_NAME = "Mr. Beaver", "Beaver Baby"

INSTALL_TXT = "charset,UTF-8\ntype,ghost\nname,Mr. Beaver\ndirectory,mr_beaver\n"
GHOST_DESCRIPT_TXT = (f"charset,UTF-8\ntype,ghost\nname,Mr. Beaver\nsakura.name,{SAKURA_NAME}\nkero.name,{KERO_NAME}\n"
                      "craftman,Ukagaka Widget\n")
SHELL_DESCRIPT_TXT = "charset,UTF-8\ntype,shell\nname,master\n"


def a(surface, text):
    return (0, surface, text)


def b(surface, text):
    return (1, surface, text)


# ---------------------------------------------------------------------------------------------------------------------
# Tutorial menus (the widget shows at most 5 buttons)

MENU_TOPICS = [("Talking & tapping", "TutTalk"), ("Ghosts & shells", "TutGhosts"), ("Balloons & layout", "TutLayout"),
               ("Saving changes", "TutApply"), ("More topics…", "TutMenu2")]
MENU_TOPICS_2 = [("Timing & greetings", "TutTiming"), ("Backgrounds", "TutBackground"),
                 ("English translation", "TutTranslate"), ("Replay intro", "TutIntro"), ("Back", "TutMenu1")]
# After each answer
MENU_AFTER = [("Another topic", "TutMenu1"), ("All done", "TutDone")]

INTRO = [
    a(0, "Oh. You're here. I'm Mr. Beaver."),
    b(13, "And I'm Beaver Baby! We live in your widget now!"),
    a(0, "We talk. You read. Tap anywhere on the widget to skip ahead."),
    b(10, "And if you tap Dad's head, he puts on his hard hat and explains stuff!"),
    a(5, "Tutorial mode. Want the tour now?"),
    [("Show me around", "TutMenu1"), ("Maybe later", "TutLater")],
]

# Tapping Mr. Beaver's head: on goes the hard hat, and the topics come up
HEAD_TAP_A = [
    [a(5, "Hard hat's on. What do you need?"), MENU_TOPICS],
    [a(6, "Tutorial mode. Pick one."), MENU_TOPICS],
    [a(5, "You tapped my head. That means questions. Go."), MENU_TOPICS],
    [b(13, "Ooh, tour time!"), a(5, "Pick a topic."), MENU_TOPICS],
]

TARGETS = {
    "TutMenu1": [[a(5, "Topics. Pick one."), MENU_TOPICS]],
    "TutMenu2": [[a(5, "More? Fine."), MENU_TOPICS_2]],
    "TutIntro": [INTRO],
    "TutLater": [[a(0, "Fine. Tap my head when you're ready."),
                  b(10, "He'll be wearing his hat. It's very serious.")]],
    "TutDone": [[a(0, "Hat's off. Back to work."), b(13, "Bye, tour! Hi, regular talking!")],
                [a(0, "That's the tour. Questions, you know where my head is."), b(12, "Right on top!")]],
    "TutTalk": [[
        a(5, "The widget plays a few topics, then holds on the last line."),
        b(10, "Tap anywhere to skip ahead, or to start new topics!"),
        a(5, "Tap our heads for reactions. Mine opens this menu."),
        b(13, "Mine gets you a fun fact. Probably."),
        a(5, "Can't find the tap spots? In the app: menu, Widget, Timing and Topics, Show Tap Areas."),
        MENU_AFTER]],
    "TutGhosts": [[
        a(5, "Ghosts are characters like us. In the app: the menu at the top left, then Ghosts."),
        b(10, "You can import more! Old desktop ghosts come as .nar or .zip files."),
        a(5, "Each ghost has a page. Stage, widget, and its shell. Shells are outfits."),
        a(6, "Each widget can show its own ghost. Long-press the widget, tap Edit Widget, pick one."),
        b(11, "But pick us."),
        MENU_AFTER]],
    "TutLayout": [[
        a(5, "Balloons are the speech bubbles. In the app: menu, then Widget. The preview is the widget."),
        b(13, "Tap a balloon in the preview to change it. Drag it to move it!"),
        a(5, "Drag its corner handle to resize. Same for us: tap or drag a character."),
        a(5, "Next Line and Longest Line try your settings on other lines."),
        b(10, "You can import balloons too, or draw your own with your colors!"),
        MENU_AFTER]],
    "TutApply": [[
        a(6, "Important part. Widget changes only reach the widget when you press Save to Widget."),
        b(10, "It's at the top right!"),
        a(5, "Everything else saves itself. Presets keep a whole look for later. Reset Widget starts over."),
        b(11, "Reset makes me nervous."),
        a(5, "Fair."),
        MENU_AFTER]],
    "TutTiming": [[
        a(5, "Widget, then Timing and Topics. Each message stays up a minimum time. Longer ones can stay longer."),
        b(10, "Topic Turn is how long we wait before new topics on our own!"),
        a(5, "We greet you and call out the hour. Quiet Hours, in Settings, stops that at night. On the stage too."),
        b(12, "Quiet Hours is my favorite."),
        MENU_AFTER]],
    "TutBackground": [[
        a(5, "Widget, then Background. A picture, a solid color, nothing, or Liquid Glass. The stage has its own, in Settings."),
        b(13, "The picture can be your own photo!"),
        a(7, "Liquid Glass is experimental. If it acts strange, that's iOS. Not me."),
        b(10, "For real glass, use the Clear or Tinted look for your home screen!"),
        MENU_AFTER]],
    "TutTranslate": [[
        a(5, "Most ghosts out there speak Japanese. The app can translate them on your phone."),
        b(10, "Settings, Language, English! Then translate each ghost on its page in Ghosts!"),
        a(6, "It's slow. Keep the app open. It picks up where it left off."),
        b(12, "We already speak English. We're very convenient."),
        MENU_AFTER]],
}

# Tapping Beaver Baby's head
HEAD_TAP_B = [
    [b(13, "Hey! That's my propeller zone!"), a(0, "You don't have a propeller zone.")],
    [b(12, "Head pats are my favorite."), a(1, "Don't encourage that.")],
    [b(11, "Ow!"), b(13, "Kidding. Didn't hurt."), a(1, "Don't scare me like that.")],
    [b(14, "Fun fact: beaver teeth are orange because of iron!"), a(0, "That one's true."), b(16, "I'm very educational.")],
    [b(10, "Fun fact: a group of beavers is called a colony!"), a(0, "Also true. Who taught you that?"), b(13, "The internet river!")],
    [b(15, "Fun fact: beavers can hold their breath for fifteen minutes!"), a(0, "Correct."), b(15, "I'm practicing right now!"),
     a(0, "You're talking.")],
    [b(10, "Psst. Tap Dad's head instead. He gets a hat."), a(1, "Only if they have questions.")],
    # Counted by the widget
    [b(13, "Head pat number ${memory.touch}! I'm counting."), a(0, "He has a chart.")],
    [b(16, "That's pat number ${memory.touch}. I'm writing them down."), a(1, "On my blueprints.")],
]

# ---------------------------------------------------------------------------------------------------------------------
# Everyday conversation

TALK = [
    [b(13, "Dad! I flew today!"), a(0, "You jumped off the couch."), b(13, "The hat was spinning, though."), a(0, "That was the fan.")],
    [a(3, "Best part of building a dam?"), b(10, "Finishing it?"), a(2, "We don't talk about finishing it.")],
    [b(14, "Can I have another lollipop?"), a(1, "No."), b(11, "You didn't even think about it."), a(0, "I thought about it fast.")],
    [a(3, "Coffee number three."), b(10, "You said two was the limit."), a(4, "Two was a draft. Three is the final version.")],
    [b(10, "Dad, why do we live in a phone?"), a(0, "Rent's free."), b(10, "That's it?"), a(0, "And the view's fine.")],
    [b(12, "I'm not sleepy."), a(0, "Your eyes are closed."), b(12, "I'm resting them. On purpose.")],
    [a(1, "Someone moved my good stick."), b(10, "Which one?"), a(1, "The good one."), b(14, "I don't know anything about a stick.")],
    [b(13, "When I grow up I want to be a pilot."), a(0, "Beavers don't fly."), b(17, "Not with that attitude.")],
    [a(0, "Water's rising downstream."), b(10, "Is that bad?"), a(0, "For them. We have a dam."), b(10, "We have half a dam."),
     a(2, "Half a dam is a dam with potential.")],
    [b(10, "What's your favorite tree?"), a(0, "Birch. Soft bark. Good structure."), b(14, "Mine's the lollipop tree."),
     a(1, "That's not a tree.")],
    [a(3, "This mug says Number One Dad."), b(13, "I got it for you!"), a(3, "There were two on the shelf."),
     b(11, "You weren't supposed to look at the shelf.")],
    [b(10, "Do fish like us?"), a(0, "Fish don't have opinions."), b(10, "That one looked at me funny."), a(1, "That's just its face.")],
    [a(0, "Lesson for today. Measure twice, chew once."), b(10, "What if I chew twice?"), a(1, "Then you measure again.")],
    [b(15, "I'm a helicopter with a snack."), a(0, "You're a beaver with a snack."), b(15, "A helicopter beaver."), a(0, "Fine.")],
    [a(1, "Who put a lollipop in the lodge wall?"), b(14, "Reinforcement."), a(2, "It's actually holding.")],
    [b(10, "Dad, tell me a story."), a(0, "There was a river. We stopped it. The end."), b(11, "That's every story you tell."),
     a(0, "It's a good story.")],
    [a(3, "Mornings are for coffee and quiet."), b(13, "GOOD MORNING!"), a(4, "Mornings are for coffee.")],
    [b(10, "Why is your tail flat?"), a(0, "For slapping the water. It's a warning."), b(13, "Can I slap it?"), a(0, "No.")],
    [b(10, "What do you do all day?"), a(0, "Wood in. Dam up. Repeat."), b(10, "That sounds boring."), a(0, "It's called a career.")],
    [a(1, "Don't chew the phone."), b(10, "I wasn't going to!"), a(1, "You were looking at it."), b(12, "It looks crunchy.")],
    [b(11, "I lost my propeller hat."), a(0, "It's on your head."), b(13, "Found it!")],
    [a(1, "The neighbors built their dam taller."), b(10, "Is that bad?"), a(1, "It's a statement."), b(10, "What does it say?"),
     a(1, "Nothing I'd repeat.")],
    [b(14, "If I eat enough lollipops, will my teeth get bigger?"), a(0, "Fewer. Your teeth get fewer."), b(11, "That's the opposite.")],
    [a(0, "Rain tomorrow."), b(13, "Puddles!"), a(0, "Floods."), b(13, "BIG puddles!")],
    [b(10, "Dad, are you smiling?"), a(0, "No."), b(10, "Your whiskers moved."), a(1, "Wind.")],
    [a(3, "I've been up since four."), b(12, "Why?"), a(3, "Beaver. It's the job. Also, you were singing.")],
    [b(10, "What's the internet?"), a(0, "A river, but for nonsense."), b(10, "Can we dam it?"), a(2, "People have tried.")],
    [b(13, "Watch this!"), a(0, "I'm watching."), b(17, "It didn't spin."), a(0, "Wind's not right today.")],
    [a(0, "Everything you build should hold weight."), b(10, "Even sandwiches?"), a(0, "Especially sandwiches.")],
    [b(12, "I dreamed I was a log."), a(0, "Good log?"), b(16, "The best log."), a(0, "Proud of you.")],
    [a(1, "Who used my blueprints as a napkin?"), b(14, "Napkins are blueprints for clean faces."), a(2, "That's almost an argument.")],
    [b(10, "Can you really hold your breath for fifteen minutes?"), a(0, "Yes."), b(13, "Do it now!"),
     a(0, "I'm not in water. That's just sulking.")],
    [a(0, "Never skip the boring parts of a dam."), b(10, "Which parts are boring?"), a(0, "All of them. That's why you don't skip them.")],
    [b(10, "Why are you called Mr. Beaver?"), a(0, "I'm a beaver. I'm a mister."), b(10, "What am I?"),
     a(0, "Baby. Until you finish a dam.")],
    [b(13, "I'm going to build my own dam."), a(0, "Out of what?"), b(14, "Lollipop sticks."), a(1, "Send me the plans.")],
    [a(3, "Coffee's cold."), b(10, "You forgot it again?"), a(3, "I didn't forget. I let it rest.")],
    [b(11, "Nobody's tapped us in a while."), a(0, "They're busy."), b(11, "Busy with what?"), a(0, "Their own dams. Everyone's got a dam.")],
    [b(15, "Can I drive the phone?"), a(1, "No."), b(15, "Just around the block?"), a(1, "It doesn't have wheels.")],
    [a(0, "Being a dad is mostly logistics."), b(10, "What's logistics?"), a(0, "You. In a schedule.")],
    [b(10, "Who's stronger, a beaver or a bear?"), a(0, "Depends on the paperwork."), b(10, "What paperwork?"), a(0, "Exactly.")],
    [a(2, "I counted the sticks in the dam."), b(10, "How many?"), a(2, "I lost count. Then I counted that. Long night.")],
    [b(12, "I like it when it's quiet like this."), a(0, "Me too."), b(13, "OKAY, THAT'S ENOUGH QUIET."), a(1, "Of course.")],
    [b(10, "What's the hardest part of your job?"), a(0, "Water. It always wants to go somewhere."), b(10, "Where?"),
     a(1, "Wherever I don't want it.")],
    [a(0, "Know why we chew wood?"), b(14, "Because it's crunchy?"), a(0, "Our teeth never stop growing. Chewing keeps them short."),
     b(13, "COOL."), a(1, "Keep chewing.")],
    [b(14, "Want some of my lollipop?"), a(0, "No."), b(14, "It's grape."), a(3, "Still no. Thank you.")],
    [a(0, "The person holding this phone looks tired."), b(10, "Should we be quiet?"), a(0, "We could try."), b(12, "Shhhh..."),
     a(0, "That was loud.")],
    [b(10, "Do you ever take a day off?"), a(3, "Today's a day off."), b(10, "You built three things today."), a(3, "Small things.")],
    [a(1, "Somebody's been chewing the porch."), b(14, "It was a test bite."), a(1, "Of the porch."), b(14, "For science.")],
    [b(13, "I'm going to be the first beaver on the moon."), a(0, "Moon's dry. No river."), b(17, "I'll bring one.")],
    [b(10, "Psst. Tap Dad's head."), a(1, "Don't."), b(13, "He puts on his hard hat and explains everything!"), a(1, "Only when asked.")],
    [a(0, "If the widget's too quiet or too chatty, there are settings for that."), b(10, "Behavior page!"), a(0, "See. Educational.")],
    [b(16, "Dad, what's your favorite thing?"), a(0, "A dam that holds."), b(16, "What's your second favorite thing?"),
     a(3, "Coffee. Then you. Then the dam again.")],
    [a(1, "Someone keeps rearranging my balloons."), b(10, "That's the person with the phone."), a(2, "They're allowed to do that?"),
     b(13, "It's their phone!")],
    [b(11, "...Dam it."), a(0, "That's right, son.")],
    [b(10, "Dam."), a(3, "It sure is, son.")],
    # What they remember
    [b(10, "How long have we lived in this phone?"), a(0, "This is day ${memory.days}."), b(13, "Forever!"), a(3, "Give it time.")],
    [a(3, "Topic number ${memory.talks}."), b(10, "You count topics?"), a(0, "I count everything. Logs, sticks, topics.")],
    [b(10, "Dad, how many times have we been tapped?"), a(0, "${memory.touches}."), b(13, "Is that a lot?"), a(0, "It's a number.")],
    [b(10, "What's a ghost?"), a(0, "Characters like us that live on screens. They used to live on computers."), b(13, "We're ghosts?"),
     a(0, "Technically. Don't let it go to your head.")],
]

# Greetings when a conversation starts, by time of day (Kawari TalkBootup<Zone>)
GREETINGS = {
    "Midnight": [[a(2, "It's the middle of the night."), b(12, "We're sleeping. You should too.")]],
    "Earlymorning": [[a(3, "You're up early. Good. Work's better before anyone talks."), b(13, "GOOD MORNING!"),
                      a(4, "Before anyone talks.")]],
    "Morning": [[a(3, "Morning. Coffee's on."), b(13, "Morning! Dad's on coffee number one!")]],
    "Day": [[a(0, "Afternoon. Dam's still standing."), b(10, "Hi! We missed you!")]],
    "Evening": [[a(0, "Evening. Good time to stop working."), b(10, "You never stop working."), a(1, "Good time for you to stop.")]],
    "Night": [[a(0, "It's late. Don't stay up on your phone."), b(12, "Says the guy who lives in it.")]],
}

# Said on the hour (Kawari TalkTimeHH)
HOURLY = {
    "07": [[a(3, "Seven o'clock. Up and building."), b(12, "Five more minutes...")]],
    "09": [[a(0, "Nine o'clock. Good time to start something hard.")]],
    "12": [[a(0, "Noon. Eat something."), b(14, "Lollipop!"), a(1, "Something else.")]],
    "15": [[a(3, "Three o'clock. Coffee number four."), b(10, "Dad!")]],
    "18": [[a(0, "Six. Dinner."), b(10, "Is it wood again?"), a(0, "It's always wood.")]],
    "21": [[a(0, "Nine. Wind down."), b(12, "Okay...")]],
    "00": [[a(2, "Midnight. Why are we awake?"), b(12, "Zzz...")]],
}

BIRTHDAY = [[b(13, "Happy birthday! I made you a card! It's a leaf!"), a(3, "Happy birthday. I'd build you a dam, but you live on land.")]]


# ---------------------------------------------------------------------------------------------------------------------
# Kawari output

def script(line):
    """One line as SakuraScript: \\0 / \\1 per turn, \\s[n] for the surface, \\q[label,id] per choice, \\e at the end."""
    out = []
    for item in line:
        if isinstance(item, list):
            out += [f"\\q[{label},{cid}]" for label, cid in item]
        else:
            who, surface, text = item
            out.append(("\\0" if who == 0 else "\\1") + f"\\s[{surface}]" + text)
    return "".join(out) + "\\e"


def entries():
    """Kawari entry name -> lines."""
    e = {"sentence": TALK, "TalkFirstBoot": [INTRO], "Character0Doubleclick.Head": HEAD_TAP_A,
         "Character1Doubleclick.Head": HEAD_TAP_B, "TalkBirthDay": BIRTHDAY}
    for zone, lines in GREETINGS.items():
        e[f"TalkBootup{zone}"] = lines
    for hh, lines in HOURLY.items():
        e[f"TalkTime{hh}"] = lines
    for cid, lines in TARGETS.items():
        e[f"Select.{cid}"] = lines
    return e


def ghost_files():
    """Files for ghost/master/."""
    out = ["# Mr. Beaver & Beaver Baby: generated by scripts/beaver_ghost/build.py from dialogue.py. Edit that, not this.", ""]
    for name, lines in entries().items():
        # Kawari 8 block values, one per entry line, so commas in the English text don't split values
        for line in lines:
            out += [f"{name} : (", "\t" + script(line), ")"]
        out.append("")
    return {"dict-beaver.txt": "\n".join(out), "descript.txt": GHOST_DESCRIPT_TXT}


# ---------------------------------------------------------------------------------------------------------------------
# Checks

FORBIDDEN = re.compile(r'[()\[\]{}"\\$%¥]')
MEMORY_WORD = re.compile(r"\$\{memory\.(days|talks|touches|touch)\}")


def validate(surface_ids):
    problems = []
    for name, lines in entries().items():
        for n, line in enumerate(lines):
            where = f"{name} #{n + 1}"
            menus = [item for item in line if isinstance(item, list)]
            turns = [item for item in line if not isinstance(item, list)]
            if not turns:
                problems.append(f"{where}: no text")
            for who, surface, text in turns:
                if surface not in surface_ids:
                    problems.append(f"{where}: surface{surface} doesn't exist")
                if (who == 0) != (surface < 10):
                    problems.append(f"{where}: surface{surface} belongs to the other character")
                if "${memory.touch}" in text and not name.endswith("Doubleclick.Head"):
                    problems.append(f"{where}: memory.touch is only filled in in tap reactions")
                if FORBIDDEN.search(MEMORY_WORD.sub("", text)):
                    problems.append(f"{where}: text has a character the dictionary reader treats as syntax: {text!r}")
                if text.rstrip().endswith(","):
                    problems.append(f"{where}: turn ends with a comma, which ends the script early: {text!r}")
                if len(text) > 120:
                    problems.append(f"{where}: turn is {len(text)} characters; keep it under 120")
                if "kiddo" in text.lower():
                    problems.append(f"{where}: Mr. Beaver doesn't say kiddo")
            for menu in menus:
                if len(menu) > 5:
                    problems.append(f"{where}: {len(menu)} choices; the widget shows 5")
                for label, cid in menu:
                    if cid not in TARGETS:
                        problems.append(f"{where}: choice {label!r} leads to {cid!r}, which has no TARGETS entry")
                    if len(label) > 22 or re.search(r"[,\[\]]", label):
                        problems.append(f"{where}: choice label {label!r} is too long or has , [ ]")
    problems += check_round_trip()
    return problems


def check_round_trip():
    """Reads dict-beaver.txt back the way GhostImporter.parseDictionaryEntries does and checks every script survives."""
    text = ghost_files()["dict-beaver.txt"]
    expected = {name: [script(line) for line in lines] for name, lines in entries().items()}
    parsed = parse_kawari(text)
    problems = []
    for name, scripts in expected.items():
        if parsed.get(name) != scripts:
            got = parsed.get(name)
            problems.append(f"{name}: reads back as {len(got or [])} values, not the {len(scripts)} written"
                            + ("" if not got else f"; first differs: {next((g for g, s in zip(got, scripts) if g != s), '?')!r}"))
    for name in parsed:
        if name not in expected:
            problems.append(f"unexpected entry {name!r} read back")
    return problems


def parse_kawari(text):
    """Python port of GhostImporter.parseDictionaryEntries / openBrackets / splitEntryValues / unwrapBlock."""
    entry_re = re.compile(r"^\s*([\w.\-@]+(?:\s*,\s*[\w.\-@]+)*)\s*:(.*)$")

    def open_brackets(t):
        depth, quoted, previous, last = 0, False, ",", " "
        for ch in t:
            if ch == '"':
                quoted = not quoted
            elif not quoted and ch == "(" and (last == "$" or previous in (",", "\n")):
                depth += 1
            elif not quoted and ch == ")":
                depth = max(0, depth - 1)
            if ch == "\n":
                previous = "\n"
            elif ch not in " \t":
                previous = ch
            last = ch
        return depth

    def split_values(raw):
        values, current, depth, quoted = [], "", 0, False
        for ch in raw:
            if ch == '"':
                quoted = not quoted
            if not quoted:
                if ch in "([{":
                    depth += 1
                elif ch in ")]}":
                    depth = max(0, depth - 1)
                elif ch == "," and depth == 0:
                    if current.strip(" \t"):
                        values.append(current.strip(" \t"))
                    current = ""
                    continue
            current += ch
        if current.strip(" \t"):
            values.append(current.strip(" \t"))
        return values

    def unwrap(v):
        v = v.strip()
        if "\n" not in v or not v.startswith("(") or not v.endswith(")"):
            return v
        return "".join(part.strip(" \t") for part in v[1:-1].split("\n") if part != "")

    result, lines, i = {}, text.split("\n"), 0
    while i < len(lines):
        line = lines[i]
        i += 1
        if line.startswith("#"):
            continue
        m = entry_re.match(line)
        if not m:
            continue
        raw = m.group(2)
        block = raw.strip(" \t").startswith("(")
        added = 0
        while i < len(lines) and added < 500 and (open_brackets(raw) > 0 or (block and raw.strip(" \t").endswith(","))):
            nxt = lines[i]
            if nxt and not nxt[0].isspace() and (nxt[0] == "#" or entry_re.match(nxt)):
                break
            raw += "\n" + nxt
            i += 1
            added += 1
        for name in m.group(1).split(","):
            result.setdefault(name.strip(), []).extend(unwrap(v) for v in split_values(raw))
    return result


def summary():
    turns = sum(1 for lines in entries().values() for line in lines for item in line if not isinstance(item, list))
    return (f"{len(TALK)} conversations, {len(HEAD_TAP_B)} Beaver Baby reactions, {len(HEAD_TAP_A)} tutorial openers, "
            f"{len(TARGETS)} menu targets, {len(GREETINGS)} greetings, {len(HOURLY)} hourly lines; {turns} turns in all")
