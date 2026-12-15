"""Build Cmdchest image assets: transparent logo, dark rounded logo, multi-size .ico."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets" / "logo-src.webp"
OUT = ROOT / "assets"

im = Image.open(SRC).convert("RGBA")
w, h = im.size
px = im.load()

# 1) Transparent version for the dark in-app sidebar: key out the flat navy background.
trans = Image.new("RGBA", (w, h), (0, 0, 0, 0))
tp = trans.load()
for y in range(h):
    for x in range(w):
        r, g, b, _ = px[x, y]
        if r < 58 and g < 62 and b < 78 and abs(r - g) < 18 and (b - r) < 32:
            tp[x, y] = (r, g, b, 0)
        else:
            tp[x, y] = (r, g, b, 255)

bbox = trans.getbbox()
pad = 14
box = (max(0, bbox[0] - pad), max(0, bbox[1] - pad), min(w, bbox[2] + pad), min(h, bbox[3] + pad))
trans = trans.crop(box)
side = max(trans.size)
canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
canvas.paste(trans, ((side - trans.width) // 2, (side - trans.height) // 2), trans)
canvas.resize((512, 512), Image.LANCZOS).save(OUT / "cmdchest-transparent.png")

# 2) Dark rounded-square logo for READMEs, social preview and the exe icon.
def rounded(size):
    s = im.resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=int(size * 4 * 0.19), fill=255)
    mask = mask.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(s, (0, 0), mask)
    return out

rounded(1024).save(OUT / "cmdchest.png")
ico = rounded(256)
ico.save(OUT / "cmdchest.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("assets written")
