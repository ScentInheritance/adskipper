#!/usr/bin/env bash
# build_ipa.sh — 在 macOS 上从源码产出可直接自签的 IPA（需要 Theos + Xcode CLT）
#
#   ./tools/build_ipa.sh
#   THEOS=~/theos ./tools/build_ipa.sh
#
# 产物：dist/AdSkipperTester.ipa      （含 tester App + 注入好的 AdSkipper.dylib）
#       dist/AdSkipper.dylib          （可单独注入到任意已砸壳 App）

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export THEOS="${THEOS:-$HOME/theos}"
DIST="$ROOT/dist"
STAGE="$ROOT/build/ipa-stage"

if [ ! -d "$THEOS/makefiles" ]; then
  echo "!! 找不到 Theos：$THEOS"
  echo "   安装：git clone --recursive https://github.com/theos/theos.git ~/theos"
  echo "       然后把 iOS SDK 放进 ~/theos/sdks/"
  exit 1
fi

echo "==> 1/6 编译 AdSkipper.dylib"
make -C "$ROOT" FINALPACKAGE=1

DYLIB="$(find "$ROOT/.theos" -name 'AdSkipper.dylib' -type f | head -n1)"
[ -n "$DYLIB" ] || { echo "!! 没找到 AdSkipper.dylib"; exit 1; }
echo "    $DYLIB"
echo "    $(/usr/bin/file "$DYLIB" | sed 's/.*: //')"

echo "==> 2/6 编译 AdSkipperTester.app"
make -C "$ROOT/tester" FINALPACKAGE=1

APP="$(find "$ROOT/tester/.theos" -maxdepth 4 -name 'AdSkipperTester.app' -type d | head -n1)"
[ -n "$APP" ] || { echo "!! 没找到 AdSkipperTester.app"; exit 1; }
echo "    $APP"

echo "==> 3/6 组装 Payload"
rm -rf "$STAGE"
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
rm -rf "$STAGE/Payload/AdSkipperTester.app/_CodeSignature"

echo "==> 4/6 打未签名 IPA"
mkdir -p "$DIST"
( cd "$STAGE" && /usr/bin/zip -qry "$DIST/_raw.ipa" Payload )
echo "    $DIST/_raw.ipa"

echo "==> 5/6 注入 dylib"
python3 "$ROOT/tools/inject_ipa.py" \
  --ipa "$DIST/_raw.ipa" \
  --dylib "$DYLIB" \
  --config "$ROOT/AdSkipperConfig.plist" \
  --out "$DIST/AdSkipperTester.ipa" \
  --strip-codesig

cp "$DYLIB" "$DIST/AdSkipper.dylib"
rm -f "$DIST/_raw.ipa"

echo "==> 6/6 完成"
ls -lh "$DIST"
echo
echo "把 dist/AdSkipperTester.ipa 拖进 Sideloadly / Esign，用你的 Apple ID 自签安装。"
echo "dist/AdSkipper.dylib 可单独注入到任意已砸壳的 App。"
