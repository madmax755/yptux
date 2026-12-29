#!/bin/sh
# Removes what install.sh installed. Settings and study data are kept.
set -eu

prefix=${PREFIX:-$HOME/.local}
share=$prefix/share

rm -f "$prefix/bin/yptux" "$prefix/bin/yptuxctl" \
    "$share/applications/io.github.yptux.desktop" \
    "$share/metainfo/io.github.yptux.metainfo.xml" \
    "$share"/icons/hicolor/*/apps/io.github.yptux.png \
    "$share/icons/hicolor/scalable/apps/io.github.yptux.svg"
rm -rf "$prefix/lib/yptux" "$share/yptux"
echo "Removed yptux from $prefix"
