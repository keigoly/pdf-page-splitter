# PDF ページ分割 — DEVELOPMENT.md

## 1. このリポジトリの役割

アプリ「PDF ページ分割」。PDF を 1 ページずつ別の PDF に分けて保存する。
ファイルを外部へ送らずに、PC の中だけで処理する。使い方は [README.md](README.md)。

- **Windows 版** (PdfPageSplitter.exe・C# と PDFsharp): この文書が扱う。
- **Mac 版** (試作・Swift と PDFKit): `mac/` にあり、問題点・手順・仕組みは [mac/DEVELOPMENT.md](mac/DEVELOPMENT.md) に分けてある。分割の規則・画面の文言・起動の仕方・ログの項目は 2 つで揃えてあるので、片方を変えるときは、もう片方も揃えるかを決める。

## 2. 現在の問題点

- **暗号化の情報 (`/Encrypt`) が trailer に直接書かれた PDF は分割できない** (MuPDF 系のツールが作る形)。PDFsharp 6.2.4 がこの形を暗号化なしとして読み、復号しないままのページを「成功」として書き出すため、`PdfSplitter.HasDirectEncryptDictionary` が開く前に見つけて止めている (テストあり)。一般的な形 (`/Encrypt 12 0 R`) の暗号化 PDF は中身まで正しく分割できる。対応するなら qpdf を同梱してこの形だけ任せる案がある (未着手)。
- **PDFsharp を 6.2.4 から上げられない。** 6.5.0 でライセンスが MIT から AGPL-3.0 (商用は有償) に変わり、ライセンスの登録が無いと実行時に `PdfSharpLicenseException` で止まる。6.2.x には今後の修正が入らない見込み。
- **PDFsharp 6.2.4 が連れてくる `System.Security.Cryptography.Pkcs` 8.0.1 に既知の脆弱性がある** (GHSA-846f-f764-76mx・GHSA-2fmv-rv2c-59x7)。`PdfPageSplitter.Core.csproj` で直った版を直接指定して上書きしている。このアプリは PDF の電子署名を扱わないので通らない道で、配る exe にも入らない (発行物の deps.json に出ない = .NET デスクトップ ランタイムの側の版が使われる)。ビルドで NU1902 / NU1903 が出たら、ここを新しい版に上げる。
- **次の操作は、画像では確かめられていない**: ドラッグ＆ドロップ中の強調・ボタンのホバー・キーボード操作 (Tab / Enter / Space)・パスワードを入力して進む操作・100% 以外の表示倍率。`windows\shots.ps1` が取るのは止まった画面だけ。パスワードの判定そのものはテスト済み。
- **ダークの配色は WinForms の評価版の API に乗っている** (`Application.SetColorMode`・WFO5001 の警告つきなので csproj で抑えている)。標準の Button は、ダークでは OS の描画に切り替わって自前の描画が呼ばれないので、ボタンは Control から作ってある (`Controls.cs` の `RoundedButton`)。.NET を上げたときは `windows\shots.ps1` で見た目を見直す。
- **`--screenshot` の画像は、最初の 1 回の取得に白い塗り残しが混じることがあった。** 画面の外に開いた窓には WM_PAINT が来ず、部品の描画は PrintWindow の中で起きる (1 回目は 15 回中 3 回で白が混じり、2 回目以降は 30 回中 0 回)。`MainForm.CaptureWindow` が、続けて 2 回同じ絵になるまで撮り直す (直した後は 45 回中 0 回)。
- しおり (目次) と文書情報 (タイトルなど) は、分割後の各 PDF には引き継がない。別のページへ飛ぶリンクは残るが、飛び先のページが無いので働かない。ページの本文・大きさ・回転・画像は引き継ぐ。
- exe に署名をしていない (初めて開くときに Windows の SmartScreen が出ることがある)。

## 3. バグ修正時の手順 (一気に直さない)

### Step 1: 調査とログ追加 (見える化)
- 分割のログ: `%LOCALAPPDATA%\PdfPageSplitter\logs\split.jsonl` (1 行 1 JSON)。項目は `ts` / `requestId` (1 回の操作で共通) / `phase` (`split.start` `split.done` `split.failed` `split.password` `split.canceled` `selftest` `ui.error`) / `ok` / `ms` / `file` / `pages` / `output` / `error`。
- インストールの記録: 同じ場所の `install.jsonl`。
- 実物の点検: `windows\check.ps1` (読むだけ + 自己テスト・終了コード 0 = OK)。
- 「分割はできたが中身がおかしい」ときは、問題の PDF を画面無しで分割し (`PdfPageSplitter.exe --cli --report 結果.json <PDF>`)、出力を別のツール (PyMuPDF・`pdfseparate`) の結果と突き合わせる。**終了コードとページ数だけで正しいと判断しない** (暗号化の件は、これで見つけた)。
- 画面の見た目・画面の道の点検: `windows\shots.ps1` (発行済みの exe の画面を、ダーク・ライトの 空 / 一覧 / 分割後、パスワード入力欄、「このアプリについて」の 9 枚で `artifacts\shots\` に保存する)。中身は `PdfPageSplitter.exe [--theme light|dark] --screenshot 画像.png [--run] [PDF...]` (`--run` を付けると「分割する」と同じ道を通した後の画面)・`--screenshot-password 画像.png`・`--screenshot-about 画像.png`。窓は画面の外に・前面に出さずに開くので、作業の邪魔をしない。
- 結果を確認してから Step 2 へ。

### Step 2: 原因箇所のみ最小限の改修
- 分割の規則は `src/PdfPageSplitter.Core/PdfSplitter.cs` だけにあり、画面 (`MainForm.cs`) とコマンド行 (`Program.cs`) は `SplitJob.Run` を呼ぶだけなので、分割の不具合で画面を触らない。
- 先に `tests/PdfPageSplitter.Tests/Program.cs` に再現するテストを足し、`windows\build.ps1 -TestOnly` で落ちるのを見てから直す。ほかのツールが作った PDF が要るときは `tests/PdfPageSplitter.Tests/fixtures/make_fixtures.py` に足して作り直す。
- 守る性質: 既にあるフォルダーを上書きしない (`_pages (2)`)・途中で失敗や中止をしたら何も残さない (書きかけは `.partial-*` に作って最後に名前を変える)・壊れた PDF を黙って作らない。
- 結果を確認してから Step 3 へ。

### Step 3: 周辺の整合性確認と改修
- `windows\install.ps1` で入れ直し、`windows\check.ps1` が `RESULT OK` になるのを見る。
- 起動の仕方 (引数)・保存先の規則・インストール先を変えたら、`windows\install.ps1` `windows\check.ps1`・README・この文書を同じ変更で直す。

## 4. 仕組み

```
src/PdfPageSplitter.Core/     分割・ログ・自己テスト (PDFsharp 6.2.4)
src/PdfPageSplitter/          画面 (WinForms) と起動の振り分け
tests/PdfPageSplitter.Tests/  分割のテスト (終了コード 0 = 全部通過) と、試験用の PDF (fixtures/)
windows/*.ps1                 build / install / check / shots
assets/icon/                  アイコン (app.ico) を作るスクリプトと元の絵
docs/images/                  README の画像と、それを作るスクリプト
mac/                          Mac 版 (mac/DEVELOPMENT.md)

artifacts\                    ビルドの生成物 (git に入れない)
dist\                         発行物 (PdfPageSplitter.exe 1 個・git に入れない)
%LOCALAPPDATA%\Programs\PdfPageSplitter\   インストール先
%LOCALAPPDATA%\PdfPageSplitter\logs\       ログ
```

| やること | コマンド (PowerShell で) |
|---|---|
| テストだけ | `windows\build.ps1 -TestOnly` |
| テスト + 発行 | `windows\build.ps1` |
| インストール | `windows\install.ps1` |
| 入っているものの点検 | `windows\check.ps1` |
| 消す (ログは残す) | `windows\install.ps1 -Uninstall` |
| 画面を PNG に保存する | `windows\shots.ps1` (先に `build`。デスクトップにログインした状態で実行する) |

- **対象**: .NET 10 (分割とテストは net10.0・画面は net10.0-windows)。使うには PC に .NET 10 デスクトップ ランタイムが要る (`RollForward=LatestMajor` で、それより新しい版しか無い PC でも動く)。
- **分割の規則**: 「資料.pdf」→ 同じ場所 (または指定した保存先) の「資料_pages」フォルダーに「資料_p001.pdf」…。桁数は 3 桁以上でページ数に合わせる。
- **アプリの起動の仕方**: 引数なし = 画面 / PDF を渡す = 一覧に並べて開く / `--run` = 開いてすぐ分割 (右クリック「送る」のショートカットがこれ) / `--cli` = 画面なし / `--selftest` = 点検 / `--screenshot` `--screenshot-password` `--screenshot-about` `--theme` = 開発用。詳しくは `src/PdfPageSplitter/Program.cs` の先頭。
- **インストール**: 利用者ごと。スタートメニュー「PDF ページ分割」と「送る」の「PDF をページごとに分割」を作る。管理者権限は使わない。Windows の別アカウントで使うには、そのアカウントで `windows\install.ps1` を実行する。
- **インストールの入れ替え**: アプリが起動中でも入れ替えられる。動いている exe は `PdfPageSplitter.old-*.exe` に名前を変えて退避し、新しい exe を置く (起動中の画面は古い版のまま・開き直すと新しい版)。退避した exe は次のインストールのときに消す。
- **ショートカットのアイコン**: スタートメニューと「送る」のショートカットは、exe ではなく置き場所の `app-<中身のハッシュ>.ico` を指す (`install.ps1` の `install.icon`)。タスクバーは「ショートカットのアイコンの指定 (ファイル名,番号)」ごとに絵を覚えていて、exe の中の絵が変わっても読み直さないため (実測: exe・ショートカット・窓のアイコンはどれも新しいのに、タスクバーだけ最初の絵のままだった。指定を別名の .ico に向けたら、アプリを起動したまますぐ変わった)。絵を替えるとファイル名が変わる。古い `app-*.ico` は消さない。`check.ps1` はアイコンの指定先が実在するかも見る。
- **発行物**: 1 ファイルの exe (約 2.4 MB)。.NET デスクトップ ランタイム (10 以上) は PC に入っているものを使う。
- **ライセンスの表記**: exe 1 つで配るので、`LICENSE` と `THIRD-PARTY-NOTICES.txt` を exe に埋め込み、画面の右下の「このアプリについて」(`AboutDialog.cs`) で見せる。
- **画面の作り**: 配色は `src/PdfPageSplitter/Theme.cs` だけに置き (ライト / ダークを Windows の「アプリのモード」に合わせる)、画面には色の値を直接書かない。自前の部品 (角の丸いボタン・ドロップの案内・縁つきの入力欄・進み具合の線) は `Controls.cs`。
- **アイコン**: `src/PdfPageSplitter/app.ico` (16〜256px の 8 枚入り)。exe のアイコン・窓・ドロップの案内が同じファイルを使う。一覧の行の絵 (紙 1 枚) は `Theme.cs` の `AppIcon.RenderPageGlyph`。
  - 今の絵: 女の子が片目を閉じて、紙を 1 枚かかげている絵・背景は白。元の絵は `assets/icon/nai/source.png` (画像生成 AI の NovelAI で作った・背景は赤)、作り直しは `python3 assets/icon/make_icon_nai.py` (Pillow と numpy が要る)。このスクリプトが背景を白に替え (`nai/source-white.png` に残す)、角を丸くして薄い縁を付ける。背景は色ではなく「絵の縁からつながっているか」で決めている (リボンの中にも背景と同じ赤があるため。手と首の間のすき間だけは場所を指定)。絵を替えたら `BACKGROUND` と `ENCLOSED_SEEDS` を合わせ直す。
  - 前の絵 (紙 2 枚の図形) に戻すとき: `python3 assets/icon/make_icon.py` (PyMuPDF が要る)。
- **README の画像**: `docs/images/make_samples.py` で見本の PDF を作り、`windows\shots.ps1 -Samples <そのフォルダー>` で `pub-*.png` を撮り、`docs/images/make_images.py <artifacts\shots>` で切り出す。保存先を「元の PDF と同じ場所」のままにして撮るので、フォルダーの名前が写らない。
- **罠**: `.ps1` は BOM 付き UTF-8 でないと日本語が壊れる (PowerShell 5.1)。SSH などデスクトップではないセッション (session 0) で取った画面は、テーマ抜きの見た目になる。本当の見た目は、デスクトップにログインした状態で `windows\shots.ps1` を走らせて見る。

## 5. 関連ドキュメント

- 使い方: [README.md](README.md)
- Mac 版: [mac/DEVELOPMENT.md](mac/DEVELOPMENT.md)
- ライセンス: [LICENSE](LICENSE)・[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt)
