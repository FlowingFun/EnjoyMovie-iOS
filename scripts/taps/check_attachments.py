"""Catch runtime hierarchy diagnostics even when XCTest reports a pass."""
import json
import sys
from pathlib import Path

folder = Path(sys.argv[1])
manifest = json.loads((folder / "manifest.json").read_text())
if not manifest:
    sys.exit("Missing UI test attachments")
warnings = []
for case in manifest:
    for attachment in case["attachments"]:
        path = folder / attachment["exportedFileName"]
        if path.suffix == ".txt" and "_UIReparentingView" in path.read_text(errors="replace"):
            warnings.append(case["testIdentifier"])
if warnings:
    sys.exit("UIKit hierarchy warning in " + ", ".join(warnings))
print("No _UIReparentingView diagnostics in XCTest attachments")
