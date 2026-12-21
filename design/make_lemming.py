#!/usr/bin/env python3
"""My Lemming: the app icon's lemming as layered parts (fur, eyes, mouth, cheeks,
glasses, hat, background) that stack into one picture.

Run it to draw a sample sheet of the parts: design/lemming/parts-sheet.png.

Built on the Lemmy logo by Andy Cuccaro, CC BY-SA 4.0 (see make_icon.py); the parts and
the pictures made from them are CC BY-SA 4.0 too.
"""
import os, subprocess
from make_icon import EAR_LEFT, EAR_RIGHT, HEAD, WHISKERS, NOSE, EYE_L, EYE_R, NOSE_C, GEL_STOPS, radial

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "lemming")

# A little smaller than on the icon and a little lower, so hats fit above.
PLACE = "translate(512 560) scale(0.88) translate(-512 -540)"

INK = "#1E3A6B"      # mouth, brows: the gel's darkest blue, so it matches the eyes
MOUTH_IN = "#5B2333"
TONGUE = "#FF7A9A"

FUR = {
    "white":    [(0, "#FFFFFF"), (0.5, "#F6F9FE"), (0.75, "#DFE8F5"), (1, "#B8CAE2")],
    "sand":     [(0, "#FFF6E8"), (0.5, "#F7E3C4"), (0.75, "#EACB9F"), (1, "#D2A877")],
    "grey":     [(0, "#F4F5F7"), (0.5, "#DDE0E6"), (0.75, "#C3C8D1"), (1, "#9EA4B1")],
    "charcoal": [(0, "#6A707D"), (0.5, "#50545F"), (0.75, "#3C3F48"), (1, "#26282E")],
    "orange":   [(0, "#FFE6CC"), (0.5, "#FFC793"), (0.75, "#F9A15F"), (1, "#DA7A33")],
    "pink":     [(0, "#FFEFF5"), (0.5, "#FFD3E3"), (0.75, "#F8AECA"), (1, "#E384A8")],
}
GELS = {
    "blue": GEL_STOPS,
    "pink": [(0, "#FFC2D6"), (0.35, "#FF5E95"), (0.8, "#D81B5C"), (1, "#9E0F42")],
    "gold": [(0, "#FFF4B0"), (0.35, "#FFD23F"), (0.8, "#E8A70C"), (1, "#B87A00")],
    "purple": [(0, "#D8B8FF"), (0.35, "#A262FF"), (0.8, "#6C22D8"), (1, "#4A12A0")],
    "green": [(0, "#A6F5C6"), (0.35, "#34CF78"), (0.8, "#14914E"), (1, "#0B6234")],
    "orange": [(0, "#FFD6A0"), (0.35, "#FF9C33"), (0.8, "#E0680B"), (1, "#A54504")],
    "red": [(0, "#FFB3B3"), (0.35, "#FF4A4A"), (0.8, "#C81E1E"), (1, "#8A0F0F")],
    "teal": [(0, "#A8F0F5"), (0.35, "#22C3D6"), (0.8, "#0E8796"), (1, "#075A64")],
    "ice": [(0, "#FFFFFF"), (0.35, "#CFE6FF"), (0.8, "#7FB2F0"), (1, "#4F82C4")],
    "graphite": [(0, "#9AA0AD"), (0.35, "#4B505C"), (0.8, "#22252C"), (1, "#0E0F12")],
}
BACKGROUNDS = {
    "blue":   ('<linearGradient id="{p}bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2E90FF"/>'
               '<stop offset="1" stop-color="#0060E6"/></linearGradient>', "url(#{p}bg)", ""),
    "sunset": ('<linearGradient id="{p}bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFB25B"/>'
               '<stop offset="0.55" stop-color="#FF6A6A"/><stop offset="1" stop-color="#E5408F"/></linearGradient>',
               "url(#{p}bg)", ""),
    "mint":   ('<linearGradient id="{p}bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4EDBA3"/>'
               '<stop offset="1" stop-color="#16A06A"/></linearGradient>', "url(#{p}bg)", ""),
    "night":  ("", "#1B1E28", "dots"),
    "none":   ("", "none", ""),
}


def shine(cx, cy, rx, ry, angle, opacity):
    return (f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="#FFFFFF" opacity="{opacity}" '
            f'transform="rotate({angle} {cx} {cy})"/>')


