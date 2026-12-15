#!/bin/sh
# Remove one Hammer Control edition from a Mac.
#
# Usage: sudo packaging/uninstall.sh --edition community|enterprise [options]
#
# --edition        community or enterprise; only that namespace is removed
# --dry-run        print the commands without changing anything (no root needed)
# --keep-state     keep this edition's user state directory
# --keep-logs      keep this edition's log directory
# --keep-profile   keep the managed profile (Enterprise only)
set -eu

EDITION=""
DRY_RUN=0
KEEP_STATE=0
KEEP_LOGS=0
KEEP_PROFILE=0

usage() {
  cat <<'USAGE'
Usage: sudo uninstall.sh --edition community|enterprise [options]

  --edition        community or enterprise; only that namespace is removed
  --dry-run        print the commands without changing anything
  --keep-state     keep this edition's user state directory
  --keep-logs      keep this edition's log directory
  --keep-profile   keep the managed profile (Enterprise only)
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --edition)
      [ "$#" -ge 2 ] || { echo "--edition needs a value" >&2; exit 2; }
      EDITION="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    --keep-state) KEEP_STATE=1; shift ;;
    --keep-logs) KEEP_LOGS=1; shift ;;
    --keep-profile) KEEP_PROFILE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$EDITION" in
  community) TITLE="Community" ;;
  enterprise) TITLE="Enterprise" ;;
  *) echo "--edition community|enterprise is required" >&2; usage >&2; exit 2 ;;
esac

if [ "$DRY_RUN" -ne 1 ] && [ "$(id -u)" -ne 0 ]; then
  echo "run as root (sudo) or use --dry-run" >&2
  exit 1
fi

BASE_ID="com.helloworldpc.hammer-control.$EDITION"
if [ "$EDITION" = "enterprise" ]; then
  APP="/Applications/Hammer Control Enterprise.app"
else
  APP="/Applications/Hammer Control Community.app"
fi
LIBEXEC="/usr/local/libexec/hammer-control-$EDITION"
CLI="/usr/local/bin/hammer-control-$EDITION"
SUPPORT="/Library/Application Support/Hammer Control $TITLE"
SOCKET_DIR="/var/run/hammer-control-$EDITION"
STATE_FOLDER="hammer-control-$EDITION"
LOG_FOLDER="hammer-control-$EDITION"

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'would: %s\n' "$*"
  else
    "$@"
  fi
}

try_run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf 'would: %s\n' "$*"
  else
    "$@" >/dev/null 2>&1 || true
  fi
}

remove_path() {
  if [ -e "$1" ] || [ -L "$1" ]; then
    run rm -f "$1"
  fi
}

remove_dir() {
  if [ -d "$1" ]; then
    run rm -rf "$1"
  fi
}

console_user=$(stat -f%Su /dev/console 2>/dev/null || true)
console_uid=""
console_home=""
case "$console_user" in
  ""|root|loginwindow) ;;
  *)
    console_uid=$(id -u "$console_user" 2>/dev/null || true)
    console_home=$(dscl . -read "/Users/$console_user" NFSHomeDirectory 2>/dev/null \
      | awk '/^NFSHomeDirectory:/ {print $2}')
    ;;
esac

if [ -n "$console_uid" ]; then
  try_run launchctl bootout "gui/$console_uid/$BASE_ID.agent"
  try_run launchctl bootout "gui/$console_uid/$BASE_ID.report"
  try_run launchctl bootout "gui/$console_uid/$BASE_ID.pq-report"
  try_run launchctl asuser "$console_uid" sudo -u "$console_user" pkill -f "$APP/Contents/MacOS/HammerMenu"
fi

try_run launchctl bootout system "$BASE_ID.helper"
remove_path "/Library/LaunchDaemons/$BASE_ID.helper.plist"
remove_path "/Library/LaunchAgents/$BASE_ID.agent.plist"
remove_path "/Library/LaunchAgents/$BASE_ID.report.plist"
remove_path "/Library/LaunchAgents/$BASE_ID.pq-report.plist"
remove_path "$LIBEXEC/hammer-control-helper"
remove_path "$LIBEXEC/hammer-control"
remove_dir "$LIBEXEC"
remove_path "$CLI"
remove_dir "$APP"
remove_dir "$SUPPORT"
remove_dir "$SOCKET_DIR"

if [ -n "$console_home" ]; then
  if [ "$KEEP_STATE" -ne 1 ]; then
    remove_dir "$console_home/Library/Application Support/$STATE_FOLDER"
  fi
  if [ "$KEEP_LOGS" -ne 1 ]; then
    remove_dir "$console_home/Library/Logs/$LOG_FOLDER"
  fi
fi

if [ "$EDITION" = "enterprise" ] && [ "$KEEP_PROFILE" -ne 1 ]; then
  remove_path "/Library/Managed Preferences/$BASE_ID.plist"
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "dry run complete; nothing changed"
else
  echo "Hammer Control $TITLE uninstalled"
fi
