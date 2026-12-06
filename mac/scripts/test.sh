#!/bin/bash
# PDF ページ分割 (macOS 版) の点検。ビルドしてから、次の 4 つを順に確かめる (どれかが失敗したら止まる)。
#
#   scripts/test.sh
#
#   1. 分割のテスト (pdf-split-tests。ほかのツールが作った試験用 PDF を含む)
#   2. 自己テスト (--selftest)
#   3. コマンド行 (--cli) で分けて、結果ファイルと終了コードを見る
#   4. 画面の道 (--screenshot --run。窓は画面に出さない) で分けて、できたファイルを数える
#
# ログは一時フォルダーに書かせる (利用者のログを汚さない)。
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh >/dev/null
BIN="$(swift build -c release --show-bin-path)"
APP="build/PDF Page Splitter.app/Contents/MacOS/pdf-page-splitter"
FIXTURES="../tests/PdfPageSplitter.Tests/fixtures"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export PDF_PAGE_SPLITTER_LOG_DIR="$WORK/logs"

echo "== 1. 分割のテスト"
"$BIN/pdf-split-tests" "$FIXTURES" 2>/dev/null | tail -n 3

echo "== 2. 自己テスト"
"$APP" --selftest

echo "== 3. コマンド行"
mkdir -p "$WORK/cli"
cp "$FIXTURES/plain.pdf" "$FIXTURES/rc4-user.pdf" "$WORK/cli/"
"$APP" --cli --report "$WORK/cli-ok.json" --password pw123 "$WORK/cli/plain.pdf" "$WORK/cli/rc4-user.pdf" 2>/dev/null
[ "$(ls "$WORK/cli/plain_pages" | wc -l | tr -d ' ')" = 3 ] && [ "$(ls "$WORK/cli/rc4-user_pages" | wc -l | tr -d ' ')" = 3 ]
grep -q '"ok" : true' "$WORK/cli-ok.json"
set +e
"$APP" --cli --report "$WORK/cli-ng.json" "$WORK/cli/rc4-user.pdf" "$WORK/cli/nai.pdf" >/dev/null 2>&1; NG=$?
"$APP" --cli >/dev/null 2>&1; USAGE=$?
set -e
[ "$NG" = 1 ] && [ "$USAGE" = 2 ] && grep -q '"ok" : false' "$WORK/cli-ng.json"
[ ! -e "$WORK/cli/rc4-user_pages (2)" ]
echo "OK  成功 0 / 失敗あり 1 / 指定の誤り 2"

echo "== 4. 画面の道"
mkdir -p "$WORK/gui"
cp "$FIXTURES/plain.pdf" "$FIXTURES/rc4-user.pdf" "$FIXTURES/direct-aes128-owner.pdf" "$WORK/gui/"
"$APP" --run --password pw123 --screenshot "$WORK/gui.png" "$WORK/gui/plain.pdf" "$WORK/gui/rc4-user.pdf" "$WORK/gui/direct-aes128-owner.pdf" 2>/dev/null
for NAME in plain rc4-user direct-aes128-owner; do
  [ "$(ls "$WORK/gui/${NAME}_pages" | wc -l | tr -d ' ')" = 3 ]
done
[ -s "$WORK/gui.png" ]
[ "$(grep -c '"phase":"split.done"' "$WORK/logs/split.jsonl")" = 5 ]
echo "OK  3 個とも 3 ページに分かれ、画面の絵が保存された"
echo "全部通りました"
