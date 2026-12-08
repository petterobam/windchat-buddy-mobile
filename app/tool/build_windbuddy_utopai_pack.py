#!/usr/bin/env python3
"""Build the shipping 花小呆 pack from Utopai Pai Image sprite sheets.

有风 Buddy's built-in image tool generates one 4×2 sprite sheet per action with
``pai-image`` (Utopai). The model uses a single-cell master as its identity
reference, but adds readable phase captions below the frames. This tool keys the
flat green background, drops the caption band, normalizes every action into the
same 344×384 cell grid, and writes the app's existing PetSprite format.

Source files are named ``<animation>.jpg`` or ``<animation>.png``. Run from
``app/`` with a folder exported from 有风 Buddy's 生成历史:

    /Users/oyjie/ComfyUI/.venv/bin/python \
      tool/build_windbuddy_utopai_pack.py \
      --source-dir tool/pet_src/windbuddy-utopai/raw
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage

HERE = Path(__file__).resolve().parent
APP = HERE.parent
DEFAULT_SOURCE = HERE / "pet_src/windbuddy-utopai/raw"
DEFAULT_OUT = APP / "assets/pets/windbuddy-detail"

CELL_W = 344
CELL_H = 384
COLS = 4
ROWS = 2
# Pai Image sometimes lets a petal touch a cell edge after the 4×2 layout is
# generated. A small uniform inset preserves every frame's motion while keeping
# all petals and feet inside the sprite cell.
SAFE_SCALE = 0.92
FRAME_MS = {
    "idle": 190,
    "idle-look": 170,
    "listening": 220,
    "thinking": 210,
    "speaking": 135,
    "typing": 150,
    "happy": 140,
    "cheer": 130,
    "wave": 115,
    "dance": 105,
    "spin": 100,
    "stretch": 145,
    "yawn": 190,
    "shy": 175,
    "peek": 135,
    "surprised": 165,
    "sad": 190,
    "sleeping": 420,
    "waking": 165,
    "sit": 210,
    "snack": 180,
    "play": 140,
    "notification": 180,
    "error": 180,
    "carrying": 180,
    "drag": 145,
    "hug": 190,
    "roam-hop": 145,
}
LOOPING = {
    "idle",
    "idle-look",
    "listening",
    "thinking",
    "speaking",
    "typing",
    "dance",
    "sleeping",
    "sit",
    "carrying",
    "drag",
    "roam-hop",
}


def source_for(directory: Path, name: str) -> Path:
    for suffix in (".jpg", ".jpeg", ".png", ".webp"):
        path = directory / f"{name}{suffix}"
        if path.exists():
            return path
    raise FileNotFoundError(f"missing Utopai sheet for {name!r} in {directory}")


def key_green(path: Path) -> Image.Image:
    """Return a hard-alpha RGBA sheet with the JPEG green screen removed."""
    image = Image.open(path).convert("RGB")
    if image.size != (CELL_W * COLS, CELL_H * ROWS):
        raise ValueError(f"{path.name}: expected {CELL_W * COLS}×{CELL_H * ROWS}, got {image.size}")
    rgb = np.asarray(image, dtype=np.int16)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    # The model returns a saturated chroma background; the pale green petal is
    # deliberately excluded from this threshold.
    green = (g >= 150) & (g - r >= 90) & (g - b >= 90)
    seeds = np.zeros_like(green)
    seeds[0, :] = seeds[-1, :] = seeds[:, 0] = seeds[:, -1] = True
    background = ndimage.binary_propagation(seeds & green, mask=green)
    background = ndimage.binary_closing(background, iterations=2)
    # JPEG chroma noise can survive at the canvas edge even when it no longer
    # passes the main threshold. The character never touches the edge.
    background[:3, :] = background[-3:, :] = True
    background[:, :3] = background[:, -3:] = True
    background = ndimage.binary_dilation(background, iterations=1)
    alpha = np.where(background, 0, 255).astype(np.uint8)

    # A two-pixel despill band prevents a fluorescent green fringe around the
    # otherwise hard pixel-art outline.
    edge = ndimage.binary_dilation(background, iterations=2) & ~background
    for channel, other_a, other_b in ((1, r, b),):
        rgb[..., channel] = np.where(edge, np.minimum(rgb[..., channel], np.maximum(other_a, other_b) + 20), rgb[..., channel])

    rgba = np.dstack([rgb.clip(0, 255).astype(np.uint8), alpha])
    return Image.fromarray(rgba, "RGBA")


def caption_free_cell(sheet: Image.Image, index: int, name: str) -> Image.Image:
    col, row = index % COLS, index // COLS
    cell = sheet.crop((col * CELL_W, row * CELL_H, (col + 1) * CELL_W, (row + 1) * CELL_H)).copy()
    alpha = np.array(cell.getchannel("A"), copy=True)
    occupied_rows = np.flatnonzero((alpha > 16).sum(axis=1) > 4)
    if occupied_rows.size == 0:
        raise ValueError(f"frame {index} is empty after chroma key")

    # The character is one tall contiguous band; the caption is a short band
    # separated by a blank row. Find bands and keep the tallest band.
    bands: list[tuple[int, int]] = []
    start = previous = int(occupied_rows[0])
    for value in occupied_rows[1:]:
        value = int(value)
        if value > previous + 1:
            bands.append((start, previous))
            start = value
        previous = value
    bands.append((start, previous))
    body_start, body_end = max(bands, key=lambda band: band[1] - band[0])
    if body_end - body_start < CELL_H * 0.45:
        raise ValueError(f"{name} frame {index}: no dominant character band")

    # Remove the caption and any compression speck below the character. The
    # body band itself stays in place, preserving jump arcs and ground contact.
    alpha[body_end + 2 :, :] = 0
    data = np.asarray(cell).copy()
    data[..., 3] = alpha
    data[alpha == 0] = 0
    clean = Image.fromarray(data, "RGBA")
    scaled_size = (round(CELL_W * SAFE_SCALE), round(CELL_H * SAFE_SCALE))
    scaled = clean.resize(scaled_size, Image.Resampling.NEAREST)
    inset = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
    inset.alpha_composite(scaled, ((CELL_W - scaled.width) // 2, (CELL_H - scaled.height) // 2))
    return inset


def build_sheet(name: str, frames: list[Image.Image]) -> dict[str, object]:
    sheet = Image.new("RGBA", (CELL_W * COLS, CELL_H * ROWS), (0, 0, 0, 0))
    for index, frame in enumerate(frames):
        sheet.alpha_composite(frame, ((index % COLS) * CELL_W, (index // COLS) * CELL_H))
    palette = sheet.quantize(colors=256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    return {
        "image": palette,
        "meta": {
            "sheet": f"{name}.png",
            "frameW": CELL_W,
            "frameH": CELL_H,
            "cols": COLS,
            "box": {"x": 0, "y": 0, "w": CELL_W, "h": CELL_H},
            "loop": name in LOOPING,
            "ms": FRAME_MS[name] * len(frames),
            "frames": [{"i": i, "ms": FRAME_MS[name]} for i in range(len(frames))],
        },
    }


def content_box(frames: list[Image.Image]) -> dict[str, int]:
    bbox: tuple[int, int, int, int] | None = None
    for frame in frames:
        current = frame.getchannel("A").getbbox()
        if current is None:
            continue
        bbox = current if bbox is None else (
            min(bbox[0], current[0]),
            min(bbox[1], current[1]),
            max(bbox[2], current[2]),
            max(bbox[3], current[3]),
        )
    if bbox is None:
        raise ValueError("generated pack has no opaque pixels")
    x0, y0, x1, y1 = bbox
    return {
        "x": max(0, x0 - 8),
        "y": max(0, y0 - 8),
        "w": min(CELL_W, x1 + 8) - max(0, x0 - 8),
        "h": min(CELL_H, y1 + 8) - max(0, y0 - 8),
    }


def build_pack(animations: dict[str, object], content: dict[str, int], out: Path) -> None:
    anchor_x = content["x"] + content["w"] // 2
    baseline = content["y"] + content["h"]
    play = (
        "wave",
        "dance",
        "spin",
        "stretch",
        "yawn",
        "shy",
        "peek",
        "happy",
        "cheer",
        "surprised",
        "sad",
        "sit",
        "snack",
        "play",
        "hug",
        "roam-hop",
    )
    states = {
        "idle": ["idle", "idle-look", "peek", "stretch", "yawn", "dance"],
        "thinking": ["thinking"],
        "working": ["typing"],
        "juggling": ["play"],
        "error": ["error"],
        "attention": ["cheer", "happy", "notification"],
        "notification": ["notification"],
        "sweeping": ["carrying"],
        "carrying": ["carrying"],
        "sleeping": ["sleeping"],
        "waking": ["waking"],
        "roam": ["roam-hop"],
    }
    pack = {
        "schema": 1,
        "id": "windbuddy-detail",
        "name": "花小呆",
        "author": "有风 Buddy",
        "license": "有风 Buddy 品牌吉祥物；由有风 Buddy 内置 Utopai Pai Image 生成",
        "source": "有风 Buddy 生成历史 · pai-image（Utopai）",
        "pixelArt": True,
        "scale": 1,
        "canvas": {"w": CELL_W, "h": CELL_H},
        "anchor": {"x": anchor_x, "baseline": baseline},
        "contentBox": content,
        "hitBoxes": {
            "default": content,
            "wide": {"x": 8, "y": 8, "w": CELL_W - 16, "h": CELL_H - 16},
            "sleeping": {"x": 20, "y": 150, "w": CELL_W - 40, "h": 220},
            "wideAnims": ["cheer", "wave", "dance", "spin", "stretch", "play", "notification"],
            "sleepingAnims": ["sleeping"],
            "byAnim": {"drag": {"x": 18, "y": 0, "w": CELL_W - 36, "h": CELL_H}},
        },
        "animations": animations,
        "idlePool": {
            "everyMs": {"mean": 21000, "min": 9000, "max": 42000},
            "anims": [
                {"anim": "idle-look", "ms": 0, "weight": 3},
                {"anim": "peek", "ms": 0, "weight": 2},
                {"anim": "stretch", "ms": 0, "weight": 2},
                {"anim": "yawn", "ms": 0, "weight": 2},
                {"anim": "dance", "ms": 0, "weight": 1},
            ],
        },
        "states": states,
        "tiers": {},
        "timings": {
            "minDisplay": {"attention": 4200, "error": 4200, "carrying": 3000, "working": 1000, "thinking": 1000},
            "autoReturn": {"attention": 4200, "error": 4200, "carrying": 3000},
            "playMs": {name: FRAME_MS[name] * COLS * ROWS for name in play if name in animations},
            "wakeMs": FRAME_MS["waking"] * COLS * ROWS,
        },
        "reactions": {"tapLeft": "wave", "tapRight": "peek", "tickle": "dance", "drag": "drag", "hug": "hug", "annoyed": "yawn"},
        "roam": {"anim": "roam-hop", "facing": "front", "flip": False},
        "sleep": {"afterMs": 60000},
        "bonus": {},
    }
    (out / "pack.json").write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n")


def contact_sheet(frames_by_name: dict[str, list[Image.Image]], out: Path) -> None:
    names = sorted(frames_by_name)
    scale = 0.36
    tw, th = round(CELL_W * scale), round(CELL_H * scale)
    label_h = 28
    cols = 7
    rows = (len(names) + cols - 1) // cols
    canvas = Image.new("RGB", (cols * tw, rows * (th + label_h)), (32, 35, 38))
    draw = ImageDraw.Draw(canvas)
    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 18)
    except OSError:
        font = ImageFont.load_default()
    for index, name in enumerate(names):
        frame = frames_by_name[name][COLS // 2].resize((tw, th), Image.Resampling.NEAREST)
        x, y = (index % cols) * tw, (index // cols) * (th + label_h)
        checker = Image.new("RGBA", (tw, th), (52, 57, 62, 255))
        cd = ImageDraw.Draw(checker)
        for yy in range(0, th, 18):
            for xx in range(0, tw, 18):
                if (xx // 18 + yy // 18) % 2 == 0:
                    cd.rectangle((xx, yy, xx + 17, yy + 17), fill=(76, 82, 88, 255))
        canvas.paste(checker, (x, y))
        canvas.paste(frame, (x, y), frame)
        draw.rectangle((x, y + th, x + tw, y + th + label_h), fill=(18, 20, 22))
        draw.text((x + 5, y + th + 3), name, fill=(245, 245, 245), font=font)
    canvas.save(out)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-dir", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--contact-sheet", type=Path)
    parser.add_argument("--only", nargs="*", choices=sorted(FRAME_MS))
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    selected = args.only or list(FRAME_MS)
    animations: dict[str, object] = {}
    frames_by_name: dict[str, list[Image.Image]] = {}
    all_frames: list[Image.Image] = []
    for name in selected:
        keyed = key_green(source_for(args.source_dir, name))
        frames = [caption_free_cell(keyed, index, name) for index in range(COLS * ROWS)]
        built = build_sheet(name, frames)
        built["image"].save(args.out / f"{name}.png", optimize=True)
        animations[name] = built["meta"]
        frames_by_name[name] = frames
        all_frames.extend(frames)
        print(f"built {name:12} {args.out / f'{name}.png'}")

    if len(selected) == len(FRAME_MS):
        content = content_box(all_frames)
        build_pack(animations, content, args.out)
        print(f"wrote {args.out / 'pack.json'}")
    if args.contact_sheet is not None:
        contact_sheet(frames_by_name, args.contact_sheet)
        print(f"wrote {args.contact_sheet}")


if __name__ == "__main__":
    main()
