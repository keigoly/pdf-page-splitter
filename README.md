<p align="center"><img src="docs/images/icon.png" width="128" alt="PDF ページ分割 のアイコン"></p>

# PDF ページ分割

[![stars](https://img.shields.io/github/stars/keigoly/pdf-page-splitter?style=flat&label=stars&color=38bdf8)](https://github.com/keigoly/pdf-page-splitter/stargazers)
[![license](https://img.shields.io/badge/license-MIT-38bdf8?style=flat)](LICENSE)
![Windows](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D4?style=flat&logo=windows&logoColor=white)
![macOS](https://img.shields.io/badge/macOS-14%2B-000000?style=flat&logo=apple&logoColor=white)
![.NET](https://img.shields.io/badge/.NET-10-512BD4?style=flat&logo=dotnet&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-F05138?style=flat&logo=swift&logoColor=white)
![Claude](https://img.shields.io/badge/Claude-D97757?style=flat&logo=claude&logoColor=white)

PDF を **1 ページずつ別の PDF** に分けて保存する、小さなアプリです。PDF をドラッグ＆ドロップして「分割する」を押すだけで、ファイルはどこにも送らず、PC の中だけで処理します。Windows 版は単体の exe 1 つ (約 2.4 MB) で動きます。Mac 版 (試作) はソースからビルドして使います (下の「[Mac 版](#mac-版)」)。

A small app for Windows (and macOS, as a prototype built from source) that splits a PDF into one PDF per page. Drop your PDFs, press the button, and each page is saved as its own file. Everything is processed on your PC — nothing is uploaded, and the app makes no network connections.

<p align="center"><img src="docs/images/hero.png" width="880" alt="PDF を入れる前の画面 (ダーク) と、分割し終えた画面 (ライト)"></p>

| PDF を並べたところ | 分割し終えたところ |
|---|---|
| ![一覧の画面 (ダーク)](docs/images/dark-files.png) | ![分割し終えた画面 (ダーク)](docs/images/dark-done.png) |
| **パスワード付きの PDF** | **このアプリについて (ライセンスの表記)** |
| ![パスワードの入力欄](docs/images/password.png) | ![このアプリについての画面](docs/images/about.png) |

<sub>画面のファイル名は見本です (`docs/images/make_samples.py` で作った PDF を並べたもので、実際の文書ではありません)。</sub>

## できること

- **1 ページずつに分ける**: 「資料.pdf」を、同じ場所の「資料_pages」フォルダーに「資料_p001.pdf」「資料_p002.pdf」… として保存します。ページの本文・大きさ・回転・画像はそのまま引き継ぎます
- **まとめて分割**: PDF をいくつでも並べて、一度に分割できます。ドラッグ＆ドロップ、「PDF を追加…」、どちらでも入れられます
- **保存先を選べる**: 元の PDF と同じ場所か、指定したフォルダーに保存します。終わったら保存先のフォルダーを開けます
- **上書きしない**: 同じ名前のフォルダーが既にあれば「資料_pages (2)」のように別の名前にします
- **途中で止めても残さない**: 「中止」や失敗のときは、書きかけのファイルを残しません
- **パスワード付きの PDF**: 開くときにパスワードが要る PDF は、入力欄を出して聞きます。その PDF だけ飛ばして先へ進むこともできます
- **ダーク / ライト**: Windows の「アプリのモード」に合わせて配色が変わります
- **右クリックの「送る」から**: `--run` を付けて起動すると、渡した PDF をすぐ分割します (下の「[「送る」に入れる](#送るに入れる)」)
- **画面なしでも使える**: `--cli` で、バッチやスクリプトから分割できます (下の「[コマンドから使う](#コマンドから使う)」)
- **外へ送らない**: アプリは通信しません。PDF もファイル名も、PC の外へ出ません

## 使い方 (Windows 版)

1. [Releases](https://github.com/keigoly/pdf-page-splitter/releases/latest) から `PdfPageSplitter.exe` をダウンロードして、好きな場所に置きます (インストールは要りません)
2. `PdfPageSplitter.exe` を開き、PDF をドラッグ＆ドロップします
3. 「分割する」を押します。元の PDF と同じ場所に「PDF の名前_pages」フォルダーができます

### 動かすのに要るもの

- Windows 10 / 11 (64 ビット)。動作は Windows 11 で確かめています
- **[.NET 10 デスクトップ ランタイム](https://dotnet.microsoft.com/download/dotnet/10.0)** (「.NET Desktop Runtime」の x64)。入っていない PC では、起動したときにダウンロードのページを案内する画面が出ます

exe に署名をしていないので、初めて開くときに Windows の「Windows によって PC が保護されました」が出ることがあります。「詳細情報」→「実行」で開けます。

### 「送る」に入れる

エクスプローラーで PDF を右クリック →「送る」から分割できるようにするには、

1. `Win + R` で `shell:sendto` を開きます
2. そのフォルダーに `PdfPageSplitter.exe` のショートカットを作ります
3. ショートカットのプロパティの「リンク先」の末尾に、半角の空白と `--run` を足します (例: `"D:\Tools\PdfPageSplitter.exe" --run`)

ソースからビルドした場合は、`windows\install.ps1` がスタートメニューと「送る」への登録までまとめて行います (下の「[ビルド](#ビルド)」)。

### コマンドから使う

```
PdfPageSplitter.exe --cli [--out フォルダー] [--password パスワード] [--report 結果.json] PDF...
```

画面を出さずに分割します。終了コードは 0 = すべて成功 / 1 = 失敗あり / 2 = 指定の誤り。`--report` を付けると、PDF ごとの結果 (ページ数・保存先・かかった時間・失敗の理由) を JSON で書き出します。

| 起動の仕方 | 動き |
|---|---|
| `PdfPageSplitter.exe` | 画面を開く |
| `PdfPageSplitter.exe PDF...` | PDF を一覧に並べた状態で開く |
| `PdfPageSplitter.exe --run PDF...` | 開いてすぐ分割を始める |
| `PdfPageSplitter.exe --cli ... PDF...` | 画面を出さずに分割する |
| `PdfPageSplitter.exe --selftest [--report 結果.json]` | 動作の点検 (終了コード 0 = OK) |
| `--theme light` / `--theme dark` | 配色を固定する |

## Mac 版

Mac 版は試作です (版は 0.1.0)。分割の規則と画面の作りは Windows 版と同じで、PDF の読み書きには macOS に入っている PDFKit を使います。ビルド済みのアプリは配っていないので、ソースからビルドします (1 分ほど)。

| PDF を並べたところ | 分割し終えたところ |
|---|---|
| ![Mac 版の一覧の画面 (ダーク)](docs/images/mac-dark-files.png) | ![Mac 版の分割し終えた画面 (ライト)](docs/images/mac-light-done.png) |

### 要るもの

- macOS 14 以降。動作は macOS 27・Apple シリコンの Mac で確かめています
- Xcode Command Line Tools (Xcode は要りません)。無ければ、ターミナルで `xcode-select --install`

### 入れ方

ターミナルで、

```
git clone https://github.com/keigoly/pdf-page-splitter.git
cd pdf-page-splitter/mac
scripts/build.sh
open "build/PDF Page Splitter.app"
```

`build/PDF Page Splitter.app` ができます (Finder には「PDF ページ分割」と出ます)。「アプリケーション」フォルダーに入れておくと、Spotlight から開けます。

```
cp -R "build/PDF Page Splitter.app" /Applications/
```

git を使わないときは、[ZIP](https://github.com/keigoly/pdf-page-splitter/archive/refs/heads/main.zip) をダウンロードして展開し、その中の `mac` フォルダーで `scripts/build.sh` を実行します。

### 使い方

1. 「PDF ページ分割」を開き、PDF をドラッグ＆ドロップします (「PDF を追加…」でも選べます)
2. 「分割する」を押します。元の PDF と同じ場所に「PDF の名前_pages」フォルダーができます

- Finder で PDF を右クリック →「このアプリケーションで開く」→「PDF ページ分割」、または Dock のアイコンに PDF を落とすと、その PDF を一覧に並べて開きます
- 書類・デスクトップ・ダウンロードなどのフォルダーにある PDF を初めて分けるとき、macOS がフォルダーへのアクセスの許可を求めることがあります
- コマンドからも使えます。アプリの中の実行ファイルに、Windows 版と同じ引数を渡します

```
"/Applications/PDF Page Splitter.app/Contents/MacOS/pdf-page-splitter" --cli [--out フォルダー] [--password パスワード] [--report 結果.json] PDF...
```

### Windows 版との違い

- **試作です。** 分割そのものは試験 (159 件) と別のツールでの照合で確かめていますが、実際の画面での操作 (ドラッグ＆ドロップ・パスワードの入力・中止など) の確認は、まだ十分ではありません
- `/Encrypt` を trailer に直接書いた PDF (下の「分かっている制限」の 1 つ目) も、Mac 版は分割できます
- 開くのにパスワードが要る PDF や、編集・印刷を禁じた PDF を分けると、できた PDF にはパスワードも制限も付きません
- 右クリックの「送る」はありません (上の「このアプリケーションで開く」を使います。こちらは一覧に並べるだけで、分割は「分割する」を押してから始まります)
- 記録の場所は `~/Library/Logs/PdfPageSplitter/split.jsonl` です

## 分かっている制限

- **暗号化の情報が特殊な書き方の PDF は分割できません** (Windows 版。一部のツールが作る、`/Encrypt` を trailer に直接書いた形)。中身を正しく取り出せないので、分割せずに「失敗」として知らせます。一般的な形の暗号化 PDF は分割できます
- しおり (目次) と文書情報 (タイトルなど) は、分割後の PDF には引き継ぎません。別のページへ飛ぶリンクは、飛び先のページが無いので働きません
- 記録: 分割のたびに、日時・ファイルの場所・ページ数・成否を `%LOCALAPPDATA%\PdfPageSplitter\logs\split.jsonl` (Mac 版は `~/Library/Logs/PdfPageSplitter/split.jsonl`) に 1 行ずつ残します (PC の中だけ。不具合を調べるためのものです)

## ビルド

Mac 版のビルドは上の「[Mac 版](#mac-版)」と [mac/DEVELOPMENT.md](mac/DEVELOPMENT.md)。Windows 版は、Windows と [.NET SDK 10](https://dotnet.microsoft.com/download/dotnet/10.0) が要ります。PowerShell で、

```
powershell -ExecutionPolicy Bypass -File windows\build.ps1      # テスト (124 件) と発行 → dist\PdfPageSplitter.exe
powershell -ExecutionPolicy Bypass -File windows\install.ps1    # スタートメニューと「送る」に入れる (管理者権限は不要)
powershell -ExecutionPolicy Bypass -File windows\check.ps1      # 入れたものの点検 (RESULT OK)
```

消すときは `windows\install.ps1 -Uninstall`。作りと開発の手順は [DEVELOPMENT.md](DEVELOPMENT.md) にあります。

| 場所 | 中身 |
|---|---|
| `src/PdfPageSplitter.Core/` | 分割・ログ・自己テスト |
| `src/PdfPageSplitter/` | 画面 (WinForms) と起動の振り分け |
| `tests/PdfPageSplitter.Tests/` | 分割のテストと、試験用の PDF |
| `windows/` | ビルド・インストール・点検・画面の画像の取得 |
| `assets/icon/` | アイコンの元の絵と、`app.ico` を作るスクリプト |
| `mac/` | Mac 版 (Swift・PDFKit)。分割・画面・テスト・ビルドの手順 |

## ライセンス

[MIT License](LICENSE)。

- Windows 版は、PDF の読み書きに [PDFsharp](https://github.com/empira/PDFsharp) 6.2.4 (MIT) を使っています。exe に含まれるライブラリの表記は [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt) と、アプリの「このアプリについて」にあります
- Mac 版は、PDF の読み書きに macOS の PDFKit を使っています (外部のライブラリは入っていません)
- アイコンの絵は、画像生成 AI の NovelAI で作りました