def eye_shines(x, y, big=1.0):
    return (shine(x - 14 * big, y - 17 * big, 14 * big, 9 * big, -35, 0.95)
            + shine(x + 16 * big, y + 20 * big, 6 * big, 4 * big, -35, 0.45))


def heart(x, y, s):
    return (f'M {x} {y + 34 * s} C {x - 70 * s} {y - 10 * s} {x - 52 * s} {y - 62 * s} {x} {y - 34 * s} '
            f'C {x + 52 * s} {y - 62 * s} {x + 70 * s} {y - 10 * s} {x} {y + 34 * s} Z')


def star(x, y, r):
    import math
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.45
        pts.append(f"{x + rr * math.cos(a):.1f},{y + rr * math.sin(a):.1f}")
    return "M " + " L ".join(pts) + " Z"


def eyes(kind, p, fur):
    gl, gr = f"url(#{p}eyeL)", f"url(#{p}eyeR)"
    (lx, ly), (rx, ry) = EYE_L, EYE_R
    if kind == "normal":
        return (f'<circle cx="{lx}" cy="{ly}" r="43" fill="{gl}"/><circle cx="{rx}" cy="{ry}" r="43" fill="{gr}"/>'
                + eye_shines(lx, ly) + eye_shines(rx, ry))
    if kind == "wink":
        return (f'<circle cx="{lx}" cy="{ly}" r="43" fill="{gl}"/>' + eye_shines(lx, ly)
                + f'<path d="M {rx - 52} {ry - 10} Q {rx} {ry + 48} {rx + 52} {ry - 10}" fill="none" '
                  f'stroke="{gr}" stroke-width="34" stroke-linecap="round"/>')
    if kind == "happy":
        return "".join(f'<path d="M {x - 50} {y + 16} Q {x} {y - 46} {x + 50} {y + 16}" fill="none" '
                       f'stroke="{g}" stroke-width="32" stroke-linecap="round"/>'
                       for (x, y), g in ((EYE_L, gl), (EYE_R, gr)))
    if kind == "sleepy":
        # The lids are their own layer, in the fur's colour (see `lids`).
        return (f'<circle cx="{lx}" cy="{ly}" r="43" fill="{gl}"/><circle cx="{rx}" cy="{ry}" r="43" fill="{gr}"/>'
                + eye_shines(lx, ly + 14, 0.7) + eye_shines(rx, ry + 14, 0.7))
    if kind == "closed":
        # Both eyes shut, for blinking.
        return "".join(f'<path d="M {x - 52} {y - 10} Q {x} {y + 48} {x + 52} {y - 10}" fill="none" '
                       f'stroke="{g}" stroke-width="34" stroke-linecap="round"/>'
                       for (x, y), g in ((EYE_L, gl), (EYE_R, gr)))
    if kind == "surprised":
        return (f'<circle cx="{lx}" cy="{ly}" r="55" fill="{gl}"/><circle cx="{rx}" cy="{ry}" r="55" fill="{gr}"/>'
                + eye_shines(lx, ly, 1.3) + eye_shines(rx, ry, 1.3)
                + "".join(f'<path d="M {x - 42} {y - 92} Q {x} {y - 116} {x + 42} {y - 92}" fill="none" '
                          f'stroke="{INK}" stroke-width="16" stroke-linecap="round"/>' for x, y in (EYE_L, EYE_R)))
    if kind == "angry":
        return (f'<circle cx="{lx}" cy="{ly}" r="40" fill="{gl}"/><circle cx="{rx}" cy="{ry}" r="40" fill="{gr}"/>'
                + eye_shines(lx, ly) + eye_shines(rx, ry)
                + f'<path d="M {lx - 56} {ly - 84} L {lx + 46} {ly - 52}" stroke="{INK}" stroke-width="22" stroke-linecap="round"/>'
                + f'<path d="M {rx + 56} {ry - 84} L {rx - 46} {ry - 52}" stroke="{INK}" stroke-width="22" stroke-linecap="round"/>')
    if kind == "hearts":
        return "".join(f'<path d="{heart(x, y, 1.15)}" fill="url(#{p}heart)"/>' + shine(x - 26, y - 24, 12, 7, -35, 0.9)
                       for x, y in (EYE_L, EYE_R))
    if kind == "stars":
        return "".join(f'<path d="{star(x, y, 62)}" fill="url(#{p}star)" stroke="url(#{p}star)" stroke-width="10" '
                       f'stroke-linejoin="round"/>' + shine(x - 14, y - 18, 10, 6, -35, 0.9)
                       for x, y in (EYE_L, EYE_R))
    raise ValueError(kind)


