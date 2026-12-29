#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
checker="$PWD/scripts/taps/check_attachments.py"
work=$(mktemp -d "$PWD/build/preview.XXXXXX")
cp -R EnjoyMovie.xcodeproj EnjoyMovie "$work/"
screens="$PWD/build/screens"
mkdir -p "$screens"
cp scripts/gallery/pages.txt "$work/EnjoyMovie/"
printf 'startup-tide\nlogin-tide\npaused\npress\n' >> "$work/EnjoyMovie/pages.txt"
python3 scripts/gallery/prepare.py "$work"
python3 scripts/gallery/scenes.py "$work/EnjoyMovie"
if [[ "${TAP_TESTS:-}" = 1 ]]; then python3 scripts/taps/prepare.py "$work"; fi
cd "$work"
if [[ "${PREPARE_ONLY:-}" = 1 ]]; then swiftc -parse EnjoyMovie/*.swift; exit; fi
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
phones=[d for family,items in json.load(sys.stdin)["devices"].items() if "iOS" in family for d in items if d["name"].startswith("iPhone")]
print(next((d for d in phones if d["name"]=="iPhone 16"),phones[0])["udid"])')
xcrun simctl boot "$device" || true
if [[ "${TAP_TESTS:-}" = 1 ]]; then
    xcrun simctl bootstatus "$device" -b
    status=0
    xcodebuild -project EnjoyMovie.xcodeproj -scheme ShelfTests -configuration Debug \
      -destination "platform=iOS Simulator,id=$device" -derivedDataPath DerivedData \
      -parallel-testing-enabled NO -resultBundlePath Taps.xcresult test || status=$?
    xcrun xcresulttool export attachments --path Taps.xcresult --output-path "$screens"
    if [[ "$status" == 0 ]]; then
        python3 "$checker" "$screens"
    fi
    exit "$status"
fi
xcodebuild -quiet -project EnjoyMovie.xcodeproj -scheme EnjoyMovie -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath DerivedData build
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time "9:41" --batteryLevel 100 || true
xcrun simctl install "$device" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMovie.app
container=$(xcrun simctl get_app_container "$device" app.enjoymovie.ios data)
xcrun simctl launch --terminate-running-process "$device" app.enjoymovie.ios -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN
while read -r view; do
    ready="$container/Documents/ready-$view"
    for n in {1..120}; do
        if test -f "$ready"; then break; fi
        sleep 1
    done
    test -f "$ready" || { echo "Missing view $view"; exit 1; }
    xcrun simctl io "$device" screenshot "$screens/$view.png"
    touch "$container/Documents/done-$view"
done < EnjoyMovie/pages.txt
