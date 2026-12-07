#!/usr/bin/env python3
"""Builds the chat-page pet pack from the approved Wind Buddy mascot.

The source is the transparent in-app mark at ``assets/brand/windbuddy-mark.png``.
This script never calls the network: it turns that master into a small,
palette-quantised pixel mascot and derives every animation frame from the one
character.  The generated pack has its own id; the app migrates the old default
selection to it once, while the original pet remains available to tests and
as an archive fixture.

Run from ``app/``:

    uv run --with pillow python tool/make_windbuddy_pet.py [--preview out.png]

The generated pack follows ``docs/design/pets.md`` §3 and is used by both the
in-app chat pet and the Android overlay.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

HERE = Path(__file__).resolve().parent
APP = HERE.parent
SOURCE = APP / "assets" / "brand" / "windbuddy-mark.png"
OUT = APP / "assets" / "pets" / "windbuddy"

# Logical sprite geometry. This is three times denser than the first shipped
# pack: the mascot keeps crisp facial and plush details on a Retina display
# instead of magnifying a 28 × 34 thumbnail into large blocks.
BASE_CW, BASE_CH = 46, 48
SPRITE_SCALE = 3
CW, CH = BASE_CW * SPRITE_SCALE, BASE_CH * SPRITE_SCALE
BODY_W, BODY_H = 28 * SPRITE_SCALE, 34 * SPRITE_SCALE
ANCHOR_X = CW // 2
BASELINE = 41 * SPRITE_SCALE
BOX = {"x": 0, "y": 0, "w": CW, "h": CH}
CONTENT = {"x": ANCHOR_X - BODY_W // 2, "y": BASELINE - BODY_H, "w": BODY_W, "h": BODY_H}
SCALE = 4
INK = (18, 29, 40, 255)
OUTLINE = (10, 20, 29, 235)
GOLD = (242, 197, 102, 255)
CYAN = (82, 220, 207, 255)
RED = (204, 31, 51, 255)
PINK = (255, 143, 177, 255)
CREAM = (255, 240, 202, 255)


def source_body() -> Image.Image:
    with Image.open(SOURCE) as raw:
        image = raw.convert("RGBA")
    bbox = image.getchannel("A").getbbox()
    if bbox is None:
        raise SystemExit(f"{SOURCE}: no opaque mascot")
    body = image.crop(bbox)
    body = body.resize((BODY_W, BODY_H), Image.Resampling.LANCZOS)
    body = body.filter(ImageFilter.UnsharpMask(radius=2.2, percent=145, threshold=2))
    body = ImageEnhance.Color(body).enhance(1.14)
    body = ImageEnhance.Contrast(body).enhance(1.08)
    body = ImageEnhance.Sharpness(body).enhance(1.25)
    # A firm alpha edge keeps the plush silhouette readable while preserving
    # the extra facial detail in the denser logical sprite.
    alpha = body.getchannel("A").point(lambda a: 255 if a >= 42 else 0)
    rgb = body.convert("RGB").quantize(colors=44, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
    body = rgb.convert("RGBA")
    body.putalpha(alpha)

    # A two-art-pixel navy rim at this density: legible on light pages and dark glass.
    grown = alpha.filter(ImageFilter.MaxFilter(5))
    outline = Image.new("RGBA", body.size, (0, 0, 0, 0))
    outline.paste(OUTLINE, mask=ImageChops.subtract(grown, alpha))
    outline.alpha_composite(body)
    return outline


def canvas(body: Image.Image, *, sx: float = 1.0, sy: float = 1.0, angle: float = 0.0,
           dx: int = 0, dy: int = 0, brightness: float = 1.0) -> Image.Image:
    w = max(1, round(body.width * sx))
    h = max(1, round(body.height * sy))
    art = body.resize((w, h), Image.Resampling.BICUBIC)
    if brightness != 1.0:
        art = ImageEnhance.Brightness(art).enhance(brightness)
    if angle:
        art = art.rotate(angle, resample=Image.Resampling.BICUBIC, expand=True)
    frame = Image.new("RGBA", (CW, CH), (0, 0, 0, 0))
    x = round(ANCHOR_X - art.width / 2 + dx * SPRITE_SCALE)
    y = round(BASELINE - art.height + dy * SPRITE_SCALE)
    frame.alpha_composite(art, (x, y))
    return frame


def point(draw, x: int, y: int, colour=CREAM) -> None:
    draw.point((x, y), fill=colour)


def note(draw, x: int, y: int, colour=CYAN) -> None:
    for yy in range(y, y + 4):
        point(draw, x, yy, colour)
    point(draw, x + 1, y + 3, colour)
    point(draw, x + 2, y + 3, colour)
    point(draw, x + 2, y + 2, colour)
    point(draw, x + 3, y + 2, colour)


def sparkle(draw, x: int, y: int, colour=GOLD) -> None:
    for d in range(-1, 2):
        point(draw, x + d, y, colour)
        point(draw, x, y + d, colour)
    point(draw, x, y, CREAM)


def zed(draw, x: int, y: int, size: int = 3, colour=CREAM) -> None:
    for i in range(size):
        point(draw, x + i, y, colour)
        point(draw, x + size - 1 - i, y + size - 1, colour)
    for i in range(1, size - 1):
        point(draw, x + i, y + i, colour)


def heart(draw, x: int, y: int, colour=PINK) -> None:
    for dx, dy in ((-1, 0), (0, 0), (1, 0), (-2, 1), (-1, 1), (0, 1), (1, 1), (2, 1),
                   (-1, 2), (0, 2), (1, 2), (0, 3)):
        point(draw, x + dx, y + dy, colour)


def mark(frame: Image.Image, kind: str, step: int) -> Image.Image:
    """Pixel effects drawn at the original density, then aligned to the denser sprite."""
    overlay = Image.new("RGBA", (BASE_CW, BASE_CH), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    if kind == "thinking":
        for i, x in enumerate((35, 38, 41)):
            if step >= i:
                point(draw, x, 8 + (i % 2), GOLD if i == 2 else CREAM)
    elif kind in ("music", "dance"):
        note(draw, 36, 6 + (step % 2), CYAN)
        sparkle(draw, 35 + (step % 3), 15, GOLD)
        if kind == "dance":
            note(draw, 42, 12 + (step % 2), GOLD)
            heart(draw, 7 + (step % 2), 8, PINK)
    elif kind == "building":
        for i, (x, y) in enumerate(((35, 8), (40, 12), (35, 17))):
            if step >= i:
                sparkle(draw, x, y, GOLD if i != 1 else CYAN)
    elif kind == "error":
        for d in range(4):
            point(draw, 36 + d, 6 + d, RED)
            point(draw, 39 - d, 6 + d, RED)
    elif kind == "notification":
        for y in range(5, 11):
            point(draw, 38, y, GOLD)
        point(draw, 38, 13, GOLD)
    elif kind == "carrying":
        x0, y0 = 16, 31
        for y in range(y0, y0 + 6):
            for x in range(x0, x0 + 14):
                edge = y in (y0, y0 + 5) or x in (x0, x0 + 13)
                point(draw, x, y, INK if edge else (139, 91, 54, 255))
        for x in range(x0 + 3, x0 + 11, 3):
            point(draw, x, y0 + 2, GOLD)
        point(draw, x0 + 6, y0, CREAM)
        point(draw, x0 + 7, y0, CREAM)
    elif kind == "typing":
        for x in range(14, 33, 2):
            point(draw, x, 39, CYAN if (x // 2 + step) % 2 else CREAM)
    elif kind == "sleeping":
        zed(draw, 35, 9, 3)
        if step % 2:
            zed(draw, 39, 4, 2, GOLD)
    elif kind == "waking":
        sparkle(draw, 36, 8 + step, GOLD)
    elif kind == "wave":
        for i, y in enumerate((11, 15, 19)):
            if step % 4 >= i:
                point(draw, 38 + i, y, CYAN if i != 1 else GOLD)
                point(draw, 39 + i, y - 1, CREAM)
    elif kind == "spin":
        for y in range(7, 18, 2):
            point(draw, 8 + (step + y) % 2, y, CYAN)
            point(draw, 38 - (step + y) % 2, y, GOLD)
    elif kind == "stretch":
        sparkle(draw, 33, 5 + (step % 2), GOLD)
        sparkle(draw, 40, 11 + (step % 2), CYAN)
        point(draw, 36, 3 + step % 3, CREAM)
    elif kind == "yawn":
        for i, (x, y) in enumerate(((7, 13), (9, 10), (11, 8))):
            if step >= i:
                point(draw, x, y, CREAM)
                point(draw, x + 1, y, GOLD if i == 2 else CYAN)
    elif kind == "shy":
        heart(draw, 9, 9 + (step % 2), PINK)
        heart(draw, 37, 13 - (step % 2), PINK)
    elif kind == "peek":
        for x, y in ((38, 7), (37, 8), (38, 8), (39, 8), (38, 9), (38, 11)):
            point(draw, x, y, GOLD)
    elif kind == "cheer":
        for i, (x, y) in enumerate(((7, 8), (38, 6), (40, 15), (8, 18))):
            if step >= i:
                sparkle(draw, x, y, GOLD if i % 2 == 0 else CYAN)
    elif kind == "sit":
        for x in range(13, 34, 3):
            point(draw, x, 41, CYAN if (x + step) % 2 else CREAM)
    elif kind == "sneeze":
        for x, y in ((8, 12), (7, 15), (9, 18)):
            point(draw, x, y, CREAM)
        if step % 2:
            point(draw, 6, 13, GOLD)
    effect = overlay.resize((CW, CH), Image.Resampling.NEAREST)
    return Image.alpha_composite(frame, effect)


def quantise(frame: Image.Image) -> Image.Image:
    alpha = frame.getchannel("A").point(lambda a: 255 if a >= 48 else 0)
    rgb = frame.convert("RGB").quantize(colors=32, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
    out = rgb.convert("RGBA")
    out.putalpha(alpha)
    return out


def frames(name: str, body: Image.Image) -> list[Image.Image]:
    result: list[Image.Image] = []
    if name == "idle":
        poses = [(1, 1, 0, 0, 0), (1.01, .985, -1.5, 0, 0), (1.02, .97, -2, 0, 0),
                 (1.01, .985, -1, 0, 0), (1, 1, 0, 0, 0), (1, 1, 1.5, 1, 0),
                 (1, 1, 2, 1, 0), (1, 1, 1, 0, 0)]
        for i, (sx, sy, a, dx, dy) in enumerate(poses):
            result.append(mark(quantise(canvas(body, sx=sx, sy=sy, angle=a, dx=dx, dy=dy)), "idle", i))
    elif name == "idle-look":
        for i, a in enumerate((0, -2, -3, -2, 0, 2, 3, 2)):
            result.append(mark(quantise(canvas(body, angle=a, dx=0 if a == 0 else (1 if a > 0 else -1))), "idle", i))
    elif name == "thinking":
        for i, (a, dy) in enumerate(((0, 0), (-3, 0), (-5, 1), (-3, 1), (0, 0), (3, 0), (5, 1), (3, 1))):
            result.append(mark(quantise(canvas(body, angle=a, dy=dy)), "thinking", i))
    elif name == "typing":
        for i, dy in enumerate((0, 1, 0, 1, 0, 1)):
            result.append(mark(quantise(canvas(body, sy=.985, dy=dy)), "typing", i))
    elif name == "building":
        for i, (a, dx) in enumerate(((-2, -1), (1, 1), (3, 1), (1, 0), (-2, -1), (-4, -1), (-2, 0), (0, 1))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx)), "building", i))
    elif name == "music":
        for i, (a, dy) in enumerate(((-2, 0), (0, -1), (2, -1), (0, 0), (-2, 1), (0, 0), (2, 1), (0, 0))):
            result.append(mark(quantise(canvas(body, angle=a, dy=dy)), "music", i))
    elif name == "conducting":
        for i, a in enumerate((-4, -2, 0, 2, 4, 2, 0, -2)):
            result.append(mark(quantise(canvas(body, angle=a, dx=1 if i in (5, 6) else 0)), "music", i))
    elif name == "error":
        for i, a in enumerate((-2, 2, -2, 2, -1, 0)):
            result.append(mark(quantise(canvas(body, angle=a, brightness=.78)), "error", i))
    elif name == "happy":
        for i, (dy, sy) in enumerate(((0, 1), (-2, 1), (-4, 1), (-2, 1), (0, 1), (-1, .98), (0, 1), (0, 1))):
            result.append(mark(quantise(canvas(body, sy=sy, dy=dy)), "building", i))
    elif name == "notification":
        for i, dy in enumerate((0, -1, -3, -2, 0, -1, -2, 0)):
            result.append(mark(quantise(canvas(body, dy=dy)), "notification", i))
    elif name == "compacting":
        for i, (sx, sy) in enumerate(((1, 1), (1.04, .94), (1.1, .88), (1.16, .82), (1.1, .88), (1.04, .94))):
            result.append(mark(quantise(canvas(body, sx=sx, sy=sy)), "idle", i))
    elif name == "carrying":
        for i, dy in enumerate((0, 1, 0, -1, 0, 1, 0, -1)):
            result.append(mark(quantise(canvas(body, dy=dy)), "carrying", i))
    elif name == "sleeping":
        for i, (sy, brightness) in enumerate(((.98, .76), (.96, .74), (.95, .73), (.96, .74), (.95, .73), (.96, .74), (.98, .76), (1, .78))):
            result.append(mark(quantise(canvas(body, sy=sy, brightness=brightness)), "sleeping", i))
    elif name == "waking":
        for i, (sy, dy, brightness) in enumerate(((.88, 1, .76), (.93, 0, .82), (1.04, -1, .94), (.99, 0, 1), (1.02, 0, 1), (1, 0, 1))):
            result.append(mark(quantise(canvas(body, sy=sy, dy=dy, brightness=brightness)), "waking", i))
    elif name == "roam-hop":
        for i, (dy, a) in enumerate(((0, 0), (-2, -2), (-5, -3), (-7, -2), (-5, 1), (-2, 2), (0, 1), (1, 0))):
            result.append(mark(quantise(canvas(body, dy=dy, angle=a)), "idle", i))
    elif name == "react-left":
        for i, (a, dx) in enumerate(((0, 0), (4, -2), (7, -3), (4, -2), (0, 0))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx)), "idle", i))
    elif name == "react-right":
        for i, (a, dx) in enumerate(((0, 0), (-4, 2), (-7, 3), (-4, 2), (0, 0))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx)), "idle", i))
    elif name == "react-double":
        for i, (a, dy) in enumerate(((0, 0), (-4, -1), (4, -2), (-5, -1), (5, -1), (-3, 0), (3, 0), (0, 0))):
            result.append(mark(quantise(canvas(body, angle=a, dy=dy)), "building", i))
    elif name == "react-drag":
        for i, (a, sy, dy) in enumerate(((-3, 1, -1), (-2, 1.02, -2), (-1, 1.04, -1), (1, 1.02, 0), (2, 1.04, -1), (1, 1, 0))):
            result.append(mark(quantise(canvas(body, angle=a, sy=sy, dy=dy)), "idle", i))
    elif name == "wave":
        for i, (a, dx, dy) in enumerate(((0, 0, 0), (3, 1, 0), (6, 2, -1), (10, 3, -1),
                                          (6, 2, 0), (3, 1, 0), (-2, -1, 0), (0, 0, 0))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx, dy=dy)), "wave", i))
    elif name == "spin":
        for i, (sx, dy) in enumerate(((1, 0), (.96, -1), (.84, -3), (.62, -4), (.38, -5),
                                      (.62, -4), (.84, -3), (.96, -1))):
            result.append(mark(quantise(canvas(body, sx=sx, dy=dy)), "spin", i))
    elif name == "dance":
        for i, (a, dx, dy) in enumerate(((-7, -2, 0), (0, 0, -2), (7, 2, -1), (0, 0, -3),
                                          (-7, -2, -1), (0, 0, -2), (7, 2, 0), (0, 0, -1),
                                          (-4, -1, 0), (4, 1, -1))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx, dy=dy)), "dance", i))
    elif name == "stretch":
        for i, (sx, sy, dy) in enumerate(((1, .92, 0), (1.04, 1.02, -1), (1.06, 1.15, -3),
                                           (1.03, 1.08, -2), (.98, 1.02, -1), (1, 1, 0),
                                           (1.02, 1.04, -1), (1, 1, 0))):
            result.append(mark(quantise(canvas(body, sx=sx, sy=sy, dy=dy)), "stretch", i))
    elif name == "yawn":
        for i, (sy, brightness) in enumerate(((.96, .88), (.99, .9), (1.03, .92), (1.05, .94),
                                               (1.03, .95), (1.01, .98), (1, 1), (1, 1))):
            result.append(mark(quantise(canvas(body, sy=sy, brightness=brightness)), "yawn", i))
    elif name == "shy":
        for i, (a, dx, sy) in enumerate(((0, 0, 1), (-2, -1, .99), (-3, -2, .97), (-1, -1, .96),
                                          (2, 1, .97), (3, 2, .98), (1, 1, .99), (0, 0, 1))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx, sy=sy)), "shy", i))
    elif name == "peek":
        for i, (a, dx, sy) in enumerate(((0, 0, 1), (-3, -3, .98), (-5, -6, .96), (-3, -7, .97),
                                          (2, -3, .99), (5, 3, .97), (3, 6, .98), (0, 0, 1))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx, sy=sy)), "peek", i))
    elif name == "cheer":
        for i, (dy, sx, sy) in enumerate(((0, 1, 1), (-3, .98, 1.03), (-6, .96, 1.06),
                                           (-8, .97, 1.05), (-6, .99, 1.03), (-3, 1.02, 1),
                                           (0, 1.04, .96), (-1, 1, 1))):
            result.append(mark(quantise(canvas(body, sx=sx, sy=sy, dy=dy)), "cheer", i))
    elif name == "sit":
        for i, (sy, dy) in enumerate(((.92, 0), (.9, 0), (.88, 1), (.9, 0), (.92, 0), (.9, 1), (.88, 0), (.9, 0))):
            result.append(mark(quantise(canvas(body, sy=sy, dy=dy)), "sit", i))
    elif name == "sneeze":
        for i, (a, dx, sy, brightness) in enumerate(((0, 0, 1, 1), (-4, -1, 1.02, .96),
                                                      (4, 2, .98, .9), (-5, -2, 1.02, .88),
                                                      (3, 1, 1, .94), (-2, -1, 1, .98),
                                                      (1, 0, 1, 1), (0, 0, 1, 1))):
            result.append(mark(quantise(canvas(body, angle=a, dx=dx, sy=sy, brightness=brightness)), "sneeze", i))
    else:
        raise KeyError(name)
    return result


SPEC = {
    "idle": (120, True),
    "idle-look": (150, True),
    "thinking": (150, True),
    "typing": (100, True),
    "building": (100, True),
    "music": (120, True),
    "conducting": (120, True),
    "error": (120, True),
    "happy": (110, True),
    "notification": (110, True),
    "compacting": (120, True),
    "carrying": (120, True),
    "sleeping": (300, True),
    "waking": (120, False),
    "roam-hop": (100, True),
    "react-left": (100, False),
    "react-right": (100, False),
    "react-double": (90, False),
    "react-drag": (100, True),
    "wave": (95, False),
    "spin": (80, False),
    "dance": (105, True),
    "stretch": (115, False),
    "yawn": (145, False),
    "shy": (120, False),
    "peek": (120, False),
    "cheer": (90, False),
    "sit": (190, True),
    "sneeze": (85, False),
}
COLS = 5


def write_animation(name: str, ims: list[Image.Image], ms: int, loop: bool) -> dict:
    rows = math.ceil(len(ims) / COLS)
    sheet = Image.new("RGBA", (COLS * CW * SCALE, rows * CH * SCALE), (0, 0, 0, 0))
    for i, frame in enumerate(ims):
        big = frame.resize((CW * SCALE, CH * SCALE), Image.Resampling.NEAREST)
        sheet.alpha_composite(big, ((i % COLS) * CW * SCALE, (i // COLS) * CH * SCALE))
    sheet.save(OUT / f"{name}.png", optimize=True)
    return {
        "sheet": f"{name}.png",
        "frameW": CW * SCALE,
        "frameH": CH * SCALE,
        "cols": COLS,
        "box": BOX,
        "loop": loop,
        "ms": ms * len(ims),
        "frames": [{"i": i, "ms": ms} for i in range(len(ims))],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--preview", type=Path, help="write a contact sheet of the generated animations")
    args = parser.parse_args()

    body = source_body()
    OUT.mkdir(parents=True, exist_ok=True)
    animations = {}
    previews: list[Image.Image] = []
    for name, (ms, loop) in SPEC.items():
        ims = frames(name, body)
        animations[name] = write_animation(name, ims, ms, loop)
        previews.append(ims[len(ims) // 2])

    pack = {
        "schema": 1,
        "id": "windbuddy",
        "name": "花小呆",
        "author": "有风 Buddy",
        "license": "有风 Buddy 品牌吉祥物",
        "source": "assets/brand/windbuddy-mark.png",
        "pixelArt": True,
        "scale": SCALE,
        "canvas": {"w": CW, "h": CH},
        "anchor": {"x": ANCHOR_X, "baseline": BASELINE},
        "contentBox": CONTENT,
        "hitBoxes": {
            "default": {"x": CONTENT["x"] - SPRITE_SCALE, "y": CONTENT["y"] - SPRITE_SCALE,
                        "w": CONTENT["w"] + 2 * SPRITE_SCALE, "h": CONTENT["h"] + 2 * SPRITE_SCALE},
            "wide": {"x": 2 * SPRITE_SCALE, "y": 2 * SPRITE_SCALE,
                     "w": CW - 4 * SPRITE_SCALE, "h": CH - 3 * SPRITE_SCALE},
            "sleeping": {"x": 4 * SPRITE_SCALE, "y": 7 * SPRITE_SCALE,
                         "w": CW - 8 * SPRITE_SCALE, "h": CH - 12 * SPRITE_SCALE},
            "byAnim": {"react-drag": {"x": 6 * SPRITE_SCALE, "y": 0,
                                       "w": CW - 12 * SPRITE_SCALE, "h": CH}},
            "wideAnims": ["notification", "carrying", "waking", "roam-hop", "react-double",
                          "wave", "spin", "dance", "stretch", "cheer", "sneeze"],
            "sleepingAnims": ["sleeping"],
        },
        "animations": animations,
        "idlePool": {
            "everyMs": {"mean": 28000, "min": 14000, "max": 55000},
            "anims": [
                {"anim": "idle-look", "ms": 2400, "weight": 3},
                {"anim": "peek", "ms": 1920, "weight": 2},
                {"anim": "stretch", "ms": 1840, "weight": 1},
                {"anim": "yawn", "ms": 2320, "weight": 1},
                {"anim": "spin", "ms": 1280, "weight": 1},
                {"anim": "dance", "ms": 1680, "weight": 1},
            ],
        },
        "states": {
            "idle": ["idle"],
            "thinking": ["thinking"],
            "working": ["typing"],
            "juggling": ["music"],
            "error": ["error"],
            "attention": ["cheer"],
            "notification": ["notification"],
            "sweeping": ["compacting"],
            "carrying": ["carrying"],
            "sleeping": ["sleeping"],
            "waking": ["waking"],
            "roam": ["roam-hop"],
        },
        "bonus": {},
        "tiers": {
            "working": [{"min": 3, "anim": "building"}, {"min": 2, "anim": "music"}, {"min": 1, "anim": "typing"}],
            "juggling": [{"min": 2, "anim": "conducting"}, {"min": 1, "anim": "music"}],
        },
        "timings": {
            "minDisplay": {"attention": 5200, "error": 4800, "sweeping": 5600, "notification": 3200,
                            "carrying": 3200, "working": 1000, "thinking": 1000},
            "autoReturn": {"attention": 5200, "error": 4800, "sweeping": 300000, "carrying": 3200},
            "wakeMs": animations["waking"]["ms"],
        },
        "reactions": {
            "tapLeft": "wave",
            "tapRight": "peek",
            "tickle": "dance",
            "drag": "react-drag",
            "hug": "shy",
            "annoyed": "yawn",
        },
        "roam": {"anim": "roam-hop", "faces": "front"},
        "sleep": {"afterMs": 60000},
    }
    (OUT / "pack.json").write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    if args.preview:
        gap = 8
        cell = 96
        cols = 5
        rows = math.ceil(len(previews) / cols)
        sheet = Image.new("RGBA", (cols * (cell + gap) + gap, rows * (cell + gap) + gap), (22, 27, 34, 255))
        for i, frame in enumerate(previews):
            art = frame.resize((cell, cell), Image.Resampling.NEAREST)
            sheet.alpha_composite(art, (gap + (i % cols) * (cell + gap), gap + (i // cols) * (cell + gap)))
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(args.preview)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
