#!/usr/bin/env python3
"""Writes fixtures/sheets.json and fixtures/projects.json from SPEC.md. Independent of both apps: never copy their output here.
Needs fontTools and HarfBuzz (pip install fonttools uharfbuzz)."""
import json, math, os, unicodedata
import uharfbuzz as hb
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
J = json.load(open(f"{ROOT}/fonts.json")); FONTS = {f["id"]: f for f in J["fonts"]}
for m in J["mac"]: FONTS[m["id"]] = FONTS[m["like"]]
for s in J["scripts"]: FONTS[s["id"]] = {**s, "italics": False}
files, shapers = {}, {}
def file(font, bold, italic):
    f = FONTS[font]; italic = italic and f["italics"]
    return f["file"] + ("-BoldItalic" if bold and italic else "-Bold" if bold else "-Italic" if italic else "-Regular")
def face(font, bold, italic):
    name = file(font, bold, italic)
    if name not in files:
        t = TTFont(f"{ROOT}/fonts/{name}.ttf"); files[name] = (t.getBestCmap(), t["hmtx"], t["head"].unitsPerEm)
    return files[name]
def region(text):
    has = lambda a, b: any(a <= ord(c) <= b for c in text)
    return "JP" if has(0x3040, 0x30ff) else "KR" if has(0xac00, 0xd7a3) else "TC" if any(c in J["traditional"] for c in text) else "SC"
def source(font, bold, italic, ch, where):
    """The font a character comes from."""
    def order(s): return not s["region"] or s["region"] != where, ["", "SC", "TC", "JP", "KR"].index(s["region"])
    near = [s["id"] for s in sorted(J["scripts"], key=order) if any(a <= ord(ch) <= b for a, b in s["covers"])]
    return next((f for f in (font, J["fallback"][FONTS[font]["group"]], *near) if ord(ch) in face(f, bold, italic)[0]), None)
def shaped(font, bold, text):
    """What HarfBuzz makes of it, in ems."""
    name = file(font, bold, False)
    if name not in shapers: shapers[name] = hb.Font(hb.Face(hb.Blob.from_file_path(f"{ROOT}/fonts/{name}.ttf")))
    buf = hb.Buffer(); buf.add_str(text); buf.guess_segment_properties()
    hb.shape(shapers[name], buf, {"kern": False, "liga": False, "clig": False})
    return sum(p.x_advance for p in buf.glyph_positions) / shapers[name].face.upem
mark = lambda c: unicodedata.category(c)[0] == "M" or c in "\u200c\u200d"
def goes_on(a, b, after):
    """True when b is in the cluster of a, the character before it."""
    return mark(b) or after == "\u103a" or b in "\u0e33\u0eb3" or ord(a) in (0x94d, 0x9cd, 0xa4d, 0xacd, 0xb4d, 0xbcd, 0xc4d, 0xccd, 0xd4d, 0xdca, 0x1039, 0x17d2) or 0xe40 <= ord(a) <= 0xe44 or 0xec0 <= ord(a) <= 0xec4
wide = lambda c: any(a <= ord(c) <= b for a, b in [(0x2e80, 0x2fdf), (0x3000, 0x30ff), (0x3105, 0x312f), (0x31a0, 0x9fff), (0xf900, 0xfaff), (0xfe30, 0xfe4f), (0xff00, 0xffef)])
NO_START = "、。，．・：；？！）］｝〕〉》」』】〙〗〟ー々ゝゞヽヾぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ…‥,.:;!?)]}”’%ๆฯໆຯ၊။។៕"
NO_END = "（［｛〔〈《「『【〘〖〝([{“‘"
class Char:
    def __init__(s, c, font, bold, italic, where, before):
        s.c, s.look, s.goes_on = c, (bold, italic), False
        s.font = source(font, bold, italic, c, where)
        if c in "\u200c\u200d" and before and before.shaping: s.font = before.font
        s.shaping = FONTS[s.font].get("shaping", "") if s.font and unicodedata.category(c) != "Nd" else ""
        cmap, hmtx, units = face(s.font or font, bold, italic)
        s.w = hmtx[cmap[ord(c)]][0] / units if s.font and ord(c) in cmap else 1
