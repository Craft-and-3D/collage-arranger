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
ratios = [15000, 10000]
p["dividers"] = {"3|places:two-rows|2|0|21000|29700|200|600|" + "|".join(map(str, ratios)): {"row1": 30}}
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))
    for n in src.namelist():
        if n != "project.json": z.writestr(n, src.read(n))