# With a mouth the nose is smaller and higher, leaving room under it.
SMALL_NOSE = "translate(512 708) scale(0.62) translate(-512 -784.2)"
MOUTH_Y = 764
# Mouths are drawn a little larger than their paths, about their middle.
MOUTH_SCALE = 1.22


def nose(mouth, p):
    t = "" if mouth == "classic" else f' transform="{SMALL_NOSE}"'
    return (f'<g{t}><path d="{NOSE}" fill="url(#{p}nose)" stroke="url(#{p}nose)" stroke-width="28" stroke-linejoin="round"/>'
            + shine(NOSE_C[0] - 26, NOSE_C[1] - 34, 30, 15, -22, 0.9)
            + shine(NOSE_C[0] + 30, NOSE_C[1] + 38, 14, 7, -22, 0.4) + '</g>')


def mouth(kind):
    y = MOUTH_Y
    line = f'fill="none" stroke="{INK}" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"'
    if kind == "classic":
        return ""
    if kind == "smile":
        return f'<path d="M 470 {y - 2} Q 512 {y + 30} 554 {y - 2}" {line}/>'
    if kind == "cat":
        return f'<path d="M 462 {y - 4} Q 487 {y + 24} 512 {y + 2} Q 537 {y + 24} 562 {y - 4}" {line}/>'
    if kind == "grin":
        return (f'<path d="M 458 {y - 6} Q 512 {y + 2} 566 {y - 6} Q 558 {y + 50} 512 {y + 52} Q 466 {y + 50} 458 {y - 6} Z" '
                f'fill="{MOUTH_IN}" stroke="{INK}" stroke-width="8" stroke-linejoin="round"/>'
                f'<ellipse cx="512" cy="{y + 38}" rx="28" ry="13" fill="{TONGUE}"/>'
                f'<rect x="482" y="{y - 4}" width="60" height="14" rx="5" fill="#FFFFFF"/>')
    if kind == "tongue":
        return (f'<path d="M 488 {y + 8} q 0 46 24 46 q 24 0 24 -46 z" fill="{TONGUE}" stroke="{INK}" stroke-width="8" stroke-linejoin="round"/>'
                f'<path d="M 512 {y + 16} v 20" stroke="#E0557A" stroke-width="6" stroke-linecap="round"/>'
                f'<path d="M 466 {y - 2} Q 512 {y + 26} 558 {y - 2}" {line}/>')
    if kind == "o":
        return f'<ellipse cx="512" cy="{y + 14}" rx="19" ry="23" fill="{MOUTH_IN}" stroke="{INK}" stroke-width="8"/>'
    if kind == "flat":
        return f'<path d="M 482 {y + 10} L 542 {y + 10}" {line}/>'
    raise ValueError(kind)


def cheeks(kind):
    if kind == "blush":
        return "".join(f'<ellipse cx="{x}" cy="718" rx="44" ry="24" fill="#FF7FA3" opacity="0.45"/>' for x in (300, 724))
    if kind == "freckles":
        dots = [(-22, -8), (0, 6), (22, -6), (-10, 18), (14, 20)]
        return "".join(f'<circle cx="{x + dx}" cy="{712 + dy}" r="6.5" fill="#B9825A" opacity="0.75"/>'
                       for x in (305, 719) for dx, dy in dots)
    return ""


FRAME = "#1F2430"


