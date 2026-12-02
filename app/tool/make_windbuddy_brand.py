#!/usr/bin/env python3
"""Builds the checked-in 有风 Buddy Mobile launcher and in-app brand assets.

The illustrated masters in ``app/assets/brand/source`` were generated with the
Huace MaaS image model (``openai/gpt-image-2``) from the supplied plush mascot
and Huace seal references. This script only crops, pads, derives the small
variants and writes the platform files; it never calls the network.

Run from the repository root:

    python3 app/tool/make_windbuddy_brand.py
"""
from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "app"
BRAND = APP / "assets" / "brand"
SOURCE = BRAND / "source"
ANDROID = APP / "android/app/src/main/res"
IOS = APP / "ios/Runner/Assets.xcassets"


def padded_square(image: Image.Image, side: int = 1024, margin: float = 0.08) -> Image.Image:
    image = image.convert("RGBA")
    bbox = image.getchannel("A").getbbox()
    if bbox:
        image = image.crop(bbox)
    inner = round(side * (1 - margin * 2))
    image.thumbnail((inner, inner), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.alpha_composite(image, ((side - image.width) // 2, (side - image.height) // 2))
    return canvas


def resized(image: Image.Image, side: int, *, circle: bool = False) -> Image.Image:
    out = image.convert("RGBA").resize((side, side), Image.Resampling.LANCZOS)
    if circle:
        mask = Image.new("L", (side, side), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, side - 1, side - 1), fill=255)
        out.putalpha(mask)
    return out


def save(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, optimize=True)


def plugin_icon(icon: Image.Image) -> Image.Image:
    out = icon.convert("RGBA").copy()
    draw = ImageDraw.Draw(out)
    cx, cy, r = 802, 802, 116
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(7, 23, 35, 255), outline=(244, 201, 102, 255), width=12)
    draw.rounded_rectangle((cx - 43, cy - 70, cx + 43, cy + 70), radius=22, outline=(255, 242, 196, 255), width=11)
    draw.line((cx - 12, cy + 55, cx + 12, cy + 55), fill=(255, 242, 196, 255), width=9)
    draw.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), fill=(107, 225, 213, 255))
    draw.arc((cx - 32, cy - 20, cx + 32, cy + 20), 200, 340, fill=(107, 225, 213, 255), width=9)
    draw.arc((cx - 57, cy - 38, cx + 57, cy + 38), 205, 335, fill=(107, 225, 213, 170), width=8)
    return out


def main() -> None:
    icon = Image.open(SOURCE / "windbuddy-icon-master.png").convert("RGB")
    night = Image.open(SOURCE / "windbuddy-icon-night-master.png").convert("RGB")
    frost = Image.open(SOURCE / "windbuddy-icon-frost-master.png").convert("RGB")
    mascot = padded_square(Image.open(SOURCE / "windbuddy-mascot-master.png"))

    ink = ImageEnhance.Color(night).enhance(0.55)
    ink = ImageEnhance.Brightness(ink).enhance(0.72)
    ink = ImageEnhance.Contrast(ink).enhance(1.08)

    save(icon, BRAND / "windbuddy-icon.png")
    save(night, BRAND / "windbuddy-icon-night.png")
    save(frost, BRAND / "windbuddy-icon-frost.png")
    save(ink, BRAND / "windbuddy-icon-ink.png")
    save(mascot, BRAND / "windbuddy-mark.png")
    save(plugin_icon(icon), BRAND / "windbuddy-plugin.png")
    save(resized(plugin_icon(icon), 256), BRAND / "windbuddy-plugin-256.png")

    for folder, legacy, foreground in (
        ("mdpi", 48, 108),
        ("hdpi", 72, 162),
        ("xhdpi", 96, 216),
        ("xxhdpi", 144, 324),
        ("xxxhdpi", 192, 432),
    ):
        out = ANDROID / f"mipmap-{folder}"
        for name, art in (("frost", frost), ("ink", ink), ("night", night)):
            save(resized(art, legacy), out / f"ic_launcher_{name}.png")
            save(resized(art, legacy, circle=True), out / f"ic_launcher_{name}_round.png")
            save(resized(resized(art, foreground), foreground), out / f"ic_launcher_{name}_foreground.png")
        save(resized(icon, legacy), out / "ic_launcher.png")
        save(resized(icon, legacy, circle=True), out / "ic_launcher_round.png")
        save(resized(icon, foreground), out / "ic_launcher_foreground.png")

    for name, art in (
        ("AppIcon", icon),
        ("AppIconFrost", frost),
        ("AppIconInk", ink),
        ("AppIconNight", night),
    ):
        save(art, IOS / f"{name}.appiconset" / f"{name}-1024.png")
    for name, art in (
        ("LaunchIconMist", icon),
        ("LaunchIconFrost", frost),
        ("LaunchIconInk", ink),
        ("LaunchIconNight", night),
    ):
        save(resized(art, 512), IOS / f"{name}.imageset" / f"{name}.png")

    save(resized(plugin_icon(icon), 256), ROOT / "icon.png")


if __name__ == "__main__":
    main()
