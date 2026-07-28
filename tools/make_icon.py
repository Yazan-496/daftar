"""Generates the launcher icon: a ledger book whose cover is the Syrian flag.

Drawn at 1024px and downsampled, because Pillow's polygon edges are aliased and
the small densities (48px) turn to mush otherwise. Run from the project root:

    python tools/make_icon.py
"""

import math
import os

from PIL import Image, ImageDraw

# Current Syrian flag: green over white over black, three red stars.
GREEN = (0, 122, 61)
WHITE = (255, 255, 255)
BLACK = (17, 17, 17)
RED = (206, 17, 38)

# Warm dark backdrop so the flag reads as an object sitting on the icon,
# not as the icon itself -- the app is a ledger first.
BACKDROP = (24, 32, 30)
PAGE = (247, 245, 238)
PAGE_EDGE = (214, 209, 196)
RULE = (196, 205, 200)

SIZE = 1024
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "android", "app", "src", "main", "res")

DENSITIES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def star(draw, cx, cy, radius, colour):
    """Five-pointed star, point upwards."""
    points = []
    for i in range(10):
        angle = math.pi / 2 + i * math.pi / 5
        r = radius if i % 2 == 0 else radius * 0.382
        points.append((cx + r * math.cos(angle), cy - r * math.sin(angle)))
    draw.polygon(points, fill=colour)


def build(size=SIZE):
    img = Image.new("RGBA", (size, size), BACKDROP + (255,))
    d = ImageDraw.Draw(img)
    s = size / 1024.0

    # Book block: page stack on the right, flag cover on the left.
    left, top = 168 * s, 150 * s
    right, bottom = 856 * s, 874 * s
    spine_w = 46 * s

    # Page stack peeking out from under the cover.
    d.rounded_rectangle(
        [left + spine_w, top + 26 * s, right + 26 * s, bottom + 26 * s],
        radius=28 * s,
        fill=PAGE_EDGE,
    )
    d.rounded_rectangle(
        [left + spine_w, top + 14 * s, right + 14 * s, bottom + 14 * s],
        radius=28 * s,
        fill=PAGE,
    )

    # Ruled lines on the visible page edge, so it reads as a ledger.
    for i in range(6):
        y = top + 150 * s + i * 105 * s
        d.rounded_rectangle(
            [right - 150 * s, y, right + 2 * s, y + 16 * s],
            radius=8 * s,
            fill=RULE,
        )

    # Flag cover, three equal bands.
    cover_r = right - 168 * s
    band = (bottom - top) / 3.0
    cover = Image.new("RGBA", (int(cover_r - left), int(bottom - top)), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cover)
    w = cover.width
    cd.rectangle([0, 0, w, band], fill=GREEN)
    cd.rectangle([0, band, w, band * 2], fill=WHITE)
    cd.rectangle([0, band * 2, w, band * 3], fill=BLACK)

    # Three red stars centred in the white band. Spacing is wider than the
    # real flag's because at 48px adjacent points otherwise bleed together.
    star_r = band * 0.25
    for frac in (0.23, 0.5, 0.77):
        star(cd, w * frac, band * 1.5, star_r, RED)

    # Round only the outer corners; the spine edge stays square.
    mask = Image.new("L", cover.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, cover.width, cover.height], radius=int(30 * s), fill=255
    )
    ImageDraw.Draw(mask).rectangle([0, 0, int(40 * s), cover.height], fill=255)
    img.paste(cover, (int(left), int(top)), mask)

    # Spine.
    d.rounded_rectangle(
        [left, top, left + spine_w, bottom], radius=14 * s, fill=(11, 61, 34)
    )
    d.rectangle([left + spine_w - 14 * s, top, left + spine_w, bottom],
                fill=(11, 61, 34))

    return img


def main():
    master = build()

    play = os.path.join(ROOT, "assets", "branding")
    os.makedirs(play, exist_ok=True)
    master.resize((512, 512), Image.LANCZOS).convert("RGB").save(
        os.path.join(play, "play_icon_512.png")
    )
    master.save(os.path.join(play, "icon_1024.png"))

    for folder, px in DENSITIES.items():
        out_dir = os.path.join(RES, folder)
        os.makedirs(out_dir, exist_ok=True)
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(out_dir, "ic_launcher.png")
        )
        print(f"{folder:<18} {px}x{px}")

    print("play_icon_512.png and icon_1024.png -> assets/branding")


if __name__ == "__main__":
    main()
