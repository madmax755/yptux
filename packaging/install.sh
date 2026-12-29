#!/bin/sh
# Installs this tarball for the current user (PREFIX defaults to ~/.local).
set -eu

src=$(cd "$(dirname "$0")" && pwd)
prefix=${PREFIX:-$HOME/.local}
share=$prefix/share
lib=$prefix/lib/yptux

rm -rf "$lib"
rm -rf "$share/yptux"
mkdir -p "$lib" "$prefix/bin" "$share/applications" "$share/metainfo" "$share/yptux"
cp -R "$src/bundle/." "$lib"
install -m 755 "$src/uninstall.sh" "$lib/uninstall.sh"
ln -sf "$lib/yptux" "$prefix/bin/yptux"
install -m 755 "$src/yptuxctl" "$prefix/bin/yptuxctl"
cp -R "$src/icons/." "$share/icons"
cp -R "$src/omarchy" "$share/yptux/omarchy"
install -m 644 "$src/io.github.yptux.metainfo.xml" "$share/metainfo/"
# Desktop launchers do not necessarily have $prefix/bin on their PATH.
sed "s|^Exec=\([a-z]*\)|Exec=\"$prefix/bin/\1\"|" "$src/io.github.yptux.desktop" \
    >"$share/applications/io.github.yptux.desktop"

command -v update-desktop-database >/dev/null 2>&1 &&
    update-desktop-database -q "$share/applications" || true
echo "Installed to $prefix. Remove with $lib/uninstall.sh"
