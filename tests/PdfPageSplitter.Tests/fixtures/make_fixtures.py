"""テスト用の実物 PDF を作る (Mac で 1 回だけ。作ったものを git に入れる)。

    python3 tests/PdfPageSplitter.Tests/fixtures/make_fixtures.py

要るもの: PyMuPDF (fitz) と pypdf。3 ページ・ページごとに本文が違う PDF を元にして、
  plain.pdf              暗号化なし (MuPDF・オブジェクトストリームあり)
  rc4-user.pdf           pypdf が暗号化 (RC4-128・開くパスワード pw123)。/Encrypt は参照 (一般的な書き方)
  rc4-owner.pdf          pypdf が暗号化 (RC4-128・開くパスワードなし・権限パスワードだけ)
  direct-aes256-user.pdf MuPDF が暗号化 (AES-256・開くパスワード pw123)。/Encrypt が trailer に直接書かれる
  direct-aes128-owner.pdf MuPDF が暗号化 (AES-128・権限パスワードだけ)。同上
"""
import os
import fitz
import pypdf

here = os.path.dirname(os.path.abspath(__file__))
doc = fitz.open()
for i in range(1, 4):
    page = doc.new_page(width=300 + 20 * i, height=400)
    page.insert_text((40, 80), f"PAGE {i} MARK-{i:03d}", fontsize=18)
    page.draw_rect(fitz.Rect(40, 120, 40 + 30 * i, 160), color=(0, 0, 1), fill=(0.2 * i, 0.5, 0.8))
plain = os.path.join(here, "plain.pdf")
doc.save(plain, garbage=4, deflate=True, use_objstms=1)
doc.save(os.path.join(here, "direct-aes256-user.pdf"), encryption=fitz.PDF_ENCRYPT_AES_256, user_pw="pw123", owner_pw="owner")
doc.save(os.path.join(here, "direct-aes128-owner.pdf"), encryption=fitz.PDF_ENCRYPT_AES_128, owner_pw="owner",
         permissions=fitz.PDF_PERM_ACCESSIBILITY)

reader = pypdf.PdfReader(plain)
for name, kw in (("rc4-user.pdf", dict(user_password="pw123", algorithm="RC4-128")),
                 ("rc4-owner.pdf", dict(user_password="", owner_password="owner", algorithm="RC4-128"))):
    writer = pypdf.PdfWriter()
    for p in reader.pages:
        writer.add_page(p)
    writer.encrypt(**kw)
    writer.write(os.path.join(here, name))

for f in sorted(os.listdir(here)):
    if f.endswith(".pdf"):
        print(f, os.path.getsize(os.path.join(here, f)))