def glasses(kind):
    (lx, ly), (rx, ry) = EYE_L, EYE_R
    arms = (f'<path d="M {lx - 70} {ly - 8} L {lx - 140} {ly - 30}" stroke="{FRAME}" stroke-width="12" stroke-linecap="round"/>'
            f'<path d="M {rx + 70} {ry - 8} L {rx + 140} {ry - 30}" stroke="{FRAME}" stroke-width="12" stroke-linecap="round"/>')
    if kind == "round":
        return (arms + "".join(f'<circle cx="{x}" cy="{y}" r="72" fill="#FFFFFF" fill-opacity="0.08" stroke="{FRAME}" stroke-width="13"/>'
                               for x, y in (EYE_L, EYE_R))
                + f'<path d="M {lx + 70} {ly - 6} Q 512 {ly - 40} {rx - 70} {ry - 6}" fill="none" stroke="{FRAME}" stroke-width="12" stroke-linecap="round"/>')
    if kind == "sun":
        lens = ""
        for x, y in (EYE_L, EYE_R):
            lens += (f'<path d="M {x - 88} {y - 52} H {x + 88} Q {x + 92} {y + 64} {x} {y + 66} Q {x - 92} {y + 64} {x - 88} {y - 52} Z" '
                     f'fill="#11141B" stroke="{FRAME}" stroke-width="10" stroke-linejoin="round"/>'
                     f'<path d="M {x - 56} {y - 34} L {x - 20} {y - 34} L {x - 62} {y + 22} Z" fill="#FFFFFF" opacity="0.18"/>')
        return (arms + lens + f'<path d="M {lx + 88} {ly - 44} Q 512 {ly - 62} {rx - 88} {ry - 44}" fill="none" '
                f'stroke="{FRAME}" stroke-width="14" stroke-linecap="round"/>')
    if kind == "nerd":
        return (arms + "".join(f'<rect x="{x - 78}" y="{y - 58}" width="156" height="116" rx="22" fill="#FFFFFF" fill-opacity="0.1" '
                               f'stroke="{FRAME}" stroke-width="24"/>' for x, y in (EYE_L, EYE_R))
                + f'<path d="M {lx + 78} {ly - 10} H {rx - 78}" stroke="{FRAME}" stroke-width="20"/>')
    if kind == "monocle":
        return (f'<circle cx="{rx}" cy="{ry}" r="70" fill="#FFFFFF" fill-opacity="0.1" stroke="#D4A017" stroke-width="12"/>'
                f'<path d="M {rx + 40} {ry + 58} Q {rx + 70} {ry + 160} {rx - 10} {ry + 230}" fill="none" stroke="#D4A017" '
                f'stroke-width="6" stroke-dasharray="2 12" stroke-linecap="round"/>')
    return ""


def hat(kind):
    if kind == "beanie":
        ribs = "".join(f'<path d="M {x} 448 V 498" stroke="#A92B31" stroke-width="8" stroke-linecap="round"/>' for x in range(316, 720, 32))
        return ('<path d="M 300 470 Q 296 262 512 254 Q 728 262 724 470 Z" fill="#E5484D"/>'
                '<path d="M 370 300 Q 512 250 654 300" fill="none" stroke="#FFFFFF" stroke-opacity="0.18" stroke-width="18" stroke-linecap="round"/>'
                '<rect x="288" y="438" width="448" height="70" rx="30" fill="#C2363B"/>' + ribs
                + '<circle cx="512" cy="246" r="46" fill="#FFFFFF"/><circle cx="498" cy="232" r="14" fill="#FFFFFF" opacity="0.6"/>'
                '<circle cx="530" cy="262" r="30" fill="#E8EDF5"/><circle cx="512" cy="246" r="34" fill="#FFFFFF"/>')
    if kind == "cap":
        return ('<path d="M 326 440 Q 334 278 512 272 Q 690 278 698 440 Z" fill="#2F6FED"/>'
                '<path d="M 512 274 V 440" stroke="#2559C7" stroke-width="8"/>'
                '<path d="M 640 430 Q 800 404 872 446 Q 792 482 644 462 Z" fill="#1E4FB8"/>'
                '<circle cx="512" cy="276" r="16" fill="#1E4FB8"/>'
                '<path d="M 380 330 Q 440 300 490 296" fill="none" stroke="#FFFFFF" stroke-opacity="0.25" stroke-width="14" stroke-linecap="round"/>')
    if kind == "crown":
        return ('<path d="M 372 430 L 352 266 L 436 336 L 512 236 L 588 336 L 672 266 L 652 430 Z" fill="url(#crown)" '
                'stroke="#B8860B" stroke-width="10" stroke-linejoin="round"/>'
                '<rect x="366" y="404" width="292" height="40" rx="12" fill="#E8B10C" stroke="#B8860B" stroke-width="8"/>'
                '<circle cx="512" cy="424" r="14" fill="#E5484D"/><circle cx="436" cy="424" r="11" fill="#2F6FED"/>'
                '<circle cx="588" cy="424" r="11" fill="#16A06A"/>'
                + "".join(f'<circle cx="{x}" cy="{y}" r="13" fill="#FFF4B0"/>' for x, y in ((352, 266), (512, 236), (672, 266))))
    if kind == "party":
        return ('<g transform="rotate(12 512 420)">'
                '<path d="M 430 420 L 512 150 L 594 420 Z" fill="#9B5CF6"/>'
                '<path d="M 452 348 L 572 348 L 560 308 L 464 308 Z M 476 268 L 548 268 L 536 228 L 488 228 Z" fill="#FFD23F"/>'
                '<path d="M 420 420 Q 512 446 604 420" fill="none" stroke="#7C3AED" stroke-width="16" stroke-linecap="round"/>'
                '<circle cx="512" cy="146" r="30" fill="#FF5E95"/></g>')
    if kind == "santa":
        return ('<path d="M 300 452 Q 312 254 520 244 Q 690 240 764 336 Q 806 396 800 486 L 752 480 Q 742 400 700 370 '
                'Q 712 420 724 452 Z" fill="#D62F3A"/>'
                '<path d="M 380 300 Q 470 262 560 262" fill="none" stroke="#FFFFFF" stroke-opacity="0.2" stroke-width="16" stroke-linecap="round"/>'
                '<rect x="282" y="424" width="460" height="74" rx="37" fill="#FFFFFF"/>'
                '<circle cx="782" cy="494" r="42" fill="#FFFFFF"/>')
    return ""


