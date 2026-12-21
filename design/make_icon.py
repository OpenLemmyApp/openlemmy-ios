#!/usr/bin/env python3
"""Builds the app icon (an Icon Composer document) from the Lemmy logo.

Lemmy logo by Andy Cuccaro, CC BY-SA 4.0 (https://github.com/LemmyNet/lemmy).
Changed for OpenLemmy: split into layers, outlines removed, recoloured.
The layers and the icon made from them are CC BY-SA 4.0 too.
"""
import json, os, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "OpenLemmy", "Resources", "AppIcon.icon")

# Paths from the original logo (lemmy.svg), in its own coordinates.
EAR_RIGHT = ("m 716.85595,362.96478 c 15.29075,-21.36763 35.36198,-41.10921 56.50979,-53.31749 66.66377,-38.48393 137.02617,-33.22172 170.08018,22.43043 33.09493,55.72093 14.98656,117.48866 -47.64399,159.85496 -31.95554,19.26819 -62.93318,30.92309 -97.22892,35.54473")
EAR_LEFT = ("M 307.14407,362.96478 C 291.85332,341.59715 271.78209,321.85557 250.63429,309.64729 183.97051,271.16336 113.60811,276.42557 80.554051,332.07772 47.459131,387.79865 65.56752,449.56638 128.19809,491.93268 c 31.95554,19.26819 62.93319,30.92309 97.22893,35.54473")
EARS = EAR_RIGHT + " " + EAR_LEFT
HEAD = "M 801.23205,576.8699 C 812.73478,427.06971 720.58431,321.98291 511.99999,325.38859 303.41568,328.79426 213.71393,428.0311 222.76794,576.8699 c 8.64289,142.08048 176.80223,246.40388 288.12038,246.40388 111.31815,0 279.45076,-104.5447 290.34373,-246.40388 z"
EYES = "m 610.4991,644.28932 c 0,23.11198 18.70595,41.84795 41.78091,41.84795 23.07495,0 41.7809,-18.73597 41.7809,-41.84795 0,-23.112 -18.70594,-41.84796 -41.7809,-41.84796 -23.07496,0 -41.78091,18.73596 -41.78091,41.84796 z m -280.56002,0 c 0,23.32492 18.87829,42.23352 42.16586,42.23352 23.28755,0 42.16585,-18.9086 42.16585,-42.23352 0,-23.32494 -18.87829,-42.23353 -42.16585,-42.23353 -23.28757,0 -42.16586,18.90859 -42.16586,42.23353 z"
WHISKERS = "m 339.72919,769.2467 -54.54422,72.22481 m 399.08582,-72.22481 54.54423,72.22481 M 263.68341,697.82002 175.92752,733.64353 m 579.85765,-35.82351 87.7559,35.82351"
NOSE = "m 512.00082,713.08977 c -45.86417,0 -75.13006,31.84485 -74.14159,71.10084 1.07048,42.51275 32.46865,71.10323 74.14159,71.10323 41.67296,0 74.05118,-32.99608 74.14161,-71.10323 0.0932,-39.26839 -28.27742,-71.10084 -74.14161,-71.10084 z"

# The face spans y 271…856 and x 55…969 in the original; centre it and leave room
# for the icon's rounded corners.
SCALE = 0.84
TRANSFORM = f"translate(512 512) scale({SCALE}) translate(-512 -563.5)"

def svg(body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
            f'  <g transform="{TRANSFORM}">\n{body}\n  </g>\n</svg>\n')

def shape(d, fill, stroke_width=28):
    # The original drew a 28-wide outline round each shape; the same width in the
    # fill colour keeps every shape its original size.
    return (f'    <path d="{d}" fill="{fill}" stroke="{fill}" stroke-width="{stroke_width}" '
            'stroke-linecap="round" stroke-linejoin="round"/>')

import sys

def write(out, layers, doc):
    if os.path.exists(out):
        shutil.rmtree(out)
    os.makedirs(os.path.join(out, "Assets"))
    for name, text in layers.items():
        with open(os.path.join(out, "Assets", name), "w") as f:
            f.write(text)
    with open(os.path.join(out, "icon.json"), "w") as f:
        json.dump(doc, f, indent=2)
    print("wrote", os.path.normpath(out))


def srgb(r, g, b, a=1.0):
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},{a:.5f}"

