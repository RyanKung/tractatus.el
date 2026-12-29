#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Build a native FreeBSD package from the portable archive. The archive
# already contains LispM UI, so packaging never needs a sibling checkout.
set -eu
cd "$(dirname "$0")/.."
dist=$PWD/dist
version=$(sed -n 's/^;; Version: //p' lispm-tractatus.el)
archive="$dist/Tractatus-$version-unix.tar.gz"
test -f "$archive"

# Match the dependency metadata to the full Emacs installed by pkg.
abi=$(pkg config ABI)
case "$abi" in
    FreeBSD:15:amd64) ;;
    *) echo "Expected FreeBSD:15:amd64, found $abi" >&2; exit 1 ;;
esac
emacs_version=$(pkg query '%v' emacs)
emacs_origin=$(pkg query '%o' emacs)
test -n "$emacs_version" && test -n "$emacs_origin" || exit 1

# Keep the portable launcher's relative paths intact. The small wrapper
# gives it the installed directory even when invoked through PATH.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
prefix=/usr/local
stage=$tmp/root
tree=$stage$prefix
mkdir -p "$tree/bin" "$tree/share/applications" "$tree/share/pixmaps"
tar -xzf "$archive" -C "$tree/share"
mv "$tree/share/Tractatus" "$tree/share/tractatus"
test -x "$tree/share/tractatus/tractatus"
cat > "$tree/bin/tractatus" <<'LAUNCH'
#!/bin/sh
exec /usr/local/share/tractatus/tractatus "$@"
LAUNCH
chmod 755 "$tree/bin/tractatus"
install -m 644 "$tree/share/tractatus/book.svg" "$tree/share/pixmaps/tractatus.svg"
cat > "$tree/share/applications/tractatus.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Tractatus
Comment=Read Wittgenstein's Tractatus with interactive diagrams
Exec=/usr/local/bin/tractatus
Icon=tractatus
Terminal=false
Categories=Education;Literature;
DESKTOP

# pkg create calculates the file checksums and sizes from the staged tree.
cat > "$tmp/manifest" <<EOF
name: "tractatus"
version: "$version"
origin: "misc/tractatus"
prefix: "$prefix"
abi: "$abi"
maintainer: "662346+RyanKung@users.noreply.github.com"
www: "https://github.com/RyanKung/tractatus.el"
comment: "Interactive reader for Wittgenstein's Tractatus"
desc: "Read all 526 propositions with an editable network and a block matrix."
deps: { "emacs": { origin: "$emacs_origin", version: "$emacs_version" } }
EOF
(cd "$tree" && find . \( -type f -o -type l \) -print) > "$tmp/files"
sed 's|^\./||' "$tmp/files" | LC_ALL=C sort > "$tmp/plist"
pkg create -M "$tmp/manifest" -p "$tmp/plist" -r "$stage" -o "$dist"
test -s "$dist/tractatus-$version.pkg"
