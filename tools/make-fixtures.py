#!/usr/bin/env python3
"""Writes fixtures/layout.json from SPEC.md §3-4. Independent of both apps: never copy their output here."""
import json, math, os
def fl(v, m): return math.floor(v*m+0.5)
def place(sizes, start, gap, off):
    def run(o):
        out, c = [], start
        for i, s in enumerate(sizes):
            a = c + o.get(i, 0); b = c + s + o.get(i+1, 0); out.append((a, b-a)); c += s + gap
        return out
    r = run(off)
    return r if all(s > 0 for _, s in r) else run({})
def layout(c, page):
    just = c["mode"] == "justified"; w, h = c["width"], c["height"]
    if c["landscape"]: w, h = h, w
    m = c["margin"]; rs = c["ratios"][page*c["perPage"]:(page+1)*c["perPage"]]
    if not rs: return []
    LW, LH = ((h, w) if just else (w, h)); W, H = LW-2*m, LH-2*m
    a = [r if just else 1/r for r in rs]
    k = min(len(rs), c["strips"] or max(1, math.floor(math.sqrt(W/H*sum(a))+0.5)))
    gap = min(c["gap"], W/(2*k), H*k/(2*len(rs)))
    strips = [[] for _ in range(k)]
    for i in range(len(rs)):
        tot = [sum(a[q] for q in s) for s in strips]; strips[tot.index(min(tot))].append(i)
    gap = min(gap, H/(2*max(map(len, strips))))
    off = c.get("offsets", {})
    pick = lambda p: {int(q[len(p):]): v for q, v in off.items() if q.startswith(p)}
    bands = place([(W-(k-1)*gap)/k]*k, m, gap, pick("band")); boxes = {}
    for j, s in enumerate(strips):
        t = sum(a[i] for i in s)
        for i, (y, l) in zip(s, place([(H-(len(s)-1)*gap)*a[i]/t for i in s], m, gap, pick(f"cell{j}-"))):
            x, b = bands[j]; boxes[i] = [y, x, l, b] if just else [x, y, b, l]
    return [[round(v, 4) for v in boxes[i]] for i in range(len(rs))]
def key(c, p):
    w, h = c["width"], c["height"]
    if c["landscape"]: w, h = h, w
    rs = c["ratios"][p*c["perPage"]:(p+1)*c["perPage"]]
    return "|".join(map(str, [p, c["mode"], c["perPage"], c["strips"], *(fl(v,100) for v in (w,h,c["gap"],c["margin"])), *(fl(r,10000) for r in rs)]))
B = dict(mode="masonry", perPage=9, strips=0, width=210, height=297, landscape=False, gap=2, margin=6)
mix = [1.5, .6667, 1, 1.7778, .75, 1.3333, 1.5, .8, 1]
cases = [("one photo", {"ratios":[1.5]}, 0), ("nine mixed, automatic columns", {"ratios":mix}, 0),
 ("nine mixed, rows, landscape", {"ratios":mix,"mode":"justified","landscape":True}, 0),
 ("four fixed columns, second page", {"ratios":mix+mix[:6],"strips":4}, 1),
 ("more strips than photos", {"ratios":[1,1],"strips":10,"gap":10}, 0),
 ("gap squeezed on tiny paper", {"ratios":[1]*100,"perPage":100,"strips":10,"gap":10,"margin":20,"width":50,"height":50}, 0),
 ("tie goes to the first strip", {"ratios":[1]*5,"strips":2}, 0),
 ("moved dividers", {"ratios":mix,"strips":3,"offsets":{"band1":12.5,"cell0-1":-9,"cell2-1":7}}, 0),
 ("moved dividers, rows", {"ratios":mix,"strips":3,"mode":"justified","offsets":{"band2":-20,"cell1-1":15}}, 0),
 ("impossible strip offsets ignored, photo offsets kept", {"ratios":mix,"strips":3,"offsets":{"band1":900,"cell0-1":5}}, 0)]
out = []
for name, o, page in cases:
    c = {**B, **o}; out.append({"name": name, "page": page, "input": c, "key": key(c, page), "boxes": layout(c, page)})
def frame(w,h,r,z,x,y):
    W = max(w,h*r)*z; H = W/r; return [round(v,4) for v in ((w-W)*x,(h-H)*y,W,H)]
crops = [{"input":i,"frame":frame(*i)} for i in ([60,40,1.5,1,.5,.5],[60,40,.6667,1,.5,0],[30,90,1.7778,2.5,.2,.8])]
p = os.path.join(os.path.dirname(__file__), "..", "fixtures", "layout.json")
json.dump({"layout": out, "crop": crops}, open(p, "w"), indent=1); print(len(out), "cases")
