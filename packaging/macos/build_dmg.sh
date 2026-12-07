#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: build_dmg.sh --app <app-bundle> --output <file> [--volname <name>]

Ad-hoc signs a macOS app bundle and writes a compressed DMG containing the app
and an Applications symlink.
USAGE
}

die() {
  echo "build_dmg.sh: $*" >&2
  exit 1
}

app=
output=
volname=ScanWorkshop
while [ "$#" -gt 0 ]; do
  case "$1" in
    --app)
      app=${2:?missing value for --app}
      shift 2
      ;;
    --output)
      output=${2:?missing value for --output}
      shift 2
      ;;
    --volname)
      volname=${2:?missing value for --volname}
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument $1"
      ;;
  esac
done

[ -n "$app" ] || die '--app is required'
[ -n "$output" ] || die '--output is required'
[ -d "$app" ] || die "app bundle does not exist: $app"
[ ! -e "$output" ] || die "output already exists: $output"
command -v codesign >/dev/null 2>&1 || die 'codesign is required'
command -v hdiutil >/dev/null 2>&1 || die 'hdiutil is required'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
stage="$tmp/dmg-root"
mkdir -p "$stage"
app_name=$(basename "$app")

ditto "$app" "$stage/$app_name"
ln -s /Applications "$stage/Applications"

codesign --force --deep --sign - "$stage/$app_name"
codesign --verify --deep --strict "$stage/$app_name" >/dev/null

mkdir -p "$(dirname -- "$output")"
hdiutil create -volname "$volname" -srcfolder "$stage" -format UDZO -o "$output" >/dev/null
[ -s "$output" ] || die 'hdiutil did not create the output file'
