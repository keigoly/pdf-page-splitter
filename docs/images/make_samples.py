"""README とアプリ紹介の画面に使う、見本の PDF を作る (中身は見出しと番号だけ。実在の文書ではない)。

    python3 docs/images/make_samples.py <出力先のフォルダー>

要るもの: PyMuPDF (fitz) と pypdf。画面の画像に利用者のフォルダー名やファイル名を写さないために使う。
"""
import os
import sys

import fitz
import pypdf

SAMPLES = [("請求書_2026年11月.pdf", 2), ("会議資料.pdf", 12), ("製品カタログ.pdf", 24), ("取扱説明書.pdf", 48)]
LOCKED = ("契約書（パスワード付き）.pdf", 6, "sample")


def make(path: str, pages: int) -> None:
    doc = fitz.open()
    for i in range(1, pages + 1):
        page = doc.new_page(width=595, height=842)
        page.insert_text((60, 100), f"SAMPLE PAGE {i} / {pages}", fontsize=20)
        page.draw_rect(fitz.Rect(60, 130, 535, 134), color=(0.8, 0.1, 0.2), fill=(0.8, 0.1, 0.2))
    doc.save(path, garbage=4, deflate=True)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, pages in SAMPLES:
        make(os.path.join(out, name), pages)
    name, pages, password = LOCKED
    plain = os.path.join(out, "_plain.pdf")
    make(plain, pages)
    writer = pypdf.PdfWriter()
    for p in pypdf.PdfReader(plain).pages:
        writer.add_page(p)
    writer.encrypt(user_password=password, algorithm="RC4-128")   # 開くときにパスワードを聞かれる PDF
    writer.write(os.path.join(out, name))
    os.remove(plain)
    for f in sorted(os.listdir(out)):
        print(f, os.path.getsize(os.path.join(out, f)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
