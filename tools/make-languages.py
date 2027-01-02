#!/usr/bin/env python3
"""Writes a sample with text in many scripts: make-languages.py OUT.collage. For trying the apps and for their pictures."""
import json, sys, zipfile
def block(size, *runs, kind="p", color="#333333", font="noto-sans"):
    return {"kind": kind, "font": font, "size": size, "align": "center", "dir": "auto", "color": color, "runs": [{"text": r} if isinstance(r, str) else r for r in runs]}
B = lambda t, c=None: {"text": t, "bold": True, **({"color": c} if c else {})}
def text(fill, *blocks): return {"type": "text", "fit": "shrink", "fill": fill, "blocks": list(blocks)}
items = [
 text("#fde8cf", block(30, B("صيف عند البحر"), kind="h1", color="#8a3b12"), block(14, "أسبوعان، ثلاث مدن وسيارة قديمة ", B("جدًا", "#b3261e"), " في صيف 2026."), block(14, "تابستان کنار دریا، می‌خواهیم برگردیم")),
 text("#dcebe4", block(30, B("海辺の夏"), kind="h1", color="#146450"), block(14, "二週間、三つの町、そして「とても」古い車。写真はみんなで撮りました。")),
 text("#e6e3f4", block(30, B("海边的夏天"), kind="h1", color="#3c3280"), block(14, "两个星期，三座城市，还有一辆非常旧的车。"), block(14, "兩個星期，三座城市，還有一輛非常舊的車。")),
 text("#f6dfe0", block(30, B("समुद्र किनारे गर्मियाँ"), kind="h1", color="#8c1d2f"), block(14, "दो हफ़्ते, तीन शहर और एक ", B("बहुत", "#1b5fa8"), " पुरानी गाड़ी।"), block(14, "கடலோரக் கோடை · সমুদ্রের ধারে গ্রীষ্ম")),
 text("#e3eef7", block(30, B("바닷가의 여름"), kind="h1", color="#1b4a7a"), block(14, "두 주, 세 도시, 그리고 아주 오래된 차 한 대.")),
 text("#eef0d8", block(30, B("ฤดูร้อนริมทะเล"), kind="h1", color="#56611a"), block(14, "สองสัปดาห์ สามเมือง กับรถเก่ามากหนึ่งคัน"), block(14, "קיץ בים · Лето у моря · Καλοκαίρι στη θάλασσα"), block(14, "შავი ზღვა · Ծով · ባሕር")),
]
p = {"format": "collage", "version": 2, "layout": {"mode": "grid", "perPage": 6, "strips": 2}, "alternating": [], "sheets": {},
     "paper": {"width": 210, "height": 297, "landscape": False, "gap": 4, "margin": 8, "color": "#ffffff"},
     "captions": {"font": "noto-sans", "size": 9, "align": "center", "dir": "auto", "color": "#333333"}, "items": items, "dividers": {}}
with zipfile.ZipFile(sys.argv[1], "w") as z: z.writestr("project.json", json.dumps(p, ensure_ascii=False, indent=1))
