"""アプリのアイコン (src/PdfPageSplitter/app.ico) を作る。Mac で実行する (PyMuPDF と Pillow が要る)。

    python3 assets/icon/make_icon.py

絵柄: 1 つの PDF が 2 枚の紙に分かれたところ (すき間を空けて段違いに並んだ 2 枚)。紙は白、帯は赤 (PDF の色)。
32px 以上は紙に本文の線を入れ、16〜24px は線を省く。
サイズごとに整数の画素で形を決めて描くので、小さいサイズでも縁がにじまない。
出力: app.ico (16/20/24/32/40/48/64/256・256 だけ PNG 圧縮) と preview.png (確認用)。
"""
import io
import os
import struct

import fitz
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_ICO = os.path.join(HERE, "..", "..", "src", "PdfPageSplitter", "app.ico")
SIZES = [16, 20, 24, 32, 40, 48, 64, 256]

RED = (0.898, 0.282, 0.302)        # #E5484D
RED_DARK = (0.706, 0.137, 0.165)   # #B4232A
PAPER = (1, 1, 1)
EDGE = (0.45, 0.49, 0.55)          # 紙の縁 (明るい背景でも紙が見えるように)
LINE = (0.72, 0.75, 0.79)          # 本文の線
FOLD = (0.86, 0.88, 0.91)          # 折り返しの裏


def sheet(page, x, y, w, h, size):
    """左上 (x, y)・幅 w・高さ h (どれも整数 px) の紙を描く。右上が折れていて、上の方に赤い帯がある。"""
    stroke = max(1, round(size / 40))
    o = stroke / 2                       # 線の中心を画素の境目からずらして、縁をにじませない
    fold = max(2, round(w * 0.32))
    band = max(2, round(h * 0.20))
    band_top = y + fold + max(1, round(h * 0.05))
    shape = page.new_shape()
    outline = [fitz.Point(x + o, y + o), fitz.Point(x + w - fold, y + o), fitz.Point(x + w - o, y + fold),
               fitz.Point(x + w - o, y + h - o), fitz.Point(x + o, y + h - o)]
    shape.draw_polyline(outline + [outline[0]])
    shape.finish(color=None, fill=PAPER, closePath=True)
    shape.draw_rect(fitz.Rect(x + stroke, band_top, x + w - stroke, band_top + band))
    shape.finish(color=None, fill=RED)
    if size >= 32:
        inset = max(2, round(w * 0.16))
        lw = max(1, round(h * 0.045))
        ly = band_top + band + max(2, round(h * 0.10))
        step = max(lw + 1, round(h * 0.125))
        for i, frac in enumerate((1.0, 1.0, 0.6)):
            if ly + i * step + lw > y + h - stroke - 1:
                break
            shape.draw_rect(fitz.Rect(x + inset, ly + i * step, x + inset + (w - 2 * inset) * frac, ly + i * step + lw))
            shape.finish(color=None, fill=LINE)
    shape.draw_polyline([fitz.Point(x + w - fold, y + o), fitz.Point(x + w - fold, y + fold), fitz.Point(x + w - o, y + fold)])
    shape.finish(color=EDGE, fill=FOLD, width=stroke, closePath=False, lineJoin=1)
    shape.draw_polyline(outline + [outline[0]])
    shape.finish(color=EDGE, fill=None, width=stroke, closePath=True, lineJoin=1)
    shape.commit()


def render(size):
    """size px の RGBA 画像。紙 2 枚を、すき間を空けて左上と右下に段違いに並べる (左が 1 ページ目・右が 2 ページ目)。"""
    doc = fitz.open()
    page = doc.new_page(width=size, height=size)
    margin = max(1, round(size * 0.05))
    gap = max(2, round(size * 0.09))
    w = (size - 2 * margin - gap) // 2
    h = min(size - 2 * margin - 2, round(w * 1.62))     # 紙らしい縦横比にして、余った高さを段違いに使う
    stagger = size - 2 * margin - h
    left = (size - (2 * w + gap)) // 2
    sheet(page, left, margin, w, h, size)
    sheet(page, left + w + gap, margin + stagger, w, h, size)
    pix = page.get_pixmap(alpha=True)
    return Image.frombytes("RGBA", (pix.width, pix.height), pix.samples)


def dib_entry(img):
    """ICO 用の 32bit BMP (高さ 2 倍のヘッダー + 下から上の BGRA + 1bit の AND マスク)。"""
    w, h = img.size
    header = struct.pack("<IiiHHIIiiII", 40, w, h * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    px = img.tobytes("raw", "BGRA")
    rows = [px[i * w * 4:(i + 1) * w * 4] for i in range(h)][::-1]
    mask_row = ((w + 31) // 32) * 4
    return header + b"".join(rows) + b"\x00" * (mask_row * h)


def main():
    images = {s: render(s) for s in SIZES}
    entries = []
    for s in SIZES:
        if s >= 256:
            buf = io.BytesIO(); images[s].save(buf, "PNG", optimize=True); data = buf.getvalue()
        else:
            data = dib_entry(images[s])
        entries.append((s, data))
    out = struct.pack("<HHH", 0, 1, len(entries))
    offset = 6 + 16 * len(entries)
    for s, data in entries:
        out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    out += b"".join(d for _, d in entries)
    with open(OUT_ICO, "wb") as f:
        f.write(out)

    # 確認用: 明るい背景と暗い背景に、実寸 (上) と 16〜48px の 4 倍拡大 (下) を並べる
    pad, zoom = 16, 4
    actual_w = pad + sum(sz + pad for sz in SIZES)
    small = [sz for sz in SIZES if sz <= 48]
    zoom_w = pad + sum(sz * zoom + pad for sz in small)
    row_h = 256 + 48 * zoom + 3 * pad
    canvas = Image.new("RGBA", (max(actual_w, zoom_w), 2 * row_h), (243, 243, 243, 255))
    canvas.paste(Image.new("RGBA", (canvas.width, row_h), (32, 32, 32, 255)), (0, row_h))
    for row in (0, 1):
        x = pad
        for sz in SIZES:
            canvas.alpha_composite(images[sz], (x, row * row_h + pad + 256 - sz))
            x += sz + pad
        x = pad
        for sz in small:
            canvas.alpha_composite(images[sz].resize((sz * zoom, sz * zoom), Image.NEAREST), (x, row * row_h + 256 + 2 * pad + (48 - sz) * zoom))
            x += sz * zoom + pad
    canvas.save(os.path.join(HERE, "preview.png"))
    print("wrote", os.path.normpath(OUT_ICO), os.path.getsize(OUT_ICO), "bytes")


if __name__ == "__main__":
    main()