BLUE = srgb(0.0, 0.47, 1.0)        # background
BUBBLE = srgb(0.0, 0.40, 0.98)     # eyes and nose

def layer(name, fill=None, glass=True, opacity=None):
    item = {"image-name": name, "name": name.removesuffix(".svg"), "glass": glass}
    if fill:
        item["fill"] = {"solid": fill}
    if opacity is not None:
        item["opacity"] = opacity
    return item


def version1():
    layers = {
        "ears.svg": svg(shape(EARS, "#FFFFFF")),
        "head.svg": svg(shape(HEAD, "#FFFFFF")),
        "whiskers.svg": svg(f'    <path d="{WHISKERS}" fill="none" stroke="#FFFFFF" stroke-width="32" stroke-linecap="round"/>'),
        "eyes.svg": svg(shape(EYES, "#FFFFFF", 0)),
        "nose.svg": svg(shape(NOSE, "#FFFFFF")),
    }

    doc = {
        "fill": {"automatic-gradient": BLUE},
        # First group is in front.
        "groups": [
            {
                "name": "Eyes and nose",
                "layers": [layer("nose.svg", BUBBLE), layer("eyes.svg", BUBBLE)],
                "shadow": {"kind": "layer-color", "opacity": 0.6},
                "translucency": {"enabled": False, "value": 0.0},
                "specular": True,
                "lighting": "individual",
            },
            {
                "name": "Face",
                "layers": [layer("head.svg"), layer("whiskers.svg")],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.3},
                "specular": True,
            },
            {
                "name": "Ears",
                "layers": [layer("ears.svg")],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": True, "value": 0.45},
                "specular": True,
            },
        ],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    return layers, doc


# Version 2: the face has volume (lighter in the middle, shaded towards the edges and
# below), the eyes and nose are gel bubbles with a light catching on them.

def radial(gid, cx, cy, r, fx, fy, stops):
    s = "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops)
    return (f'<radialGradient id="{gid}" gradientUnits="userSpaceOnUse" cx="{cx}" cy="{cy}" r="{r}" '
            f'fx="{fx}" fy="{fy}">{s}</radialGradient>')

FACE_STOPS = [(0, "#FFFFFF"), (0.5, "#F6F9FE"), (0.75, "#DFE8F5"), (1, "#B8CAE2")]
GEL_STOPS = [(0, "#8CC8FF"), (0.35, "#3B8CFF"), (0.8, "#0F55E0"), (1, "#0A3BA8")]
EYE_L, EYE_R, NOSE_C = (372.1, 644.3), (652.3, 644.3), (512.0, 784.2)

def svg_defs(defs, body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
            f'  <defs>{defs}</defs>\n'
            f'  <g transform="{TRANSFORM}">\n{body}\n  </g>\n</svg>\n')

def shine(cx, cy, rx, ry, angle, opacity):
    return (f'    <ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="#FFFFFF" opacity="{opacity}" '
            f'transform="rotate({angle} {cx} {cy})"/>')

