#!/bin/zsh
# Opens several files at once in the built app, as Finder's Open With does, and checks
# that they land in one window. CI only.
#   ./build.sh first (BUILD_ONLY=1), then: mac/Tests/open-with.sh [FOLDER for screenshots]
set -euo pipefail
[[ -n "${CI:-}" ]] || { echo "Runs in CI only: it clears the app's unsaved projects."; exit 1; }
cd "${0:A:h}/.."
APP="$PWD/build/CollageArranger.app"; ID=com.tombigel.CollageArranger; PROC=CollageArranger
TYPES=(jpg png heic webp gif tiff svg); WORD=photos
OUT="${1:-}"
DIR=$(mktemp -d)
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
cat > "$DIR/a.svg" <<'X'
<svg xmlns="http://www.w3.org/2000/svg" width="90mm" height="50mm" viewBox="0 0 90 50"><rect width="90" height="50" fill="#2d8a5a"/></svg>
X
cat > "$DIR/check.swift" <<'X'
import AppKit
import ApplicationServices
import UniformTypeIdentifiers
let args = CommandLine.arguments, id = args[2]
if args[1] == "listed" {   // listed ID EXT…: the app is in Open With for each type
    var ok = true
    for ext in args.dropFirst(3) {
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: UTType(filenameExtension: ext)!)
        if !apps.contains(where: { Bundle(url: $0)?.bundleIdentifier == id }) { print("not listed for \(ext)"); ok = false }
    }
    exit(ok ? 0 : 1)
}
// windows ID WORD: each window's count, such as "5 artworks"
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func count(_ e: AXUIElement, _ depth: Int = 0) -> String? {
    for k in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute] {
        if let s = get(e, k) as? String, let r = s.range(of: "(\\d+|No) \(args[3])", options: .regularExpression) { return String(s[r]) }
    }
    guard depth < 30 else { return nil }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let f = count(c, depth + 1) { return f } }
    return nil
}
guard AXIsProcessTrusted() else { print("no accessibility access"); exit(2) }
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { print("not running"); exit(2) }
let windows = get(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? []
for w in windows where count(w) == nil {
    let size = get(w, kAXSizeAttribute).map { "\($0)" } ?? ""
    FileHandle.standardError.write(Data("  other window: \(get(w, kAXTitleAttribute) ?? "" as CFString) \(get(w, kAXSubroleAttribute) ?? "" as CFString) \(size) children \((get(w, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { get($0, kAXRoleAttribute) as? String ?? "" })\n".utf8))
}
print(windows.map { count($0) ?? "?" }.sorted().joined(separator: ", "))
X
swiftc -o "$DIR/check" "$DIR/check.swift"
sips -s format png "$DIR/a.svg" --out "$DIR/b.png" >/dev/null 2>&1 || cp ../site/assets/web-light.png "$DIR/b.png"
sips -s format jpeg "$DIR/b.png" --out "$DIR/c.jpg" >/dev/null
sips -s format heic "$DIR/b.png" --out "$DIR/d.heic" >/dev/null
sips -s format tiff "$DIR/b.png" --out "$DIR/e.tiff" >/dev/null
cp ../fixtures/web.collage "$DIR/p.collage"; PROJECT="$DIR/p.collage"
failed=0
quit() { # and forget its unsaved projects, which the next launch would bring back
  pkill -x $PROC || true; sleep 2
  rm -rf "$HOME/Library/Autosave Information"/*(N) "$HOME/Library/Saved Application State/$ID.savedState"
}
expect() { # name, expected windows
  sleep 8
  [[ -n "$OUT" ]] && mkdir -p "$OUT" && screencapture -x "$OUT/${1// /-}.png"
  local got=$("$DIR/check" windows $ID $WORD || true)
  if [[ "$got" == "$2" ]]; then echo "ok   $1: $got"; else echo "FAIL $1: \"$got\", expected \"$2\""; failed=1; fi
}
"$DIR/check" listed $ID $TYPES && echo "ok   listed in Open With for $TYPES" || failed=1
quit
open -F -a "$APP" "$DIR"/{a.svg,b.png,c.jpg}
expect "launched with 3 files" "3 $WORD"
open -a "$APP" "$DIR"/{d.heic,e.tiff}
expect "2 more go into a new window" "2 $WORD, 3 $WORD"
open -a "$APP" "$PROJECT"
expect "a project opens as itself" "11 $WORD, 2 $WORD, 3 $WORD"
quit
open -F -a "$APP" "$PROJECT"
expect "launched with a project" "11 $WORD"
quit
open -F -a "$APP"; sleep 6
open -a "$APP" "$DIR"/{a.svg,b.png,c.jpg,d.heic,e.tiff}
expect "an empty window takes 5" "5 $WORD"
quit
# PROBE: what File > Open lets you choose
mkdir -p $HOME/Desktop/probe; cp "$DIR"/*.* $HOME/Desktop/probe/
defaults write $ID NSNavLastRootDirectory "$HOME/Desktop/probe"; open -F -a "$APP"; sleep 6
osascript -e 'tell application "System Events" to keystroke "o" using command down' || true
sleep 4; screencapture -x "$OUT/probe-panel.png"; quit
git fetch -q --depth 1 origin main; git worktree add -q "$DIR/base" FETCH_HEAD; BUILD_ONLY=1 "$DIR/base/mac/build.sh" >/dev/null 2>&1
for n in 1 2; do open -F -a "$DIR/base/mac/build/CollageArranger.app"; sleep 8; echo "ok   BASE plain launch: $("$DIR/check" windows $ID $WORD 2>&1)"; quit; done
rm -rf "$DIR"
exit $failed