def same_stretch(a, b): return a.shaping and a.shaping == b.shaping and a.font == b.font and a.look == b.look and (a.shaping == "word" or b.goes_on)
def ems(chars):
    out, i = 0, 0
    while i < len(chars):
        j = i + 1
        while j < len(chars) and same_stretch(chars[j-1], chars[j]): j += 1
        out += shaped(chars[i].font, chars[i].look[0], "".join(c.c for c in chars[i:j])) if chars[i].shaping else chars[i].w
        i = j
    return out
def parts(a, b):
    """True when a line can end between these two without a space."""
    if mark(b.c) or b.c in NO_START or a.c in NO_END: return False
    return wide(a.c) or wide(b.c) or a.shaping == b.shaping == "cluster" and not b.goes_on
strong_rtl = lambda c: 0x590 <= ord(c) <= 0x8ff or 0xfb1d <= ord(c) <= 0xfdff or 0xfe70 <= ord(c) <= 0xfeff
def breaks(b, size, w):
    """[(text, width, right to left)] of one block."""
    where, chars = region("".join(r["text"] for r in b["runs"])), []
    for r in b["runs"]:
        for c in r["text"].replace("\t", " "): chars.append(Char(c, b["font"], r.get("bold", False), r.get("italic", False), where, chars[-1] if chars else None))
    for a, c, n in zip(chars, chars[1:], [*chars[2:], None]): c.goes_on = goes_on(a.c, c.c, n and n.c)
    paras = [[]]
    for i, c in enumerate(chars):
        if c.c == "\r" and i + 1 < len(chars) and chars[i+1].c == "\n": continue
        if c.c in "\r\n": paras.append([])
        else: paras[-1].append(c)
    out = []; wide_ = lambda s: ems(s) * size * MM; put = lambda s, r: out.append(("".join(c.c for c in s), wide_(s), r))
    for para in paras:
        letters = [c.c for c in para if c.c.isalpha()]
        rtl = b["dir"] == "rtl" or b["dir"] == "auto" and bool(letters) and strong_rtl(letters[0])
        words, space = [], None      # (the first space before it, the word)
        for c in para:
            if c.c == " ": space = space or c; continue
            if not words or space or parts(words[-1][1][-1], c): words.append([space, []]); space = None
            words[-1][1].append(c)
        line, used = [], 0
        for sp, word in words:
            gap = wide_([sp]) if sp else 0
            if line and used + gap + wide_(word) <= w + 0.001: line = line + ([sp] if sp else []) + word; used += gap + wide_(word); continue
            if line: put(line, rtl)
            while wide_(word) > w + 0.001:
                # Where it can be broken: everywhere, but shaped letters only between clusters.
                ends = [n for n in range(1, len(word)) if not (same_stretch(word[n-1], word[n]) and word[n].goes_on)]
                if not ends: break
                fit = [n for n in ends if wide_(word[:n]) <= w + 0.001]
                n = ends[0]
                for e in ends[1:]:
                    if e not in fit: break
                    n = e
                put(word[:n], rtl); word = word[n:]
            line, used = word, wide_(word)
        put(line, rtl)
    return out
def setting(blocks, fit, w, h, top=False):
    """Every line that is drawn, from the top left of a w by h box."""
    big = max(b["size"] for b in blocks)
    def at(s):
        q = s / big; y, out = 0, []
        for i, b in enumerate(blocks):
            z = b["size"] * q * MM
            if i: y += 0.5 * z
            for text, width, rtl in breaks(b, b["size"] * q, w):
                out.append({"block": i, "text": text, "rtl": rtl, "x": (w - width) * {"left": 0, "center": .5, "right": 1}[b["align"]], "y": y + 0.65*z + 0.35*z, "w": width, "end": y + 1.3*z}); y += 1.3 * z
        return out
    s = big; lines = at(s)
    if fit == "shrink":
        while lines[-1]["end"] > h + 0.001 and s - 0.5 >= 4: s -= 0.5; lines = at(s)
    kept = []
    for l in lines:
        if kept and l["end"] > h + 0.001: break
        kept.append(l)
    down = 0 if top else (h - kept[-1]["end"]) / 2
    return {"scale": s / big, "cut": len(kept) < len(lines), "lines": [{k: v + down if k == "y" else v for k, v in l.items() if k != "end"} for l in kept]}
