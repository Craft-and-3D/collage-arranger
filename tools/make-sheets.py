#!/usr/bin/env python3
"""Writes fixtures/sheets.json and fixtures/projects.json from SPEC.md. Independent of both apps: never copy their output here.
Needs fontTools (pip install fonttools)."""
import json, math, os
from fontTools.ttLib import TTFont
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PLACES = {p["id"]: p["areas"] for p in json.load(open(f"{ROOT}/layouts.json"))}
MM = 25.4 / 72
fl = math.floor

# --- §2 ---
def capacity(l): return len({c for row in PLACES[l["places"]] for c in row.split()}) if l["mode"] == "places" else l["perPage"]
def layout_of(base, alternating, own, n):
    if str(n) in own: return own[str(n)]
    due = [(a["every"], i, a["layout"]) for i, a in enumerate(alternating) if (n+1) % a["every"] == 0]
    return max(due, key=lambda d: d[:2])[2] if due else base
def sheets(pick, n):
    out, at = [], 0
    while at < n or not out:
        l = pick(len(out))
        out.append([at, min(n, at + capacity(l))]); at += capacity(l)
    return out

# --- §3 ---
def tracks(size, n, gap, m, off, name):
    def run(o): return [(m + i*(size+gap) + (o.get(f"{name}{i}", 0) if i else 0), m + i*(size+gap) + size + (o.get(f"{name}{i+1}", 0) if i < n-1 else 0)) for i in range(n)]
    t = run(off)
    return t if all(b > a for a, b in t) else run({})
def uneven(sizes, gap, m, off, name):
    def run(o):
        out, c = [], m
        for i, s in enumerate(sizes):
            out.append((c + (o.get(f"{name}{i}", 0) if i else 0), c + s + (o.get(f"{name}{i+1}", 0) if i < len(sizes)-1 else 0))); c += s + gap
        return out
    t = run(off)
    return t if all(b > a for a, b in t) else run({})
def deal(a, k):
    lanes = [[] for _ in range(k)]
    for i in range(len(a)):
        sums = [sum(a[q] for q in s) for s in lanes]; lanes[sums.index(min(sums))].append(i)
    return lanes