def version2(bg=BLUE, gel_stops=GEL_STOPS, wink=False, hurt=None, sleepy=False, flag=None):
    """The icon in use. `bg` and `gel_stops` recolour it; `wink` closes one eye,
    `hurt` adds plasters and a swollen eye: "wrap" bends the ear plaster over onto the
    face, "ear" keeps it on the ear. `sleepy` half-closes both eyes. `flag` is a
    full-size picture drawn behind the lemming, as (svg, glass)."""
    ears = svg_defs(
        radial("earL", 175, 400, 175, 200, 350, FACE_STOPS) + radial("earR", 849, 400, 175, 824, 350, FACE_STOPS),
        shape(EAR_LEFT, "url(#earL)") + "\n"
        + shape(EAR_RIGHT, "url(#earR)"))
    head = svg_defs(
        radial("head", 512, 520, 345, 500, 420, FACE_STOPS),
        f'    <path d="{HEAD}" fill="url(#head)" stroke="url(#head)" stroke-width="28" stroke-linejoin="round"/>')
    whiskers = svg_defs("", f'    <path d="{WHISKERS}" fill="none" stroke="#FFFFFF" stroke-width="32" stroke-linecap="round"/>')
    gel = (radial("eyeL", *EYE_L, 46, EYE_L[0] - 14, EYE_L[1] - 18, gel_stops)
           + radial("eyeR", *EYE_R, 46, EYE_R[0] - 14, EYE_R[1] - 18, gel_stops)
           + radial("nose", *NOSE_C, 84, NOSE_C[0] - 22, NOSE_C[1] - 30, gel_stops))
    if wink:
        # The right eye closed: a gel arc curving down, like a happy closed eye.
        x, y = EYE_R
        right_eye = (f'    <path d="M {x - 52} {y - 10} Q {x} {y + 48} {x + 52} {y - 10}" fill="none" '
                     'stroke="url(#eyeR)" stroke-width="34" stroke-linecap="round"/>')
    else:
        right_eye = f'    <circle cx="{EYE_R[0]}" cy="{EYE_R[1]}" r="43" fill="url(#eyeR)"/>'
    eyes = svg_defs(gel,
        f'    <circle cx="{EYE_L[0]}" cy="{EYE_L[1]}" r="43" fill="url(#eyeL)"/>\n' + right_eye)
    nose = svg_defs(gel, f'    <path d="{NOSE}" fill="url(#nose)" stroke="url(#nose)" stroke-width="28" stroke-linejoin="round"/>')
    shine_list = [
        shine(EYE_L[0] - 14, EYE_L[1] - 17, 14, 9, -35, 0.95),
        shine(EYE_L[0] + 16, EYE_L[1] + 20, 6, 4, -35, 0.45),
        shine(NOSE_C[0] - 26, NOSE_C[1] - 34, 30, 15, -22, 0.9),
        shine(NOSE_C[0] + 30, NOSE_C[1] + 38, 14, 7, -22, 0.4),
    ]
    if wink:
        shine_list.append(shine(EYE_R[0] - 26, EYE_R[1] + 4, 11, 5, 30, 0.85))
    else:
        shine_list += [shine(EYE_R[0] - 14, EYE_R[1] - 17, 14, 9, -35, 0.95),
                       shine(EYE_R[0] + 16, EYE_R[1] + 20, 6, 4, -35, 0.45)]
    shines = svg_defs("", "\n".join(shine_list))
    layers = {"ears.svg": ears, "head.svg": head, "whiskers.svg": whiskers,
              "eyes.svg": eyes, "nose.svg": nose, "shine.svg": shines}
    front = [layer("shine.svg", glass=False), layer("nose.svg"), layer("eyes.svg")]
    groups = []
    ear_layers = [layer("ears.svg")]
    if hurt or sleepy:
        layers["eyelid.svg"] = eyelid([EYE_L, EYE_R] if sleepy else [EYE_R])
        front.insert(0, layer("eyelid.svg"))
    if hurt:
        layers["plasters.svg"] = plasters(wrap=hurt == "wrap")
        # The ear plaster sits on the ear layer, under the face, so it follows the ear.
        layers["earplaster.svg"] = ear_plaster(hurt)
        ear_layers.insert(0, layer("earplaster.svg"))
    groups.append({
        "name": "Eyes and nose",
        "layers": front,
        "shadow": {"kind": "layer-color", "opacity": 0.7},
        "translucency": {"enabled": False, "value": 0.0},
        "specular": True,
        "lighting": "individual",
    })
    if hurt:
        groups.append({
            "name": "Plasters",
            "layers": [layer("plasters.svg")],
            "shadow": {"kind": "neutral", "opacity": 0.45},
            "translucency": {"enabled": False, "value": 0.0},
            "specular": True,
        })
    groups += [
        {
            "name": "Face",
            "layers": [layer("head.svg"), layer("whiskers.svg")],
            "shadow": {"kind": "neutral", "opacity": 0.6},
            "translucency": {"enabled": False, "value": 0.0},
            "specular": True,
        },
        {
            "name": "Ears",
            "layers": ear_layers,
            "shadow": {"kind": "neutral", "opacity": 0.5},
            "translucency": {"enabled": False, "value": 0.0},
            "specular": True,
        },
    ]
    if flag:
        layers["flag.svg"] = flag[0]
        groups.append({
            "name": "Flag",
            "layers": [layer("flag.svg", glass=flag[1])],
            "shadow": {"kind": "neutral", "opacity": 0.4 if flag[1] else 0.0},
            "translucency": {"enabled": False, "value": 0.0},
            "specular": flag[1],
        })
    doc = {
        "fill": {"automatic-gradient": bg},
        "groups": groups,
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    return layers, doc


def plaster(cx, cy, length, width, angle):
    """A sticking plaster: tan strip, darker pad in the middle, small holes."""
    x, y, h = cx - length / 2, cy - width / 2, width
    pad = length * 0.34
    holes = "".join(
        f'<circle cx="{cx + dx}" cy="{cy + dy}" r="3.2" fill="#C98F62"/>'
        for dx in (-length * 0.36, -length * 0.28, length * 0.28, length * 0.36) for dy in (-h * 0.18, h * 0.18))
    return (f'    <g transform="rotate({angle} {cx} {cy})">'
            f'<rect x="{x}" y="{y}" width="{length}" height="{h}" rx="{h / 2}" fill="url(#tape)"/>'
            f'<rect x="{cx - pad / 2}" y="{y + h * 0.16}" width="{pad}" height="{h * 0.68}" rx="8" fill="#E9B98F"/>'
            f'{holes}</g>')

TAPE = ('<linearGradient id="tape" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#FBE0C3"/><stop offset="1" stop-color="#EBC29B"/></linearGradient>')

# The head's outer edge: the path plus the 28-wide outline it is drawn with, roughly,
# by growing the path about its middle.
GROW = "translate(512 574) scale(1.048 1.056) translate(-512 -574)"
OUTSIDE_HEAD = ('<clipPath id="outsideHead"><path clip-rule="evenodd" '
                f'd="M -2000 -2000 H 4000 V 4000 H -2000 Z {HEAD}" transform="{GROW}"/></clipPath>')
INSIDE_HEAD = f'<clipPath id="insideHead"><path d="{HEAD}" transform="{GROW}"/></clipPath>'

# Where the ear plaster goes: across the ear and over the edge of the face, or on the ear only.
EAR_PLASTER = {"wrap": (815, 432, 210, 52, -50), "ear": (872, 382, 118, 46, -50)}

def plasters(wrap):
    parts = [
        # A cross on the forehead, left of centre.
        plaster(405, 455, 230, 62, 35),
        plaster(405, 455, 230, 62, -35),
    ]
    defs = TAPE
    if wrap:
        # The part of the ear plaster that has bent over onto the face, with a crease
        # along the face's edge.
        cx, cy, length, width, angle = EAR_PLASTER["wrap"]
        defs += INSIDE_HEAD + (f'<clipPath id="strip"><rect x="{cx - length / 2}" y="{cy - width / 2}" '
                               f'width="{length}" height="{width}" rx="{width / 2}" '
                               f'transform="rotate({angle} {cx} {cy})"/></clipPath>')
        parts.append(f'    <g clip-path="url(#insideHead)">{plaster(*EAR_PLASTER["wrap"])}</g>')
        parts.append(f'    <g clip-path="url(#strip)"><path d="{HEAD}" transform="{GROW}" fill="none" '
                     'stroke="#C9936A" stroke-width="12" stroke-opacity="0.55"/></g>')
    return svg_defs(defs, "\n".join(parts))

def ear_plaster(kind):
    """The ear plaster, or with "wrap" only the part of it beside the face."""
    body = plaster(*EAR_PLASTER[kind])
    if kind == "wrap":
        return svg_defs(TAPE + OUTSIDE_HEAD, f'    <g clip-path="url(#outsideHead)">{body}</g>')
    return svg_defs(TAPE, body)

def eyelid(eyes):
    """Swollen or sleepy, half-closed eyes: a lid in the face's colour over the top half."""
    r = 48
    body = []
    for x, y in eyes:
        lid = (f'M {x - r} {y + 2} A {r} {r} 0 0 1 {x + r} {y + 2} '
               f'Q {x} {y + 18} {x - r} {y + 2} Z')
        body.append(f'    <path d="{lid}" fill="url(#lid)"/>')
        body.append(f'    <path d="M {x - r + 2} {y + 3} Q {x} {y + 18} {x + r - 2} {y + 3}" fill="none" '
                    'stroke="#8FA6C8" stroke-width="7" stroke-linecap="round"/>')
    return svg_defs(
        '<linearGradient id="lid" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#F7FAFE"/><stop offset="1" stop-color="#DCE6F3"/></linearGradient>',
        "\n".join(body))


# Retro screens: the original line drawing in glowing phosphor on a dark screen,
# with scanlines.

def screen(colour, glow):
    parts = [("EARS", EARS), ("HEAD", HEAD), ("NOSE", NOSE)]
    def lines(width, opacity):
        body = "\n".join(
            f'    <path d="{d}" fill="none" stroke="{colour}" stroke-width="{width}" stroke-opacity="{opacity}" '
            'stroke-linecap="round" stroke-linejoin="round"/>' for _, d in parts)
        body += (f'\n    <path d="{WHISKERS}" fill="none" stroke="{colour}" stroke-width="{width + 4}" '
                 f'stroke-opacity="{opacity}" stroke-linecap="round"/>')
        return body
    face = svg("\n".join([
        lines(90, 0.06), lines(60, 0.10), lines(40, 0.18),
        lines(26, 1.0),
        f'    <path d="{EYES}" fill="{colour}"/>',
    ]))
    scan = "".join(f'<rect x="0" y="{y}" width="1024" height="4" fill="#000000" opacity="0.28"/>'
                   for y in range(0, 1024, 10))
    scanlines = ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
                 f'{scan}</svg>\n')
    layers = {"face.svg": face, "scanlines.svg": scanlines}
    doc = {
        "fill": {"automatic-gradient": glow},
        "groups": [
            {"name": "Scanlines", "layers": [layer("scanlines.svg", glass=False)],
             "shadow": {"kind": "none", "opacity": 0.0},
             "translucency": {"enabled": False, "value": 0.0}, "specular": False},
            {"name": "Screen", "layers": [layer("face.svg", glass=False)],
             "shadow": {"kind": "layer-color", "opacity": 0.5},
             "translucency": {"enabled": False, "value": 0.0}, "specular": True},
        ],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    return layers, doc


# Pride flags, drawn over the whole canvas behind the lemming.

RAINBOW = ["#E40303", "#FF8C00", "#FFED00", "#008026", "#004DFF", "#750787"]

def canvas(body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
            f'{body}\n</svg>\n')

def stripes(colours):
    h = 1024 / len(colours)
    return "\n".join(f'  <rect x="0" y="{i * h:.2f}" width="1024" height="{h + 0.5:.2f}" fill="{c}"/>'
                     for i, c in enumerate(colours))

def progress_pride():
    """The rainbow with the chevron of white, pink, light blue, brown and black from the left."""
    chevrons = [("#000000", -60), ("#784F17", -130), ("#5BCEFA", -200), ("#F5A9B8", -270), ("#FFFFFF", -340)]
    body = [stripes(RAINBOW)]
    for colour, c in chevrons:
        body.append(f'  <polygon points="-1,-1 {c},-1 {c + 513},512 {c},1025 -1,1025" fill="{colour}"/>')
    return canvas("\n".join(body)), False

def trans_flag():
    return canvas(stripes(["#5BCEFA", "#F5A9B8", "#FFFFFF", "#F5A9B8", "#5BCEFA"])), False

def rainbow_bands():
    """Two six-colour bands running straight across, above and below the lemming."""
    w = 24
    body = []
    for top in (118, 768):
        for i, colour in enumerate(RAINBOW):
            body.append(f'  <rect x="-10" y="{top + i * w}" width="1044" height="{w + 0.5}" fill="{colour}"/>')
    return canvas("\n".join(body)), True


def gel(light, mid, deep, deepest):
    return [(0, light), (0.35, mid), (0.8, deep), (1, deepest)]

# Alternate icons: name -> builder. The name is what the app passes to
# setAlternateIconName, and the .icon file is AppIcon-<name>.icon.
VARIANTS = {
    "Night": lambda: version2(srgb(0.11, 0.12, 0.16), GEL_STOPS),
    "Purple": lambda: version2(srgb(0.50, 0.25, 0.92), gel("#D8B8FF", "#A262FF", "#6C22D8", "#4A12A0")),
    "Green": lambda: version2(srgb(0.10, 0.70, 0.40), gel("#A6F5C6", "#34CF78", "#14914E", "#0B6234")),
    "Orange": lambda: version2(srgb(1.00, 0.55, 0.12), gel("#FFD6A0", "#FF9C33", "#E0680B", "#A54504")),
    "Pink": lambda: version2(srgb(1.00, 0.36, 0.60), gel("#FFC6DD", "#FF5E9C", "#D92B6F", "#9E144C")),
    "Wink": lambda: version2(wink=True),
    "Hurt": lambda: version2(hurt="wrap"),
    "Sleepy": lambda: version2(sleepy=True),
    "Rainbow": lambda: version2(srgb(0.12, 0.12, 0.15), flag=rainbow_bands()),
    "ProgressPride": lambda: version2(srgb(0.0, 0.0, 0.0), flag=progress_pride()),
    "Trans": lambda: version2(srgb(0.36, 0.81, 0.98), flag=trans_flag()),
    "Terminal": lambda: screen("#45FF8A", srgb(0.02, 0.10, 0.05)),
    "Amber": lambda: screen("#FFB23F", srgb(0.10, 0.05, 0.01)),
}

ALT_DIR = os.path.join(HERE, "..", "OpenLemmy", "Resources", "AlternateIcons")
PREVIEWS = os.path.join(HERE, "..", "OpenLemmy", "Resources", "Assets.xcassets", "IconPreviews")
ICTOOL = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"


def preview(icon, name):
    """A small picture of the icon for the app's icon picker, drawn by Icon Composer."""
    import subprocess
    folder = os.path.join(PREVIEWS, f"IconPreview-{name}.imageset")
    os.makedirs(folder, exist_ok=True)
    subprocess.run([ICTOOL, icon, "--export-image", "--output-file", os.path.join(folder, "preview.png"),
                    "--platform", "iOS", "--rendition", "Default", "--width", "180", "--height", "180",
                    "--scale", "1"], check=True, capture_output=True)
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": "preview.png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)


