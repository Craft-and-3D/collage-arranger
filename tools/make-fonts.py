#!/usr/bin/env python3
"""Makes the files in fonts/ and fonts.json from Google Fonts: regular and bold (and italic where the family has it), cut down to
Latin, Greek, Cyrillic and Hebrew. Families with a Reserved Font Name (Lato, Lora, Playfair Display, Raleway…) can't be cut down
under their own name, so they are not here. Heebo, Frank Ruhl Libre and Amatic SC are older files, left as they are.
Noto Sans starts every text and has a file for each script (SCRIPTS): what the other fonts lack comes from there.
Needs fontTools and a folder of downloads from github.com/google/fonts, ofl/<folder>/: make-fonts.py DOWNLOADS."""
import json, os, sys
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
# id, name, group, downloads folder, files' start, has italics, fixed axes
F = [("noto-sans", "Noto Sans", "sans", "notosans", "NotoSans", 1, {"wdth": 100}), ("open-sans", "Open Sans", "sans", "opensans", "OpenSans", 1, {"wdth": 100}), ("rubik", "Rubik", "sans", "rubik", "Rubik", 1, {}), ("heebo", "Heebo", "sans", None, "Heebo", 0, {}),
 ("roboto", "Roboto", "sans", "roboto", "Roboto", 1, {"wdth": 100}), ("inter", "Inter", "sans", "inter", "Inter", 1, {"opsz": 18}), ("montserrat", "Montserrat", "sans", "montserrat", "Montserrat", 1, {}),
 ("poppins", "Poppins", "sans", "poppins", "Poppins", 1, {}), ("nunito", "Nunito", "sans", "nunito", "Nunito", 1, {}), ("arimo", "Arimo", "sans", "arimo", "Arimo", 1, {}), ("oswald", "Oswald", "sans", "oswald", "Oswald", 0, {}),
 ("frank-ruhl-libre", "Frank Ruhl Libre", "serif", None, "FrankRuhlLibre", 0, {}), ("tinos", "Tinos", "serif", "tinos", "Tinos", 1, {}), ("eb-garamond", "EB Garamond", "serif", "ebgaramond", "EBGaramond", 1, {}),
 ("playfair", "Playfair", "serif", "playfair", "Playfair", 1, {"wdth": 100, "opsz": 24}), ("cousine", "Cousine", "mono", "cousine", "Cousine", 1, {}),
 ("amatic-sc", "Amatic SC", "hand", None, "AmaticSC", 0, {}), ("caveat", "Caveat", "hand", "caveat", "Caveat", 0, {})]
# Fonts that come with every Mac. `like` is what shows where they are missing.
MAC = [("helvetica-neue", "Helvetica Neue", "arimo"), ("arial", "Arial", "arimo"), ("avenir-next", "Avenir Next", "nunito"), ("futura", "Futura", "poppins"), ("gill-sans", "Gill Sans", "open-sans"), ("optima", "Optima", "open-sans"),
 ("times-new-roman", "Times New Roman", "tinos"), ("georgia", "Georgia", "tinos"), ("baskerville", "Baskerville", "eb-garamond"), ("palatino", "Palatino", "eb-garamond"), ("didot", "Didot", "playfair"),
 ("american-typewriter", "American Typewriter", "cousine"), ("courier-new", "Courier New", "cousine"), ("marker-felt", "Marker Felt", "caveat")]
KEEP = [*range(0x20, 0x7f), *range(0xa0, 0x250), *range(0x2b0, 0x300), *range(0x300, 0x370), *range(0x370, 0x400), *range(0x400, 0x530), *range(0x591, 0x5f5), *range(0x1e00, 0x1f00),
        *range(0x2010, 0x2028), *range(0x202f, 0x2060), *range(0x2070, 0x20c0), *range(0x2100, 0x2150), *range(0x2190, 0x2194), 0x2212, 0x2248, 0x2260, 0x2264, 0x2265, 0x25cf, 0x2022, *range(0xfb1d, 0xfb50)]