def caption_boxes(bx, caps, rs, shared, lanes):
    made = [c and {**shared, **({"fill": "", **c["style"]} if "style" in c else {}), "runs": c["runs"]} if not isinstance(c, str) else c and {**shared, "runs": [{"text": c}]} for c in caps]
    filled = [bool(b and b.get("fill")) for b in made]
    side = [min(1.5, b[2]/10) if on else 0 for b, on in zip(bx, filled)]
    need = {i: 1.5 + 1.5*filled[i] + 1.3*b["size"]*MM*len(breaks(b, b["size"], bx[i][2] - 2*side[i])) for i, b in enumerate(made) if b}
    out = []
    for i, (x, y, w, h) in enumerate(bx):
        if i not in need: out.append({"box": [x, y, w, h]}); continue
        mates = [need[j] for j in need if abs(bx[j][1]-y) <= 0.01 and abs(bx[j][3]-h) <= 0.01]
        c = min(max(mates), 0.4*h); ph = h - c; pw = ph*rs[i] if lanes else w
        q = side[i]; inner = [x+q, y+ph+1.5, w-2*q, max(0, c-1.5-1.5*filled[i])]
        out.append({"box": [x+(w-pw)/2, y, pw, ph], "caption": [x, y+ph, w, c] if filled[i] else inner, "inner": inner, "text": setting([made[i]], "shrink", inner[2], inner[3], True)})
    return out

# --- §5, borders ---
CORNERS = {"square": (0, 0), "round": (.5, 1-2**-.5), "squircle": (.5, 1-2**-.25), "bevel": (.4, .5), "scoop": (.25, 2**-.5), "notch": (.25, 1)}
def outline(w, h, corner, R, d, N=4000):
    """Points of the outline d inside the box's, clockwise from the start of the top side."""
    most, c = CORNERS[corner]
    if not R: return [(d, d), (w-d, d), (w-d, h-d), (d, h-d)]
    if corner in ("scoop", "notch"):
        q = R + d
        if corner == "notch": one = [(d, q), (q, q), (q, d)]
        else:
            a = math.asin(d/q); one = [(q*math.cos(t), q*math.sin(t)) for t in (math.pi/2-a + (2*a-math.pi/2)*i/N for i in range(N+1))]
    else:
        q = R - d*(1-2**-.5)/c
        if q <= 0: return outline(w, h, "square", 0, d)
        n = {"round": 2, "squircle": 4, "bevel": 1}[corner]
        one = [(d+q-q*math.cos(t)**(2/n), d+q-q*math.sin(t)**(2/n)) for t in (math.pi/2*i/N for i in range(N+1))]
        one[-1] = (d+q, d)
    return [(w-x, y) for x, y in reversed(one)] + [(w-x, h-y) for x, y in one] + [(x, h-y) for x, y in reversed(one)] + one
