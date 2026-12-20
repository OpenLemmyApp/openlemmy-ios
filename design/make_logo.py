#!/usr/bin/env python3
"""Builds the OpenLemmy logos in design/logo: the lemming from the app icon beside the
name, set in Inter (SIL OFL 1.1, design/fonts). Two layouts — "horizontal" (lemming,
OpenLemmy) and "stacked" (lemming, OPEN over LEMMY) — on several backgrounds, as SVG
and PNG. The text is turned into outlines, so the files don't need the font.

The lemming is from the Lemmy logo by Andy Cuccaro, CC BY-SA 4.0; these logos are
CC BY-SA 4.0 too (see ATTRIBUTION.md).
"""
import json, os, subprocess
import make_icon as icon

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "logo")
FONT = os.path.join(HERE, "fonts", "Inter-Variable.ttf")


def text(s, weight, size, tracking=0.0):
    out = subprocess.run(["swift", os.path.join(HERE, "text_to_path.swift"), FONT, str(weight), str(size),
                          str(tracking), s], check=True, capture_output=True, text=True).stdout
    return json.loads(out)


# The lemming's box in the original logo's coordinates (with its outline).
LX, LY, LW, LH = 52, 268, 920, 592


def lemming(outline, dark=False):
    """The icon's lemming as one SVG group, in the original logo's coordinates.
    `outline` adds a soft edge and darker whiskers so it shows on white."""
    f = DARK_FACE if dark else icon.FACE_STOPS
    defs = (icon.radial("earL", 175, 400, 175, 200, 350, f) + icon.radial("earR", 849, 400, 175, 824, 350, f)
            + icon.radial("head", 512, 520, 345, 500, 420, f)
            + icon.radial("eyeL", *icon.EYE_L, 46, icon.EYE_L[0] - 14, icon.EYE_L[1] - 18, icon.GEL_STOPS)
            + icon.radial("eyeR", *icon.EYE_R, 46, icon.EYE_R[0] - 14, icon.EYE_R[1] - 18, icon.GEL_STOPS)
            + icon.radial("nose", *icon.NOSE_C, 84, icon.NOSE_C[0] - 22, icon.NOSE_C[1] - 30, icon.GEL_STOPS)
            # Soft shadows give the layers depth, as Icon Composer does for the icon.
            + '<filter id="lift" x="-20%" y="-20%" width="140%" height="150%">'
              '<feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#0A1E46" flood-opacity="0.28"/></filter>'
            + '<filter id="gelShadow" x="-30%" y="-30%" width="160%" height="170%">'
              '<feDropShadow dx="0" dy="6" stdDeviation="6" flood-color="#0A3BA8" flood-opacity="0.45"/></filter>')
    edge = ' stroke="#BFCDE0" stroke-width="40" stroke-linejoin="round"' if outline else ""
    whisker = "#1A1C22" if dark else "#AFC2DC" if outline else "#FFFFFF"
    body = []
    if outline:
        # A slightly wider grey copy behind the white shapes, as an edge.
        body.append(f'<path d="{icon.EARS}" fill="#BFCDE0"{edge}/>')
        body.append(f'<path d="{icon.HEAD}" fill="#BFCDE0"{edge}/>')
    body += [
        f'<g filter="url(#lift)">',
        f'<path d="{icon.EAR_LEFT}" fill="url(#earL)" stroke="url(#earL)" stroke-width="28" stroke-linejoin="round"/>',
        f'<path d="{icon.EAR_RIGHT}" fill="url(#earR)" stroke="url(#earR)" stroke-width="28" stroke-linejoin="round"/>',
        '</g>',
        f'<path d="{icon.WHISKERS}" fill="none" stroke="{whisker}" stroke-width="32" stroke-linecap="round"/>',
        f'<path d="{icon.HEAD}" fill="url(#head)" stroke="url(#head)" stroke-width="28" stroke-linejoin="round" filter="url(#lift)"/>',
        '<g filter="url(#gelShadow)">',
        f'<circle cx="{icon.EYE_L[0]}" cy="{icon.EYE_L[1]}" r="43" fill="url(#eyeL)"/>',
        f'<circle cx="{icon.EYE_R[0]}" cy="{icon.EYE_R[1]}" r="43" fill="url(#eyeR)"/>',
        f'<path d="{icon.NOSE}" fill="url(#nose)" stroke="url(#nose)" stroke-width="28" stroke-linejoin="round"/>',
        '</g>',
    ]
    for cx, cy, rx, ry, a, o in [
        (icon.EYE_L[0] - 14, icon.EYE_L[1] - 17, 14, 9, -35, 0.95), (icon.EYE_R[0] - 14, icon.EYE_R[1] - 17, 14, 9, -35, 0.95),
        (icon.EYE_L[0] + 16, icon.EYE_L[1] + 20, 6, 4, -35, 0.45), (icon.EYE_R[0] + 16, icon.EYE_R[1] + 20, 6, 4, -35, 0.45),
        (icon.NOSE_C[0] - 26, icon.NOSE_C[1] - 34, 30, 15, -22, 0.9), (icon.NOSE_C[0] + 30, icon.NOSE_C[1] + 38, 14, 7, -22, 0.4)]:
        body.append(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="#FFFFFF" opacity="{o}" transform="rotate({a} {cx} {cy})"/>')
    return defs, "\n".join(body)


# A black lemming for white backgrounds: the same shading, from charcoal to black.
DARK_FACE = [(0, "#4A4E58"), (0.5, "#30333B"), (0.75, "#1E2026"), (1, "#0B0C0F")]

# Backgrounds: name -> (fill or None for transparent, text colour, lemming outline, black lemming)
NAVY = "#0E1B33"
BACKGROUNDS = {
    "blue": ('url(#bg)', "#FFFFFF", False, False),
    "night": ("#15161C", "#FFFFFF", False, False),
    "black": ("#000000", "#FFFFFF", False, False),
    "white": ("#FFFFFF", NAVY, True, False),
    "white-black-lemming": ("#FFFFFF", "#000000", False, True),
    "transparent-dark-text": (None, NAVY, True, False),
    "transparent-light-text": (None, "#FFFFFF", False, False),
    "transparent-black-lemming": (None, "#000000", False, True),
}
BLUE_BG = ('<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">'
           '<stop offset="0" stop-color="#3A93FF"/><stop offset="1" stop-color="#0A62F0"/></linearGradient>')

H = 240          # lemming height in the logo
PAD = 80


def compose(words, layout):
    """Returns (width, height, body without background, defs)."""
    s = H / LH
    lem_w = LW * s
    if layout == "horizontal":
        t = words[0]
        cap = 0.727 * t["size"]
        gap = 0.16 * H
        width = PAD + lem_w + gap + t["maxX"] + PAD
        height = PAD + H + PAD
        # Centre the capitals on the lemming's face rather than the whole box.
        base = PAD + H * 0.56 + cap / 2
        place = [(PAD + lem_w + gap, base, t)]
    else:
        a, b = words
        cap = 0.727 * a["size"]
        line_gap = 0.26 * cap
        block = 2 * cap + line_gap
        gap = 0.15 * H
        width = PAD + lem_w + gap + max(a["maxX"], b["maxX"]) + PAD
        height = PAD + H + PAD
        top = PAD + H * 0.53 - block / 2
        place = [(PAD + lem_w + gap, top + cap, a), (PAD + lem_w + gap, top + 2 * cap + line_gap, b)]
    lem = f'<g transform="translate({PAD} {PAD}) scale({s:.5f}) translate({-LX} {-LY})">{{lemming}}</g>'
    return width, height, lem, place


def build():
    os.makedirs(OUT, exist_ok=True)
    horizontal = text("OpenLemmy", 700, 150, -3)
    horizontal["size"] = 150
    lemmy = text("LEMMY", 800, 118, 0)
    open_ = text("OPEN", 800, 118, 0)
    for t in (lemmy, open_):
        t["size"] = 118
    layouts = {"horizontal": [horizontal], "stacked": [open_, lemmy]}
    written = []
    for layout, words in layouts.items():
        w, h, lem, place = compose(words, layout)
        for name, (fill, colour, outline, dark) in BACKGROUNDS.items():
            ldefs, lbody = lemming(outline, dark)
            defs = ldefs + (BLUE_BG if fill == "url(#bg)" else "")
            bg = f'<rect width="{w:.0f}" height="{h:.0f}" fill="{fill}"/>' if fill else ""
            words_svg = "".join(
                f'<path transform="translate({x - t["minX"]:.2f} {y:.2f})" d="{t["d"]}" fill="{colour}"/>'
                for x, y, t in place)
            svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w:.0f}" height="{h:.0f}" '
                   f'viewBox="0 0 {w:.0f} {h:.0f}">\n<defs>{defs}</defs>\n{bg}\n'
                   f'{lem.replace("{lemming}", lbody)}\n{words_svg}\n</svg>\n')
            path = os.path.join(OUT, f"openlemmy-{layout}-{name}.svg")
            with open(path, "w") as f:
                f.write(svg)
            written.append(path)
    print("\n".join(os.path.relpath(p, HERE) for p in written))
    return written