# Files with one script each, in the order they are tried: file's end, the characters it is for, what its letters need.
# "word": the letters of a word are shaped together; "cluster": a letter and its marks are. The others need nothing.
SCRIPTS = [("Hebrew", [(0x590, 0x5ff), (0xfb1d, 0xfb4f)], ""), ("Arabic", [(0x600, 0x6ff), (0x750, 0x77f), (0x870, 0x8ff), (0xfb50, 0xfdff), (0xfe70, 0xfefe)], "word"),
 ("Devanagari", [(0x900, 0x97f), (0xa8e0, 0xa8ff)], "word"), ("Bengali", [(0x980, 0x9ff)], "word"), ("Gurmukhi", [(0xa00, 0xa7f)], "word"), ("Gujarati", [(0xa80, 0xaff)], "word"), ("Oriya", [(0xb00, 0xb7f)], "word"),
 ("Tamil", [(0xb80, 0xbff)], "word"), ("Telugu", [(0xc00, 0xc7f)], "word"), ("Kannada", [(0xc80, 0xcff)], "word"), ("Malayalam", [(0xd00, 0xd7f)], "word"), ("Sinhala", [(0xd80, 0xdff)], "word"),
 ("Thai", [(0xe00, 0xe7f)], "cluster"), ("Lao", [(0xe80, 0xeff)], "cluster"), ("Myanmar", [(0x1000, 0x109f)], "cluster"), ("Khmer", [(0x1780, 0x17ff), (0x19e0, 0x19ff)], "cluster"),
 ("Armenian", [(0x530, 0x58f), (0xfb13, 0xfb17)], ""), ("Georgian", [(0x10a0, 0x10ff), (0x1c90, 0x1cbf), (0x2d00, 0x2d2f)], ""), ("Ethiopic", [(0x1200, 0x139f), (0x2d80, 0x2ddf)], "")]
WIDE = [(0x2e80, 0x2fdf), (0x3000, 0x33ff), (0x3400, 0x4dbf), (0x4e00, 0x9fff), (0xf900, 0xfaff), (0xfe30, 0xfe4f), (0xff00, 0xffef)]
def coded(codec, a, b):
    out = set()
    for x in range(a, b):
        for y in range(0x40, 0xff):
            try: s = bytes([x, y]).decode(codec)
            except UnicodeDecodeError: continue
            if len(s) == 1 and any(l <= ord(s) <= h for l, h in WIDE): out.add(ord(s))
    return out
KANA = {*range(0x3000, 0x3100), *range(0x31f0, 0x3200), *range(0xff00, 0xfff0)}
# The characters of each region's own standard.
EAST = {"SC": coded("gb2312", 0xa1, 0xf8) | {*range(0x3105, 0x3130)}, "TC": coded("big5", 0xa1, 0xfa) | {*range(0x3105, 0x3130)}, "JP": coded("cp932", 0x81, 0xfd) | KANA, "KR": {*range(0x3130, 0x3190), *range(0xac00, 0xd7a4)}}
def names(f, family, start, style):
    # One family name for the four of them, and a PostScript name that says which one this is.
    ps, bold, italic = f"{start}-{style}", "Bold" in style, "Italic" in style
    look = {"Regular": "Regular", "Bold": "Bold", "Italic": "Italic", "BoldItalic": "Bold Italic"}[style]
    for i, v in {1: family, 2: look, 3: ps, 4: f"{family} {look}", 6: ps}.items(): f["name"].setName(v, i, 3, 1, 0x409)
    f["name"].names = [n for n in f["name"].names if n.platformID == 3 and n.langID == 0x409]
    f["OS/2"].usWeightClass = 700 if bold else 400
    f["OS/2"].fsSelection = (f["OS/2"].fsSelection & ~0x61) | (0x20 if bold else 0) | (0x01 if italic else 0) | (0 if bold or italic else 0x40)
    f["head"].macStyle = (1 if bold else 0) | (2 if italic else 0)
def script(src, end, keep, features, out, weight):
    name = next(n for n in sorted(os.listdir(src)) if n.startswith("NotoSans") and n.endswith(".ttf"))
    f = TTFont(f"{src}/{name}"); axes = {a.axisTag for a in f["fvar"].axes}
    f = instantiateVariableFont(f, {"wght": weight, **({"wdth": 100} if "wdth" in axes else {})}, inplace=True)
    o = Options(); o.layout_features = features; o.hinting = False; o.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]; o.notdef_outline = True; o.drop_tables += ["vhea", "vmtx", "VORG", "BASE", "STAT"] + ([] if features else ["GSUB", "GPOS", "GDEF"])
    s = Subsetter(o); s.populate(unicodes=keep); s.subset(f)
    names(f, f"Noto Sans {end}", f"NotoSans{end}", "Bold" if weight == 700 else "Regular"); f.save(out)
