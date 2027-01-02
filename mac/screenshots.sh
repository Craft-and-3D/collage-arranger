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
# The menu of alternating layouts, open, with a row highlighted. A menu is a window of its own, so this takes the screen.
cat > /tmp/menu.swift <<'S'
import AppKit
import ApplicationServices
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func find(_ e: AXUIElement, _ depth: Int = 0) -> AXUIElement? {
    if get(e, kAXRoleAttribute) as? String == kAXPopUpButtonRole, "\(get(e, kAXDescriptionAttribute) ?? "" as CFString)\(get(e, kAXTitleAttribute) ?? "" as CFString)".contains("Alternating layout") { return e }
    guard depth < 40 else { return nil }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let f = find(c, depth + 1) { return f } }
    return nil
}
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.tombigel.CollageArranger").first else { print("not running"); exit(1) }
app.activate()
guard AXIsProcessTrusted() else { print("no accessibility access"); exit(1) }
guard let menu = find(AXUIElementCreateApplication(app.processIdentifier)) else { print("no menu button"); exit(1) }
AXUIElementPerformAction(menu, kAXPressAction as CFString)
usleep(700_000)
for _ in 0..<2 { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 125, keyDown: down)?.post(tap: .cghidEventTap); usleep(80_000) } }
S
swiftc -o /tmp/menu /tmp/menu.swift
menu() { # name, file, KEY=value…
  local name=$1 file=$2; shift 2
  local env=(); for e in "$@"; do env+=(--env "$e"); done
  open -n -F "${env[@]}" -a "$APP" "$file"; sleep 6
  /tmp/menu && sleep 1 && screencapture -x "$OUT/$name.png"
  pkill -x CollageArranger; sleep 1
}
# Uses the app as a hand does: STEPs are click:NAME, double:NAME, type:WORDS, key:CODE, cmd:CODE (⇧⌘), drag:NAME>NAME and shot:NAME. Prints where things are.
cat > /tmp/drive.swift <<'S'
import AppKit
import ApplicationServices
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func name(_ e: AXUIElement) -> String { "\(get(e, kAXDescriptionAttribute) as? String ?? "") \(get(e, kAXTitleAttribute) as? String ?? "")" }
func find(_ e: AXUIElement, _ what: String, _ depth: Int = 0) -> AXUIElement? {
    if depth > 1, get(e, kAXRoleAttribute) as? String != kAXMenuBarRole, name(e).contains(what) { return e }
    guard depth < 40, get(e, kAXRoleAttribute) as? String != kAXMenuBarRole else { return nil }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let f = find(c, what, depth + 1) { return f } }
    return nil
}
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.tombigel.CollageArranger").first else { print("not running"); exit(1) }
running.activate()
guard AXIsProcessTrusted() else { print("no accessibility access"); exit(1) }
let app = AXUIElementCreateApplication(running.processIdentifier), step = CommandLine.arguments[1].split(separator: ":", maxSplits: 1).map(String.init)
func place(_ what: String) -> CGPoint {
    guard let e = find(app, what) else { print("  no \(what)"); exit(1) }
    return CGPoint(x: frame(e).midX, y: frame(e).midY)
}
func mouse(_ t: CGEventType, _ at: CGPoint, _ n: Int64 = 1) {
    let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: .left)
    e?.setIntegerValueField(.mouseEventClickState, value: n); e?.post(tap: .cghidEventTap); usleep(40_000)
}
switch step[0] {
case "click", "double":
    let at = place(step[1])
    mouse(.mouseMoved, at)
    for n in 1...(step[0] == "double" ? 2 : 1) { mouse(.leftMouseDown, at, Int64(n)); mouse(.leftMouseUp, at, Int64(n)) }
case "drag":
    let ends = step[1].split(separator: ">").map { place(String($0)) }
    mouse(.mouseMoved, ends[0]); mouse(.leftMouseDown, ends[0])
    for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: ends[0].x + (ends[1].x - ends[0].x) * Double(i) / 10, y: ends[0].y + (ends[1].y - ends[0].y) * Double(i) / 10)) }
    usleep(300_000); mouse(.leftMouseUp, ends[1])
case "type":
    for c in step[1].utf16 { for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); var u = c; e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &u); e?.post(tap: .cghidEventTap); usleep(20_000) } }
case "key", "cmd":
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(step[1])!, keyDown: down)
        if step[0] == "cmd" { e?.flags = [.maskCommand, .maskShift] }
        e?.post(tap: .cghidEventTap)
    }
