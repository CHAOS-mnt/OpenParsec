#!/usr/bin/env bash
# Generate the build inputs that Package.swift and xtool.yml expect in .build/ios-scripts. Run by build-ios.sh;
# run it once by hand after cloning if an editor (sourcekit-lsp) should load the package before the first build.
#
#   scripts/prepare-ios.sh [debug|release]
#
#   Info.plist              OpenParsec/Info.plist with Xcode's $(...) values resolved, the launch storyboard replaced
#                           by UILaunchScreen (no ibtool on Linux), CFBundleVersion = number of commits, and
#                           GitCommitInfo = "<config> (<branch>/<commit>)" as the Xcode build phase writes it
#   ParsecSDK.xcframework   Frameworks/ParsecSDK.framework (submodule) in the form SwiftPM accepts
set -euo pipefail
. "$(dirname "$0")/env.sh"

CONFIG="${1:-debug}"
case "$CONFIG" in debug|release) ;; *) echo "usage: $0 [debug|release]" >&2; exit 2 ;; esac

framework="$REPO_ROOT/Frameworks/ParsecSDK.framework"
if [ ! -f "$framework/ParsecSDK" ]; then
  echo "error: $framework is empty. Run: git submodule update --init" >&2
  exit 1
fi

build_number="$(git -C "$REPO_ROOT" rev-list --count HEAD)"
branch="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD)"
commit="$(git -C "$REPO_ROOT" log -1 --format=%h)"
[ -z "$(git -C "$REPO_ROOT" --no-optional-locks status --porcelain --untracked-files=no)" ] || commit="$commit-dirty"

mkdir -p "$WORK_DIR"
python3 -I - "$REPO_ROOT/OpenParsec/Info.plist" "$WORK_DIR/Info.plist" \
  "$APP_PRODUCT" "$build_number" "${CONFIG^} ($branch/$commit)" <<'PY'
import plistlib
import sys

source, target, module, build, commit_info = sys.argv[1:6]
with open(source, "rb") as f:
    info = plistlib.load(f)

# xtool writes these itself; its values match this build (arm64, the xtool.yml bundle ID, ...).
for key in ("CFBundleExecutable", "CFBundleIdentifier", "CFBundleName", "CFBundlePackageType",
            "UIRequiredDeviceCapabilities"):
    info.pop(key, None)

variables = {"$(DEVELOPMENT_LANGUAGE)": "en", "$(PRODUCT_MODULE_NAME)": module}

def resolve(value):
    if isinstance(value, dict):
        return {k: resolve(v) for k, v in value.items()}
    if isinstance(value, list):
        return [resolve(v) for v in value]
    if isinstance(value, str):
        for name, text in variables.items():
            value = value.replace(name, text)
        if "$(" in value:
            sys.exit(f"error: unknown build setting in {source}: {value}")
    return value

info = resolve(info)
info.pop("UILaunchStoryboardName", None)
info["UILaunchScreen"] = {}
info["CFBundleVersion"] = build
info["GitCommitInfo"] = commit_info
with open(target, "wb") as f:
    plistlib.dump(info, f)
print(f"Version: {info['CFBundleShortVersionString']} ({build}) {commit_info}")
PY

xcframework="$WORK_DIR/ParsecSDK.xcframework"
slice="$xcframework/ios-arm64/ParsecSDK.framework"
if [ ! -f "$xcframework/Info.plist" ] || ! diff -rq -x .git "$framework" "$slice" >/dev/null 2>&1; then
  rm -rf "$xcframework"
  mkdir -p "$slice"
  cp -R "$framework/ParsecSDK" "$framework/Info.plist" "$framework/Headers" "$framework/Modules" "$slice/"
  cat > "$xcframework/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AvailableLibraries</key>
	<array>
		<dict>
			<key>LibraryIdentifier</key>
			<string>ios-arm64</string>
			<key>LibraryPath</key>
			<string>ParsecSDK.framework</string>
			<key>SupportedArchitectures</key>
			<array>
				<string>arm64</string>
			</array>
			<key>SupportedPlatform</key>
			<string>ios</string>
		</dict>
	</array>
	<key>CFBundlePackageType</key>
	<string>XFWK</string>
	<key>XCFrameworkFormatVersion</key>
	<string>1.0</string>
</dict>
</plist>
PLIST
fi
