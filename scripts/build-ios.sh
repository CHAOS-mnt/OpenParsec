#!/usr/bin/env bash
# Cross-compile the iOS app on Linux with xtool + the Darwin Swift SDK and package an unsigned .ipa.
#
#   scripts/build-ios.sh [debug|release]      (default: debug)
set -euo pipefail
. "$(dirname "$0")/env.sh"

CONFIG="${1:-debug}"
case "$CONFIG" in debug|release) ;; *) echo "usage: $0 [debug|release]" >&2; exit 2 ;; esac
# Needed for the checks after the build; a missing tool should not cost a build.
for tool in xtool llvm-objdump llvm-nm unzip python3; do
  command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found on PATH" >&2; exit 1; }
done

rm -f "$IPA_PATH"   # a failed build leaves the previous .ipa behind; never report a stale one
"$SCRIPTS_DIR/prepare-ios.sh" "$CONFIG"
cd "$REPO_ROOT"
xtool dev build --ipa --configuration "$CONFIG"
[ -f "$IPA_PATH" ] || { echo "error: xtool did not produce $IPA_PATH" >&2; exit 1; }

# Only a run that passes every check leaves an .ipa, so deploy-ios.sh with SKIP_BUILD=1 cannot install a bad one.
binary="$WORK_DIR/$APP_PRODUCT.bin"
checked=0
cleanup() {
  rm -f "$binary"
  [ "$checked" -eq 1 ] || rm -f "$IPA_PATH"
}
trap cleanup EXIT

listing="$(unzip -Z1 "$IPA_PATH")"
for path in Frameworks/ParsecSDK.framework/ParsecSDK Assets.xcassets/AccentColor.colorset/Contents.json; do
  if ! grep -qxF "Payload/$APP_PRODUCT.app/$path" <<<"$listing"; then
    echo "error: $path is missing from the .ipa" >&2
    exit 1
  fi
done

# iOS picks "linked on or after" behaviour, including the iOS 26 design, from the SDK version in LC_BUILD_VERSION.
unzip -p "$IPA_PATH" "Payload/$APP_PRODUCT.app/$APP_PRODUCT" > "$binary"

# UIKit loads the scene delegate by the name in Info.plist; if the class is not registered with the Objective-C
# runtime, the app is a black screen. The symbol is the class's entry in __objc_classlist.
delegate="$(python3 -I -c 'import plistlib, sys
info = plistlib.load(open(sys.argv[1], "rb"))
roles = info["UIApplicationSceneManifest"]["UISceneConfigurations"]["UIWindowSceneSessionRoleApplication"]
module, name = roles[0]["UISceneDelegateClassName"].split(".")
print(f"_objc_classes_$s{len(module)}{module}{len(name)}{name}CN")' "$WORK_DIR/Info.plist")"
symbols="$(llvm-nm "$binary" | awk '{ print $NF }')"
if ! grep -qxF -- "$delegate" <<<"$symbols"; then
  echo "error: the scene delegate is not in the binary: no $delegate (see SceneDelegateAnchor.swift)" >&2
  exit 1
fi

stamped_sdk="$(llvm-objdump --macho --private-headers "$binary" | awk '$1 == "sdk" && !s { s = $2 } END { print s }')"
sdk_root="$(swift sdk configure --show-configuration darwin arm64-apple-ios 2>/dev/null \
  | awk -F': ' '$1 == "sdkRootPath" { print $2 }')" || sdk_root=""
sdk_version="$(sed -n 's/.*"Version" *: *"\([0-9.]*\)".*/\1/p' "$sdk_root/SDKSettings.json" 2>/dev/null | head -1)" || sdk_version=""
stamped_major="${stamped_sdk%%.*}"
case "$stamped_major" in ''|*[!0-9]*) stamped_major=0 ;; esac
if [ "$stamped_major" -lt 26 ]; then
  echo "error: binary is stamped with SDK '${stamped_sdk:-?}'; iOS would run it in compatibility mode." >&2
  echo "       Check -platform_version in Package.swift." >&2
  exit 1
fi
if [ -n "$sdk_version" ] && [ "$stamped_sdk" != "$sdk_version" ]; then
  echo "warning: binary stamped with SDK $stamped_sdk but the Darwin SDK is $sdk_version;" \
    "update -platform_version in Package.swift" >&2
fi
echo "SDK stamp: $stamped_sdk (Darwin SDK ${sdk_version:-unknown})"

checked=1
echo "Built ($CONFIG, unsigned): $IPA_PATH"
