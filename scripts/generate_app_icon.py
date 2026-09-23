#!/usr/bin/env python3
"""Generate Harness iOS app icon PNGs for AppIcon.appiconset."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageOps

SIZE = 1024
LOGO_SCALE_RATIO = 0.76
BLACK = (0, 0, 0, 255)
WHITE = (255, 255, 255, 255)

REPO_ROOT = Path(__file__).resolve().parents[1]
SOURCE_PATH = REPO_ROOT / "assets" / "app_logo" / "mars.png"
OUT_DIR = REPO_ROOT / "harness" / "Assets.xcassets" / "AppIcon.appiconset"


def load_logo() -> Image.Image:
    if not SOURCE_PATH.exists():
        raise FileNotFoundError(f"Logo source not found at {SOURCE_PATH}")
    return Image.open(SOURCE_PATH).convert("RGBA")


def square_logo(logo: Image.Image) -> Image.Image:
    side = max(logo.size)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    offset = ((side - logo.width) // 2, (side - logo.height) // 2)
    canvas.alpha_composite(logo, offset)

    logo_size = int(SIZE * LOGO_SCALE_RATIO)
    logo_canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    resized = canvas.resize((logo_size, logo_size), Image.Resampling.LANCZOS)
    logo_offset = ((SIZE - logo_size) // 2, (SIZE - logo_size) // 2)
    logo_canvas.alpha_composite(resized, logo_offset)
    return logo_canvas


def color_icon(logo: Image.Image) -> Image.Image:
    image = Image.new("RGBA", (SIZE, SIZE), BLACK)
    image.alpha_composite(logo)
    return image.convert("RGB")


def tinted_icon(logo: Image.Image) -> Image.Image:
    alpha = logo.getchannel("A")
    grayscale = ImageOps.grayscale(logo)
    contrast = ImageOps.autocontrast(grayscale)
    monochrome = Image.new("RGBA", (SIZE, SIZE), WHITE)
    monochrome.putalpha(ImageChops.multiply(alpha, contrast))

    image = Image.new("RGBA", (SIZE, SIZE), BLACK)
    image.alpha_composite(monochrome)
    return image.convert("RGB")


def render_icon(source: Image.Image, filename: str, *, tinted: bool = False) -> Path:
    img = tinted_icon(source) if tinted else color_icon(source)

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
    source = square_logo(load_logo())

    specs: list[tuple[str, bool]] = [
        ("AppIcon-black-bg.png", False),
        ("AppIcon-Dark.png", False),
        ("AppIcon-Tinted.png", True),
    ]

    paths = [render_icon(source, name, tinted=tinted) for name, tinted in specs]
    print(f"Logo source: {SOURCE_PATH}")
    print(f"Logo scale: {round(100 * LOGO_SCALE_RATIO)}% of {SIZE}px canvas")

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
