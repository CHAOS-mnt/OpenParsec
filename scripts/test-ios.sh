#!/usr/bin/env bash
# Run the Linux (WSL) unit tests of every package under Packages that has a Tests directory.
# They cover app sources without Apple frameworks; everything else only builds as part of the iOS app.
#
#   scripts/test-ios.sh                          all packages
#   scripts/test-ios.sh --package InputLogic     one package (directory name under Packages)
#   scripts/test-ios.sh --filter KoreanKeyboard  other arguments are passed to every `swift test`
#
# Exits non-zero if any package fails; all selected packages are run regardless.
set -uo pipefail
. "$(dirname "$0")/env.sh"

PACKAGES_DIR="$REPO_ROOT/Packages"
only=""
args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --package) [ $# -ge 2 ] || { echo "error: --package needs a name" >&2; exit 2; }; only="$2"; shift 2 ;;
    --package=*) only="${1#--package=}"; shift ;;
    *) args+=("$1"); shift ;;
  esac
done

packages=()
for dir in "$PACKAGES_DIR"/*/; do
  name="$(basename "$dir")"
  [ -f "$dir/Package.swift" ] && [ -d "$dir/Tests" ] || continue
  [ -z "$only" ] || [ "$name" = "$only" ] || continue
  packages+=("$name")
done
if [ ${#packages[@]} -eq 0 ]; then
  echo "error: no package with a Tests directory${only:+ named '$only'} under $PACKAGES_DIR" >&2
  exit 2
fi

failed=()
for name in "${packages[@]}"; do
  echo "=== swift test: Packages/$name ==="
  if ! swift test --package-path "$PACKAGES_DIR/$name" ${args[@]+"${args[@]}"}; then
    failed+=("$name")
  fi
done

if [ ${#failed[@]} -ne 0 ]; then
  echo "FAILED: ${failed[*]}" >&2
  exit 1
fi
echo "OK: ${packages[*]}"
