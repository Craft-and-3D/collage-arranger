#!/usr/bin/env python3
"""Puts the Mac app's pictures from a "docs pictures" run into site/assets/docs: mac-pictures.py RUN (needs gh).
The whole window goes in as it is, except where CROP names the part with the open panel."""
import base64, io, json, os, subprocess, sys
from PIL import Image
repo = "repos/Craft-and-3D/collage-arranger"; out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../site/assets/docs")
api = lambda path: subprocess.run(["gh", "api", f"{repo}/{path}"], check=True, capture_output=True).stdout.decode("utf-8", "replace")
job = json.loads(api(f"actions/runs/{sys.argv[1]}/jobs"))["jobs"][0]["id"]
CROP = {"mac-sheet": (210, 224, 750, 674), "mac-spacing": (370, 224, 910, 674)}  # in a window of 1024 × 674
os.makedirs(out, exist_ok=True)
for line in api(f"actions/jobs/{job}/logs").splitlines():
    at = line.find(" PICTURE mac-")
    if at < 0: continue
    name, data = line[at + 9:].split(" ", 1)
    im = Image.open(io.BytesIO(base64.b64decode(data)))
    if (box := CROP.get(name.rsplit("-", 1)[0])): im = im.crop(box)
    im.save(f"{sys.argv[2] if len(sys.argv) > 2 else out}/{name}.jpg", quality=86); print(name, im.size)