def boxes(l, w, h, gap, m, rs, off):
    W, H, n = w - 2*m, h - 2*m, len(rs)
    if l["mode"] == "places":
        rows = [r.split() for r in PLACES[l["places"]]]; C, R = len(rows[0]), len(rows)
        g = min(gap, W/(2*C), H/(2*R))
        cs, rt = tracks((W-(C-1)*g)/C, C, g, m, off, "col"), tracks((H-(R-1)*g)/R, R, g, m, off, "row")
        out = []
        for i in range(n):
            at = [(y, x) for y in range(R) for x in range(C) if rows[y][x] == chr(97+i)]
            ys, xs = [p[0] for p in at], [p[1] for p in at]
            x, y = cs[min(xs)][0], rt[min(ys)][0]; out.append([x, y, cs[max(xs)][1]-x, rt[max(ys)][1]-y])
        return out
    if l["mode"] == "grid":
        c = min(n, l["strips"] or max(1, fl(math.sqrt(n*W/H)+0.5))); k = math.ceil(n/c)
        counts = [n//k + (i < n % k) for i in range(k)]
        g = min(gap, H/(2*k), W*k/(2*n)); g = min(g, W/(2*max(counts)))
        rt = tracks((H-(k-1)*g)/k, k, g, m, off, "band"); out = []
        for j, q in enumerate(counts):
            for a, b in tracks((W-(q-1)*g)/q, q, g, m, off, f"cell{j}-"): out.append([a, rt[j][0], b-a, rt[j][1]-rt[j][0]])
        return out
    if l["mode"] == "lanes":
        a = [1/r for r in rs]; best = None
        for k in ([min(n, l["strips"])] if l["strips"] else range(1, min(10, n)+1)):
            g = min(gap, W/(2*k)); lanes = deal(a, k); g = min(g, H/(2*max(map(len, lanes))))
            lw = min([(W-(k-1)*g)/k] + [(H-(len(s)-1)*g)/sum(a[i] for i in s) for s in lanes if s])
            if best is None or lw > best[0] + 1e-6: best = (lw, k, g, lanes)
        lw, k, g, lanes = best
        tall = max(sum(a[i] for i in s)*lw + (len(s)-1)*g for s in lanes)
        out = [None]*n
        for j, s in enumerate(lanes):
            y = m + (H-tall)/2
            for i in s: out[i] = [m + (W-k*lw-(k-1)*g)/2 + j*(lw+g), y, lw, a[i]*lw]; y += a[i]*lw + g
        return out
    raise ValueError(l)
def key(l, page, w, h, gap, m, rs):
    mode = "places:" + l["places"] if l["mode"] == "places" else l["mode"]
    return "|".join(map(str, [page, mode, capacity(l), l.get("strips", 0), *(fl(v*100+0.5) for v in (w, h, gap, m)), *(fl(r*10000+0.5) for r in rs)]))

# --- §5 ---
FILES = {"sans": "Heebo", "serif": "FrankRuhlLibre", "hand": "AmaticSC"}
fonts = {}
def em(font, bold, ch):
    f = fonts.setdefault((font, bold), TTFont(f"{ROOT}/fonts/{FILES[font]}-{'Bold' if bold else 'Regular'}.ttf"))
    g = f.getBestCmap().get(ord(ch))
    return f["hmtx"][g][0] / f["head"].unitsPerEm if g else 1
def breaks(text, font, bold, size, w):
    wide = lambda s: sum(em(font, bold, c) for c in s) * size * MM
    out = []
    for para in text.replace("\r\n", "\n").replace("\r", "\n").replace("\t", " ").split("\n"):
        line = ""
        for word in (x for x in para.split(" ") if x):
            if line and wide(line + " " + word) <= w + 0.001: line += " " + word; continue
            if line: out.append(line)
            while wide(word) > w + 0.001 and len(word) > 1:
                n = 1
                while n < len(word) and wide(word[:n+1]) <= w + 0.001: n += 1
                if n == len(word): break
                out.append(word[:n]); word = word[n:]
            line = word
        out.append(line)
    return out
def fit(text, font, bold, size, w, h):
    s = size
    while s >= 4:
        lines = breaks(text, font, bold, s, w)
        if len(lines)*1.3*s*MM <= h + 0.001: return s, lines
        s -= 0.5
    lines = breaks(text, font, bold, 4, w)
    return 4, lines[:max(1, fl((h + 0.001)/(1.3*4*MM)))]
def caption_boxes(bx, caps, rs, style, lanes):
    need = {i: 1.5 + 1.3*style["size"]*MM*len(breaks(c, style["font"], False, style["size"], bx[i][2])) for i, c in enumerate(caps) if c}
    out = []
    for i, (x, y, w, h) in enumerate(bx):
        if i not in need: out.append({"box": [x, y, w, h]}); continue
        mates = [need[j] for j in need if abs(bx[j][1]-y) <= 0.01 and abs(bx[j][3]-h) <= 0.01]
        c = min(max(mates), 0.4*h); ph = h - c; pw = ph*rs[i] if lanes else w
        s, lines = fit(caps[i], style["font"], False, style["size"], w, c - 1.5)
        out.append({"box": [x+(w-pw)/2, y, pw, ph], "caption": [x, y+ph+1.5, w, c-1.5], "size": s, "lines": lines})
    return out

r4 = lambda v: [r4(x) for x in v] if isinstance(v, list) else ({k: r4(x) for k, x in v.items()} if isinstance(v, dict) else round(v, 4) if isinstance(v, float) else v)
mix = [1.5, .6667, 1, 1.7778, .75, 1.3333, 1.5, .8, 1]
flow = lambda mode, per=9, strips=0: {"mode": mode, "perPage": per, "strips": strips}
pl = lambda i: {"mode": "places", "places": i}
cases = []
def case(name, l, rs, off={}, w=210, h=297, gap=2, m=6, page=0):
    cases.append({"name": name, "layout": l, "page": page, "width": w, "height": h, "gap": gap, "margin": m, "ratios": rs, "offsets": off,
                  "key": key(l, page, w, h, gap, m, rs), "boxes": r4(boxes(l, w, h, gap, m, rs, off))})
case("grid, nine, automatic", flow("grid"), mix)
case("grid, seven: full rows first", flow("grid"), mix[:7])
case("grid, one", flow("grid"), [1.5])
case("grid, five columns for three photos", flow("grid", 9, 5), mix[:3], w=297, h=210)
case("grid, moved dividers", flow("grid", 9, 3), mix, {"band1": -12, "cell1-2": 8})
case("grid, impossible row offsets ignored, others kept", flow("grid", 9, 3), mix, {"band1": 500, "cell0-1": 4})
case("grid, squeezed gap", flow("grid", 100, 10), [1]*100, w=50, h=50, gap=10, m=20)
case("lanes, nine, automatic", flow("lanes"), mix)
case("lanes, landscape", flow("lanes"), mix, w=297, h=210)
case("lanes, one tall photo", flow("lanes"), [.4])
case("lanes, one wide photo", flow("lanes"), [3])
case("lanes, four fixed", flow("lanes", 9, 4), mix, page=2)
case("lanes, squeezed gap", flow("lanes", 100, 2), [1]*60, w=50, h=50, gap=10, m=20)
for p in PLACES: case(f"places, {p}", pl(p), [1]*capacity(pl(p)))
case("places, fewer photos than places", pl("corner"), [1, 1.5, .7], w=297, h=210)
case("places, moved dividers", pl("pinwheel"), [1]*5, {"col1": 10, "row2": -15})
case("places, impossible columns ignored, rows kept", pl("pinwheel"), [1]*5, {"col1": 190, "row2": -15})
case("places, squeezed gap", pl("title-four"), [1]*5, w=50, h=50, gap=10, m=20)
alt = lambda every, l: {"every": every, "layout": l}
flows = [{"layout": L, "alternating": A, "sheets": S, "items": n, "ranges": (R := sheets(lambda i: layout_of(L, A, S, i), n)), "layouts": [layout_of(L, A, S, i) for i in range(len(R))]} for L, A, S, n in [
  (flow("masonry"), [], {}, 0), (flow("masonry"), [], {}, 9), (flow("masonry"), [], {}, 10),
  (flow("grid", 4), [alt(2, pl("one"))], {}, 12), (flow("grid", 4), [alt(3, pl("one")), alt(2, pl("two-rows"))], {}, 30), (flow("grid", 4), [alt(2, pl("two-rows")), alt(3, pl("one")), alt(3, pl("corner"))], {"5": flow("lanes", 7)}, 50),
  (pl("one"), [alt(2, pl("corner"))], {"1": pl("two-rows"), "7": pl("one")}, 20), (pl("one"), [alt(100, flow("grid", 5))], {}, 110), (pl("one"), [], {"0": flow("masonry", 5)}, 5)]]
long = "A quiet morning by the lake, before anyone else was awake.  We made coffee and watched the fog lift."
heb = "בוקר שקט ליד האגם, לפני שמישהו התעורר. הכנו קפה וצפינו בערפל"
texts = []
for t, f, b, s, w, h in [("Summer", "hand", True, 48, 90, 60), (long, "serif", False, 12, 60, 60), (long, "sans", True, 30, 60, 40), (heb, "sans", False, 14, 50, 60), (heb, "hand", True, 40, 50, 30),
  ("One\r\n\r\n  Two\tthree  \n", "sans", False, 20, 100, 100), ("Donaudampfschifffahrtsgesellschaft ja", "serif", True, 24, 40, 80), ("W", "sans", True, 200, 10, 10), (long, "sans", False, 6, 10, 5), ("Hi 😀 你好", "sans", False, 20, 22, 50), ("", "sans", False, 18, 50, 50)]:
    fs, lines = fit(t, f, b, s, w, h); texts.append({"text": t, "font": f, "bold": b, "size": s, "width": w, "height": h, "fitted": fs, "lines": lines})
caps = []
def cap(name, l, rs, cs, style, w=210, h=297):
    caps.append({"name": name, "layout": l, "width": w, "height": h, "gap": 2, "margin": 6, "ratios": rs, "captions": cs, "style": style, "items": r4(caption_boxes(boxes(l, w, h, 2, 6, rs, {}), cs, rs, style, l["mode"] == "lanes"))})
st = {"font": "sans", "size": 9}
cap("row mates line up", flow("grid", 9, 3), mix[:6], ["Short", long, "", "Alone in this row", "", ""], st)
cap("lanes stay whole", flow("lanes", 9, 2), mix[:4], ["The lake", "", long, "x"], {"font": "serif", "size": 11})
cap("a long caption takes at most 40%", pl("large-three-below"), [1]*4, ["", long*3, "b", "c"], {"font": "hand", "size": 36})
json.dump({"flow": flows, "layout": cases, "text": texts, "captions": caps}, open(f"{ROOT}/fixtures/sheets.json", "w"), indent=1, ensure_ascii=False)

# --- §7 ---
paper = {"width": 210, "height": 297, "landscape": False, "gap": 2, "margin": 6, "color": "#ffffff"}
style = {"font": "sans", "size": 9, "color": "#333333"}
photo = {"type": "photo", "file": "photos/0001.jpg", "name": "A.jpg", "zoom": 1, "x": .5, "y": .5}
text = {"type": "text", "text": "Hi", "font": "sans", "bold": False, "size": 18, "align": "center", "color": "#333333", "fill": ""}
v2 = {"format": "collage", "version": 2, "layout": flow("masonry"), "alternating": [alt(2, pl("one"))], "sheets": {"3": flow("grid", 4, 2)}, "paper": paper, "captions": style, "items": [{**photo, "caption": "x", "frame": 2}, text], "dividers": {"k": {"col1": 1, "row2": -2, "band1": 1, "cell0-1": 1}}}
v1 = {"format": "collage", "version": 1, "layout": flow("justified", 5, 2), "paper": paper, "photos": [{k: v for k, v in photo.items() if k != "type"}], "dividers": {"k": {"band1": 2}}}
no = lambda d, *ks: {k: v for k, v in d.items() if k not in ks}
plain = no(v2, "alternating", "sheets", "dividers")
def turns(layouts, own, n):
    """A file from before 1.1 was finished, and the settings it turns into."""
    k = len(layouts); was = sheets(lambda i: own.get(str(i), layouts[i % k]), n)
    now = {"layout": layouts[0], "alternating": [alt(k, layouts[-1])] if k > 1 else [], "sheets": {**{str(i): layouts[i % k] for i in range(len(was)) if 1 <= i % k <= k-2}, **own}}
    assert sheets(lambda i: layout_of(now["layout"], now["alternating"], now["sheets"], i), n) == was
    return {**no(v2, "layout", "alternating"), "layouts": layouts, "sheets": own, "items": [text]*n}, now
P = [("version 1", True, 1, v1), ("version 2", True, 2, v2), ("no alternating, sheets or dividers, unknown key", True, 2, {**plain, "extra": 1}),
 ("new settings at their defaults are written as version 1", True, 1, {**plain, "items": [photo]}),
 ("an alternating layout needs version 2", True, 2, {**plain, "items": [photo], "alternating": [alt(100, flow("masonry"))]}),
 ("grid needs version 2", True, 2, {**plain, "layout": flow("grid"), "items": [photo]}),
 ("an SVG needs version 2", True, 2, {**plain, "items": [{**photo, "file": "photos/0001.svg"}]}),
 ("caption style needs version 2", True, 2, {**plain, "items": [photo], "captions": {**style, "size": 10}})]
reads = {}
for name, args in [("one that took turns", ([pl("corner")], {}, 9)), ("two that took turns", ([pl("one"), flow("masonry")], {"3": flow("grid", 4, 2)}, 40)), ("four that took turns", ([pl("one"), pl("corner"), flow("grid", 4), pl("two-rows")], {"2": pl("one"), "9": flow("lanes", 2)}, 33))]:
    d, reads[name] = turns(*args); P.append((name, True, 2, d))
for name, o in [("version 3", {"version": 3}), ("unknown mode", {"layout": flow("spiral")}), ("unknown places", {"layout": pl("nope")}),
  ("every 1", {"alternating": [alt(1, pl("one"))]}), ("every 101", {"alternating": [alt(101, pl("one"))]}), ("every 2.5", {"alternating": [alt(2.5, pl("one"))]}), ("9 alternating", {"alternating": [alt(2, pl("one"))]*9}), ("alternating without a layout", {"alternating": [{"every": 2}]}), ("alternating not a list", {"alternating": {}}),
  ("perPage 0", {"layout": flow("grid", 0)}), ("strips 1.5", {"layout": flow("grid", 9, 1.5)}), ("sheet 500", {"sheets": {"500": pl("one")}}), ("sheet 01", {"sheets": {"01": pl("one")}}), ("sheet x", {"sheets": {"x": pl("one")}}),
  ("no captions style", {"captions": None}), ("caption size 99", {"captions": {**style, "size": 99}}), ("caption font", {"captions": {**style, "font": "Arial"}}),
  ("unknown type", {"items": [{**photo, "type": "video"}]}), ("long caption", {"items": [{**photo, "caption": "x"*301}]}), ("frame -1", {"items": [{**photo, "frame": -1}]}), ("outside path", {"items": [{**photo, "file": "../a.jpg"}]}),
  ("long text", {"items": [{**text, "text": "x"*5001}]}), ("text size 5", {"items": [{**text, "size": 5}]}), ("text color", {"items": [{**text, "color": "red"}]}), ("text align", {"items": [{**text, "align": "justify"}]}), ("no fill", {"items": [no(text, "fill")]}),
  ("501 items", {"items": [text]*501}), ("offset name", {"dividers": {"k": {"col": 1}}}), ("offset size", {"dividers": {"k": {"col1": 1001}}})]:
    P.append((name, False, 0, {**v2, **o}))
old = no(v2, "layout", "alternating")
for name, o in [("no layout", {}), ("no layouts", {"layouts": []}), ("13 layouts", {"layouts": [pl("one")]*13}), ("one of the layouts unknown", {"layouts": [pl("one"), flow("spiral")]})]: P.append((name, False, 0, {**old, **o}))
P.append(("version 1 with a new mode", False, 0, {**v1, "layout": flow("grid")}))
json.dump([{"name": n, "ok": ok, **({"writes": w} if ok else {}), **({"reads": reads[n]} if n in reads else {}), "project": p} for n, ok, w, p in P], open(f"{ROOT}/fixtures/projects.json", "w"), ensure_ascii=False)
print(len(cases), "layouts,", len(texts), "texts,", len(caps), "captions,", len(P), "projects")
