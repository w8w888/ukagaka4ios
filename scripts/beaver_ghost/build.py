"""Builds Mr. Beaver, the bundled tutorial ghost, into Ghost_Widget_Project/DefaultNars/beaver_ghost.nar.

The package is an ordinary ukagaka ghost (Kawari dictionary + shell with surfaces.txt), installed through the same
importer as any user's ghost, so it also exercises that pipeline.

    python3 -m venv .venv && .venv/bin/pip install psd-tools
    .venv/bin/python scripts/beaver_ghost/build.py            # build and validate
    .venv/bin/python scripts/beaver_ghost/build.py --preview  # also write a contact sheet of every surface

Art: art/beavers/*.psd, each a base layer plus overlay layers (expressions, props). Each overlay is exported as a
full-size transparent part and combined with the base by surfaces.txt elements, which the importer composes at install.
Dialogue: dialogue.py next to this file.
"""
import io
import json
import os
import sys
import zipfile

from PIL import Image, ImageDraw
from psd_tools import PSDImage

sys.path.insert(0, os.path.dirname(__file__))
import dialogue  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ART = os.path.join(ROOT, "art", "beavers")
OUT_NAR = os.path.join(ROOT, "Ghost_Widget_Project", "DefaultNars", "beaver_ghost.nar")
PACKAGE = "mr_beaver"  # top folder inside the .nar

# Transparent border around every exported image: the importer keys out the top-left pixel's colour on images whose
# corner isn't see-through, which would eat into the art.
MARGIN = 6

# The ghost's default widget layout (ghost/master/widget_layout.json; GhostLayout keys, widget points). Two columns:
# Beaver Baby bottom left with his bubble above him, Mr. Beaver bottom right with his bubble top right, the choice
# menu over Beaver Baby. Cream drawn bubbles, dark brown text.
CREAM, BROWN = "#FFF6E5", "#4A2E1A"
LAYOUT = {
    "charAScale": 0.85, "charAx": 0.0, "charAy": 0.0,
    "charBScale": 1.0, "charBx": 0.0, "charBy": 0.0,
    "masterStackOrder": "Bubbles over Characters", "charStackOrder": "B over A", "bubbleStackOrder": "A over B",
    **{f"{k}{c}": v for c in "AB" for k, v in {
        "activeBalloon": "None", "bubbleColorHex": CREAM, "fontColorHex": BROWN, "bubbleOpacity": 0.95, "fontSize": 12.0,
        "bubblePadding": 12.0, "cornerRadius": 14.0, "showTail": True, "flipBalloon": False,
        "balloonFixed": True, "balloonScale": 0.5, "balloonInset": 20.0}.items()},
    "textOffsetX_A": 0.0, "textOffsetY_A": 0.0, "textOffsetX_B": 0.0, "textOffsetY_B": 0.0,
    # A's bubble starts top left (20, 25): moved to the top right, above Mr. Beaver
    "bubbleAx": 150.0, "bubbleAy": -13.0, "bubbleMaxWidthA": 160.0, "bubbleMaxHeightA": 140.0,
    # B's bubble starts 30 in and 150 up from the bottom left: moved to sit just above Beaver Baby, growing upwards
    "bubbleBx": -22.0, "bubbleBy": 21.0, "bubbleMaxWidthB": 160.0, "bubbleMaxHeightB": 200.0,
    "menuPosition": "B", "menuX": 0.0, "menuY": 0.0, "menuWidth": 190.0, "menuFontSize": 12.0,
    "menuColors": "balloonA", "menuTextColorHex": BROWN, "menuButtonColorHex": CREAM, "menuOpacity": 1.0,
}

CHARACTERS = {
    "A": {
        "psd": "mr_beaver.psd",
        "width": 760,  # px; the widget draws Character A 250pt wide (750px at 3x)
        "prefix": "mr",
        # Tap area for the tutorial menu, in the PSD's pixels: left, top, right, bottom
        "head": (250, 20, 700, 470),
        "surfaces": dialogue.SURFACES_A,
    },
    "B": {
        "psd": "baby_beaver.psd",
        "width": 460,  # px; Character B is drawn 140pt wide
        "prefix": "baby",
        "head": (370, 60, 650, 350),
        "surfaces": dialogue.SURFACES_B,
    },
}


