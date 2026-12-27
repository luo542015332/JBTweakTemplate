#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
export THEOS="${THEOS:-$HOME/theos}"

make clean || true
make package

mkdir -p repo
cp packages/*.deb repo/

cd repo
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
Architectures: iphoneos-arm64 iphoneos-arm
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
