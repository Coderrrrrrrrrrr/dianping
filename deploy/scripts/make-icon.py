"""Generate the app icon set (legacy + adaptive) with Pillow. Run with the server venv python."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "app" / "assets" / "icon"
OUT.mkdir(parents=True, exist_ok=True)
SIZE = 1024
TOP = (255, 138, 80)
BOTTOM = (226, 74, 18)


def gradient(size: int, radius: int | None) -> Image.Image:
    img = Image.new("RGB", (size, size), 0)
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * size - 2)
            px[x, y] = tuple(int(TOP[i] * (1 - t) + BOTTOM[i] * t) for i in range(3))
    if radius:
        mask = Image.new("L", (size, size), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
        out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        out.paste(img, (0, 0), mask)
        return out
    return img.convert("RGBA")


def font(size: int) -> ImageFont.FreeTypeFont:
    for name in ("msyhbd.ttc", "msyh.ttc", "simhei.ttf", "simsun.ttc"):
        p = Path("C:/Windows/Fonts") / name
        if p.exists():
            return ImageFont.truetype(str(p), size)
    raise SystemExit("no CJK font found")


def glyph(canvas: Image.Image, size: int, shadow: bool = True) -> Image.Image:
    f = font(size)
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    text = "众"
    bbox = d.textbbox((0, 0), text, font=f)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    x = (canvas.width - w) / 2 - bbox[0]
    y = (canvas.height - h) / 2 - bbox[1] + size * 0.04
    if shadow:
        sh = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).text((x, y + size * 0.04), text, font=f, fill=(120, 30, 0, 110))
        sh = sh.filter(ImageFilter.GaussianBlur(size * 0.03))
        canvas.alpha_composite(sh)
    d.text((x, y), text, font=f, fill=(255, 255, 255, 255))
    canvas.alpha_composite(layer)
    return canvas


def star(canvas: Image.Image, cx: float, cy: float, r: float) -> Image.Image:
    import math

    pts = []
    for i in range(10):
        ang = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).polygon(pts, fill=(255, 214, 102, 255))
    canvas.alpha_composite(layer)
    return canvas


# legacy / storefront icon: rounded gradient square with the glyph and a small star
icon = gradient(SIZE, 220)
icon = glyph(icon, 600)
icon = star(icon, SIZE * 0.80, SIZE * 0.22, SIZE * 0.075)
icon.save(OUT / "app_icon.png")

# adaptive: background gradient (full bleed) + foreground glyph inside the 66% safe zone
gradient(SIZE, None).save(OUT / "app_icon_bg.png")
fg = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
fg = glyph(fg, 470)
fg = star(fg, SIZE * 0.70, SIZE * 0.33, SIZE * 0.06)
fg.save(OUT / "app_icon_fg.png")

# splash / login branding: rounded gradient tile with the glyph and star
brand = gradient(1200, 260)
brand = glyph(brand, 720)
brand = star(brand, 1200 * 0.80, 1200 * 0.22, 1200 * 0.075)
brand.resize((600, 600), Image.LANCZOS).save(OUT / "brand.png")
print("icons written to", OUT)
