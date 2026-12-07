#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: build_appimage.sh --bundle <flutter-linux-bundle> --version <version> --output <file>

Builds a simple x86-64 AppImage from an existing Flutter Linux release bundle.
Requires curl, sha256sum and mksquashfs.
USAGE
}

die() {
  echo "build_appimage.sh: $*" >&2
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
command -v curl >/dev/null 2>&1 || die 'curl is required'
command -v sha256sum >/dev/null 2>&1 || die 'sha256sum is required'
command -v mksquashfs >/dev/null 2>&1 || die 'mksquashfs is required (package: squashfs-tools)'

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

appdir="$tmp/ScanWorkshop.AppDir"
mkdir -p \
  "$appdir/usr/bin" \
  "$appdir/usr/lib/scanworkshop" \
  "$appdir/usr/share/applications" \
  "$appdir/usr/share/icons/hicolor/scalable/apps" \
  "$appdir/usr/share/metainfo" \
  "$appdir/usr/share/pixmaps" \
  "$appdir/usr/share/doc/scanworkshop"

cp -a "$bundle/." "$appdir/usr/lib/scanworkshop/"

cat > "$appdir/AppRun" <<'EOF'
#!/bin/sh
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$here/usr/lib/scanworkshop/scanworkshop" "$@"
EOF
chmod 755 "$appdir/AppRun"

cat > "$appdir/usr/bin/scanworkshop" <<'EOF'
#!/bin/sh
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$here/../lib/scanworkshop/scanworkshop" "$@"
EOF
chmod 755 "$appdir/usr/bin/scanworkshop"

cp "$script_dir/app.scanworkshop.desktop" "$appdir/app.scanworkshop.desktop"
cp "$script_dir/app.scanworkshop.svg" "$appdir/app.scanworkshop.svg"
cp "$script_dir/app.scanworkshop.xpm" "$appdir/app.scanworkshop.xpm"
cp "$script_dir/app.scanworkshop.desktop" "$appdir/usr/share/applications/app.scanworkshop.desktop"
cp "$script_dir/app.scanworkshop.svg" "$appdir/usr/share/icons/hicolor/scalable/apps/app.scanworkshop.svg"
cp "$script_dir/app.scanworkshop.xpm" "$appdir/usr/share/pixmaps/app.scanworkshop.xpm"
cp "$script_dir/app.scanworkshop.metainfo.xml" "$appdir/usr/share/metainfo/app.scanworkshop.metainfo.xml"
cp "$script_dir/appimage-runtime-notices.txt" "$appdir/usr/share/doc/scanworkshop/appimage-runtime-notices.txt"

# The pinned legacy runtime loads the host libfuse2 at runtime instead of embedding
# the LGPL-licensed libfuse code found in the current static AppImage runtime.
# xz is used because this runtime predates zstd support.
runtime="$tmp/runtime-x86_64"
squashfs_image="$tmp/payload.squashfs"
staged_output="$tmp/ScanWorkshop.AppImage"
curl --proto '=https' --tlsv1.2 -fL \
  -o "$runtime" \
  https://github.com/AppImage/AppImageKit/releases/download/13/obsolete-runtime-x86_64
printf '%s  %s\n' '328e0d745c5c6817048c27bc3e8314871703f8f47ffa81a37cb06cd95a94b323' "$runtime" | sha256sum -c - >/dev/null

mksquashfs "$appdir" "$squashfs_image" -comp xz -root-owned -noappend -quiet
cat "$runtime" "$squashfs_image" > "$staged_output"
chmod 755 "$staged_output"

mkdir -p "$(dirname -- "$output")"
mv "$staged_output" "$output"
[ -s "$output" ] || die 'the output file was not created'
