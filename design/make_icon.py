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

def version2():
    ears = svg_defs(
        radial("earL", 175, 400, 175, 200, 350, FACE_STOPS) + radial("earR", 849, 400, 175, 824, 350, FACE_STOPS),
        shape(EAR_LEFT, "url(#earL)") + "\n"
        + shape(EAR_RIGHT, "url(#earR)"))
    head = svg_defs(
        radial("head", 512, 520, 345, 500, 420, FACE_STOPS),
        f'    <path d="{HEAD}" fill="url(#head)" stroke="url(#head)" stroke-width="28" stroke-linejoin="round"/>')
    whiskers = svg_defs("", f'    <path d="{WHISKERS}" fill="none" stroke="#FFFFFF" stroke-width="32" stroke-linecap="round"/>')
    gel = (radial("eyeL", *EYE_L, 46, EYE_L[0] - 14, EYE_L[1] - 18, GEL_STOPS)
           + radial("eyeR", *EYE_R, 46, EYE_R[0] - 14, EYE_R[1] - 18, GEL_STOPS)
           + radial("nose", *NOSE_C, 84, NOSE_C[0] - 22, NOSE_C[1] - 30, GEL_STOPS))
    eyes = svg_defs(gel,
        f'    <circle cx="{EYE_L[0]}" cy="{EYE_L[1]}" r="43" fill="url(#eyeL)"/>\n'
        f'    <circle cx="{EYE_R[0]}" cy="{EYE_R[1]}" r="43" fill="url(#eyeR)"/>')
    nose = svg_defs(gel, f'    <path d="{NOSE}" fill="url(#nose)" stroke="url(#nose)" stroke-width="28" stroke-linejoin="round"/>')
    shines = svg_defs("", "\n".join([
        shine(EYE_L[0] - 14, EYE_L[1] - 17, 14, 9, -35, 0.95),
        shine(EYE_R[0] - 14, EYE_R[1] - 17, 14, 9, -35, 0.95),
        shine(EYE_L[0] + 16, EYE_L[1] + 20, 6, 4, -35, 0.45),
        shine(EYE_R[0] + 16, EYE_R[1] + 20, 6, 4, -35, 0.45),
        shine(NOSE_C[0] - 26, NOSE_C[1] - 34, 30, 15, -22, 0.9),
        shine(NOSE_C[0] + 30, NOSE_C[1] + 38, 14, 7, -22, 0.4),
    ]))
    layers = {"ears.svg": ears, "head.svg": head, "whiskers.svg": whiskers,
              "eyes.svg": eyes, "nose.svg": nose, "shine.svg": shines}
    doc = {
        "fill": {"automatic-gradient": BLUE},
        "groups": [
            {
                "name": "Eyes and nose",
                "layers": [layer("shine.svg", glass=False), layer("nose.svg"), layer("eyes.svg")],
                "shadow": {"kind": "layer-color", "opacity": 0.7},
                "translucency": {"enabled": False, "value": 0.0},
                "specular": True,
                "lighting": "individual",
            },
            {
                "name": "Face",
                "layers": [layer("head.svg"), layer("whiskers.svg")],
                "shadow": {"kind": "neutral", "opacity": 0.6},
                "translucency": {"enabled": False, "value": 0.0},
                "specular": True,
            },
            {
                "name": "Ears",
                "layers": [layer("ears.svg")],
                "shadow": {"kind": "neutral", "opacity": 0.5},
                "translucency": {"enabled": False, "value": 0.0},
                "specular": True,
            },
        ],
        "supported-platforms": {"circles": ["watchOS"], "squares": "shared"},
    }
    return layers, doc


if __name__ == "__main__":
    # make_icon.py [v1|v2] [output.icon]
    which = sys.argv[1] if len(sys.argv) > 1 else "v2"
    out = sys.argv[2] if len(sys.argv) > 2 else OUT
    write(out, *(version1() if which == "v1" else version2()))