HAT_DEFS = ('<linearGradient id="crown" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFE36A"/>'
            '<stop offset="1" stop-color="#E8A70C"/></linearGradient>')


def lids(p):
    """Half-closed lids over both eyes, for sleepy eyes."""
    r = 48
    out = ""
    for x, y in (EYE_L, EYE_R):
        out += (f'<path d="M {x - r} {y + 4} A {r} {r} 0 0 1 {x + r} {y + 4} Q {x} {y + 20} {x - r} {y + 4} Z" '
                f'fill="url(#{p}lid)"/>'
                f'<path d="M {x - r + 2} {y + 5} Q {x} {y + 20} {x + r - 2} {y + 5}" fill="none" '
                f'stroke="{INK}" stroke-opacity="0.55" stroke-width="7" stroke-linecap="round"/>')
    return out


def background(kind, p, rounded):
    bg_def, fill, pattern = BACKGROUNDS[kind]
    rx = ' rx="180"' if rounded else ""
    body = f'<rect width="1024" height="1024"{rx} fill="{fill.format(p=p)}"/>'
    if pattern == "dots":
        body += "".join(f'<circle cx="{x}" cy="{y}" r="7" fill="#FFFFFF" opacity="0.12"/>'
                        for x in range(64, 1024, 96) for y in range(64, 1024, 96))
    return bg_def.format(p=p), body


