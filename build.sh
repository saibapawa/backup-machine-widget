#!/bin/sh
# Builds the app and checks its signature. `./build.sh install` also copies it to /Applications and opens it.
# The first time, say which Apple developer team to sign with: TEAM_ID=ABCDE12345 ./build.sh install
# Without a team: `./build.sh test` runs the unit tests, and `./build.sh check` only compiles the code.
cd "$(dirname "$0")" || exit 1
MODE=${1:-build}
case $MODE in build|install|test|check) ;; *) echo "usage: ./build.sh [install|test|check]"; exit 2 ;; esac
command -v xcodegen >/dev/null || { echo "Install XcodeGen first: brew install xcodegen"; exit 1; }

case $MODE in
  test|check) TEAM_ID=NOTEAM0000 ;;   # stands in for a real team; nothing built this way can be used
  *)
    [ -n "$TEAM_ID" ] || TEAM_ID=$(cat .team-id 2>/dev/null)
    echo "$TEAM_ID" | grep -Eqx '[A-Z0-9]{10}' || { echo "Set your 10-character Apple team ID: TEAM_ID=ABCDE12345 ./build.sh $MODE"; exit 1; }
    echo "$TEAM_ID" > .team-id ;;
esac
export TEAM_ID
printf '// Made by build.sh.\nlet teamID = "%s"\n' "$TEAM_ID" > Shared/TeamID.swift
xcodegen -q || exit 1

OUT="$HOME/Library/Caches/backup-machine-widget-build"
APP="Backup Machine Widget.app"
set -- -project BackupMachineWidget.xcodeproj -scheme BackupMachineWidget
case $MODE in
  test) OUT="$OUT-unsigned"; mkdir -p "$OUT"
    xcodebuild test "$@" -derivedDataPath "$OUT" -destination 'platform=macOS' CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= > "$OUT/log.txt" 2>&1 ;;
  check) OUT="$OUT-unsigned"; mkdir -p "$OUT"
    xcodebuild build "$@" -derivedDataPath "$OUT" -configuration Release CODE_SIGNING_ALLOWED=NO > "$OUT/log.txt" 2>&1 ;;
  *) mkdir -p "$OUT"
    xcodebuild build "$@" -derivedDataPath "$OUT" -configuration Release > "$OUT/log.txt" 2>&1 ;;
esac
code=$?
grep -E "error:|Executed|\*\* (BUILD|TEST)" "$OUT/log.txt" | grep -v 'export ' | sort -u | head -30
[ $code -eq 0 ] || { echo "Full log: $OUT/log.txt"; exit $code; }
case $MODE in
  test) exit 0 ;;
  check) echo "The code compiles. This copy isn't signed, so its helper can't run."; exit 0 ;;
esac

# The root helper trusts exactly this, so check every part really has it.
BUILT="$OUT/Build/Products/Release/$APP"
check() {
  rule="anchor apple generic and certificate leaf[subject.OU] = \"$TEAM_ID\" and !(entitlement[\"com.apple.security.get-task-allow\"] exists) and identifier \"$2\""
  codesign --verify --strict -R="$rule" "$1" && codesign -dv "$1" 2>&1 | grep -q 'flags=.*runtime' || { echo "Signature check failed: $2"; exit 1; }
}
check "$BUILT" local.backupmachinewidget
check "$BUILT/Contents/MacOS/BackupMachineHelper" local.backupmachinewidget.helper
check "$BUILT/Contents/PlugIns/BackupMachineWidgetExtension.appex" local.backupmachinewidget.widget
grep -q "$TEAM_ID" "$BUILT/Contents/Library/LaunchDaemons/local.backupmachinewidget.schedule.plist" || { echo "The helper's service name wasn't filled in."; exit 1; }
echo "Signature checks passed"

if [ "$MODE" = install ]; then
  osascript -e 'if application id "local.backupmachinewidget" is running then tell application id "local.backupmachinewidget" to quit' 2>/dev/null
  # Old copies would keep answering, and the new app won't trust them. The root one quits by itself when idle.
  pkill -U "$(id -u)" -x 'BackupMachineHelper|BackupMachineWidgetExtension'
  for _ in $(seq 30); do pgrep -x BackupMachineHelper >/dev/null || break; sleep 1; done
  rm -rf "/Applications/$APP"
  ditto "$BUILT" "/Applications/$APP" && open "/Applications/$APP"
else
  echo "Built $BUILT"
fi
