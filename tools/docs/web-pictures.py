#!/usr/bin/env python3
"""Puts what web-pictures.cjs wrote into site/assets/docs, as WebP at the size the docs show: web-pictures.py [FOLDER]"""
import os, sys
from PIL import Image
src = sys.argv[1] if len(sys.argv) > 1 else "/tmp/docs-web"; out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../site/assets/docs")
os.makedirs(out, exist_ok=True)
for f in sorted(os.listdir(src)):
    if not f.endswith(".png"): continue
    im = Image.open(f"{src}/{f}").convert("RGB"); im.thumbnail((520, 1000) if f.startswith("page-") else (1760, 1760), Image.LANCZOS)
    im.save(f"{out}/{f[:-4]}.webp", quality=86, method=6); print(f[:-4], im.size)
