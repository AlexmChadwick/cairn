#!/usr/bin/env bash
# Regenerate the prebuilt app icon committed at assets/AppIcon.prebuilt/.
#
# assets/AppIcon.icon is the Icon Composer source. It does not use the "refractivity" (Liquid Glass)
# feature that crashes actool on GitHub's macOS runners (Apple regression FB20183399), but the build
# scripts still copy a committed prebuilt icon so CI never needs actool.
#
# Assets.car must be regenerated on a Mac: it was never compiled for the Cairn icon, so for now only the
# Linux-generated AppIcon.icns is committed, and the build scripts copy Assets.car only when present.
# Run this on a Mac with Xcode, then commit the updated assets/AppIcon.prebuilt/ whenever the icon
# changes.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT_DIR/assets/AppIcon.prebuilt"

rm -rf "$OUT"
mkdir -p "$OUT"
xcrun actool "$ROOT_DIR/assets/AppIcon.icon" --compile "$OUT" \
  --app-icon AppIcon --enable-on-demand-resources NO --development-region en \
  --target-device mac --platform macosx --minimum-deployment-target 15.0 \
  --output-partial-info-plist /dev/null --output-format human-readable-text --errors --warnings

echo "Wrote $OUT/Assets.car and AppIcon.icns"
