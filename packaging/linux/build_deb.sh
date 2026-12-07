#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: build_deb.sh --bundle <flutter-linux-bundle> --version <version> --output <file>

Builds an amd64 Debian package from an existing Flutter Linux release bundle.
USAGE
}

die() {
  echo "build_deb.sh: $*" >&2
  exit 1
}

bundle=
version=
output=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --bundle)
      bundle=${2:?missing value for --bundle}
      shift 2
      ;;
    --version)
      version=${2:?missing value for --version}
      shift 2
      ;;
    --output)
      output=${2:?missing value for --output}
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

[ -n "$bundle" ] || die '--bundle is required'
[ -n "$version" ] || die '--version is required'
[ -n "$output" ] || die '--output is required'
[ -d "$bundle" ] || die "bundle directory does not exist: $bundle"
[ -x "$bundle/scanworkshop" ] || die "bundle has no executable scanworkshop: $bundle"
[ ! -e "$output" ] || die "output already exists: $output"
command -v dpkg-deb >/dev/null 2>&1 || die 'dpkg-deb is required'

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

root="$tmp/root"
mkdir -p \
  "$root/DEBIAN" \
  "$root/usr/bin" \
  "$root/usr/lib/scanworkshop" \
  "$root/usr/share/applications" \
  "$root/usr/share/doc/scanworkshop" \
  "$root/usr/share/icons/hicolor/scalable/apps" \
  "$root/usr/share/metainfo" \
  "$root/usr/share/pixmaps"

cp -a "$bundle/." "$root/usr/lib/scanworkshop/"

cat > "$root/usr/bin/scanworkshop" <<'EOF'
#!/bin/sh
exec /usr/lib/scanworkshop/scanworkshop "$@"
EOF
chmod 755 "$root/usr/bin/scanworkshop"

install -m 644 "$script_dir/app.scanworkshop.desktop" "$root/usr/share/applications/app.scanworkshop.desktop"
install -m 644 "$script_dir/app.scanworkshop.svg" "$root/usr/share/icons/hicolor/scalable/apps/app.scanworkshop.svg"
install -m 644 "$script_dir/app.scanworkshop.xpm" "$root/usr/share/pixmaps/app.scanworkshop.xpm"
install -m 644 "$script_dir/app.scanworkshop.metainfo.xml" "$root/usr/share/metainfo/app.scanworkshop.metainfo.xml"

cat > "$root/usr/share/doc/scanworkshop/copyright" <<'EOF'
ScanWorkshop

Copyright 2026 ScanWorkshop contributors.
All rights reserved. This package contains a proprietary binary distribution.
EOF

installed_size=$(du -sk "$root" | awk '{print $1}')
cat > "$root/DEBIAN/control" <<EOF
Package: scanworkshop
Version: $version
Section: utils
Priority: optional
Architecture: amd64
Installed-Size: $installed_size
Maintainer: ScanWorkshop Maintainers <noreply@example.invalid>
Depends: libc6, libgcc-s1, libglib2.0-0, libgtk-3-0, libstdc++6
Description: local-first document scanner
 ScanWorkshop scans paper documents with a phone camera and edits them on
 desktop computers. Document detection, OCR and PDF creation run locally.
EOF

find "$root" -type d -exec chmod 755 {} +
mkdir -p "$(dirname -- "$output")"
dpkg-deb --root-owner-group --build "$root" "$output" >/dev/null
[ -s "$output" ] || die 'dpkg-deb did not create the output file'
