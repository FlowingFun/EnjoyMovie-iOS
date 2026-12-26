#!/bin/bash
set -euo pipefail
mkdir -p build
python3 scripts/gallery/scenes.py build/scenes
if [[ "${PREPARE_ONLY:-}" != 1 ]]; then
    device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[d for family,items in json.load(sys.stdin)["devices"].items() if "iOS" in family for d in items if d["name"].startswith("iPhone")]
print(next((d for d in phones if d["name"]=="iPhone 16"),phones[0])["udid"])')
    xcrun simctl boot "$device" || true
fi
for rev in 3a667cf95f34844dd051e0463a0a545f1727ff1c e7ac3f8c0d9cebdd74f8bc8dc981622533efbbde; do
    work=$(mktemp -d "$PWD/build/probe.XXXXXX")
    git archive "$rev" EnjoyMovie.xcodeproj EnjoyMovie | tar -xf - -C "$work"
    python3 scripts/gallery/prepare.py "$work"
    cp build/scenes/*.png scripts/gallery/TabProbe.swift "$work/EnjoyMovie/"
    python3 - "$work/EnjoyMovie/EnjoyMovieApp.swift" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
p.write_text(s[:s.index('    let folder = URL.documentsDirectory')]+"""
    let model = Gallery.make("home")
    let library: [Film] = (0..<1200).map { i in
        Film(["name":"样片"+String(i), "year":"2024", "kind": (i%2==0 ? "电影" : "剧集"), "genre":"剧情", "country":"中国大陆", "pic":"art/4.webp"])
    }
    model.catalog.add(library)
    app = model
    Task { @MainActor in
        try? await Task.sleep(for: .seconds(3))
        TabProbe(model).run()
    }
            }
""" + s[s.index('            .onChange(of: phase)'):])
PY
    if [[ "${PREPARE_ONLY:-}" == 1 ]]; then swiftc -parse "$work"/EnjoyMovie/*.swift;continue;fi
    xcodebuild -quiet -project "$work/EnjoyMovie.xcodeproj" -scheme EnjoyMovie -configuration Release \
      -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$work/DerivedData" build
    xcrun simctl bootstatus "$device" -b
    xcrun simctl install "$device" "$work/DerivedData/Build/Products/Release-iphonesimulator/EnjoyMovie.app"
    container=$(xcrun simctl get_app_container "$device" app.enjoymovie.ios data)
    file="$container/Documents/switches.csv"
    rm -f "$file"
    xcrun simctl launch --terminate-running-process "$device" app.enjoymovie.ios
    for n in {1..160}; do test ! -f "$file" || break; sleep 1; done
    cp "$file" "build/$rev.csv"
    python3 - "$file" <<'PY'
import sys,statistics,csv
rows=list(csv.DictReader(open(sys.argv[1])))
assert len(rows)==44
for label, subset in [('first',rows[:11]),('warm',rows[11:])]:
    values=sorted(float(r['peakGapMs']) for r in subset)
    print(label,'main-loop worst gap per switch (ms), median',statistics.median(values),'p95',values[int(len(values)*.95)])
PY
done