default: break
}
usleep(900_000)
for what in ["Photo tools", "Text tools", "This photo", "This text"] { if let e = find(app, what) { print("  \(what): \(frame(e))") } }
S
swiftc -o /tmp/drive /tmp/drive.swift
drive() { # file, "KEY=value …", STEP…
  local file=$1 env=() s; for e in ${=2}; do env+=(--env "$e"); done; shift 2
  open -n -F "${env[@]}" -a "$APP" "$file"; sleep 6
  for s in "$@"; do
    echo "$s"
    if [[ $s == shot:* ]]; then screencapture -x -o -l"$(/tmp/window)" "$OUT/${s#shot:}.png"; else /tmp/drive "$s"; fi
  done
  pkill -x CollageArranger; sleep 1
}
ALBUM=/tmp/Album.collage; python3 "$HERE/../tools/make-album.py" $ALBUM
shot empty ""
shot light "$DOC" COLLAGE_APPEARANCE=light
# The toolbar with a long name: in the narrowest window, on both sides of where it drops words, and before the first save.
LONG="/tmp/Summer by the sea with everyone, 2026, second try.collage"; cp "$ALBUM" "$LONG"
for w in 760 979 980; do shot toolbar-$w "$LONG" COLLAGE_APPEARANCE=light COLLAGE_WIDTH=$w; done
shot toolbar-new "" COLLAGE_APPEARANCE=dark COLLAGE_WIDTH=760
shot layout "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=3 COLLAGE_OPEN_PANEL=layout
shot alternating "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=2 COLLAGE_OPEN_PANEL=layout COLLAGE_MORE=1
shot page-bar "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=4
shot page "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=4 COLLAGE_OPEN_PANEL=page
shot text "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=${TEXT_ITEM:-1} COLLAGE_OPEN_PANEL=photo
shot still "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=7 COLLAGE_OPEN_PANEL=photo
shot sheet3 "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=3
shot caption-style "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_MORE=1 COLLAGE_SELECT=${STYLED_ITEM:-10} COLLAGE_OPEN_PANEL=photo
shot caption "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SELECT=${PHOTO_ITEM:-9} COLLAGE_OPEN_PANEL=photo
shot dark "$ALBUM" COLLAGE_APPEARANCE=dark COLLAGE_SHEET=2 COLLAGE_OPEN_PANEL=layout
menu menu-light "$ALBUM" COLLAGE_APPEARANCE=light COLLAGE_SHEET=3 COLLAGE_OPEN_PANEL=layout
menu menu-dark "$ALBUM" COLLAGE_APPEARANCE=dark COLLAGE_SHEET=3 COLLAGE_OPEN_PANEL=layout
WORDS=/tmp/Languages.collage; python3 "$HERE/../tools/make-languages.py" $WORDS
shot languages "$WORDS" COLLAGE_APPEARANCE=light
WAYS=/tmp/Directions.collage; python3 "$HERE/../tools/make-directions.py" $WAYS
shot text-rtl "$WAYS" COLLAGE_APPEARANCE=light COLLAGE_SELECT=6 COLLAGE_OPEN_PANEL=photo
# The small toolbar by the selected item, and its panel beside it.
drive "$DOC" COLLAGE_APPEARANCE=light click:snow.jpg shot:tools click:More shot:tools-panel click:fern.jpg shot:tools-panel-next key:53 \
  click:dunes.jpg shot:tools-top "click:Add Caption" "type:At the dunes" shot:tools-caption key:53 double:fern.jpg shot:tools-crop key:53 \
  "drag:dunes.jpg>sea.jpg" shot:tools-dragged click:tulips.jpg cmd:24 cmd:24 cmd:24 shot:tools-scrolled-away key:53 "click:sea.jpg" shot:tools-zoomed cmd:24 cmd:24 cmd:24 shot:tools-zoomed-more
drive "$DOC" "COLLAGE_APPEARANCE=dark COLLAGE_WIDTH=760" click:tulips.jpg shot:tools-narrow click:More shot:tools-narrow-panel
drive "$ALBUM" COLLAGE_APPEARANCE=dark "click:Text: Summer" shot:tools-text "click:Edit Text" shot:tools-text-panel
shot sheet "$DOC" COLLAGE_APPEARANCE=light COLLAGE_OPEN_PANEL=sheet
ls -la "$OUT"
