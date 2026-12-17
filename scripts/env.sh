# shellcheck shell=bash
# Common settings for the ios scripts. Sourced, not executed:  . "$(dirname "$0")/env.sh"
# DEVICE_UDID and USBMUXD_SOCKET_ADDRESS can be overridden from the environment before calling a script.

# Toolchain: swiftly's Swift and xtool. Only this script's process environment is changed.
if ! command -v swift >/dev/null 2>&1 && [ -f "$HOME/.local/share/swiftly/env.sh" ]; then
  # shellcheck disable=SC1091
  . "$HOME/.local/share/swiftly/env.sh"
fi
if ! command -v xtool >/dev/null 2>&1 && [ -x "$HOME/.local/bin/xtool" ]; then
  PATH="$HOME/.local/bin:$PATH"
fi

# Devices are reached through the Windows Apple Mobile Device Service (WSL mirrored networking).
export USBMUXD_SOCKET_ADDRESS="${USBMUXD_SOCKET_ADDRESS:-127.0.0.1:27015}"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS_DIR="$REPO_ROOT/scripts"
APP_PRODUCT="OpenParsec"                    # library product = executable = process name
APP_BUNDLE_ID="com.aigch.OpenParsec"        # xtool.yml; installed as XTL-<TeamID>.<this> with a free Apple ID
IPA_PATH="$REPO_ROOT/xtool/$APP_PRODUCT.ipa"
WORK_DIR="$REPO_ROOT/.build/ios-scripts"    # generated build inputs (gitignored); also named in Package.swift, xtool.yml

# Deploy target. Not committed: put `DEVICE_UDID=<UDID>` in .local/device.env (gitignored).
# A DEVICE_UDID already set in the environment takes precedence over the file.
_env_udid="${DEVICE_UDID:-}"
if [ -f "$REPO_ROOT/.local/device.env" ]; then
  # shellcheck disable=SC1091
  . "$REPO_ROOT/.local/device.env"
fi
DEVICE_UDID="${_env_udid:-${DEVICE_UDID:-}}"
unset _env_udid

require_device() {
  if [ -z "${DEVICE_UDID:-}" ]; then
    echo "error: DEVICE_UDID is not set. Create $REPO_ROOT/.local/device.env containing" >&2
    echo "       DEVICE_UDID=<UDID from \"xtool devices --usb\">" >&2
    exit 1
  fi
}
