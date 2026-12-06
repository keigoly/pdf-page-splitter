# PDF ページ分割 (macOS 版) — DEVELOPMENT.md

## 1. このディレクトリの役割

「PDF ページ分割」の macOS 版 (試作・版は 0.1.0)。Swift で書いてあり、PDF の読み書きは macOS に入っている PDFKit を使う (外部のライブラリは使わない)。
分割の規則・画面の文言・起動の仕方・ログの項目は Windows 版 (`../src/`) と同じにしてある。使い方は [../README.md](../README.md) の「Mac 版」。

配り方は「ソースからビルド」だけ (Apple の開発者 ID での署名と公証をしていないので、ビルド済みのアプリは配っていない)。

## 2. 現在の問題点

- **実際の画面での操作を確かめていない。** 確かめたのは、分割 (テスト 159 件)・コマンド行・画面の道 (`--screenshot --run`: 窓を画面に出さずに「分割する」と同じ道を通す)・止まった画面の絵 (ダークとライト) まで。次の操作は、アプリを開いて手で確かめる必要がある: 起動してメニューが出ること・ドラッグ＆ドロップ (強調を含む)・「PDF を追加…」と「参照…」の選ぶ画面・パスワードの入力欄 (シート) に入力して進む操作・「中止」・分割の途中で閉じるときの確認・Finder の「このアプリケーションで開く」と Dock のアイコンへのドロップ・キーボード操作・VoiceOver。
- **`--screenshot` の絵は「前面にない窓」の見た目になる** (信号機のボタンが灰色・既定のボタンに色が付かない)。窓を画面に出さずに描かせているため。画面に出すと、使っている人の作業に割り込むのでやらない (activationPolicy を `.prohibited` にしても、前に出す指示をした窓は画面に載ることを 1×1 の透明な窓で確かめた)。
- **書類・デスクトップ・ダウンロードなどのフォルダーにある PDF を初めて分けるとき、macOS がフォルダーへのアクセスの許可を求めることがある。** その場かぎりの署名 (ad hoc) なので、ビルドし直すと、もう一度聞かれることがある。
- しおり (目次) と文書情報 (タイトルなど) は、分割後の PDF には引き継がない。別のページへ飛ぶリンクは残るが、飛び先のページが無いので働かない (PyMuPDF で確認)。フォームの入力欄がどうなるかは確かめていない。
- 開くのにパスワードが要る PDF や、編集・印刷を禁じた PDF を分けると、できた PDF にはパスワードも制限も付かない (テストあり)。
- 確かめたのは macOS 27・Apple シリコンだけ。対象は macOS 14 以降としているが、14〜26 と Intel の Mac では動かしていない。

Windows 版の制限のうち「`/Encrypt` を trailer に直接書いた PDF は分割できない」は、Mac 版には無い (PDFKit はこの形を読める。試験用の PDF で、本文・大きさが元と同じになることを確かめてある)。そのため Mac 版には、この形を見つけて止める処理を入れていない。

## 3. バグ修正時の手順 (一気に直さない)

### Step 1: 調査とログ追加 (見える化)
- 分割のログ: `~/Library/Logs/PdfPageSplitter/split.jsonl` (1 行 1 JSON)。項目は Windows 版と同じ: `ts` / `requestId` (1 回の操作で共通) / `phase` (`split.start` `split.done` `split.failed` `split.password` `split.canceled` `selftest`) / `ok` / `ms` / `file` / `pages` / `output` / `error`。置き場は環境変数 `PDF_PAGE_SPLITTER_LOG_DIR` で変えられる (点検のときは一時フォルダーに向ける)。
- 「分割はできたが中身がおかしい」ときは、問題の PDF を画面なしで分け (`pdf-page-splitter --cli --report 結果.json <PDF>`)、できたページを別のツール (PyMuPDF など) で開いて、元のページと本文・大きさ・回転・画像を突き合わせる。**終了コードとページ数だけで正しいと判断しない。**
- 画面の見た目・画面の道: `scripts/shots.sh` (見本の PDF で 8 枚)。中身は `pdf-page-splitter [--theme light|dark] --screenshot 画像.png [--run] [--password パスワード] [PDF...]`。
- 結果を確認してから Step 2 へ。

