"""README の画像を、画面の画像 (pub-*.png) から作る。

    python3 docs/images/make_images.py <pub-*.png のあるフォルダー>

pub-*.png は、見本の PDF (make_samples.py) を並べて `PdfPageSplitter.exe --screenshot` で撮ったもの。
窓の外側 (見えない枠) は真っ黒に写るので切り落とす。要るもの: Pillow と numpy。
"""
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
NAMES = [("pub-dark-files", "dark-files"), ("pub-dark-done", "dark-done"), ("pub-light-files", "light-files"),
         ("pub-light-done", "light-done"), ("pub-dark-empty", "dark-empty"), ("pub-light-empty", "light-empty"),
         ("pub-dark-password", "password"), ("pub-light-about", "about")]


def crop(im: Image.Image) -> Image.Image:
    a = np.array(im.convert("RGB"))
    h, w = a.shape[:2]
    xs = np.flatnonzero(a[h // 2].any(axis=1))      # 窓の中ほどの行で左右の枠を見つける
    ys = np.flatnonzero(a[:, w // 2].any(axis=1))   # 中ほどの列で下の枠を見つける
    return im.crop((int(xs[0]), 0, int(xs[-1]) + 1, int(ys[-1]) + 1))


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    for src, dst in NAMES:
        im = crop(Image.open(os.path.join(sys.argv[1], src + ".png")).convert("RGB"))
        im.save(os.path.join(HERE, dst + ".png"), optimize=True)
        print(dst, im.size)
    a = Image.open(os.path.join(HERE, "dark-empty.png"))
    b = Image.open(os.path.join(HERE, "light-done.png"))
    pad = 24
    hero = Image.new("RGBA", (a.width + b.width + pad, max(a.height, b.height)), (0, 0, 0, 0))
    hero.paste(a, (0, 0))
    hero.paste(b, (a.width + pad, 0))
    hero.save(os.path.join(HERE, "hero.png"), optimize=True)
    print("hero", hero.size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
