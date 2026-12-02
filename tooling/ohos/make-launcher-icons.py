#!/usr/bin/env python3
"""Renders the HarmonyOS launcher art from the sources Android's comes from.

  python3 tooling/ohos/make-launcher-icons.py

Layered icons take 1024 px layers (module-configuration-file.md, shortcuts): a
full-bleed background, and a transparent foreground the launcher masks. Writes
into app/ohos, reads app/android and app/assets/brand. Needs rsvg-convert and magick.
"""
import json
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
ANDROID_RES = ROOT / 'app/android/app/src/main/res'
ENTRY_RES = ROOT / 'app/ohos/entry/src/main/resources'
APP_MEDIA = ROOT / 'app/ohos/AppScope/resources/base/media'
BRAND = ROOT / 'app/assets/brand'
NS = '{http://schemas.android.com/apk/res/android}'
SIZE = 1024
# The shortcut guide's foreground: shown at 450 px on the 1024 px layer.
SHORTCUT_GLYPH = 450
# 桌面图标's four product artworks.  The layered image carries the complete
# plush icon as its background and leaves the foreground transparent, so every
# launcher mask shows the same artwork as Android and iOS.
BRAND_ICONS = {
    'mist': 'windbuddy-icon.png',
    'night': 'windbuddy-icon-night.png',
    'frost': 'windbuddy-icon-frost.png',
    'ink': 'windbuddy-icon-ink.png',
}


def render(svg, out):
    """Keeps the PNGs small: the layers are flat colours and smooth gradients."""
    out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix='.png') as raw:
        subprocess.run(['rsvg-convert', '-w', str(SIZE), '-h', str(SIZE), '-o', raw.name], input=svg.encode(), check=True)
        subprocess.run(['magick', raw.name, '-strip', '-define', 'png:compression-level=9', str(out)], check=True)


def layered(path, background, foreground):
    path.write_text(json.dumps({'layered-image': {
        'background': f'$media:{background}', 'foreground': f'$media:{foreground}',
    }}, indent=2) + '\n')


def android_colour(res_dir, name):
    """`#FFRRGGBB` of a <color> in res_dir/entry_colors.xml, as `#RRGGBB`."""
    root = ET.parse(ANDROID_RES / res_dir / 'entry_colors.xml').getroot()
    return '#' + next(c.text for c in root.findall('color') if c.get('name') == name)[3:]


def shortcuts():
    """新对话 and 语音输入: Android's glyphs and colours (values, values-night)."""
    scale = SHORTCUT_GLYPH / 24
    inset = (SIZE - SHORTCUT_GLYPH) / 2
    for theme, res_dir in (('base', 'values'), ('dark', 'values-night')):
        media = ENTRY_RES / theme / 'media'
        fill = android_colour(res_dir, 'shortcut_icon_background')
        render(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {SIZE} {SIZE}"><rect width="{SIZE}" height="{SIZE}" fill="{fill}"/></svg>',
               media / 'shortcut_background.png')
        glyph = android_colour(res_dir, 'shortcut_icon_glyph')
        for name in ('new_chat', 'voice'):
            vector = ET.parse(ANDROID_RES / f'drawable/ic_shortcut_{name}_glyph.xml').getroot()
            data = vector.find('group/path').get(f'{NS}pathData')
            render(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {SIZE} {SIZE}">'
                   f'<g transform="translate({inset} {inset}) scale({scale})"><path fill="{glyph}" d="{data}"/></g></svg>',
                   media / f'shortcut_{name}_foreground.png')
    for name in ('new_chat', 'voice'):
        layered(ENTRY_RES / f'base/media/shortcut_{name}.json', 'shortcut_background', f'shortcut_{name}_foreground')


def brand_layers(background_name, foreground_name, source):
    """Write one full-art background and a transparent parallax foreground."""
    art = Image.open(BRAND / source).convert('RGB')
    if art.size != (SIZE, SIZE):
        art = art.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    art.save(APP_MEDIA / f'{background_name}.png', optimize=True)
    Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0)).save(
        APP_MEDIA / f'{foreground_name}.png', optimize=True)


def brand_icons():
    """The app's own icon and every alternate use the product artwork."""
    brand_layers('background', 'foreground', BRAND_ICONS['mist'])
    layered(APP_MEDIA / 'layered_image.json', 'background', 'foreground')
    for name, source in BRAND_ICONS.items():
        if name == 'mist':
            continue
        brand_layers(f'{name}_background', f'{name}_foreground', source)
        layered(APP_MEDIA / f'icon_{name}.json', f'{name}_background', f'{name}_foreground')


if __name__ == '__main__':
    shortcuts()
    brand_icons()
