#!/usr/bin/env bash
# Follow the device syslog for the app (idevicesyslog through the Windows usbmuxd).
#
#   scripts/log-ios.sh               every line from the OpenParsec process (incl. UIKit/system frameworks)
#                                    plus ReportCrash, which writes the crash summary when the app dies
#   scripts/log-ios.sh --app         only lines logged by the app's own code (os_log; print() is not in the syslog)
#   scripts/log-ios.sh [--app] 15    stop after 15 seconds
set -euo pipefail
. "$(dirname "$0")/env.sh"

app_only=0
seconds=""
for arg in "$@"; do
  case "$arg" in
    --app) app_only=1 ;;
    ''|*[!0-9]*) echo "error: unknown argument '$arg' (usage: log-ios.sh [--app] [seconds])" >&2; exit 2 ;;
    *) seconds="$arg" ;;
  esac
done
require_device
cmd=(idevicesyslog -u "$DEVICE_UDID" --no-colors -p "$APP_PRODUCT|ReportCrash")
[ -z "$seconds" ] || cmd=(timeout "$seconds" "${cmd[@]}")

status=0
if [ "$app_only" -eq 1 ]; then
  # Lines from a framework name it in parentheses: "OpenParsec(UIKitCore)[123]"; the app's own are "OpenParsec[123]".
  "${cmd[@]}" | grep --line-buffered -E " $APP_PRODUCT\[[0-9]+\]" || status=${PIPESTATUS[0]}
else
  "${cmd[@]}" || status=$?
fi
[ -n "$seconds" ] && [ "$status" -eq 124 ] && exit 0   # 124 = stopped by the timeout, as requested
exit "$status"
