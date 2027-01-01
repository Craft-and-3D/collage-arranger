#!/usr/bin/env python3
"""Writes a sample album (one layout, an alternating one, pages with their own, a crop and a moved border) from the photos in
fixtures/web-album.collage: make-album.py OUT.collage. For trying the apps and for their pictures."""
import json, os, sys, zipfile
here = os.path.dirname(os.path.abspath(__file__))
src = zipfile.ZipFile(f"{here}/../fixtures/web-album.collage"); p = json.loads(src.read("project.json"))
item = {i.get("name", "text"): i for i in p["items"]}
del p["layouts"]
p["layout"] = {"mode": "grid", "perPage": 4, "strips": 0}
p["alternating"] = [{"every": 2, "layout": {"mode": "places", "places": "corner"}}]
p["sheets"] = {"0": {"mode": "places", "places": "one"}, "3": {"mode": "places", "places": "two-rows"}}
p["items"] = [item[n] for n in "text lake.jpg logo.svg fern.jpg tulips.jpg snow.jpg move.gif sized.svg city-exif.jpg sea.jpg move.webp dunes.jpg arches.jpg lemons.jpg move.png".split()]
for i in p["items"]: i.pop("caption", None)
for name, words in {"sized.svg": "The sun", "city-exif.jpg": "The city at night, from the hill behind the old port", "sea.jpg": "The sea"}.items(): item[name]["caption"] = words
item["dunes.jpg"].update(zoom=1.6, x=.3, y=.7)
def run(text, bold=False, italic=False, color=None): return {"text": text, **({"bold": True} if bold else {}), **({"italic": True} if italic else {}), **({"color": color} if color else {})}
def block(kind, font, size, *runs, align="left", color="#333333"): return {"kind": kind, "font": font, "size": size, "align": align, "dir": "auto", "color": color, "runs": list(runs)}
p["captions"] = {"font": "open-sans", "size": 9, "align": "center", "dir": "auto", "color": "#333333"}
p["items"][0] = {"type": "text", "fit": "shrink", "fill": "#fde8cf", "blocks": [
    block("h1", "amatic-sc", 84, run("Summer by the sea", True), align="center", color="#8a3b12"),
    block("p", "eb-garamond", 20, run("Two weeks, "), run("three", italic=True), run(" towns and one "), run("very", True, True, "#b3261e"), run(" old car."), align="center"),
    block("h2", "rubik", 24, run("קיץ בים", True), align="right", color="#146450"),
    block("p", "frank-ruhl-libre", 16, run("שבועיים, שלוש ערים ומכונית "), run("אחת", True), run(" ישנה מאוד."), align="right"),
    block("h3", "playfair", 18, run("What is inside", True)),
    block("p", "open-sans", 12, run("The lake, the city at night, and the "), run("dunes", True, color="#a8620a"), run(" on the last day.\nPhotos by everyone."))]}
item["sea.jpg"]["caption"] = {"runs": [run("The sea, "), run("at last", True, color="#146450")], "style": {"font": "caveat", "size": 16, "align": "center", "dir": "auto", "color": "#333333"}}
item["move.webp"]["frame"] = 1
ratios = [15000, 10000]
p["dividers"] = {"3|places:two-rows|2|0|21000|29700|200|600|" + "|".join(map(str, ratios)): {"row1": 30}}
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))
    for n in src.namelist():
        if n != "project.json": z.writestr(n, src.read(n))
