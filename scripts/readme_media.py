"""Builds the README images from the simulator screenshots that CI publishes.

    # Run the CI workflow by hand first; it publishes a `screenshots` branch.
    git fetch origin screenshots && git --work-tree=docs/screenshots checkout origin/screenshots -- '*.png'
    python3 scripts/readme_media.py      # needs Pillow and the Inter font

Writes docs/media/banner.png, screens-1.png, screens-2.png and widgets.png.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs" / "screenshots"
OUT = ROOT / "docs" / "media"
INTER = Path("/usr/share/fonts/opentype/inter")

INK = (22, 26, 35)
FOG = (243, 244, 248)
MUTED = (91, 97, 112)
SOFT = (163, 169, 182)
EMBER = (242, 89, 42)
HABITS = [(249, 122, 31), (224, 54, 95), (124, 77, 235), (42, 111, 232), (14, 159, 143), (77, 140, 18)]


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(INTER / f"{name}.otf"), size)


def phone(name: str, width: int) -> Image.Image:
    """A screenshot in a thin dark frame with iPhone-like corners."""
    shot = Image.open(SHOTS / f"{name}.png").convert("RGB")
    height = round(shot.height * width / shot.width)
    shot = shot.resize((width, height), Image.LANCZOS)
    radius, bezel = round(width * 0.13), max(5, round(width * 0.022))
    framed = Image.new("RGBA", (width + 2 * bezel, height + 2 * bezel), (0, 0, 0, 0))
    ImageDraw.Draw(framed).rounded_rectangle([0, 0, framed.width - 1, framed.height - 1], radius=radius + bezel, fill=(12, 14, 18, 255))
    mask = Image.new("L", (width, height), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, width - 1, height - 1], radius=radius, fill=255)
    framed.paste(shot, (bezel, bezel), mask)
    return framed


def place(canvas: Image.Image, item: Image.Image, xy, blur: int = 30, alpha: int = 120) -> None:
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shadow.paste(Image.new("RGBA", item.size, (0, 0, 0, alpha)), (xy[0], xy[1] + blur // 2), item)
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(blur)))
    canvas.alpha_composite(item, xy)


def dial(draw: ImageDraw.ImageDraw, center, radius: int, width: int, fills) -> None:
    """The Today dial: one arc per habit, with a small gap between arcs."""
    n = len(fills)
    gap = 4
    box = [center[0] - radius, center[1] - radius, center[0] + radius, center[1] + radius]
    for i, (color, amount) in enumerate(fills):
        start = -90 + i * 360 / n + gap / 2
        end = -90 + (i + 1) * 360 / n - gap / 2
        draw.arc(box, start, end, fill=(38, 43, 54), width=width)
        if amount > 0:
            draw.arc(box, start, start + (end - start) * amount, fill=color, width=width)


def banner() -> None:
    w, h = 2400, 1000
    canvas = Image.new("RGBA", (w, h), INK + (255,))
    draw = ImageDraw.Draw(canvas)
    # The dial, oversized and partly off-canvas, behind the phones.
    dial(draw, (1820, 520), 620, 70, list(zip(HABITS, [1, 1, 0.7, 1, 0.45, 1])))

    icon = Image.open(ROOT / "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png").convert("RGBA").resize((140, 140), Image.LANCZOS)
    mask = Image.new("L", icon.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, 139, 139], radius=32, fill=255)
    canvas.paste(icon, (150, 250), mask)
    draw.rounded_rectangle([149, 249, 290, 390], radius=33, outline=(60, 66, 80), width=2)
    draw.text((150, 420), "Tend", font=font("InterDisplay-Bold", 150), fill=(242, 243, 246))
    draw.text((156, 610), "Habits that keep their streaks.", font=font("InterDisplay-Medium", 54), fill=(242, 243, 246))
    draw.text((156, 690), "Native SwiftUI, Apple Health goals, widgets, sync.", font=font("InterDisplay-Regular", 42), fill=SOFT)

    for name, x, y, width in (("03-detail-health", 1290, 210, 330), ("02-today-checked", 1640, 130, 360), ("05-insights", 2020, 250, 330)):
        place(canvas, phone(name, width), (x, y), blur=36, alpha=150)
    canvas.convert("RGB").save(OUT / "banner.png", optimize=True)


def strip(entries, path: Path) -> None:
    width, gap, pad = 470, 56, 70
    phones = [phone(name, width) for name, _ in entries]
    caption = font("InterDisplay-Medium", 34)
    total_w = pad * 2 + sum(p.width for p in phones) + gap * (len(phones) - 1)
    total_h = pad * 2 + phones[0].height + 80
    canvas = Image.new("RGBA", (total_w, total_h), FOG + (255,))
    draw = ImageDraw.Draw(canvas)
    x = pad
    for item, (_, text) in zip(phones, entries):
        place(canvas, item, (x, pad), blur=22, alpha=60)
        text_w = draw.textlength(text, font=caption)
        draw.text((x + (item.width - text_w) / 2, pad + item.height + 30), text, font=caption, fill=MUTED)
        x += item.width + gap
    canvas.convert("RGB").save(path, optimize=True)


def widgets() -> None:
    images = [Image.open(SHOTS / f"{n}.png").convert("RGB") for n in ("widget-medium-light", "widget-small-light", "widget-medium-dark", "widget-small-dark")]
    gap, pad = 30, 40
    height = max(i.height for i in images)
    total_w = pad * 2 + sum(i.width for i in images) + gap * (len(images) - 1)
    canvas = Image.new("RGB", (total_w, height + pad * 2), FOG)
    x = pad
    for image in images:
        mask = Image.new("L", image.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, image.width - 1, image.height - 1], radius=40, fill=255)
        canvas.paste(image, (x, pad + (height - image.height) // 2), mask)
        x += image.width + gap
    canvas.save(OUT / "widgets.png", optimize=True)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    banner()
    strip([
        ("02-today-checked", "Today"),
        ("03-detail-health", "Apple Health goal"),
        ("04-detail-weekly", "Weekly goal"),
        ("05-insights", "Insights"),
    ], OUT / "screens-1.png")
    strip([
        ("07-editor", "New habit"),
        ("06-paywall", "Tend Pro (StoreKit 2)"),
        ("08-settings", "Settings"),
        ("09-today-dark", "Dark mode"),
    ], OUT / "screens-2.png")
    widgets()


if __name__ == "__main__":
    main()
