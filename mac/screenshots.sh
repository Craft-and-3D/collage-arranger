#!/bin/zsh
# Pictures of the built app, for checking its look (CI) and for the website.
#   ./screenshots.sh FOLDER [PROJECT.collage]
set -uo pipefail
OUT="${1:A}"; HERE="${0:A:h}"; DOC="${2:-$HERE/../fixtures/web.collage}"; DOC="${DOC:A}"
APP="$HERE/build/CollageArranger.app"
mkdir -p "$OUT"
cp "$DOC" /tmp/Summer.collage; DOC=/tmp/Summer.collage
cat > /tmp/window.swift <<'S'
import CoreGraphics
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let mine = all.filter { ($0[kCGWindowOwnerName as String] as? String)?.hasPrefix("Collage") == true && $0[kCGWindowLayer as String] as? Int == 0 }
func area(_ w: [String: Any]) -> Double { let b = w[kCGWindowBounds as String] as! [String: Double]; return b["Width"]! * b["Height"]! }
if let w = mine.max(by: { area($0) < area($1) }) { print(w[kCGWindowNumber as String] as! Int) }
S
swiftc -o /tmp/window /tmp/window.swift
shot() { # name, file or "", KEY=value…
  local name=$1 file=$2; shift 2
  local env=(); for e in "$@"; do env+=(--env "$e"); done
  if [[ -n $file ]]; then open -n -F "${env[@]}" -a "$APP" "$file"; else open -n -F "${env[@]}" "$APP"; fi
  sleep 6
  local id=$(/tmp/window)
  [[ -n $id ]] && screencapture -x -o -l"$id" "$OUT/$name.png" || { echo "no window for $name"; screencapture -x "$OUT/$name-screen.png"; }
  pkill -x CollageArranger; sleep 1
}
ALBUM=/tmp/Album.collage; python3 "$HERE/../tools/make-album.py" $ALBUM
shot empty ""
shot light "$DOC" COLLAGE_APPEARANCE=light
shot layout "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=3 COLLAGE_OPEN_PANEL=layout
shot alternating "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=2 COLLAGE_OPEN_PANEL=layout COLLAGE_MORE=1
shot page-bar "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=4
shot page "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=4 COLLAGE_OPEN_PANEL=page
shot text "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=${TEXT_ITEM:-1}
shot still "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=7
shot sheet3 "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=3
shot caption-style "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_MORE=1 COLLAGE_SELECT=${STYLED_ITEM:-10}
shot caption "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=${PHOTO_ITEM:-9}
shot dark "$ALBUM" COLLAGE_APPEARANCE=dark COLLAGE_SHEET=2 COLLAGE_OPEN_PANEL=layout
WORDS=/tmp/Languages.collage; python3 "$HERE/../tools/make-languages.py" $WORDS
shot languages "$WORDS" COLLAGE_APPEARANCE=light
WAYS=/tmp/Directions.collage; python3 "$HERE/../tools/make-directions.py" $WAYS
shot text-rtl "$WAYS" COLLAGE_APPEARANCE=light COLLAGE_SELECT=6
EDGES=/tmp/Borders.collage; python3 "$HERE/../tools/make-borders.py" $EDGES
shot borders "$EDGES" COLLAGE_APPEARANCE=light COLLAGE_SELECT=1
shot borders-more "$EDGES" COLLAGE_APPEARANCE=light COLLAGE_SELECT=1 COLLAGE_SCROLL=1
shot borders-all "$EDGES" COLLAGE_APPEARANCE=dark COLLAGE_SHEET=2
shot borders-caption "$EDGES" COLLAGE_APPEARANCE=light COLLAGE_MORE=1 COLLAGE_SELECT=3
shot sheet "$DOC" COLLAGE_APPEARANCE=light COLLAGE_OPEN_PANEL=sheet
ls -la "$OUT"
