"""Draws the Audio Share icon as SVG and renders the PNGs the app uses.

Usage:  pip install cairosvg && python3 tool/make_icons.py
Then:   dart run flutter_launcher_icons
"""
import math
import pathlib

import cairosvg

BACKGROUND = "#0F766E"
FOREGROUND = "#FFFFFF"
OUT = pathlib.Path(__file__).resolve().parent.parent / "assets" / "icon"


def glyph(scale=1.0, cx=512, cy=512):
    """A broadcast symbol: a dot with two arcs on each side."""
    parts = [f'<circle cx="{cx}" cy="{cy}" r="{72 * scale:.0f}" fill="{FOREGROUND}"/>']
    angle = math.radians(42)
    for radius in (190 * scale, 330 * scale):
        for side in (1, -1):
            x = cx + side * radius * math.cos(angle)
            dy = radius * math.sin(angle)
            parts.append(
                f'<path d="M{x:.1f} {cy - dy:.1f} A{radius:.1f} {radius:.1f} 0 0 '
                f'{1 if side > 0 else 0} {x:.1f} {cy + dy:.1f}" fill="none" '
                f'stroke="{FOREGROUND}" stroke-width="{64 * scale:.0f}" '
                f'stroke-linecap="round"/>'
            )
    return "\n  ".join(parts)


def svg(body, background=""):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" '
        f'viewBox="0 0 1024 1024">\n  {background}\n  {body}\n</svg>\n'
    )


ICONS = {
    # Square, full bleed: Android legacy, iOS, web, Windows, Linux.
    "icon": svg(glyph(), f'<rect width="1024" height="1024" fill="{BACKGROUND}"/>'),
    # Android adaptive foreground: glyph only, inside the 66% safe zone.
    "foreground": svg(glyph(0.62)),
    # macOS: rounded square with the standard margin.
    "macos": svg(
        glyph(0.8),
        f'<rect x="100" y="100" width="824" height="824" rx="185" fill="{BACKGROUND}"/>',
    ),
}

OUT.mkdir(parents=True, exist_ok=True)
for name, source in ICONS.items():
    (OUT / f"{name}.svg").write_text(source)
    cairosvg.svg2png(bytestring=source.encode(), write_to=str(OUT / f"{name}.png"),
                     output_width=1024, output_height=1024)
cairosvg.svg2png(bytestring=ICONS["icon"].encode(), write_to=str(OUT / "linux.png"),
                 output_width=256, output_height=256)
print(f"Wrote icons to {OUT}")
