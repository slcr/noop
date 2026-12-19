#!/usr/bin/env python3
"""Print the AltStore / SideStore source for one release: altstore-source.py <Info.plist> <ipa> <tag>.

Called by release-ios.sh, which attaches the output to the release. Identifiers, versions and usage
descriptions come from the built app, because AltStore refuses an app that differs from its source.
"""
import datetime
import json
import os
import plistlib
import sys

REPO = "https://github.com/slcr/noop"
ICON = "https://raw.githubusercontent.com/slcr/noop/main/docs/assets/logo-v3.png"

info_path, ipa, tag = sys.argv[1:]
with open(info_path, "rb") as f:
    info = plistlib.load(f)

version = {
    "version": info["CFBundleShortVersionString"],
    "buildVersion": info["CFBundleVersion"],
    "date": datetime.date.today().isoformat(),
    "localizedDescription": f"See {REPO}/releases/tag/{tag} for the changes.",
    "downloadURL": f"{REPO}/releases/download/{tag}/{os.path.basename(ipa)}",
    "size": os.path.getsize(ipa),
    "minOSVersion": info["MinimumOSVersion"],
}
source = {
    "name": "NOOP (slcr fork)",
    "identifier": info["CFBundleIdentifier"] + ".altstore",
    "sourceURL": f"{REPO}/releases/latest/download/altstore-source.json",
    "subtitle": "A modified, Apple-only fork of NOOP.",
    "iconURL": ICON,
    "website": REPO,
    "apps": [{
        "name": "NOOP",
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": "slcr, based on NOOP by NoopApp and contributors",
        "subtitle": "Read your own WHOOP strap, on your own iPhone.",
        "localizedDescription": "Reads a WHOOP 4.0 or 5.0/MG strap you own over Bluetooth and computes "
                                "Charge, Effort and Rest on your iPhone. Unofficial, not affiliated with "
                                f"WHOOP, and not a medical device. Source: {REPO}",
        "iconURL": ICON,
        "category": "health-fitness",
        "appPermissions": {
            # The capabilities prepare-ios-sideload-app.sh signs into the app.
            "entitlements": [
                "com.apple.developer.healthkit",
                "com.apple.developer.healthkit.access",
                "com.apple.security.application-groups",
            ],
            "privacy": {k: v for k, v in sorted(info.items()) if k.startswith("NS") and k.endswith("UsageDescription")},
        },
        "versions": [version],
    }],
    "news": [],
}
json.dump(source, sys.stdout, indent=2, ensure_ascii=False)
print()