def layers(spec, p, rounded=True):
    """The lemming's layers, back to front, as (asset name, defs, body, placed).
    `placed` bodies are in the logo's coordinates and go inside PLACE. The app draws
    the same layers from the asset catalog, by the same names (see `app_layers`)."""
    fur_name = spec.get("fur", "white")
    gel_name = spec.get("gel", "blue")
    fur, gel = FUR[fur_name], GELS[gel_name]
    eye_kind = spec.get("eyes", "normal")
    mouth_kind = spec.get("mouth", "classic")
    bg_name = spec.get("bg", "blue")
    out = []
    if bg_name != "none":
        d, b = background(bg_name, p, rounded)
        out.append((f"bg-{bg_name}", d, b, False))
    out.append((f"fur-{fur_name}",
                radial(f"{p}earL", 175, 400, 175, 200, 350, fur) + radial(f"{p}earR", 849, 400, 175, 824, 350, fur)
                + radial(f"{p}head", 512, 520, 345, 500, 420, fur),
                f'<path d="{EAR_LEFT}" fill="url(#{p}earL)" stroke="url(#{p}earL)" stroke-width="28" stroke-linecap="round" stroke-linejoin="round"/>'
                f'<path d="{EAR_RIGHT}" fill="url(#{p}earR)" stroke="url(#{p}earR)" stroke-width="28" stroke-linecap="round" stroke-linejoin="round"/>'
                f'<path d="{HEAD}" fill="url(#{p}head)" stroke="url(#{p}head)" stroke-width="28" stroke-linejoin="round"/>', True))
    # On a white lemming with nothing behind it, white whiskers would vanish.
    soft = fur_name == "white" and bg_name == "none"
    out.append(("whiskers-soft" if soft else "whiskers",
                "", f'<path d="{WHISKERS}" fill="none" stroke="{"#B8CAE2" if soft else "#FFFFFF"}" stroke-width="32" stroke-linecap="round"/>', True))
    if spec.get("cheeks"):
        out.append((f"cheeks-{spec['cheeks']}", "", cheeks(spec["cheeks"]), True))
    gel_defs = (radial(f"{p}eyeL", *EYE_L, 46, EYE_L[0] - 14, EYE_L[1] - 18, gel)
                + radial(f"{p}eyeR", *EYE_R, 46, EYE_R[0] - 14, EYE_R[1] - 18, gel))
    if eye_kind in ("hearts", "stars"):
        out.append((f"eyes-{eye_kind}",
                    radial(f"{p}heart", 512, 600, 400, 400, 560, GELS["pink"]) + radial(f"{p}star", 512, 600, 400, 400, 560, GELS["gold"]),
                    eyes(eye_kind, p, fur), True))
    else:
        out.append((f"eyes-{eye_kind}-{gel_name}", gel_defs, eyes(eye_kind, p, fur), True))
    if eye_kind == "sleepy":
        out.append((f"lids-{fur_name}",
                    f'<linearGradient id="{p}lid" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{fur[1][1]}"/>'
                    f'<stop offset="1" stop-color="{fur[2][1]}"/></linearGradient>', lids(p), True))
    if spec.get("glasses"):
        out.append((f"glasses-{spec['glasses']}", "", glasses(spec["glasses"]), True))
    size = "classic" if mouth_kind == "classic" else "small"
    out.append((f"nose-{size}-{gel_name}", radial(f"{p}nose", *NOSE_C, 84, NOSE_C[0] - 22, NOSE_C[1] - 30, gel),
                nose(mouth_kind, p), True))
    if mouth_kind != "classic":
        out.append((f"mouth-{mouth_kind}", "",
                    f'<g transform="translate(512 {MOUTH_Y + 10}) scale({MOUTH_SCALE}) translate(-512 {-(MOUTH_Y + 10)})">{mouth(mouth_kind)}</g>', True))
    if spec.get("hat"):
        out.append((f"hat-{spec['hat']}", HAT_DEFS.replace('id="crown"', f'id="{p}crown"'),
                    hat(spec["hat"]).replace("url(#crown)", f"url(#{p}crown)"), True))
    return out


def lemming(spec, p):
    """One lemming as SVG: background plus the stacked parts. `p` prefixes ids."""
    parts = []
    for name, defs, body, placed in layers(spec, p):
        g = f'<g transform="{PLACE}">{body}</g>' if placed else body
        parts.append(f'<defs>{defs}</defs>{g}' if defs else g)
    return "".join(parts)


# --- Layers for the app ------------------------------------------------------------

APP_ASSETS = os.path.join(HERE, "..", "OpenLemmy", "Resources", "Assets.xcassets", "Lemming")
EYES = ["normal", "wink", "happy", "sleepy", "surprised", "angry", "closed"]
MOUTHS = ["smile", "cat", "grin", "tongue", "o", "flat"]


