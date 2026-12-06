#!/bin/bash
# PDF ページ分割 (macOS 版) をビルドする。Command Line Tools だけで足りる (Xcode は不要)。
#
#   scripts/build.sh
#
# SwiftPM でビルドし、"build/PDF Page Splitter.app" に入れて、その場かぎりの署名 (ad hoc) を付ける。
# 警告が 1 つでもあればビルドを止める (Windows 版のビルドと同じ)。
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/PDF Page Splitter.app"

mkdir -p build
if ! swift build -c release -Xswiftc -warnings-as-errors >build/swift-build.log 2>&1; then
  grep -E "error:|warning:" build/swift-build.log >&2 || tail -n 40 build/swift-build.log >&2
  echo "ビルドに失敗しました (build/swift-build.log)" >&2
  exit 1
fi
# SwiftPM は Xcode のテスト用ライブラリのフォルダーをリンクに足す。Command Line Tools だけのときは、そのフォルダーが
# 無いというリンカーの警告が出る。これは道具の側の話なので見逃し、それ以外の警告があれば止める。
QUIRK="ld: warning: search path '/Library/Developer/CommandLineTools/Developer/"
if grep "warning:" build/swift-build.log | grep -vqF "$QUIRK"; then
  grep "warning:" build/swift-build.log | grep -vF "$QUIRK" >&2
  echo "警告があります (build/swift-build.log)" >&2
  exit 1
fi
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/ja.lproj"
cp "$BIN/pdf-page-splitter" "$APP/Contents/MacOS/pdf-page-splitter"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/"
cp ja.lproj/InfoPlist.strings "$APP/Contents/Resources/ja.lproj/"
cp ../LICENSE "$APP/Contents/Resources/LICENSE.txt"
plutil -lint -s "$APP/Contents/Info.plist"

# ダウンロードした ZIP から展開したソースには「インターネットから来た」の印が付いていて、cp がそれを写してしまう。
# ここで作ったアプリは手元でビルドしたものなので、写ってきた印を外してから署名する。
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "できました: $(pwd)/$APP"