def make(src, start, style, axes, out):
    bold, italic = "Bold" in style, "Italic" in style
    one = f"{src}/{start}-{style}.ttf"
    if os.path.exists(one): f = TTFont(one)
    else:
        name = next(n for n in sorted(os.listdir(src)) if n.startswith(start + ("-Italic[" if italic else "[")))
        f = TTFont(f"{src}/{name}"); f = instantiateVariableFont(f, {**axes, "wght": 700 if bold else 400}, inplace=True)
    o = Options(); o.layout_features = ["ccmp", "mark", "mkmk", "locl"]; o.hinting = False; o.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]; o.notdef_outline = True; o.recalc_bounds = True
    s = Subsetter(o); s.populate(unicodes=KEEP); s.subset(f)
    names(f, next(x for x in F if x[4] == start)[1], start, style)
    f.save(out)
OFL = open(f"{ROOT}/fonts/Heebo-OFL.txt").read().split("\n", 1)[1]
out = []
for id, name, group, folder, start, italics, axes in F:
    styles = ["Regular", "Bold"] + (["Italic", "BoldItalic"] if italics else [])
    if folder:
        src = f"{sys.argv[1]}/{folder}"
        for s in styles: make(src, start, s, axes, f"{ROOT}/fonts/{start}-{s}.ttf")
        notice = TTFont(f"{ROOT}/fonts/{start}-Regular.ttf")["name"].getDebugName(0)
        assert "eserved" not in notice, notice
        open(f"{ROOT}/fonts/{start}-OFL.txt", "w").write(f"{notice}\n{OFL}")
    out.append({"id": id, "name": name, "group": group, "file": start, "italics": bool(italics), "credit": open(f"{ROOT}/fonts/{start}-OFL.txt").readline().strip()})
# Where a font has no such character, it comes from this one of the same group.
FALLBACK = {"sans": "noto-sans", "serif": "tinos", "mono": "cousine", "hand": "amatic-sc"}
scripts = []
for end, ranges, shaping in [*SCRIPTS, *((e, None, "") for e in EAST)]:
    src = f"{sys.argv[1]}/notosans{end.lower()}"; keep = [c for a, b in ranges for c in range(a, b + 1)] if ranges else sorted(EAST[end])
    for w, s in (400, "Regular"), (700, "Bold"): script(src, end, [0x20, *([0x200c, 0x200d, 0x25cc] if shaping else []), *keep], ["*"] if shaping else ["ccmp", "mark", "mkmk", "locl"] if ranges else [], f"{ROOT}/fonts/NotoSans{end}-{s}.ttf", w)
    notice = open(f"{src}/OFL.txt").readline().strip()
    open(f"{ROOT}/fonts/NotoSans{end}-OFL.txt", "w").write(f"{notice}\n{OFL}")
    scripts.append({"id": "noto-sans-" + end.lower(), "name": f"Noto Sans {end}", "file": f"NotoSans{end}", "covers": [list(r) for r in ranges or ([(0x3130, 0x318f), (0xac00, 0xd7a3)] if end == "KR" else WIDE)], "shaping": shaping, "region": "" if ranges else end, "credit": notice})
# Common characters (the first half of Big5) that Simplified Chinese doesn't use: text with one of them, and no kana, is Traditional.
traditional = "".join(map(chr, sorted(c for c in coded("big5", 0xa4, 0xc7) - coded("gb2312", 0xb0, 0xf8) if 0x4e00 <= c <= 0x9fff)))
json.dump({"fallback": FALLBACK, "scripts": scripts, "traditional": traditional, "fonts": out, "mac": [{"id": "mac-" + i, "name": n, "like": l} for i, n, l in MAC]}, open(f"{ROOT}/fonts.json", "w"), indent=1, ensure_ascii=False)
