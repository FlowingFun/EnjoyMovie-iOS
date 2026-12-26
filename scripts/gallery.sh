#!/bin/bash
# Render only synthetic data in a disposable simulator project. No server or account required.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/preview.XXXXXX")
cp -R EnjoyMovie.xcodeproj EnjoyMovie "$work/"
mkdir -p build/screens
screens="$PWD/build/screens"
cd "$work"
python3 - <<'PY'
from pathlib import Path
entry = Path("EnjoyMovie/EnjoyMovieApp.swift")
source = entry.read_text()
entry.write_text(source.replace('await app.restore()', '''
    app.address = "https://example.invalid"
    let screen = ProcessInfo.processInfo.environment["PREVIEW"] ?? "login"
    if screen != "login" {
        app.api = Service(endpoint:try! Endpoint(app.address))
        app.user = ["username":"Example"]
        app.prefs = ["theme":"ember","autoplay":true,"personalized":true,"show_resume":true]
        app.catalog = Catalog(["picks":Film.features.map { $0.data }])
        if screen == "settings" { app.settings = true }
        if screen == "search" { app.tab = 5 }
    }
    app.starting = false
    try? await Task.sleep(for:.seconds(2))
    try? Data().write(to:URL.documentsDirectory.appendingPathComponent("ready-"+screen))
'''))
art = Path("EnjoyMovie/Design.swift")
text = art.read_text()
start = text.index("actor ArtworkCache")
end = text.index("struct Artwork:",start)
art.write_text(text[:start]+'''
actor ArtworkCache {
    static let shared = ArtworkCache()
    func load(_ url: URL, pixels: Int) async -> UIImage? {
        let colors = [UIColor.systemOrange, .systemIndigo, .systemTeal, .systemPink]
        let n = Int(url.deletingPathExtension().lastPathComponent) ?? 0
        let size = CGSize(width:480,height:650)
        return UIGraphicsImageRenderer(size:size).image { _ in
            colors[n % 4].setFill()
            UIRectFill(CGRect(origin:.zero,size:size))
            UIColor.white.withAlphaComponent(0.3).setFill()
            UIBezierPath(ovalIn:CGRect(x:50,y:80,width:380,height:380)).fill()
        }
    }
}
''' +text[end:])
PY
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[d for family,items in json.load(sys.stdin)["devices"].items() if "iOS" in family for d in items if d["name"].startswith("iPhone")]
print(next((d for d in phones if d["name"] in ("iPhone 16","iPhone 17")),phones[0])["udid"])')
xcrun simctl boot "$device" || true
xcodebuild -quiet -project EnjoyMovie.xcodeproj -scheme EnjoyMovie -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath DerivedData build
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMovie.app
container=$(xcrun simctl get_app_container "$device" app.enjoymovie.ios data)
for view in login home search settings; do
    SIMCTL_CHILD_PREVIEW="$view" xcrun simctl launch --terminate-running-process "$device" app.enjoymovie.ios
    ready="$container/Documents/ready-$view"
    for n in {1..90}; do
        if test -f "$ready"; then break; fi
        sleep 1
    done
    test -f "$ready"
    sleep 2
    xcrun simctl io "$device" screenshot "$screens/$view.png"
done
