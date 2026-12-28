#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"

make clean || true
make package

mkdir -p repo
rm -f repo/*.deb
cp packages/*.deb repo/

cd repo

# Theos 只在 control 里写主架构 iphoneos-arm64，而产物已是 arm64 + arm64e 的 fat 包。
# 在 arm64e 设备（A12 及以上）上 Sileo 会报「不受支持的架构」，这里重写 Architecture。
ARCHES="iphoneos-arm64 iphoneos-arm64e"

for deb in *.deb; do
    tmp="$(mktemp -d)"
    dpkg-deb -R "$deb" "$tmp/pkg" >/dev/null
    if ! grep -q '^Architecture:.*iphoneos-arm64e' "$tmp/pkg/DEBIAN/control"; then
        sed -i.bak "s/^Architecture:.*/Architecture: ${ARCHES}/" "$tmp/pkg/DEBIAN/control"
        rm -f "$tmp/pkg/DEBIAN/control.bak"
        newdeb="$(echo "$deb" | sed -E 's/_iphoneos-arm64(64e)?\.deb$/_iphoneos-arm64.deb/')"
        rm -f "$newdeb"
        dpkg-deb -b "$tmp/pkg" "$newdeb" >/dev/null
        if [ "$newdeb" != "$deb" ]; then
            rm -f "$deb"
        fi
        echo "patched architecture: $newdeb"
    fi
    rm -rf "$tmp"
done

dpkg-scanpackages . /dev/null | sed 's@^Filename: \./@Filename: @' > Packages
gzip -9 -c Packages > Packages.gz

MD5_PKG=$(md5sum Packages | cut -d' ' -f1)
MD5_PKG_GZ=$(md5sum Packages.gz | cut -d' ' -f1)
SHA_PKG=$(sha256sum Packages | cut -d' ' -f1)
SHA_PKG_GZ=$(sha256sum Packages.gz | cut -d' ' -f1)
SIZE_PKG=$(wc -c < Packages | tr -d ' ')
SIZE_PKG_GZ=$(wc -c < Packages.gz | tr -d ' ')

cat > Release <<EOF
Origin: JBTweakTemplate
Label: JBTweakTemplate
Suite: stable
Codename: stable
Architectures: iphoneos-arm64 iphoneos-arm64e
Components: main
Description: JBTweakTemplate jailbreak repository
Date: $(date -Ru)
MD5Sum:
 ${MD5_PKG} ${SIZE_PKG} Packages
 ${MD5_PKG_GZ} ${SIZE_PKG_GZ} Packages.gz
SHA256:
 ${SHA_PKG} ${SIZE_PKG} Packages
 ${SHA_PKG_GZ} ${SIZE_PKG_GZ} Packages.gz
EOF

echo "Repo ready: $(pwd)"
ls -la
