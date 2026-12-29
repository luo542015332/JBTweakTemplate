#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"
export THEOS_PACKAGE_SCHEME=roothide

make clean || true
make package THEOS_PACKAGE_SCHEME=roothide

mkdir -p repo
rm -f repo/*.deb
cp packages/*.deb repo/

cd repo

# roothide 包：Irisin 的 roothide 布局使用 iphoneos-arm64e，
# 同时给所有 dylib / preference bundle 补 CS_ADHOC 签名标志（vphone 环境要求）。
ARCH="iphoneos-arm64e"
LDID="$(command -v ldid || true)"
if [ -z "$LDID" ] && [ -x "${THEOS}/bin/ldid" ]; then
    LDID="${THEOS}/bin/ldid"
fi
echo "LDID=${LDID:-NONE}"
if [ -n "$LDID" ]; then
    "$LDID" -h "$tmp/pkg/Library/MobileSubstrate/DynamicLibraries/JBTweakTemplate.dylib" 2>&1 | head -5 || true
fi

for deb in *.deb; do
    tmp="$(mktemp -d)"
    dpkg-deb -R "$deb" "$tmp/pkg" >/dev/null

    if grep -q '^Architecture:' "$tmp/pkg/DEBIAN/control"; then
        sed -i.bak "s/^Architecture:.*/Architecture: ${ARCH}/" "$tmp/pkg/DEBIAN/control"
        rm -f "$tmp/pkg/DEBIAN/control.bak"
    fi

    # 双路径兜底：roothide 用 Library/...，rootless 兼容层扫 /var/jb/Library/...
    # 两份都放，避免注入器扫不到导致完全不加载
    if [ -d "$tmp/pkg/Library/MobileSubstrate/DynamicLibraries" ]; then
        mkdir -p "$tmp/pkg/var/jb/Library/MobileSubstrate/DynamicLibraries"
        cp -f "$tmp/pkg/Library/MobileSubstrate/DynamicLibraries/"* \
              "$tmp/pkg/var/jb/Library/MobileSubstrate/DynamicLibraries/" 2>/dev/null || true
    fi

    if [ -n "$LDID" ]; then
        while IFS= read -r -d '' macho; do
            "$LDID" -S -Cadhoc "$macho" || echo "ldid skip: $macho"
            echo "signed: $macho"
            "$LDID" -h "$macho" 2>&1 | head -3 || true
        done < <(find "$tmp/pkg" -type f \( -name '*.dylib' -o -path '*/PreferenceBundles/*' -type f \) -print0 2>/dev/null || true)
    fi

    newdeb="$(echo "$deb" | sed -E 's/_iphoneos-arm64(64e)?\.deb$/_iphoneos-arm64e.deb/')"
    rm -f "$newdeb"
    dpkg-deb -b "$tmp/pkg" "$newdeb" >/dev/null
    if [ "$newdeb" != "$deb" ]; then
        rm -f "$deb"
    fi
    echo "roothide package: $newdeb"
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
Architectures: ${ARCH}
Components: main
Description: JBTweakTemplate jailbreak repository (roothide)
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
