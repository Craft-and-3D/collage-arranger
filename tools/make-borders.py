#!/usr/bin/env python3
"""Writes a project with every border style and corner, and captions with a color behind them, from the photos in
fixtures/web-album.collage: make-borders.py OUT.collage. For trying the apps and for their pictures."""
import json, os, sys, zipfile
here = os.path.dirname(os.path.abspath(__file__))
src = zipfile.ZipFile(f"{here}/../fixtures/web-album.collage"); p = json.loads(src.read("project.json"))
photo = {i["name"]: i for i in p["items"] if i["type"] == "photo"}
def run(text, bold=False): return {"text": text, **({"bold": True} if bold else {})}
def block(kind, font, size, text, color="#333333", bold=False): return {"kind": kind, "font": font, "size": size, "align": "center", "dir": "auto", "color": color, "runs": [run(text, bold)]}
def text(fill, border, *blocks): return {"type": "text", "fit": "shrink", "fill": fill, **({"border": border} if border else {}), "blocks": list(blocks)}
def border(width, style, color, corner="square", radius=0): return {"width": width, "style": style, "color": color, "corner": corner, "radius": radius}
look = {"font": "noto-sans", "size": 9, "align": "center", "dir": "auto", "color": "#333333"}
def caption(name, words, **style): return {**photo[name], "caption": {"runs": [run(words)], "style": {**look, **style}} if style else words}
del p["layouts"]
p["layout"] = {"mode": "places", "places": "title-four"}
p["sheets"] = {"1": {"mode": "grid", "perPage": 24, "strips": 4}}
p["captions"] = {**look, "fill": "#dfeee6"}
p["dividers"] = {}
p["paper"].update(width=210, height=297, landscape=False, gap=4, margin=8, color="#ffffff")
p["items"] = [
    text("#fde8cf", border(1.5, "double", "#8a3b12", "scoop", 10), block("h1", "amatic-sc", 60, "Summer by the sea", "#8a3b12", True), block("p", "eb-garamond", 16, "Two weeks, three towns and one old car.")),
    caption("lake.jpg", "The lake"), caption("sea.jpg", "The sea, at last", fill="#1f4e5f", color="#ffffff"), caption("dunes.jpg", "The dunes on the last day, after a long walk up from the road"), caption("tulips.jpg", "Tulips", fill="")]
colors = {"solid": ("#fde8cf", "#8a3b12"), "dashed": ("#dfeee6", "#146450"), "dotted": ("#e6e4f5", "#4a3f8f"), "double": ("", "#333333")}
for corner in ["square", "round", "squircle", "bevel", "scoop", "notch"]:
    for style, (fill, color) in colors.items():
        p["items"].append(text(fill, border(1.2, style, color, corner, 7), block("h3", "rubik", 11, corner.capitalize(), color, True), block("p", "noto-sans", 8, style)))
names = {i["file"] for i in p["items"] if i["type"] == "photo"}
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))
    for n in src.namelist():
        if n in names: z.writestr(n, src.read(n))
