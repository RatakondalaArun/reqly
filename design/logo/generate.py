"""The Reqly logo: a solid white R with a round counter on an indigo tile.

    python3 design/logo/generate.py            # SVGs in design/logo/
    python3 design/logo/generate.py --assets   # also every app icon (needs rsvg-convert)

Outputs:
  design/logo/reqly-icon.svg       app icon on the macOS grid (824 px tile, shadow)
  design/logo/reqly-icon-flat.svg  full-bleed tile, no shadow (Windows, Linux, small sizes)
  design/logo/reqly-mark.svg       the R alone, indigo, on transparent
  --assets: the macOS AppIcon set, windows/runner/resources/app_icon.ico, packaging/linux/reqly.png and the
            Linux window icon (linux/runner/resources/reqly.png),
            for the app and for the reqly_ui gallery

The R is also drawn in Flutter by RqLogo (packages/reqly_ui); keep the two in step.
"""
import os
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))

# The R, on a 1024 canvas: stem, bowl (radius 140), leg, and a round counter.
R = 'M362 300 H540 A140 140 0 0 1 586 572 L680 724 H558 L474 580 V724 H362 Z'
COUNTER = (530, 440, 48)

GRADIENT = ('<linearGradient id="indigo" x1="0" y1="0" x2="1" y2="1">'
            '<stop offset="0" stop-color="#5A73F5"/><stop offset="1" stop-color="#2A3CB4"/></linearGradient>')


def squircle(inset):
    """A continuous-corner square from inset to 1024 - inset."""
    a, b = inset, 1024 - inset
    r = (b - a) * 0.2245  # the macOS corner, 185 on an 824 tile
    k = r * 0.552
    return (f'M{a + r} {a} H{b - r} C{b - r + k} {a} {b} {a + r - k} {b} {a + r} V{b - r} '
            f'C{b} {b - r + k} {b - r + k} {b} {b - r} {b} H{a + r} C{a + r - k} {b} {a} {b - r + k} {a} {b - r} '
            f'V{a + r} C{a} {a + r - k} {a + r - k} {a} {a + r} {a} Z')


def letter(scale=1.0):
    cx, cy, cr = COUNTER
    t = '' if scale == 1.0 else f' transform="translate(512 512) scale({scale}) translate(-512 -512)"'
    return (f'<g{t}><path d="{R}" fill="#FFFFFF"/>'
            f'<circle cx="{cx}" cy="{cy}" r="{cr}" fill="url(#indigo)"/></g>')


def icon():
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024"><defs>'
            '<filter id="sh" x="-10%" y="-10%" width="120%" height="125%">'
            '<feDropShadow dx="0" dy="10" stdDeviation="14" flood-color="#000" flood-opacity="0.22"/></filter>'
            f'{GRADIENT}</defs><path d="{squircle(100)}" fill="url(#indigo)" filter="url(#sh)"/>{letter()}</svg>')


def icon_flat():
    # Full bleed: the tile fills the canvas and the R grows with it.
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">'
            f'<defs>{GRADIENT}</defs><path d="{squircle(24)}" fill="url(#indigo)"/>{letter(1.2)}</svg>')


def mark():
    cx, cy, cr = COUNTER
    return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="362 300 318 424" width="318" height="424">'
            f'<defs>{GRADIENT}</defs><mask id="m"><rect x="0" y="0" width="1024" height="1024" fill="#fff"/>'
            f'<circle cx="{cx}" cy="{cy}" r="{cr}" fill="#000"/></mask>'
            f'<path d="{R}" fill="url(#indigo)" mask="url(#m)"/></svg>')


def render(svg_text, size, out):
    with tempfile.NamedTemporaryFile('w', suffix='.svg', delete=False) as f:
        f.write(svg_text)
    try:
        subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), f.name, '-o', out], check=True)
    finally:
        os.unlink(f.name)


def write_ico(pngs, out):
    """An .ico holding PNG images (Windows Vista and later read these)."""
    data = [open(p, 'rb').read() for p, _ in pngs]
    header = struct.pack('<HHH', 0, 1, len(pngs))
    offset = 6 + 16 * len(pngs)
    entries = b''
    for (_, size), blob in zip(pngs, data):
        dim = 0 if size >= 256 else size
        entries += struct.pack('<BBBBHHII', dim, dim, 0, 0, 1, 32, len(blob), offset)
        offset += len(blob)
    with open(out, 'wb') as f:
        f.write(header + entries + b''.join(data))


def assets():
    full, flat = icon(), icon_flat()
    for app in ['apps/reqly_app', 'packages/reqly_ui/example']:
        iconset = os.path.join(ROOT, app, 'macos/Runner/Assets.xcassets/AppIcon.appiconset')
        if os.path.isdir(iconset):
            for size in [16, 32, 64, 128, 256, 512, 1024]:
                # The macOS grid leaves a margin; at 16 and 32 px the R would be too small.
                render(flat if size <= 32 else full, size, os.path.join(iconset, f'app_icon_{size}.png'))
        ico = os.path.join(ROOT, app, 'windows/runner/resources/app_icon.ico')
        if os.path.isfile(ico):
            with tempfile.TemporaryDirectory() as tmp:
                pngs = []
                for size in [16, 20, 24, 32, 40, 48, 64, 128, 256]:
                    p = os.path.join(tmp, f'{size}.png')
                    render(flat, size, p)
                    pngs.append((p, size))
                write_ico(pngs, ico)
    render(flat, 256, os.path.join(ROOT, 'packaging/linux/reqly.png'))
    render(flat, 256, os.path.join(ROOT, 'apps/reqly_app/linux/runner/resources/reqly.png'))


if __name__ == '__main__':
    for name, text in {'reqly-icon': icon(), 'reqly-icon-flat': icon_flat(), 'reqly-mark': mark()}.items():
        with open(os.path.join(HERE, f'{name}.svg'), 'w') as f:
            f.write(text)
    for old in os.listdir(HERE):
        if old.startswith('concept-'):
            os.remove(os.path.join(HERE, old))
    if '--assets' in sys.argv:
        assets()
