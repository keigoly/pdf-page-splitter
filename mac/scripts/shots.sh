#!/bin/bash
# 画面の画像を撮る (README とアプリ紹介用)。窓は画面に出さない。
#
#   scripts/shots.sh [出力先のフォルダー]      既定は build/shots。README 用は scripts/shots.sh ../docs/images
#
# 見本の PDF (docs/images/make_samples.py) を一時フォルダーに作って並べるので、利用者のファイル名やフォルダー名は写らない。
# できるもの: mac-{dark,light}-{empty,files,done}.png / mac-dark-password.png / mac-light-about.png
# 要るもの: python3 と PyMuPDF・pypdf (見本の PDF を作るため)。
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:-build/shots}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
scripts/build.sh >/dev/null
APP="build/PDF Page Splitter.app/Contents/MacOS/pdf-page-splitter"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export PDF_PAGE_SPLITTER_LOG_DIR="$WORK/logs"
python3 ../docs/images/make_samples.py "$WORK/samples" >/dev/null

for THEME in dark light; do
  "$APP" --theme "$THEME" --screenshot "$OUT/mac-$THEME-empty.png"
  "$APP" --theme "$THEME" --screenshot "$OUT/mac-$THEME-files.png" "$WORK"/samples/*.pdf
  # 分割し終えた画面: パスワード付きの見本は入れない (聞かれて止まるところは別の画像で見せる)
  mkdir -p "$WORK/$THEME"
  for FILE in "$WORK"/samples/*.pdf; do
    case "$FILE" in *パスワード*) ;; *) cp "$FILE" "$WORK/$THEME/" ;; esac
  done
  "$APP" --theme "$THEME" --run --screenshot "$OUT/mac-$THEME-done.png" "$WORK/$THEME"/*.pdf
done
"$APP" --theme dark --screenshot-password "$OUT/mac-dark-password.png"
"$APP" --theme light --screenshot-about "$OUT/mac-light-about.png"
ls "$OUT"/mac-*.png
