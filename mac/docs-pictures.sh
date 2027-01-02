#!/bin/zsh
# The Mac app's pictures for the docs (site/docs.html), light and dark: ./docs-pictures.sh FOLDER, after build.sh.
# On GitHub: put [docs pictures] in a commit message, then tools/docs/mac-pictures.py RUN takes them from the log into site/assets/docs.
set -uo pipefail
OUT="${1:A}"; HERE="${0:A:h}"; APP="$HERE/build/CollageArranger.app"; SAMPLES="$HERE/../tools/docs"
mkdir -p "$OUT"; cp "$SAMPLES"/*.collage /tmp/
cat > /tmp/docs-window.swift <<'S'
import CoreGraphics
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let mine = all.filter { ($0[kCGWindowOwnerName as String] as? String)?.hasPrefix("Collage") == true && $0[kCGWindowLayer as String] as? Int == 0 }
func area(_ w: [String: Any]) -> Double { let b = w[kCGWindowBounds as String] as! [String: Double]; return b["Width"]! * b["Height"]! }
if let w = mine.max(by: { area($0) < area($1) }) { print(w[kCGWindowNumber as String] as! Int) }
S
swiftc -o /tmp/docs-window /tmp/docs-window.swift
shot() { # name, file, KEY=value…: once in each appearance
  local name=$1 file=$2 look id env e; shift 2
  for look in light dark; do
    env=(--env COLLAGE_APPEARANCE=$look); for e in "$@"; do env+=(--env "$e"); done
    open -n -F "${env[@]}" -a "$APP" "$file"; sleep 6
    id=$(/tmp/docs-window)
    [[ -n $id ]] && screencapture -x -o -l"$id" "$OUT/mac-$name-$look.png" || echo "no window for $name"
    pkill -x CollageArranger; sleep 1
  done
}
SUMMER=/tmp/Summer.collage ALBUM=/tmp/Album.collage
shot window "$SUMMER"
shot sheet "$SUMMER" COLLAGE_OPEN_PANEL=sheet
shot spacing "$SUMMER" COLLAGE_OPEN_PANEL=spacing
shot layout "$ALBUM" COLLAGE_SHEET=2 COLLAGE_OPEN_PANEL=layout
shot page "$ALBUM" COLLAGE_SHEET=4 COLLAGE_OPEN_PANEL=page
shot text "$ALBUM" COLLAGE_SELECT=1 COLLAGE_OPEN_PANEL=photo
shot caption "$ALBUM" COLLAGE_SELECT=10 COLLAGE_OPEN_PANEL=photo
ls -la "$OUT"
