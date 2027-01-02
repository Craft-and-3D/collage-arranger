#!/usr/bin/env python3
"""Writes a sample with mixed Hebrew, Arabic and English in every direction and alignment: make-directions.py OUT.collage. For trying the apps and for their pictures."""
import json, sys, zipfile
LINES = [
    ["שילמנו ", {"text": "250 ש״ח (מחיר מלא)", "bold": True, "color": "#b3261e"}, " במסעדת Café Mar, וזהו!"],
    ["Fiat 500 היא מכונית ", {"text": "קטנה", "bold": True}, " (מאוד), לא?"],
    ["We said “שלום, ים!” to the sea (חיפה) on 14/8/2026."],
    ["פתוח 08:00-16:30, טל׳ 04-123-4567; 50% הנחה."],
    ["زرنا ", {"text": "Haifa (حيفا)", "italic": True}, " في 14/8، وكانت رائعة!"],
]
def block(kind, size, align, dir, color, runs):
    return {"kind": kind, "font": "noto-sans", "size": size, "align": align, "dir": dir, "color": color, "runs": [{"text": r} if isinstance(r, str) else r for r in runs]}
items = [{"type": "text", "fit": "shrink", "fill": "#eef4f0", "blocks":
          [block("h1", 20, align, dir, "#146450", [{"text": f"קיץ 2026! {dir} {align}", "bold": True}])] + [block("p", 13, align, dir, "#333333", runs) for runs in LINES]}
         for dir in ("auto", "ltr", "rtl") for align in ("left", "right")]
p = {"format": "collage", "version": 2, "layout": {"mode": "grid", "perPage": 6, "strips": 2}, "alternating": [], "sheets": {},
     "paper": {"width": 210, "height": 297, "landscape": False, "gap": 4, "margin": 8, "color": "#ffffff"},
     "captions": {"font": "noto-sans", "size": 9, "align": "center", "dir": "auto", "color": "#333333"}, "items": items, "dividers": {}}
with zipfile.ZipFile(sys.argv[1], "w") as z: z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))
