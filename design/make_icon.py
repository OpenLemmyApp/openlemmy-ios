#!/usr/bin/env python3
"""Builds design/AppIcon.icon (an Icon Composer document) from the Lemmy logo.

Lemmy logo by Andy Cuccaro, CC BY-SA 4.0 (https://github.com/LemmyNet/lemmy).
Changed for OpenLemmy: split into layers, outlines removed, recoloured.
The layers and the icon made from them are CC BY-SA 4.0 too.
"""
import json, os, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "OpenLemmy", "Resources", "AppIcon.icon")

# Paths from the original logo (lemmy.svg), in its own coordinates.
EARS = ("m 716.85595,362.96478 c 15.29075,-21.36763 35.36198,-41.10921 56.50979,-53.31749 66.66377,-38.48393 137.02617,-33.22172 170.08018,22.43043 33.09493,55.72093 14.98656,117.48866 -47.64399,159.85496 -31.95554,19.26819 -62.93318,30.92309 -97.22892,35.54473 "
        "M 307.14407,362.96478 C 291.85332,341.59715 271.78209,321.85557 250.63429,309.64729 183.97051,271.16336 113.60811,276.42557 80.554051,332.07772 47.459131,387.79865 65.56752,449.56638 128.19809,491.93268 c 31.95554,19.26819 62.93319,30.92309 97.22893,35.54473")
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

layers = {
    "ears.svg": svg(shape(EARS, "#FFFFFF")),
    "head.svg": svg(shape(HEAD, "#FFFFFF")),
    "whiskers.svg": svg(f'    <path d="{WHISKERS}" fill="none" stroke="#FFFFFF" stroke-width="32" stroke-linecap="round"/>'),
    "eyes.svg": svg(shape(EYES, "#FFFFFF", 0)),
    "nose.svg": svg(shape(NOSE, "#FFFFFF")),
}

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

if os.path.exists(OUT):
    shutil.rmtree(OUT)
os.makedirs(os.path.join(OUT, "Assets"))
for name, text in layers.items():
    with open(os.path.join(OUT, "Assets", name), "w") as f:
        f.write(text)
with open(os.path.join(OUT, "icon.json"), "w") as f:
    json.dump(doc, f, indent=2)
print("wrote", OUT)