def area(p): return abs(sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(p, p[1:]+p[:1])))/2
def around(p): return sum(math.dist(a, b) for a, b in zip(p, p[1:]+p[:1]))
def border_case(w, h, width, style, corner, radius):
    s = min(w, h); b, R = min(width, s/10), min(radius, s*CORNERS[corner][0])
    pad = b + max(R*CORNERS[corner][1], min(3, w/10, h/10))
    insets = {"solid": [0, b], "double": [0, b/3, 2*b/3, b]}.get(style, [0, b/2]); steps = []
    if b and style in ("dashed", "dotted"):
        if R: L = around(outline(w, h, corner, R, b/2)); steps = [L / fl(L/(3*b if style == "dashed" else 2*b) + .5)]
        else:
            for L in (w, h):
                n = fl((L+b)/(3*b) + .5) if style == "dashed" else fl((L-b)/(2*b) + .5)
                steps.append(2*b + (L-2*b*n)/(n-1) if style == "dashed" else (L-b)/n)
    return {"width": w, "height": h, "border": {"width": width, "style": style, "color": "#333333", "corner": corner, "radius": radius}, "line": b, "radius": R, "inner": [pad, pad, w-2*pad, h-2*pad],
            "areas": [[d, area(outline(w, h, corner, R, d))] for d in (insets if b else [0])], "steps": steps}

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
block = lambda runs, font="noto-sans", size=18, align="center", dir="auto", kind="p", color="#333333": {"kind": kind, "font": font, "size": size, "align": align, "dir": dir, "color": color, "runs": [{"text": runs}] if isinstance(runs, str) else runs}
B, I = {"bold": True}, {"italic": True}
texts = []
def words(name, blocks, w, h, fit="shrink"): texts.append({"name": name, "blocks": blocks, "fit": fit, "width": w, "height": h, **r4(setting(blocks, fit, w, h))})
words("one word", [block([{"text": "Summer", **B}], "amatic-sc", 48)], 90, 60)
words("a paragraph", [block(long, "frank-ruhl-libre", 12, "left")], 60, 60)
words("shrinks", [block([{"text": long, **B}], "heebo", 30)], 60, 40)
words("cut instead", [block([{"text": long, **B}], "heebo", 30)], 60, 40, "cut")
words("Hebrew", [block(heb, "heebo", 14)], 50, 60)
words("Hebrew, shrinks", [block([{"text": heb, **B}], "amatic-sc", 40, "right")], 50, 30)
words("line ends, tabs and runs of spaces", [block("One\r\n\r\n  Two\tthree  \n", size=20)], 100, 100)
words("a word wider than the box", [block([{"text": "Donaudampfschifffahrtsgesellschaft ja", **B}], "tinos", 24)], 40, 80)
words("a letter wider than the box", [block([{"text": "W", **B}], "inter", 200)], 10, 10)
words("too much for the smallest size", [block(long, "poppins", 6)], 10, 5)
words("characters no font has", [block("Hi 😀 你好", size=20)], 22, 50)
ar, fa, hi = "صباح هادئ عند البحيرة، قبل أن يستيقظ أحد. التقطنا 24 صورة", "می‌خواهم به خانه بروم", "झील के किनारे एक शांत सुबह, सबके जागने से पहले। क्षत्रिय"
ja, zh, tw, ko = "湖のそばの静かな朝。「コーヒー」をいれて、霧が晴れるのを見ていました。2026年の夏", "湖边安静的早晨，我们煮了咖啡，看着雾慢慢散去（真美）。Summer 2026", "湖邊安靜的早晨，我們煮了咖啡，看著霧慢慢散去。", "호숫가의 조용한 아침, 커피를 끓이고 안개가 걷히는 것을 보았다"
for n, s in [("Arabic", ar), ("Persian", fa), ("Hindi", hi), ("Japanese", ja), ("Simplified Chinese", zh), ("Traditional Chinese", tw), ("Korean", ko), ("Thai", "เช้าอันเงียบสงบริมทะเลสาบ ก่อนที่ใครจะตื่นนอน น้ำใส"),
             ("Bengali", "হ্রদের ধারে শান্ত সকাল, কফি আর কুয়াশা"), ("Tamil", "ஏரிக்கரையில் அமைதியான காலை, கொஞ்சம் காபி"), ("Telugu", "సరస్సు దగ్గర ప్రశాంతమైన ఉదయం"), ("Kannada", "ಸರೋವರದ ಬಳಿ ಶಾಂತ ಬೆಳಿಗ್ಗೆ"), ("Malayalam", "തടാകക്കരയിലെ ശാന്തമായ പ്രഭാതം"),
             ("Gujarati", "તળાવ કિનારે શાંત સવાર"), ("Gurmukhi", "ਝੀਲ ਦੇ ਕੰਢੇ ਸ਼ਾਂਤ ਸਵੇਰ"), ("Odia", "ହ୍ରଦ କୂଳରେ ଶାନ୍ତ ସକାଳ"), ("Sinhala", "වැව අසල සන්සුන් උදෑසනක්"), ("Lao", "ຕອນເຊົ້າທີ່ງຽບສະຫງົບຢູ່ແຄມທະເລສາບ"), ("Khmer", "ព្រឹកដ៏ស្ងប់ស្ងាត់នៅក្បែរបឹង"), ("Burmese", "ကန်ဘေးက တိတ်ဆိတ်တဲ့ မနက်ခင်း"),
             ("Armenian, Georgian and Amharic", "Հանգիստ առավոտ მშვიდი დილა ጸጥ ያለ ጠዋት")]: words(n, [block([{"text": s[:len(s)//2]}, {"text": s[len(s)//2:], "color": "#c03020"}] if n == "Japanese" else s, size=16)], 50, 80)
words("Arabic in a serif, bold, with English", [block([{"text": "رحلتنا", **B}, {"text": " (Haifa) في 2026 و ٢٠٢٧"}], "eb-garamond", 18, "right")], 60, 40)
words("joined words wider than the box", [block("فسيكفيكهمالله", size=40), block("राष्ट्रीयकरणक्षत्रिय", size=40)], 40, 200)
words("a short text shows its region", [block("直"), block("直す"), block("直們"), block("直 한")], 60, 60)
words("nothing", [block([])], 50, 50)
words("styles inside a paragraph", [block([{"text": "A "}, {"text": "quiet mor", **B}, {"text": "ning, ", **I, "color": "#c03020"}, {"text": "before", **B, **I}, {"text": " anyone else was awake."}], "roboto", 16, "left")], 50, 60)
words("italic where the font has none", [block([{"text": "Slanted", **I}, {"text": " and bold", **I, **B}], "oswald", 20)], 60, 30)
words("letters from the fallback font", [block([{"text": "Haifa, חיפה, Χάιφα", **B}], "poppins", 20), block("Haifa חיפה", "playfair", 14), block("Haifa חיפה", "caveat", 14)], 60, 60)
words("directions", [block("Trip to חיפה", dir="rtl", align="right", size=14), block("חיפה and back", dir="ltr", align="left", size=14), block("2026 חיפה\nHaifa 2026", size=14)], 80, 60)
page = [block([{"text": "Our summer", **B}], "playfair", 36, kind="h1"), block([{"text": "By the lake", **B}], "playfair", 24, "left", kind="h2"), block([{"text": "Day one. ", **B}, {"text": long}], "eb-garamond", 12, "left"), block(heb, "frank-ruhl-libre", 12, "right")]
words("headings and paragraphs", page, 120, 120)
words("headings and paragraphs, shrink together", page, 70, 50)
words("headings and paragraphs, cut", page, 70, 50, "cut")
words("a Mac font is set in the one like it", [block("Georgia", "mac-georgia", 20)], 60, 30)
caps = []
def cap(name, l, rs, cs, style, w=210, h=297):
    caps.append({"name": name, "layout": l, "width": w, "height": h, "gap": 2, "margin": 6, "ratios": rs, "captions": cs, "style": style, "items": r4(caption_boxes(boxes(l, w, h, 2, 6, rs, {}), cs, rs, style, l["mode"] == "lanes"))})
look = lambda font="noto-sans", size=9, align="center", dir="auto", color="#333333": {"font": font, "size": size, "align": align, "dir": dir, "color": color}
st = look()
cap("row mates line up", flow("grid", 9, 3), mix[:6], ["Short", long, "", "Alone in this row", "", ""], st)
cap("lanes stay whole", flow("lanes", 9, 2), mix[:4], ["The lake", "", long, "x"], look("frank-ruhl-libre", 11))
cap("a long caption takes at most 40%", pl("large-three-below"), [1]*4, ["", long*3, "b", "c"], look("amatic-sc", 36))
cap("captions of their own", flow("grid", 9, 2), mix[:4], [{"runs": [{"text": "The "}, {"text": "lake", "bold": True, "color": "#1060a0"}]}, {"runs": [{"text": heb}], "style": look("rubik", 14, "right", "rtl")}, "Two\nlines", {"runs": [{"text": long, "italic": True}], "style": look("tinos", 7, "left")}], st)
green = {"fill": "#dfeee6"}
cap("a color behind all captions", flow("grid", 9, 3), mix[:6], ["Short", long, "", "Alone", {"runs": [{"text": long}], "style": look("rubik", 7)}, "x"], {**st, **green})
cap("a color behind one caption", flow("grid", 9, 2), mix[:4], ["Short", {"runs": [{"text": long}], "style": {**st, **green}}, "", ""], st)
cap("a color behind captions in lanes", flow("lanes", 9, 2), mix[:4], ["The lake", "", long, "x"], {**st, **green})
cap("a color behind captions in narrow places", flow("grid", 10, 10), [1]*10, ["Lake"]*10, {**st, **green}, w=100)
borders = [border_case(w, h, b, style, corner, R) for w, h, b, R in [(80, 50, 1, 6), (50, 120, 2.5, 100), (60, 40, 0, 8), (20, 12, 10, 1), (90, 60, .3, 0)] for style in ("solid", "dashed", "dotted", "double") for corner in CORNERS]
json.dump({"flow": flows, "layout": cases, "text": texts, "captions": caps, "borders": r4(borders)}, open(f"{ROOT}/fixtures/sheets.json", "w"), indent=1, ensure_ascii=False)

# --- §7 ---
paper = {"width": 210, "height": 297, "landscape": False, "gap": 2, "margin": 6, "color": "#ffffff"}
style = look()
photo = {"type": "photo", "file": "photos/0001.jpg", "name": "A.jpg", "zoom": 1, "x": .5, "y": .5}
text = {"type": "text", "fit": "shrink", "fill": "", "blocks": [block("Hi")]}
old_style = {"font": "serif", "size": 9, "color": "#333333"}
old_text = {"type": "text", "text": "Hi\nyou", "font": "hand", "bold": True, "size": 18, "align": "left", "color": "#333333", "fill": "#ffffff"}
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
edge = {"width": 1, "style": "solid", "color": "#333333", "corner": "round", "radius": 4}
P += [("a border", True, 2, {**plain, "items": [{**text, "fill": "#fde8cf", "border": edge}]}), ("a border that only shapes the corners", True, 2, {**plain, "items": [{**text, "border": {"width": 0, "style": "double", "color": "#ABCDEF", "corner": "notch", "radius": 100}}]}),
 ("a caption color needs version 2", True, 2, {**plain, "items": [photo], "captions": {**style, "fill": "#dfeee6"}}), ("a caption of its own with a color", True, 2, {**plain, "items": [{**photo, "caption": {"runs": [{"text": "x"}], "style": {**style, "fill": "#DFEEE6"}}}]})]
reads = {"a border": {"items": [{**text, "fill": "#fde8cf", "border": edge}], "captions": style}, "a caption color needs version 2": {"captions": {**style, "fill": "#dfeee6"}, "items": [photo]}}
for name, args in [("one that took turns", ([pl("corner")], {}, 9)), ("two that took turns", ([pl("one"), flow("masonry")], {"3": flow("grid", 4, 2)}, 40)), ("four that took turns", ([pl("one"), pl("corner"), flow("grid", 4), pl("two-rows")], {"2": pl("one"), "9": flow("lanes", 2)}, 33))]:
    d, reads[name] = turns(*args); P.append((name, True, 2, d))
P += [("text from before 1.1 was finished", True, 2, {**plain, "captions": old_style, "items": [old_text, {**photo, "caption": "x"}]}), ("a caption with styles and a look of its own", True, 2, {**plain, "items": [{**photo, "caption": {"runs": [{"text": "a", "bold": True, "italic": True, "color": "#ff0000"}, {"text": "b"}], "style": look("mac-georgia", 12, "left", "rtl")}}]}), ("headings", True, 2, {**plain, "items": [{**text, "fit": "cut", "blocks": page}]})]
reads["text from before 1.1 was finished"] = {"captions": {**look("frank-ruhl-libre")}, "items": [{"type": "text", "fit": "shrink", "fill": "#ffffff", "blocks": [block([{"text": "Hi\nyou", "bold": True}], "amatic-sc", 18, "left")]}, {**photo, "caption": "x"}]}
for name, o in [("version 3", {"version": 3}), ("unknown mode", {"layout": flow("spiral")}), ("unknown places", {"layout": pl("nope")}),
  ("every 1", {"alternating": [alt(1, pl("one"))]}), ("every 101", {"alternating": [alt(101, pl("one"))]}), ("every 2.5", {"alternating": [alt(2.5, pl("one"))]}), ("9 alternating", {"alternating": [alt(2, pl("one"))]*9}), ("alternating without a layout", {"alternating": [{"every": 2}]}), ("alternating not a list", {"alternating": {}}),
  ("perPage 0", {"layout": flow("grid", 0)}), ("strips 1.5", {"layout": flow("grid", 9, 1.5)}), ("sheet 500", {"sheets": {"500": pl("one")}}), ("sheet 01", {"sheets": {"01": pl("one")}}), ("sheet x", {"sheets": {"x": pl("one")}}),
  ("no captions style", {"captions": None}), ("caption size 99", {"captions": {**style, "size": 99}}), ("caption font", {"captions": {**style, "font": "Arial"}}),
  ("unknown type", {"items": [{**photo, "type": "video"}]}), ("long caption", {"items": [{**photo, "caption": "x"*1001}]}), ("frame -1", {"items": [{**photo, "frame": -1}]}), ("outside path", {"items": [{**photo, "file": "../a.jpg"}]}),
  ("caption of its own, half a style", {"items": [{**photo, "caption": {"runs": [{"text": "x"}], "style": {"font": "inter"}}}]}), ("caption direction", {"captions": {**style, "dir": "up"}}), ("caption without runs", {"items": [{**photo, "caption": {"style": style}}]}),
  *[(n, {"items": [{**text, **o}]}) for n, o in [("no blocks", {"blocks": []}), ("51 blocks", {"blocks": [block("x")]*51}), ("fit", {"fit": "stretch"}), ("no fill", {"fill": None})]],
  *[(n, {"items": [{**text, "blocks": [block("x"), {**block("x"), **o}]}]}) for n, o in [("long text", {"runs": [{"text": "x"*2500}, {"text": "x"*2500}]}), ("201 runs", {"runs": [{"text": "x"}]*201}), ("text size 5", {"size": 5}), ("text color", {"color": "red"}), ("text align", {"align": "justify"}), ("text kind", {"kind": "h4"}), ("text font", {"font": "sans"}), ("run color", {"runs": [{"text": "x", "color": "red"}]}), ("bold 1", {"runs": [{"text": "x", "bold": 1}]}), ("run without text", {"runs": [{}]})]],
  *[(f"border {n}", {"items": [{**text, "border": {**edge, **o}}]}) for n, o in [("width 11", {"width": 11}), ("width -1", {"width": -1}), ("style", {"style": "groove"}), ("color", {"color": "red"}), ("corner", {"corner": "superellipse(2)"}), ("radius 101", {"radius": 101}), ("without a radius", {"radius": None})]],
  ("border as text", {"items": [{**text, "border": "1mm solid"}]}), ("caption fill", {"captions": {**style, "fill": "red"}}), ("caption fill of its own", {"items": [{**photo, "caption": {"runs": [{"text": "x"}], "style": {**style, "fill": "red"}}}]}),
  ("501 items", {"items": [text]*501}), ("offset name", {"dividers": {"k": {"col": 1}}}), ("offset size", {"dividers": {"k": {"col1": 1001}}})]:
    P.append((name, False, 0, {**v2, **{k: v for k, v in o.items()}}))
old = no(v2, "layout", "alternating")
for name, o in [("no layout", {}), ("no layouts", {"layouts": []}), ("13 layouts", {"layouts": [pl("one")]*13}), ("one of the layouts unknown", {"layouts": [pl("one"), flow("spiral")]})]: P.append((name, False, 0, {**old, **o}))
P.append(("version 1 with a new mode", False, 0, {**v1, "layout": flow("grid")}))
json.dump([{"name": n, "ok": ok, **({"writes": w} if ok else {}), **({"reads": reads[n]} if n in reads else {}), "project": p} for n, ok, w, p in P], open(f"{ROOT}/fixtures/projects.json", "w"), ensure_ascii=False)
print(len(cases), "layouts,", len(texts), "texts,", len(caps), "captions,", len(borders), "borders,", len(P), "projects")
