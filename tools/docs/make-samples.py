#!/usr/bin/env python3
"""Writes the two collages in the docs' pictures, Summer.collage and Album.collage, beside this file.

Their photos are drawings: site/assets/photos and photos/ here. They go in as JPEG, made with Chromium
(needs playwright, and Pillow): python3 tools/docs/make-samples.py"""
import io, json, os, subprocess, sys, tempfile, zipfile
from PIL import Image
here = os.path.dirname(os.path.abspath(__file__)); site = f"{here}/../../site/assets/photos"
svgs = {f[:-4]: f"{d}/{f}" for d in (site, f"{here}/photos") for f in sorted(os.listdir(d)) if f.endswith(".svg")}
JS = """const {chromium}=require('playwright'),fs=require('fs');(async()=>{const b=await chromium.launch(),p=await b.newPage();
for(const [n,f] of Object.entries(JSON.parse(process.argv[1]))){const s=fs.readFileSync(f,'utf8');const [w,h]=s.match(/viewBox="0 0 (\\d+) (\\d+)"/).slice(1).map(Number);
await p.setViewportSize({width:w,height:h});await p.setContent('<style>body{margin:0}svg{display:block}</style>'+s);await p.screenshot({path:process.argv[2]+'/'+n+'.png'});}await b.close()})()"""
tmp = tempfile.mkdtemp(); subprocess.run(["node", "-e", JS, json.dumps(svgs), tmp], check=True)
def jpeg(name):
    im = Image.open(f"{tmp}/{name}.png").convert("RGB"); im.thumbnail((1200, 1200), Image.LANCZOS)
    out = io.BytesIO(); im.save(out, "JPEG", quality=86, optimize=True); return out.getvalue()

def run(text, bold=False, italic=False, color=None): return {"text": text, **({"bold": True} if bold else {}), **({"italic": True} if italic else {}), **({"color": color} if color else {})}
def block(kind, font, size, *runs, align="center", color="#4a3a42"): return {"kind": kind, "font": font, "size": size, "align": align, "dir": "auto", "color": color, "runs": list(runs)}
def text(fill, *blocks): return {"type": "text", "fit": "shrink", "fill": fill, "blocks": list(blocks)}
def photo(name, caption=None, **crop): return {"type": "photo", "name": name + ".jpg", "zoom": 1, "x": .5, "y": .5, **crop, **({"caption": {"runs": caption}} if caption else {})}
def write(name, items, layout, paper={}, **more):
    p = {"format": "collage", "version": 2, "layout": layout, "alternating": [], "sheets": {}, "items": [],
         "paper": {"width": 210, "height": 297, "landscape": False, "gap": 3, "margin": 8, "color": "#ffffff", **paper},
         "captions": {"font": "caveat", "size": 24, "align": "center", "dir": "auto", "color": "#4a3a42"}, "dividers": {}, **more}
    with zipfile.ZipFile(f"{here}/{name}.collage", "w") as z:
        files = {}
        for i in items:
            if i["type"] == "photo":
                n = i["name"][:-4]
                if n not in files: files[n] = f"photos/{len(files) + 1:04}.jpg"; z.writestr(files[n], jpeg(n))
                i = {"type": "photo", "file": files[n], **{k: v for k, v in i.items() if k != "type"}}
            p["items"].append(i)
        z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))

title = text("#fbeee2", block("h1", "amatic-sc", 40, run("Summer by the sea", True), color="#8c2a63"),
             block("p", "eb-garamond", 15, run("Two weeks, three towns and one very old car.")))
write("Summer", [photo("dunes"), title, photo("arches"), photo("sea"), photo("fern"), photo("city"), photo("tulips"), photo("snow"), photo("lemons")],
      {"mode": "masonry", "perPage": 9, "strips": 0}, {"gap": 2, "margin": 6})

story = text("#fbeee2", block("h1", "amatic-sc", 104, run("Summer by the sea", True), color="#8c2a63"),
    block("p", "eb-garamond", 30, run("Two weeks, "), run("three", italic=True), run(" towns and one "), run("very", True, True, "#c0392b"), run(" old car.")),
    block("p", "eb-garamond", 30, run("We came home with forty-one shells, sand in everything and "), run("a boat we can’t park", italic=True), run(".")))
words = text("#e4efe9", block("h2", "noto-sans", 46, run("Summer", True), color="#146450"),
    block("p", "noto-sans", 28, run("صيف · Καλοκαίρι · קיץ")), block("p", "noto-sans", 28, run("夏 · 여름 · गर्मी · Лето")))
write("Album", [story,
    photo("lighthouse"), photo("beach"), photo("icecream"), photo("car"),
    photo("sea"), photo("shell"), photo("dunes"), photo("balloon"),
    photo("lunch", [run("Lunch, "), run("finally", True, color="#c0392b")]), photo("tent", [run("The last night, above the bay")]),
    photo("arches"), photo("fern"), photo("tulips"), photo("city"),
    words, photo("lemons"), photo("snow"), photo("lake")],
    {"mode": "grid", "perPage": 4, "strips": 2},
    alternating=[{"every": 2, "layout": {"mode": "places", "places": "large-three-below"}}],
    sheets={"0": {"mode": "places", "places": "one"}, "3": {"mode": "places", "places": "two-rows"}})
