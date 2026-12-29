#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Package the portable Unix reader for Debian. Emacs comes from the system.
set -eu
umask 022

# Derive the package version and destination from the release archive.
if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
    echo "Usage: sh packaging/debian.sh dist/Tractatus-VERSION-unix.tar.gz" >&2
    exit 2
fi
archive=$1
version=$(basename "$archive" | sed -n 's/^Tractatus-\([0-9][0-9.]*\)-unix\.tar\.gz$/\1/p')
if [ -z "$version" ] || ! dpkg --validate-version "$version"; then
    echo "Expected a versioned Tractatus Unix archive" >&2
    exit 2
fi
output="$(dirname "$archive")/Tractatus-$version-all.deb"

# Stage the existing reader intact so its relative resource paths keep working.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
root="$stage/package"
app="$root/usr/share/tractatus"
install -d "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/applications" "$app"
tar -xzf "$archive" -C "$app" --strip-components=1 Tractatus
test -x "$app/tractatus"
install -Dm644 "$app/book.svg" "$root/usr/share/icons/hicolor/scalable/apps/tractatus.svg"

# A wrapper lets the portable launcher resolve files relative to its own path.
cat > "$root/usr/bin/tractatus" <<'LAUNCHER'
#!/bin/sh
exec /usr/share/tractatus/tractatus "$@"
LAUNCHER
chmod 0755 "$root/usr/bin/tractatus"
cat > "$root/usr/share/applications/tractatus.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Tractatus
Comment=Read Wittgenstein's Tractatus with interactive diagrams
Exec=tractatus
Icon=tractatus
Terminal=false
Categories=Education;Literature;
DESKTOP

# Keep Debian's license pointer next to the installed package documentation.
install -d "$root/usr/share/doc/tractatus"
cat > "$root/usr/share/doc/tractatus/copyright" <<'NOTICE'
Tractatus reader, copyright 2026 Ryan Kung.
The reader code is distributed under GPL-3.0-or-later. On Debian systems
the license text is available in /usr/share/common-licenses/GPL-3.
LispM UI is distributed under AGPL-3.0-or-later. Its license and the
book credits accompany the reader under /usr/share/tractatus.
NOTICE

# Both GTK variants provide the graphical reader. CJK fonts are optional.
cat > "$root/DEBIAN/control" <<CONTROL
Package: tractatus
Version: $version
Section: text
Priority: optional
Architecture: all
Maintainer: Ryan Kung <662346+RyanKung@users.noreply.github.com>
Depends: emacs-gtk (>= 1:30.1) | emacs-pgtk (>= 1:30.1), fonts-dejavu-core
Suggests: fonts-noto-cjk
Homepage: https://github.com/RyanKung/tractatus.el
Description: Interactive reader for Wittgenstein's Tractatus
 Follow all 526 propositions in an editable network or a block matrix.
 The German text and four abridged readings are available offline.
CONTROL
dpkg-deb --root-owner-group --build "$root" "$output"