def app_layers():
    """Every layer the app stacks, as a vector PDF in the asset catalog. Backgrounds are
    left out: the app paints them, with the same colours as BACKGROUNDS."""
    import json, shutil, tempfile
    wanted = {}
    def add(spec):
        for name, defs, body, placed in layers(spec, "x", rounded=False):
            wanted.setdefault(name, (defs, body, placed))
    for fur in FUR:
        add({"fur": fur, "eyes": "sleepy"})
    for gel in GELS:
        for e in EYES:
            add({"gel": gel, "eyes": e, "mouth": "classic"})
        add({"gel": gel, "mouth": "smile"})
    for e in ("hearts", "stars"):
        add({"eyes": e})
    add({"bg": "none"})
    for m in MOUTHS:
        add({"mouth": m})
    for c in ("blush", "freckles"):
        add({"cheeks": c})
    for g in ("round", "sun", "nerd", "monocle"):
        add({"glasses": g})
    for h in ("beanie", "cap", "crown", "party", "santa"):
        add({"hat": h})
    work = tempfile.mkdtemp()
    paths = []
    for name, (defs, body, placed) in wanted.items():
        # The app draws the card's backgrounds and textures itself (MyLemmingView).
        if name.startswith("bg-"):
            continue
        g = f'<g transform="{PLACE}">{body}</g>' if placed else body
        path = os.path.join(work, f"Lemming-{name}.svg")
        with open(path, "w") as f:
            f.write('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
                    f'<defs>{defs}</defs>{g}</svg>')
        paths.append(path)
    subprocess.run(["swift", os.path.join(HERE, "svg_to_pdf.swift"), *paths], check=True)
    if os.path.exists(APP_ASSETS):
        shutil.rmtree(APP_ASSETS)
    os.makedirs(APP_ASSETS)
    with open(os.path.join(APP_ASSETS, "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    for path in paths:
        name = os.path.basename(path).removesuffix(".svg")
        folder = os.path.join(APP_ASSETS, f"{name}.imageset")
        os.makedirs(folder)
        shutil.copy(path.removesuffix(".svg") + ".pdf", os.path.join(folder, f"{name}.pdf"))
        with open(os.path.join(folder, "Contents.json"), "w") as f:
            json.dump({"images": [{"filename": f"{name}.pdf", "idiom": "universal"}],
                       "info": {"author": "xcode", "version": 1},
                       "properties": {"preserves-vector-representation": True}}, f, indent=2)
    shutil.rmtree(work)
    print("wrote", len(paths), "layers to", os.path.normpath(APP_ASSETS))


# --- The sample sheet ------------------------------------------------------------

def sheet():
    tile, gap, margin = 176, 18, 40
    rows = [
        ("Kürk rengi", [({"fur": f}, n) for f, n in
                        (("white", "Beyaz"), ("sand", "Kum"), ("grey", "Gri"), ("charcoal", "Kömür"),
                         ("orange", "Turuncu"), ("pink", "Pembe"))]),
        ("Göz ve burun", [({"gel": g}, n) for g, n in
                          (("blue", "Mavi"), ("purple", "Mor"), ("green", "Yeşil"), ("teal", "Turkuaz"),
                           ("orange", "Turuncu"), ("red", "Kırmızı"), ("pink", "Pembe"), ("graphite", "Siyah"))]),
        ("Gözler", [({"eyes": e}, n) for e, n in
                    (("normal", "Normal"), ("wink", "Göz kırpan"), ("happy", "Mutlu"), ("sleepy", "Uykulu"),
                     ("surprised", "Şaşkın"), ("angry", "Kızgın"), ("hearts", "Kalpli"), ("stars", "Yıldızlı"))]),
        ("Ağız", [({"mouth": m}, n) for m, n in
                  (("classic", "Klasik (logo)"), ("smile", "Gülümseme"), ("cat", "Kedi ağzı"), ("grin", "Kahkaha"),
                   ("tongue", "Dil"), ("o", "Şaşkın"), ("flat", "Düz"))]),
        ("Yanak · Gözlük", [({"cheeks": "blush", "mouth": "smile"}, "Kızarık"), ({"cheeks": "freckles", "mouth": "smile"}, "Çilli"),
                            ({"glasses": "round"}, "Yuvarlak"), ({"glasses": "sun"}, "Güneş"),
                            ({"glasses": "nerd"}, "İnek"), ({"glasses": "monocle"}, "Monokl")]),
        ("Başlık", [({"hat": h}, n) for h, n in
                    (("beanie", "Bere"), ("cap", "Kep"), ("crown", "Taç"), ("party", "Parti"), ("santa", "Noel"))]),
        ("Arka plan", [({"bg": b}, n) for b, n in
                       (("blue", "Mavi"), ("sunset", "Gün batımı"), ("mint", "Nane"), ("night", "Gece"), ("none", "Şeffaf"))]),
    ]
    combos = [
        ({"fur": "orange", "gel": "red", "eyes": "happy", "mouth": "grin", "cheeks": "blush", "hat": "party", "bg": "sunset"}, "Parti lemming"),
        ({"fur": "charcoal", "gel": "ice", "eyes": "normal", "mouth": "smile", "glasses": "sun", "hat": "cap", "bg": "night"}, "Havalı lemming"),
        ({"fur": "white", "gel": "green", "eyes": "wink", "mouth": "tongue", "cheeks": "freckles", "hat": "beanie", "bg": "mint"}, "Kış lemming"),
        ({"fur": "sand", "gel": "purple", "eyes": "sleepy", "mouth": "o", "glasses": "monocle", "hat": "crown", "bg": "blue"}, "Asil lemming"),
    ]
    label_w = 190
    width = margin * 2 + label_w + 8 * tile + 7 * gap
    row_h = tile + 52
    big = 300
    height = margin + 70 + len(rows) * row_h + 60 + big + 70 + margin
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
           f'<rect width="{width}" height="{height}" fill="#F2F2F7"/>',
           '<style>text{font-family:-apple-system,"SF Pro Text",Helvetica,sans-serif;fill:#1C1C1E}'
           '.t{font-size:40px;font-weight:700}.r{font-size:22px;font-weight:600}.c{font-size:17px;fill:#6B6B70}</style>',
           f'<text class="t" x="{margin}" y="{margin + 40}">Lemming\'im — parça örnekleri</text>']
    y = margin + 80
    n = 0
    for title, items in rows:
        out.append(f'<text class="r" x="{margin}" y="{y + tile / 2 + 8}">{title}</text>')
        for i, (spec, name) in enumerate(items):
            x = margin + label_w + i * (tile + gap)
            if spec.get("bg") == "none":
                out.append(f'<rect x="{x}" y="{y}" width="{tile}" height="{tile}" rx="31" fill="#FFFFFF" stroke="#D1D1D6" stroke-dasharray="6 6"/>')
            out.append(f'<svg x="{x}" y="{y}" width="{tile}" height="{tile}" viewBox="0 0 1024 1024">{lemming(spec, f"t{n}")}</svg>')
            out.append(f'<text class="c" x="{x + tile / 2}" y="{y + tile + 28}" text-anchor="middle">{name}</text>')
            n += 1
        y += row_h
    y += 20
    out.append(f'<text class="r" x="{margin}" y="{y + 10}">Birlikte</text>')
    y += 30
    for i, (spec, name) in enumerate(combos):
        x = margin + i * (big + 40)
        out.append(f'<svg x="{x}" y="{y}" width="{big}" height="{big}" viewBox="0 0 1024 1024">{lemming(spec, f"t{n}")}</svg>')
        out.append(f'<text class="c" x="{x + big / 2}" y="{y + big + 30}" text-anchor="middle">{name}</text>')
        n += 1
    out.append("</svg>")
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "parts-sheet.svg")
    with open(path, "w") as f:
        f.write("\n".join(out))
    subprocess.run(["swift", os.path.join(HERE, "svg_to_png.swift"), "1", path], check=True)
    print("wrote", os.path.join(OUT, "parts-sheet.png"))


