#!/usr/bin/env bash
# Builds the release bundle, checks that it can start on a user's machine, and
# packages it into dist/. Extra arguments go to `flutter build linux`.
set -euo pipefail

cd "$(dirname "$0")/.."
version=$(sed -n 's/^version: *\([0-9][0-9.]*\).*/\1/p' pubspec.yaml)
bundle=build/linux/x64/release/bundle

# System libraries the bundle may link to, and the Debian package of each. A
# library missing here fails the build rather than the user's launch.
declare -A packages=(
    [libc.so.6]=libc6
    [libm.so.6]=libc6
    [libdl.so.2]=libc6
    [libpthread.so.0]=libc6
    [librt.so.1]=libc6
    [ld-linux-x86-64.so.2]=libc6
    [libgcc_s.so.1]=libgcc-s1
    [libstdc++.so.6]=libstdc++6
    [libgtk-3.so.0]="libgtk-3-0 | libgtk-3-0t64"
    [libgdk-3.so.0]="libgtk-3-0 | libgtk-3-0t64"
    [libglib-2.0.so.0]="libglib2.0-0 | libglib2.0-0t64"
    [libgobject-2.0.so.0]="libglib2.0-0 | libglib2.0-0t64"
    [libgio-2.0.so.0]="libglib2.0-0 | libglib2.0-0t64"
    [libgmodule-2.0.so.0]="libglib2.0-0 | libglib2.0-0t64"
    [libpango-1.0.so.0]=libpango-1.0-0
    [libpangocairo-1.0.so.0]=libpangocairo-1.0-0
    [libharfbuzz.so.0]=libharfbuzz0b
    [libcairo.so.2]=libcairo2
    [libcairo-gobject.so.2]=libcairo-gobject2
    [libgdk_pixbuf-2.0.so.0]=libgdk-pixbuf-2.0-0
    [libatk-1.0.so.0]="libatk1.0-0 | libatk1.0-0t64"
    [libepoxy.so.0]=libepoxy0
    [libfontconfig.so.1]=libfontconfig1
    [libEGL.so.1]=libegl1
    [libGL.so.1]=libgl1
    [libGLESv2.so.2]=libgles2
    [libz.so.1]=zlib1g
    [libwayland-client.so.0]=libwayland-client0
    [libwayland-egl.so.1]=libwayland-egl1
)

die() {
    echo "build.sh: $1" >&2
    exit 1
}

grep -q "\"version\": \"$version\"" manifest.json ||
    die "manifest.json is not at version $version"

flutter build linux --release "$@"

# Verify every ELF file: relocatable search paths only, and every dependency
# either inside the bundle or declared above.
declare -A depends=()
glibc=0
while IFS= read -r -d '' file; do
    readelf -h "$file" >/dev/null 2>&1 || continue
    dynamic=$(readelf -d "$file")
    origin=$(dirname "$file")
    runpath=$(sed -n 's/.*(R[UN]*PATH).*\[\(.*\)\]/\1/p' <<<"$dynamic")
    IFS=: read -ra entries <<<"$runpath"
    search=()
    for entry in "${entries[@]}"; do
        # shellcheck disable=SC2016
        [[ $entry == '$ORIGIN' || $entry == '$ORIGIN/'* ]] ||
            die "$file has a RUNPATH outside the bundle: $entry"
        search+=("$origin${entry#\$ORIGIN}")
    done
    while IFS= read -r library; do
        [ -n "$library" ] || continue
        for dir in "${search[@]}"; do
            [ -e "$dir/$library" ] && continue 2
        done
        [ -n "${packages[$library]:-}" ] ||
            die "$file needs $library, which is neither bundled nor declared"
        depends[${packages[$library]}]=1
    done <<<"$(sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' <<<"$dynamic")"
    needs=$(readelf -V "$file" | grep -o 'GLIBC_[0-9][0-9.]*' | cut -c7- || true)
    glibc=$(printf '%s\n%s\n' "$glibc" "$needs" | sort -V | tail -n 1)