COVERS = os.path.join(HERE, "..", "OpenLemmy", "Resources", "Assets.xcassets", "CoverMarks")
# Groups that are background, not the lemming: left out of the cover mark.
NOT_LEMMING = {"Flag", "Scanlines"}


def cover_mark(layers, doc, name):
    """The icon's lemming alone, on nothing, for the app-switcher cover. Icon Composer
    always draws a backing, so the layers are stacked here instead (without the glass)."""
    import re, subprocess, tempfile
    parts = []
    # Icon Composer lists groups and layers front first; SVG draws back first.
    for group in reversed(doc["groups"]):
        if group["name"] in NOT_LEMMING:
            continue
        for item in reversed(group["layers"]):
            text = layers[item["image-name"]]
            prefix = item["image-name"].removesuffix(".svg") + "-"
            # Every layer is its own SVG; their gradient names would clash in one file.
            text = re.sub(r'id="([^"]+)"', lambda m: f'id="{prefix}{m.group(1)}"', text)
            text = re.sub(r'url\(#([^)]+)\)', lambda m: f'url(#{prefix}{m.group(1)})', text)
            text = re.sub(r'<\?xml[^>]*>', "", text)
            parts.append(text)
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="180" height="180" viewBox="0 0 1024 1024">\n'
           + "\n".join(parts) + "\n</svg>\n")
    work = tempfile.mkdtemp()
    path = os.path.join(work, "cover.svg")
    with open(path, "w") as f:
        f.write(svg)
    subprocess.run(["swift", os.path.join(HERE, "svg_to_png.swift"), "1", path], check=True, capture_output=True)
    folder = os.path.join(COVERS, f"CoverMark-{name}.imageset")
    os.makedirs(folder, exist_ok=True)
    shutil.copy(os.path.join(work, "cover.png"), os.path.join(folder, "cover.png"))
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": "cover.png", "idiom": "universal", "scale": "2x"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)
    shutil.rmtree(work)


def all_cover_marks():
    os.makedirs(COVERS, exist_ok=True)
    with open(os.path.join(COVERS, "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    cover_mark(*version2(), "Default")
    for name, build in VARIANTS.items():
        cover_mark(*build(), name)


if __name__ == "__main__":
    # make_icon.py            -> the icon in use and every alternate
    # make_icon.py v1 <out>   -> the first, flatter version
    # make_icon.py <Variant> <out>
    # make_icon.py covers     -> only the lemmings for the app-switcher cover
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    if which == "covers":
        all_cover_marks()
    elif which == "v1":
        write(sys.argv[2], *version1())
    elif which in VARIANTS:
        write(sys.argv[2], *VARIANTS[which]())
    else:
        write(OUT, *version2())
        os.makedirs(PREVIEWS, exist_ok=True)
        with open(os.path.join(PREVIEWS, "Contents.json"), "w") as f:
            json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
        preview(OUT, "Default")
        for name, build in VARIANTS.items():
            icon = os.path.join(ALT_DIR, f"AppIcon-{name}.icon")
            write(icon, *build())
            preview(icon, name)
        all_cover_marks()
