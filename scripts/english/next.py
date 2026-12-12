#!/usr/bin/env python3
"""The next untranslated words of an edition, about `chars` Japanese characters: next.py <ghost/master> <translations dir> [chars]"""
import importlib.util, json, os, sys
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("k", os.path.join(here, "kawari_edition.py"))
k = importlib.util.module_from_spec(spec)
master, folder = sys.argv[1], sys.argv[2]
size = int(sys.argv[3]) if len(sys.argv) > 3 else 2500
sys.argv = ["x", "check", master, folder]
spec.loader.exec_module(k)
done = k.load_translations(folder)
count = 0
for w in k.extract(master):
    if w["id"] in done:
        continue
    print(w["id"], "|", w["entry"], "|", w["ja"])
    count += len(k.JAPANESE.findall(w["ja"]))
    if count >= size:
        break
