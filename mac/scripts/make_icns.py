"""macOS 版のアイコン (mac/AppIcon.icns) を、Windows 版と同じ絵 (assets/icon/nai/source-white.png) から作る。

    python3 mac/scripts/make_icns.py

macOS のアイコンの形に合わせる: 1024 の枠の中央に 824 の角丸の四角を置き、まわりを透明にして、下に薄い影を付ける。
絵の背景が白なので、白い背景の上でも形が分かるよう薄い縁を付ける (Windows 版と同じ色)。
要るもの: Pillow と、macOS に入っている iconutil。
"""
import os
import shutil
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, "..", "..", "assets", "icon", "nai", "source-white.png")
OUT = os.path.join(HERE, "..", "AppIcon.icns")
CANVAS = 1024
BODY = 824                  # 角丸の四角の一辺
RADIUS = 185                # 角の丸み
EDGE = (208, 210, 218)      # 縁
SCALE = 4                   # なめらかな輪郭のために、この倍率で描いてから縮める


def rounded_mask(size, radius):
    big = Image.new("L", (size * SCALE, size * SCALE), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size * SCALE - 1, size * SCALE - 1), radius * SCALE, fill=255)
    return big.resize((size, size), Image.LANCZOS)


def master():
    picture = Image.open(SOURCE).convert("RGB").resize((BODY, BODY), Image.LANCZOS)
    mask = rounded_mask(BODY, RADIUS)
    offset = (CANVAS - BODY) // 2

    # 影
    shadow_alpha = Image.new("L", (CANVAS, CANVAS), 0)
    shadow_alpha.paste(mask, (offset, offset + 10))
    shadow_alpha = shadow_alpha.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.32))
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    canvas.putalpha(shadow_alpha)

    # 絵
    body = Image.new("RGBA", (BODY, BODY), (0, 0, 0, 0))
    body.paste(picture, (0, 0), mask)
    # 縁 (外側の輪郭から 3 px 内側までを薄い色に)
    inner = Image.new("L", (BODY, BODY), 0)
    inner.paste(rounded_mask(BODY - 6, RADIUS - 3), (3, 3))
    ring = ImageChops.subtract(mask, inner)
    body.paste(Image.new("RGBA", (BODY, BODY), EDGE + (255,)), (0, 0), ring)
    body.putalpha(mask)
    canvas.alpha_composite(body, (offset, offset))
    return canvas


def main():
    image = master()
    work = tempfile.mkdtemp()
    iconset = os.path.join(work, "AppIcon.iconset")
    os.makedirs(iconset)
    try:
        for points in (16, 32, 128, 256, 512):
            for scale in (1, 2):
                pixels = points * scale
                name = "icon_%dx%d%s.png" % (points, points, "@2x" if scale == 2 else "")
                image.resize((pixels, pixels), Image.LANCZOS).save(os.path.join(iconset, name))
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", OUT], check=True)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("wrote", os.path.normpath(OUT), os.path.getsize(OUT), "bytes")


if __name__ == "__main__":
    main()
