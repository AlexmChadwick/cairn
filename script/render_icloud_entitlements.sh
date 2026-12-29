#!/usr/bin/env bash
set -euo pipefail

# Renders an iCloud entitlements template for signing: fills in the team ID and checks that the
# provisioning profile grants the template's iCloud container, so a mismatched profile fails the build
# instead of producing an app that can't reach iCloud.
#
# Usage: script/render_icloud_entitlements.sh <template> <profile> <output>
# Env:   CAIRN_TEAM_ID  Apple Developer team ID (default 832J6JB4V7)

TEMPLATE="$1"
PROFILE="$2"
OUTPUT="$3"
TEAM_ID="${CAIRN_TEAM_ID:-832J6JB4V7}"

if [ ! -f "$PROFILE" ]; then
  echo "iCloud provisioning profile not found: $PROFILE" >&2
  exit 1
fi

sed "s/__TEAM_ID__/$TEAM_ID/g" "$TEMPLATE" >"$OUTPUT"

CONTAINER="$(/usr/libexec/PlistBuddy -c "Print :com.apple.developer.icloud-container-identifiers:0" "$OUTPUT")"
DECODED="$(mktemp)"
trap 'rm -f "$DECODED"' EXIT
/usr/bin/security cms -D -i "$PROFILE" >"$DECODED"
if ! /usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.developer.icloud-container-identifiers" "$DECODED" \
  | grep -q "$CONTAINER"; then
  echo "provisioning profile $PROFILE does not grant $CONTAINER" >&2
  exit 1
fi
PROFILE_TEAM="$(/usr/libexec/PlistBuddy -c "Print :TeamIdentifier:0" "$DECODED")"
if [ "$PROFILE_TEAM" != "$TEAM_ID" ]; then
  echo "provisioning profile team $PROFILE_TEAM does not match CAIRN_TEAM_ID $TEAM_ID" >&2
  exit 1
fi