### Step 2: 原因箇所のみ最小限の改修
- 分割の規則は `Sources/PdfSplitCore/Splitter.swift` だけにある。画面 (`MainWindow.swift`) とコマンド行 (`main.swift`) は `SplitJob.run` を呼ぶだけなので、分割の不具合で画面を触らない。
- 先に `Sources/PdfSplitTests/main.swift` に再現するテストを足し、`scripts/test.sh` で落ちるのを見てから直す。ほかのツールが作った PDF が要るときは `../tests/PdfPageSplitter.Tests/fixtures/make_fixtures.py` に足す (Windows 版と共用)。
- 守る性質 (Windows 版と同じ): 既にあるフォルダーを上書きしない (`_pages (2)`)・途中で失敗や中止をしたら何も残さない (書きかけは `.partial-*` に作って最後に名前を変える)・壊れた PDF を黙って作らない (書いたページを開き直して確かめる)。
- 結果を確認してから Step 3 へ。

### Step 3: 周辺の整合性確認と改修
- `scripts/test.sh` が「全部通りました」になるのを見る。画面を触ったら `scripts/shots.sh` の絵を、ダークとライトの両方で見る。
- 分割の規則・文言・起動の仕方を変えるときは、Windows 版 (`../src/`) と揃えるかを決め、README とこの文書を同じ変更で直す。

## 4. 仕組み

```
Package.swift                 SwiftPM の定義 (macOS 14 以降)
Sources/PdfSplitCore/         分割 (Splitter)・ログ (Log)・試験用の PDF (SamplePdf)・自己テスト (SelfTest)
Sources/PdfPageSplitter/      画面 (AppKit) と起動の振り分け (main.swift)
Sources/PdfSplitTests/        分割のテスト (実行ファイル。終了コード 0 = 全部通過)
scripts/build.sh              ビルドして build/PDF Page Splitter.app を作る
scripts/test.sh               点検 (分割のテスト・自己テスト・コマンド行・画面の道)
scripts/shots.sh              画面の画像を撮る
scripts/make_icns.py          AppIcon.icns を作る
Info.plist・ja.lproj/         アプリの包みの定義と、日本語の名前
AppIcon.icns                  アイコン

.build/・build/               ビルドの生成物 (git に入れない)
~/Library/Logs/PdfPageSplitter/   ログ
```

| やること | コマンド (`mac/` で) |
|---|---|
| ビルド | `scripts/build.sh` |
| 点検 | `scripts/test.sh` |
| 画面の画像 | `scripts/shots.sh [出力先]` (README 用は `scripts/shots.sh ../docs/images`) |
| アイコンを作り直す | `python3 scripts/make_icns.py` (Pillow が要る) |

- **要るもの**: Xcode Command Line Tools (`xcode-select --install`)。Xcode は要らない。警告が 1 つでもあればビルドを止める。
- **XCTest と SwiftUI を使っていない理由**: Command Line Tools だけでは XCTest が使えないので、テストは実行ファイルにしてある。SwiftUI は `@State` などのマクロのプラグインが Command Line Tools に無くてビルドできなかったので、画面は AppKit で組んである。
- **分割**: PDFKit でページを 1 枚ずつ新しい文書に写して書き出す。ページの中身 (本文・画像) は作り直さずにそのまま写る (JPEG の画像が元とバイト単位で同じことを確かめた)。そのページで使うものだけが入るので、ほかのページの画像を抱え込んで大きくなることはない。
- **起動の仕方**: 引数なし = 画面 / PDF を渡す = 一覧に並べて開く / `--run` = 開いてすぐ分割 / `--cli` = 画面なし / `--selftest` = 点検 / `--screenshot` `--screenshot-password` `--screenshot-about` `--theme` = 開発用。詳しくは `Sources/PdfPageSplitter/main.swift` の先頭。Finder の「このアプリケーションで開く」と Dock へのドロップは、一覧に並べるだけで、分割は「分割する」を押してから。
- **名前**: 包みのファイル名と Info.plist の名前は英字の `PDF Page Splitter`、日本語の環境で出る名前は `ja.lproj/InfoPlist.strings` の「PDF ページ分割」。ファイル名と Info.plist の名前が同じときだけ日本語の名前が出るので、片方だけ変えない。
- **版**: Mac 版の版は `Info.plist` の `CFBundleShortVersionString` (Windows 版の版とは別に数える)。
- **アイコン**: Windows 版と同じ絵 (`../assets/icon/nai/source-white.png`) を、macOS の形 (角丸の四角・まわりは透明・薄い影) にしたもの。
- **署名**: その場かぎりの署名 (ad hoc)。自分でビルドしたアプリは、その Mac でそのまま開ける。

## 5. 関連ドキュメント

- 使い方: [../README.md](../README.md)
- 全体の開発の手順: [../DEVELOPMENT.md](../DEVELOPMENT.md)
- ライセンス: [../LICENSE](../LICENSE)