def export_character(spec):
    """Returns ({path in shell: PNG bytes}, surfaces.txt lines, {surface id: composed preview image})."""
    psd = PSDImage.open(os.path.join(ART, spec["psd"]))
    layers = {layer.name: layer for layer in psd}
    base_layer = list(psd)[0]
    used = sorted({name for parts in spec["surfaces"].values() for name in parts})
    missing = [n for n in used if n not in layers]
    if missing:
        sys.exit(f"{spec['psd']}: no layer named {missing}; layers are {list(layers)}")

    # Crop to everything the surfaces use, plus the margin, then scale to the target width
    boxes = [base_layer.bbox] + [layers[n].bbox for n in used]
    left, top = min(b[0] for b in boxes) - MARGIN, min(b[1] for b in boxes) - MARGIN
    right, bottom = max(b[2] for b in boxes) + MARGIN, max(b[3] for b in boxes) + MARGIN
    scale = spec["width"] / (right - left)
    size = (spec["width"], round((bottom - top) * scale))

    def placed(layer):
        """The layer at its place on the cropped canvas, scaled."""
        canvas = Image.new("RGBA", (right - left, bottom - top), (0, 0, 0, 0))
        # topil() reads the pixels even for layers hidden in the PSD (composite() would skip them)
        canvas.alpha_composite(layer.topil().convert("RGBA"), (layer.left - left, layer.top - top))
        out = canvas.resize(size, Image.LANCZOS)
        # Clear the margin outright so resampling can't leave faint pixels in the corners
        ImageDraw.Draw(out).rectangle([0, 0, size[0] - 1, size[1] - 1], outline=(0, 0, 0, 0), width=2)
        return out

    base = placed(base_layer)
    parts = {n: placed(layers[n]) for n in used}
    files, previews = {}, {}

    def png(img):
        buf = io.BytesIO()
        img.save(buf, "PNG", optimize=True)
        return buf.getvalue()

    base_id = min(spec["surfaces"])
    files[f"surface{base_id}.png"] = png(base)
    for n in used:
        files[f"parts/{spec['prefix']}_{n}.png"] = png(parts[n])

    hl, ht, hr, hb = spec["head"]
    head = [round((hl - left) * scale), round((ht - top) * scale), round((hr - left) * scale), round((hb - top) * scale)]
    ids = sorted(spec["surfaces"])
    lines = [f"surface{','.join(map(str, ids))}", "{", f"collision0,{head[0]},{head[1]},{head[2]},{head[3]},Head", "}", ""]
    for sid in ids:
        overlay = spec["surfaces"][sid]
        composed = base.copy()
        for n in overlay:
            composed.alpha_composite(parts[n])
        previews[sid] = (composed, head)
        if not overlay:
            continue
        lines += [f"surface{sid}", "{", f"element0,base,surface{base_id}.png,0,0"]
        lines += [f"element{i + 1},overlay,parts\\{spec['prefix']}_{n}.png,0,0" for i, n in enumerate(overlay)]
        lines += ["}", ""]
    for path, data in files.items():
        if Image.open(io.BytesIO(data)).getpixel((0, 0))[3] != 0:
            sys.exit(f"{path}: top-left pixel isn't transparent")
    return files, lines, previews


def preview_sheet(previews, path):
    tiles = sorted(previews.items())
    tw = 260
    rows = (len(tiles) + 3) // 4
    th = max(round(img.height * tw / img.width) for _, (img, _) in tiles) + 20
    sheet = Image.new("RGBA", (tw * 4, th * rows), (205, 205, 205, 255))
    draw = ImageDraw.Draw(sheet)
    for i, (sid, (img, head)) in enumerate(tiles):
        x, y = (i % 4) * tw, (i // 4) * th
        s = tw / img.width
        sheet.alpha_composite(img.resize((tw, round(img.height * s))), (x, y + 20))
        draw.rectangle([x + head[0] * s, y + 20 + head[1] * s, x + head[2] * s, y + 20 + head[3] * s], outline=(255, 0, 0, 255), width=2)
        draw.text((x + 4, y + 4), f"surface{sid}", fill=(0, 0, 0, 255))
    sheet.save(path)


def main():
    shell_files, surfaces_txt, previews = {}, ["charset,UTF-8", ""], {}
    for spec in CHARACTERS.values():
        files, lines, prev = export_character(spec)
        shell_files.update(files)
        surfaces_txt += lines
        previews.update(prev)

    ghost_files = dialogue.ghost_files()
    problems = dialogue.validate(set(previews))
    if problems:
        sys.exit("Dialogue problems:\n  " + "\n  ".join(problems))

    os.makedirs(os.path.dirname(OUT_NAR), exist_ok=True)
    with zipfile.ZipFile(OUT_NAR, "w", zipfile.ZIP_DEFLATED) as nar:
        def add(path, data):
            info = zipfile.ZipInfo(f"{PACKAGE}/{path}", date_time=(2026, 10, 13, 0, 0, 0))  # fixed, so rebuilds match
            info.compress_type = zipfile.ZIP_DEFLATED
            nar.writestr(info, data)
        add("install.txt", dialogue.INSTALL_TXT.encode())
        for path, text in ghost_files.items():
            add(f"ghost/master/{path}", text.encode())
        add("ghost/master/widget_layout.json", json.dumps(LAYOUT, indent=2).encode())
        add("shell/master/descript.txt", dialogue.SHELL_DESCRIPT_TXT.encode())
        add("shell/master/surfaces.txt", "\n".join(surfaces_txt).encode())
        for path, data in sorted(shell_files.items()):
            add(f"shell/master/{path}", data)
    print(f"Wrote {os.path.relpath(OUT_NAR, ROOT)} ({os.path.getsize(OUT_NAR) // 1024} KB)")
    print(dialogue.summary())

    if "--preview" in sys.argv:
        out = os.path.join(ROOT, "art", "beavers", "build")
        os.makedirs(out, exist_ok=True)
        preview_sheet(previews, os.path.join(out, "surfaces.png"))
        with open(os.path.join(out, "dict-beaver.txt"), "w") as f:
            f.write(ghost_files["dict-beaver.txt"])
        print(f"Preview: {os.path.relpath(out, ROOT)}/surfaces.png and dict-beaver.txt")


if __name__ == "__main__":
    main()