if __name__ == "__main__":
    build()
    avatar()


def avatar(name="openlemmy-avatar", size=1024):
    """A square profile picture (GitHub and the like): the lemming on the icon's blue,
    with room around it so a circular crop doesn't cut the ears."""
    ldefs, lbody = lemming(False)
    w = size * 0.70
    s = w / LW
    x = (size - w) / 2
    y = (size - LH * s) / 2 + size * 0.02
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">\n'
           f'<defs>{ldefs}{BLUE_BG}</defs>\n<rect width="{size}" height="{size}" fill="url(#bg)"/>\n'
           f'<g transform="translate({x:.2f} {y:.2f}) scale({s:.5f}) translate({-LX} {-LY})">{lbody}</g>\n</svg>\n')
    path = os.path.join(OUT, f"{name}.svg")
    with open(path, "w") as f:
        f.write(svg)
    return path


def mark(name, outline, width=600):
    """The lemming alone on a transparent background, for the app itself (the welcome
    screen, the search bar). `outline` gives it an edge for light backgrounds."""
    ldefs, lbody = lemming(outline)
    pad = 40   # room for the edge, the nose's shine and the shadows
    h = width * LH / LW
    s = (width - 2 * pad) / LW
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{h + 2 * pad:.0f}" '
           f'viewBox="0 0 {width} {h + 2 * pad:.0f}">\n<defs>{ldefs}</defs>\n'
           f'<g transform="translate({pad} {pad}) scale({s:.5f}) translate({-LX} {-LY})">{lbody}</g>\n</svg>\n')
    path = os.path.join(OUT, f"{name}.svg")
    with open(path, "w") as f:
        f.write(svg)
    return path


def badge(name="lemming-badge", size=120):
    """The lemming on the icon's blue in a circle, small, for the search bar. Drawn at the
    size it is shown (3x), since shrinking a big picture that far leaves jagged edges."""
    ldefs, lbody = lemming(False)
    w = size * 0.80
    s = w / LW
    x = (size - w) / 2
    y = (size - LH * s) / 2 + size * 0.03
    r = size / 2
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">\n'
           f'<defs>{ldefs}{BLUE_BG}</defs>\n<circle cx="{r}" cy="{r}" r="{r}" fill="url(#bg)"/>\n'
           f'<g transform="translate({x:.2f} {y:.2f}) scale({s:.5f}) translate({-LX} {-LY})">{lbody}</g>\n</svg>\n')
    path = os.path.join(OUT, f"{name}.svg")
    with open(path, "w") as f:
        f.write(svg)
    return path