# --- Heads for the website ---------------------------------------------------------

WEB = os.path.join(HERE, "..", "website", "lemmings")
WEB_LOOKS = [
    {},
    {"fur": "orange", "gel": "blue", "eyes": "happy", "mouth": "smile", "cheeks": "blush"},
    {"fur": "charcoal", "gel": "gold", "eyes": "normal", "mouth": "cat", "glasses": "sun"},
    {"fur": "pink", "gel": "purple", "eyes": "hearts", "mouth": "grin", "cheeks": "blush"},
    {"fur": "sand", "gel": "green", "eyes": "wink", "mouth": "tongue", "hat": "cap"},
    {"fur": "grey", "gel": "teal", "eyes": "normal", "mouth": "smile", "glasses": "nerd"},
    {"fur": "white", "gel": "red", "eyes": "stars", "mouth": "o", "hat": "party"},
    {"fur": "orange", "gel": "graphite", "eyes": "sleepy", "mouth": "flat", "hat": "beanie"},
    {"fur": "charcoal", "gel": "ice", "eyes": "surprised", "mouth": "o", "cheeks": "freckles"},
    {"fur": "sand", "gel": "pink", "eyes": "happy", "mouth": "cat", "hat": "crown"},
    {"fur": "white", "gel": "orange", "eyes": "angry", "mouth": "flat", "glasses": "monocle"},
    {"fur": "pink", "gel": "blue", "eyes": "closed", "mouth": "smile", "cheeks": "blush", "hat": "santa"},
]


def web_heads():
    """Heads with nothing behind them, one SVG each, for the website's changing lemming."""
    os.makedirs(WEB, exist_ok=True)
    for i, look in enumerate(WEB_LOOKS):
        spec = dict(look, bg="none")
        path = os.path.join(WEB, f"lemming-{i:02}.svg")
        with open(path, "w") as f:
            f.write('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
                    f'{lemming(spec, f"l{i}")}</svg>')
    print("wrote", len(WEB_LOOKS), "heads to", os.path.normpath(WEB))


if __name__ == "__main__":
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == "app":
        app_layers()
    elif len(sys.argv) > 1 and sys.argv[1] == "web":
        web_heads()
    else:
        sheet()
