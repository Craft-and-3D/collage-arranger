#!/usr/bin/env python3
"""Makes the files in fonts/ and fonts.json from Google Fonts: regular and bold (and italic where the family has it), cut down to
Latin, Greek, Cyrillic and Hebrew. Families with a Reserved Font Name (Lato, Lora, Playfair Display, Raleway…) can't be cut down
under their own name, so they are not here. Heebo, Frank Ruhl Libre and Amatic SC are older files, left as they are.
Needs fontTools and a folder of downloads from github.com/google/fonts, ofl/<folder>/: make-fonts.py DOWNLOADS."""
import json, os, sys
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
# id, name, group, downloads folder, files' start, has italics, fixed axes
F = [("open-sans", "Open Sans", "sans", "opensans", "OpenSans", 1, {"wdth": 100}), ("rubik", "Rubik", "sans", "rubik", "Rubik", 1, {}), ("heebo", "Heebo", "sans", None, "Heebo", 0, {}),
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
def make(src, start, style, axes, out):
    bold, italic = "Bold" in style, "Italic" in style
    one = f"{src}/{start}-{style}.ttf"
    if os.path.exists(one): f = TTFont(one)
    else:
        name = next(n for n in sorted(os.listdir(src)) if n.startswith(start + ("-Italic[" if italic else "[")))
        f = TTFont(f"{src}/{name}"); f = instantiateVariableFont(f, {**axes, "wght": 700 if bold else 400}, inplace=True)
    o = Options(); o.layout_features = ["ccmp", "mark", "mkmk", "locl"]; o.hinting = False; o.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]; o.notdef_outline = True; o.recalc_bounds = True
    s = Subsetter(o); s.populate(unicodes=KEEP); s.subset(f)
    family, ps = f["name"].getDebugName(1), f"{start}-{style}"
    # One family name for the four of them, and a PostScript name that says which one this is.
    names = next(x for x in F if x[4] == start)[1]
    look = {"Regular": "Regular", "Bold": "Bold", "Italic": "Italic", "BoldItalic": "Bold Italic"}[style]
    for i, v in {1: names, 2: look, 3: ps, 4: f"{names} {look}", 6: ps}.items(): f["name"].setName(v, i, 3, 1, 0x409)
    f["name"].names = [n for n in f["name"].names if n.platformID == 3 and n.langID == 0x409]
    f["OS/2"].usWeightClass = 700 if bold else 400
    f["OS/2"].fsSelection = (f["OS/2"].fsSelection & ~0x61) | (0x20 if bold else 0) | (0x01 if italic else 0) | (0 if bold or italic else 0x40)
    f["head"].macStyle = (1 if bold else 0) | (2 if italic else 0)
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
FALLBACK = {"sans": "open-sans", "serif": "tinos", "mono": "cousine", "hand": "amatic-sc"}
json.dump({"fallback": FALLBACK, "fonts": out, "mac": [{"id": "mac-" + i, "name": n, "like": l} for i, n, l in MAC]}, open(f"{ROOT}/fonts.json", "w"), indent=1, ensure_ascii=False)
