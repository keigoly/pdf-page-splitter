"""アプリのアイコン (src/PdfPageSplitter/app.ico) を、NovelAI で作った絵 (assets/icon/nai/source.png) から作る。

    python3 assets/icon/make_icon_nai.py

絵柄: 女の子が片目を閉じて、紙を 1 枚かかげているところ。背景は白。元の絵 (source.png) は画像生成 AI の NovelAI で作った。
元の絵は背景が赤なので、ここで白に替える (whiten_background)。替えた絵は nai/source-white.png に残す (確認用)。
角は丸くし、白い背景の上でも形が分かるよう薄い縁を付ける。
出力: app.ico (16/20/24/32/40/48/64/256・256 だけ PNG 圧縮) と preview-nai.png (確認用)。
前の絵 (紙 2 枚の図形) に戻すときは make_icon.py を実行する。
"""
import io
import os
import struct

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from make_icon import HERE, OUT_ICO, SIZES, dib_entry

SOURCE = os.path.join(HERE, "nai", "source.png")
SOURCE_WHITE = os.path.join(HERE, "nai", "source-white.png")
BACKGROUND = np.array([254.0, 7.0, 35.0])   # 元の絵の背景の赤 (四隅の中央値を実測)
# 縁につながらない背景 (手と首の間のすき間)。ここから背景の色をたどって白にする。
# リボンと蝶結びの中にも背景と同じ赤が混ざっているが、輪郭線の内側なので触らない。
ENCLOSED_SEEDS = [(628, 752), (626, 818)]
CROP = (0, 0, 1024, 1024)
RADIUS = 0.19                       # 角の丸み (一辺に対する割合)
EDGE = (208, 210, 218)              # 縁 (白い背景の上でも形が分かるように)


def _dilate(mask):
    out = mask.copy()
    out[1:] |= mask[:-1]; out[:-1] |= mask[1:]; out[:, 1:] |= mask[:, :-1]; out[:, :-1] |= mask[:, 1:]
    return out


def _grow(seed, allowed):
    """seed から、allowed の中を上下左右につながる範囲。"""
    current = seed & allowed
    while True:
        grown = _dilate(current) & allowed
        if grown.sum() == current.sum():
            return current
        current = grown


def whiten_background(source):
    """背景の赤を白に替える。色ではなく「絵の縁からつながっているか」で背景を決める (輪郭線が境になる)。"""
    pixels = np.asarray(source).astype(float)
    distance = np.abs(pixels - BACKGROUND).sum(axis=2)
    border = np.zeros(distance.shape, dtype=bool)
    border[0] = border[-1] = True
    border[:, 0] = border[:, -1] = True
    background = _grow(border, distance < 70)
    seeds = np.zeros_like(border)
    for x, y in ENCLOSED_SEEDS:
        seeds[y, x] = True
    background |= _grow(seeds, distance < 30)
    # 背景と、その 2 画素外側 (輪郭線とのぼかし) から、背景の赤の分だけを白に置き換える。
    # 輪郭線と背景が混ざった画素は「黒 + 赤」なので、赤みの強さがそのまま背景の割合になる。
    region = _dilate(_dilate(background))
    redness = pixels[:, :, 0] - np.maximum(pixels[:, :, 1], pixels[:, :, 2])
    share = np.clip(redness / (BACKGROUND[0] - BACKGROUND[2]), 0, 1)
    share[~region] = 0
    share[background & (distance < 30)] = 1
    result = pixels + share[:, :, None] * (255.0 - BACKGROUND)
    return Image.fromarray(np.clip(result, 0, 255).astype("uint8"), "RGB"), background


def render(source, size):
    img = source.crop(CROP).resize((size, size), Image.LANCZOS)
    if size <= 64:
        img = img.filter(ImageFilter.UnsharpMask(radius=0.6, percent=70, threshold=0))   # 縮めてぼけた線を戻す
    scale = 8
    big = size * scale
    radius = round(big * RADIUS)
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, big - 1, big - 1), radius=radius, fill=255)
    edge = Image.new("L", (big, big), 0)
    width = max(scale, round(big * 0.012))          # 縁の太さ: 1 画素か、一辺の 1.2% の太いほう
    ImageDraw.Draw(edge).rounded_rectangle((0, 0, big - 1, big - 1), radius=radius, outline=255, width=width)
    img = Image.composite(Image.new("RGB", (size, size), EDGE), img, edge.resize((size, size), Image.LANCZOS))
    img.putalpha(mask.resize((size, size), Image.LANCZOS))
    return img


def main():
    source, background = whiten_background(Image.open(SOURCE).convert("RGB"))
    source.save(SOURCE_WHITE)
    print("background", round(float(background.mean()) * 100, 1), "% of the picture")
    images = {s: render(source, s) for s in SIZES}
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
    small = [sz for sz in SIZES if sz <= 48]
    width = max(pad + sum(sz + pad for sz in SIZES), pad + sum(sz * zoom + pad for sz in small))
    row_h = 256 + 48 * zoom + 3 * pad
    canvas = Image.new("RGBA", (width, 2 * row_h), (243, 243, 243, 255))
    canvas.paste(Image.new("RGBA", (width, row_h), (32, 32, 32, 255)), (0, row_h))
    for row in (0, 1):
        x = pad
        for sz in SIZES:
            canvas.alpha_composite(images[sz], (x, row * row_h + pad + 256 - sz))
            x += sz + pad
        x = pad
        for sz in small:
            canvas.alpha_composite(images[sz].resize((sz * zoom, sz * zoom), Image.NEAREST), (x, row * row_h + 256 + 2 * pad + (48 - sz) * zoom))
            x += sz * zoom + pad
    canvas.save(os.path.join(HERE, "preview-nai.png"))
    print("wrote", os.path.normpath(OUT_ICO), os.path.getsize(OUT_ICO), "bytes")


if __name__ == "__main__":
    main()
