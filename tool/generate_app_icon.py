#!/usr/bin/env python3
"""Generate the Doctor Clinic app icon assets.

The icon is drawn once at 1024x1024 (a clinic building with a medical
cross sign on a teal-to-blue gradient) and exported to every size the
Android launcher, the Windows executable and the Inno Setup installer
need. Run this after editing the drawing, then commit the outputs.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "app_icon"
SIZE = 1024

TEAL_TOP = (0, 169, 157)
TEAL_MID = (0, 128, 116)
BLUE_BOTTOM = (13, 71, 161)
WHITE = (255, 255, 255, 255)
TEAL_DARK = (0, 105, 92, 255)
BLUE_DEEP = (13, 71, 161, 255)
WINDOW_BLUE = (191, 227, 242, 255)
PALE_TEAL = (227, 240, 238, 255)
GOLD = (255, 200, 87, 255)


def gradient_background(size=SIZE):
    """Full-bleed diagonal teal-to-blue gradient (adaptive-icon layer)."""
    large = 2048
    gray = Image.linear_gradient("L").resize((large, large), Image.BICUBIC)
    gray = gray.rotate(35, resample=Image.BICUBIC)
    left = (large - size) // 2
    crop = gray.crop((left, left, left + size, left + size))
    base = ImageOps.colorize(crop, black=TEAL_TOP, white=BLUE_BOTTOM, mid=TEAL_MID)
    base = base.convert("RGBA")

    overlay = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    # Soft daylight highlight in the top-left corner.
    draw.ellipse((-320, -420, 620, 360), fill=(255, 255, 255, 46))
    # Faint halo behind the clinic so the white facade lifts off the gradient.
    draw.ellipse((92, 132, 932, 972), outline=(255, 255, 255, 58), width=10)
    overlay = overlay.filter(ImageFilter.GaussianBlur(36))
    base.alpha_composite(overlay)
    return base


def rounded_icon(background):
    """The full app icon: gradient clipped to a rounded square."""
    mask = Image.new("L", background.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, background.size[0] - 1, background.size[1] - 1),
        radius=224,
        fill=255,
    )
    out = Image.new("RGBA", background.size, (0, 0, 0, 0))
    out.paste(background, (0, 0), mask)
    return out


def clinic_glyph(size=SIZE):
    """White clinic building with a medical-cross sign, on transparency."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    # Ground shadow.
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse((272, 742, 752, 838), fill=(0, 0, 0, 82))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(16)))
    draw = ImageDraw.Draw(img)

    def rrect(box, radius, **kwargs):
        draw.rounded_rectangle(box, radius=radius, **kwargs)

    # Landscaping shrubs flanking the entrance steps.
    for cx in (322, 702):
        draw.ellipse((cx - 34, 706, cx + 34, 774), fill=(55, 180, 165, 255))

    # Steps.
    rrect((318, 736, 706, 786), 22, fill=WHITE)
    rrect((292, 770, 732, 818), 24, fill=(238, 247, 245, 255))

    # Pediment and roof band.
    draw.polygon([(258, 438), (512, 286), (766, 438)], fill=WHITE)
    rrect((284, 402, 740, 444), 12, fill=WHITE)
    draw.line([(300, 442), (724, 442)], fill=(215, 232, 229, 255), width=6)

    # Facade.
    rrect((306, 430, 718, 762), 38, fill=WHITE)

    # Pilasters.
    for x0 in (348, 618):
        rrect((x0, 458, x0 + 26, 736), 13, fill=PALE_TEAL)

    # Windows with white mullions.
    for x0 in (398, 572):
        for y0 in (478, 604):
            rrect((x0, y0, x0 + 66, y0 + 74), 16, fill=WINDOW_BLUE)
            draw.line([(x0 + 33, y0 + 10), (x0 + 33, y0 + 64)], fill=WHITE, width=7)
            draw.line([(x0 + 10, y0 + 37), (x0 + 56, y0 + 37)], fill=WHITE, width=7)

    # Arched entrance door.
    draw.rectangle((470, 626, 554, 760), fill=BLUE_DEEP)
    draw.pieslice((470, 574, 554, 658), start=180, end=360, fill=BLUE_DEEP)
    draw.line([(512, 600), (512, 758)], fill=(255, 255, 255, 210), width=6)
    draw.ellipse((536, 690, 552, 706), fill=GOLD)

    # Medical-cross sign, centred over the pediment.
    rrect((420, 280, 604, 464), 40, fill=TEAL_DARK, outline=WHITE, width=10)
    rrect((490, 316, 534, 428), 14, fill=WHITE)
    rrect((456, 350, 568, 394), 14, fill=WHITE)
    return img


def save(img, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)
    print("wrote", path.relative_to(ROOT))


def resized(img, px):
    return img.resize((px, px), Image.LANCZOS)


def main():
    background = gradient_background()
    glyph = clinic_glyph()
    full = rounded_icon(background)
    full.alpha_composite(glyph)

    save(full, OUT / "app_icon_1024.png")
    save(glyph, OUT / "app_icon_foreground_1024.png")
    save(background, OUT / "app_icon_background_1024.png")
    save(resized(full, 256), OUT / "app_icon_256.png")

    # Installer wizard variant: opaque square (no rounded transparent
    # corners), because Inno Setup pastes this bitmap onto the wizard.
    wizard = background.copy()
    wizard.alpha_composite(glyph)
    save(resized(wizard, 256), OUT / "app_icon_wizard_256.png")

    # Windows executable / installer icon (stock Flutter path is filled by
    # tool/install_app_icon.py; the installer reads this file directly).
    ico_sizes = [(16, 16), (20, 20), (24, 24), (32, 32), (40, 40),
                 (48, 48), (64, 64), (128, 128), (256, 256)]
    full.save(OUT / "app_icon.ico", format="ICO", sizes=ico_sizes)
    print("wrote", (OUT / "app_icon.ico").relative_to(ROOT))

    # Android legacy launcher icons and adaptive-icon layers, per density.
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    adaptive = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    android = OUT / "android"
    for density, px in legacy.items():
        folder = android / f"mipmap-{density}"
        save(resized(full, px), folder / "ic_launcher.png")
        save(resized(full, px), folder / "ic_launcher_round.png")
    for density, px in adaptive.items():
        folder = android / f"mipmap-{density}"
        save(resized(glyph, px), folder / "ic_launcher_foreground.png")
        save(resized(background, px), folder / "ic_launcher_background.png")

    # Adaptive icon definitions (foreground glyph sits in the safe zone).
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""
    folder = android / "mipmap-anydpi-v26"
    folder.mkdir(parents=True, exist_ok=True)
    for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        (folder / name).write_text(xml, encoding="utf-8")
        print("wrote", (folder / name).relative_to(ROOT))


if __name__ == "__main__":
    main()
