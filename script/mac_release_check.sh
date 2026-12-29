#!/usr/bin/env bash
# Pre-release verification on a Mac, for one commit. Creates a throwaway worktree of the SHA under
# ~/Developer/cairn-wt, runs the Mac suite, the focus tests and the iOS tests, logs each step to
# ~/Developer/cairn-logs/<step>-<shortsha>.log and prints a PASS/FAIL table. The focus tests need a
# key window, so run this on a Mac nobody is typing on.
#
# It never touches the Keychain, notarization profiles, /Applications, Parallels or VMBridge.
#
# Usage: script/mac_release_check.sh <sha-or-ref>
set -euo pipefail

[ "$(uname -s)" = "Darwin" ] || { echo "mac_release_check: macOS only" >&2; exit 2; }
[ $# -eq 1 ] || { echo "usage: $0 <sha-or-ref>" >&2; exit 2; }

repo="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)" || exit 2
sha="$(git -C "$repo" rev-parse --verify --quiet "$1^{commit}")" || { echo "mac_release_check: unknown commit $1" >&2; exit 2; }
short="${sha:0:8}"

simulator="E1D53685-6532-4493-9B18-1B7A22FAB630"
worktrees="$HOME/Developer/cairn-wt"
logs="$HOME/Developer/cairn-logs"
derived="$HOME/Developer/cairn-dd/ios-qa"
tree="$worktrees/release-check-$short"
mkdir -p "$worktrees" "$logs" "$derived"

if [ ! -d "$tree" ]; then
  git -C "$repo" worktree add --detach "$tree" "$sha" >/dev/null || { echo "mac_release_check: worktree failed" >&2; exit 2; }
fi
[ "$(git -C "$tree" rev-parse HEAD)" = "$sha" ] || { echo "mac_release_check: $tree is not at $short" >&2; exit 2; }

results=()
run_step() {
  local name="$1"; shift
  local log="$logs/$name-$short.log"
  echo "==> $name (log: $log)"
  { echo "commit: $(git -C "$tree" rev-parse HEAD)"; echo "status:"; git -C "$tree" status --porcelain; } >"$log"
  if "$@" >>"$log" 2>&1; then results+=("PASS  $name"); else results+=("FAIL  $name"); fi
}

mac_tests() { (cd "$tree" && script/test_quiet.sh); }
focus_tests() { (cd "$tree" && CAIRN_FOCUS_TESTS=1 swift test --filter 'InlineRenameFocusTests|UpdateControlsTests|MetricPinMenuTests'); }
ios_tests() {
  (
    cd "$tree/ios" || exit 1
    status=0
    xcodegen generate || exit 1
    xcodebuild -project CairnMobile.xcodeproj -scheme CairnMobile \
      -destination "id=$simulator" -derivedDataPath "$derived" \
      CODE_SIGNING_ALLOWED=NO test || status=$?
    # xcodegen rewrites this file; put it back so the tree stays clean.
    git checkout -- Config/CairnMobileWidgets-Info.plist
    exit "$status"
  )
}

run_step mac-tests mac_tests
run_step focus-tests focus_tests
run_step ios-tests ios_tests

echo
echo "Release check for $sha"
printf '%s\n' "${results[@]}"
echo "Logs: $logs/*-$short.log   Worktree: $tree"
for r in "${results[@]}"; do [[ "$r" == FAIL* ]] && exit 1; done
exit 0
