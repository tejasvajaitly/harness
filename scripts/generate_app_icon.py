#!/usr/bin/env python3
"""Generate Harness iOS app icon PNGs for AppIcon.appiconset."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

SIZE = 1024
BLACK = (0, 0, 0)
ACCENT = (255, 83, 7)  # #FF5307
WHITE = (255, 255, 255)

# SF Pro Display Bold — system sans for large display sizes (1024px icon).
FONT_PATH = Path("/Library/Fonts/SF-Pro-Display-Bold.otf")
FONT_NAME = "SF Pro Display Bold"

# ~50% of canvas width (was ~58%); fits iOS squircle safe area with breathing room.
GLYPH_WIDTH_RATIO = 0.50

OUT_DIR = Path(__file__).resolve().parents[1] / "harness" / "Assets.xcassets" / "AppIcon.appiconset"


def load_font(size: int) -> ImageFont.FreeTypeFont:
    if not FONT_PATH.exists():
        raise FileNotFoundError(f"{FONT_NAME} not found at {FONT_PATH}")
    return ImageFont.truetype(str(FONT_PATH), size=size)


def measure_glyph(font: ImageFont.FreeTypeFont, text: str) -> tuple[int, int, tuple[int, int, int, int]]:
    """Return (width, height, bbox) using the same anchor as draw.text below."""
    bbox = font.getbbox(text, anchor="mm")
    return bbox[2] - bbox[0], bbox[3] - bbox[1], bbox


def find_font_size(target_width: int, text: str = "H") -> ImageFont.FreeTypeFont:
    lo, hi = 200, 900
    best = load_font(lo)
    while lo <= hi:
        mid = (lo + hi) // 2
        font = load_font(mid)
        width, _, _ = measure_glyph(font, text)
        if width <= target_width:
            best = font
            lo = mid + 1
        else:
            hi = mid - 1
    return best


def render_icon(
    background: tuple[int, int, int],
    glyph_color: tuple[int, int, int],
    filename: str,
) -> Path:
    target_width = int(SIZE * GLYPH_WIDTH_RATIO)
    font = find_font_size(target_width)
    glyph = "H"

    img = Image.new("RGB", (SIZE, SIZE), background)
    draw = ImageDraw.Draw(img)

    # anchor="mm" centers the glyph ink bbox at (x, y). Do not use top-left
    # positioning: PIL's default anchor is "la" (left ascender), so treating
    # getbbox extents as a top-left box shifts the H downward (~17% on SF Pro).
    draw.text((SIZE // 2, SIZE // 2), glyph, font=font, fill=glyph_color, anchor="mm")

    out_path = OUT_DIR / filename
    img.save(out_path, format="PNG", optimize=True)
    return out_path


def verify_png(path: Path) -> dict:
    with Image.open(path) as img:
        return {
            "path": str(path.name),
            "size": img.size,
            "mode": img.mode,
            "opaque": img.mode == "RGB",
        }


def main() -> int:
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    specs: list[tuple[tuple[int, int, int], tuple[int, int, int], str]] = [
        (BLACK, ACCENT, "AppIcon-black-bg.png"),
        (BLACK, ACCENT, "AppIcon-Dark.png"),
        (BLACK, WHITE, "AppIcon-Tinted.png"),
    ]

    paths = [render_icon(bg, glyph, name) for bg, glyph, name in specs]

    font = find_font_size(int(SIZE * GLYPH_WIDTH_RATIO))
    glyph_w, _, _ = measure_glyph(font, "H")
    glyph_pct = round(100 * glyph_w / SIZE, 1)

    print(f"Font: {FONT_NAME} ({FONT_PATH})")
    print(f"Glyph width: {glyph_w}px ({glyph_pct}% of {SIZE}px canvas)")

    for path in paths:
        info = verify_png(path)
        print(info)
        if info["size"] != (SIZE, SIZE) or not info["opaque"]:
            print(f"ERROR: {path.name} failed verification", file=sys.stderr)
            return 1

    print("OK: all icons generated")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
