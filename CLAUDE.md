# PDF ページ分割 — Claude Code への指示

## 開発フロー

1. 変更は Step 1(見える化: まずログ `%LOCALAPPDATA%\PdfPageSplitter\logs\split.jsonl` と `--cli --report` の結果で、問題の所在を確かめる)→ Step 2(原因の箇所だけを最小限に直す)→ Step 3(周辺の整合: `windows/*.ps1`・README・DEVELOPMENT.md を合わせる)の順。具体は `DEVELOPMENT.md` §3。
2. 新しいブランチは専用の worktree で作ることを勧める。

## 禁止事項

- PDFsharp の版を 6.2.4 から上げる (6.5.0 からライセンスが AGPL-3.0 に変わり、ライセンスの登録が無いと実行時に止まる)。
- 分割の成否を、終了コードやページ数だけで判断する (中身が壊れていても「成功」になった実例がある。別のツールの結果と突き合わせる。`DEVELOPMENT.md` §3 Step 1)。
- PDF やファイル名を外部のサービスへ送る処理を足す (PC の中だけで処理する道具)。通信をする処理も足さない。
- 実際の文書の PDF や、利用者のフォルダー名・ファイル名が写った画像を repo に入れる。試験用の PDF は `tests/PdfPageSplitter.Tests/fixtures/make_fixtures.py`、README の画面は `docs/images/make_samples.py` の見本で作る。

## このリポジトリ固有の指示

- 使い方は `README.md`、仕組みとコマンドは `DEVELOPMENT.md` §4、既知の問題は §2。
- 動作確認の型: `windows\build.ps1` (テスト + 発行) → `windows\install.ps1` → `windows\check.ps1` (`RESULT OK`)。画面を触った変更は `windows\shots.ps1` の PNG (`artifacts\shots\`・ダークとライトの両方) を見る。
- ビルドは Windows と .NET SDK 10。`.ps1` は BOM 付き UTF-8 で保存する (PowerShell 5.1 は BOM が無いと日本語を読み違える)。
- 画面の色は `Theme.cs` の名前だけを使う (画面に色の値を直接書かない)。標準の Button はダークで自前の描画が効かないので、ボタンは `RoundedButton` を使う。
- 画面の文言は日本語。分割の規則は Core にだけ書き、画面とコマンド行で二重に持たない。
- **Mac 版は `mac/`** (Swift・PDFKit・試作)。手順と既知の問題は `mac/DEVELOPMENT.md`。動作確認の型は `mac/scripts/test.sh` (「全部通りました」)、画面を触った変更は `mac/scripts/shots.sh` の PNG を見る。窓を画面に出して確かめる処理は足さない (使っている人の作業に割り込む)。分割の規則・文言・起動の仕方は Windows 版と揃えてあるので、片方だけ変えない。
- exe に入るライブラリを足したり版を変えたりしたら、発行物の `PdfPageSplitter.deps.json` と `THIRD-PARTY-NOTICES.txt` を突き合わせて直す。