done < <(find "$bundle" -type f -print0)
echo "Bundle verified. Highest glibc symbol version required: GLIBC_$glibc"

depends["libc6 (>= $glibc)"]=1
unset 'depends[libc6]'
# yptuxctl needs one of these.
depends["libglib2.0-bin | systemd"]=1
dependency_list=$(printf '%s\n' "${!depends[@]}" | sort | paste -sd, - | sed 's/,/, /g')

rm -rf dist
name=yptux-$version-linux-x64
tar_root=dist/$name
mkdir -p "$tar_root"
cp -R "$bundle" "$tar_root/bundle"
cp -R packaging/icons "$tar_root/icons"
install -m 755 packaging/yptuxctl packaging/install.sh packaging/uninstall.sh "$tar_root/"
install -m 644 packaging/io.github.yptux.desktop packaging/io.github.yptux.metainfo.xml LICENSE NOTICE "$tar_root/"
cp -R packaging/omarchy "$tar_root/omarchy"
# The root manifest serves the repository as a plugin; installed, the widget
# files sit beside it.
sed 's|packaging/omarchy/||' manifest.json >"$tar_root/omarchy/manifest.json"
install -m 644 assets/icon.svg -D "$tar_root/icons/hicolor/scalable/apps/io.github.yptux.svg"
tar -C dist --owner=0 --group=0 -czf "dist/$name.tar.gz" "$name"

deb=dist/deb
mkdir -p "$deb/DEBIAN" "$deb/usr/lib" "$deb/usr/bin" "$deb/usr/share/applications" \
    "$deb/usr/share/metainfo" "$deb/usr/share/doc/yptux" "$deb/usr/share/yptux"
cp -R "$bundle" "$deb/usr/lib/yptux"
ln -s ../lib/yptux/yptux "$deb/usr/bin/yptux"
install -m 755 packaging/yptuxctl "$deb/usr/bin/yptuxctl"
cp -R "$tar_root/icons" "$deb/usr/share/icons"
cp -R "$tar_root/omarchy" "$deb/usr/share/yptux/omarchy"
install -m 644 packaging/io.github.yptux.desktop "$deb/usr/share/applications/"
install -m 644 packaging/io.github.yptux.metainfo.xml "$deb/usr/share/metainfo/"
install -m 644 LICENSE "$deb/usr/share/doc/yptux/copyright"
install -m 644 NOTICE "$deb/usr/share/doc/yptux/NOTICE"
cat >"$deb/DEBIAN/control" <<CONTROL
Package: yptux
Version: $version
Architecture: amd64
Maintainer: yptux contributors <noreply@github.com>
Installed-Size: $(du -sk "$deb/usr" | cut -f1)
Depends: $dependency_list
Recommends: xdg-utils, fonts-noto-cjk
Section: education
Priority: optional
Description: Unofficial YPT (Yeolpumta) study timer
 A study timer for the Linux desktop that records time to your YPT account.
CONTROL
chmod -R u=rwX,go=rX "$deb"
dpkg-deb --root-owner-group --build "$deb" "dist/yptux_${version}_amd64.deb" >/dev/null

# Arch: same files, with the metadata pacman reads from the head of the archive.
cat >dist/.PKGINFO <<PKGINFO
pkgname = yptux
pkgver = $version-1
pkgdesc = Unofficial YPT (Yeolpumta) study timer
builddate = $(date +%s)
packager = yptux contributors
size = $(du -sb "$deb/usr" | cut -f1)
arch = x86_64
license = GPL-3.0-only
depend = gtk3
depend = libepoxy
depend = fontconfig
depend = wayland
depend = gcc-libs
depend = glibc>=$glibc
optdepend = noto-fonts-cjk: Korean, Chinese and Japanese text
PKGINFO
tar --owner=0 --group=0 -cJf "dist/yptux-$version-1-x86_64.pkg.tar.xz" \
    -C "$PWD/dist" .PKGINFO -C "$PWD/$deb" usr
rm -rf "$deb" "$tar_root" dist/.PKGINFO
ls -l dist
