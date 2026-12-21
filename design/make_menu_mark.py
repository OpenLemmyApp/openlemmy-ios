#!/usr/bin/env python3
"""The Lemmy logo as a one-colour line drawing, for a menu row beside SF Symbols.

Lemmy logo by Andy Cuccaro, CC BY-SA 4.0 (https://github.com/LemmyNet/lemmy).
Changed for OpenLemmy: drawn in one colour with thicker lines so it reads at symbol size.
CC BY-SA 4.0 too.

`python3 make_menu_mark.py` writes Assets.xcassets/LemmyMark as a template vector PDF,
which takes the colour of the text beside it.
"""
import json, os, shutil, subprocess, tempfile
import make_icon as icon

HERE = os.path.dirname(os.path.abspath(__file__))
ASSET = os.path.join(HERE, "..", "OpenLemmy", "Resources", "Assets.xcassets", "LemmyMark.imageset")

LINE = 58   # the original's 28 is a hairline at 22 pt
# The ears are drawn only outside the head, as the original's white head hides them.
OUTSIDE_HEAD = (f'<clipPath id="outside"><path clip-rule="evenodd" '
                f'd="M -200 -200 H 1300 V 1300 H -200 Z {icon.HEAD}"/></clipPath>')


def svg():
    body = (f'<g clip-path="url(#outside)"><path d="{icon.EARS}" fill="none" stroke="#000" stroke-width="{LINE}" '
            'stroke-linecap="round" stroke-linejoin="round"/></g>'
            f'<path d="{icon.HEAD}" fill="none" stroke="#000" stroke-width="{LINE}" stroke-linejoin="round"/>'
            f'<path d="{icon.EYES}" fill="#000"/>'
            f'<path d="{icon.NOSE}" fill="#000"/>'
            f'<path d="{icon.WHISKERS}" fill="none" stroke="#000" stroke-width="{LINE}" stroke-linecap="round"/>')
    # The face spans x 55…969 and y 271…856; a square round it, with room for the lines.
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="1000" viewBox="12 64 1000 1000">'
            f'<defs>{OUTSIDE_HEAD}</defs>{body}</svg>')


def main():
    work = tempfile.mkdtemp()
    path = os.path.join(work, "LemmyMark.svg")
    with open(path, "w") as f:
        f.write(svg())
    subprocess.run(["swift", os.path.join(HERE, "svg_to_pdf.swift"), path], check=True)
    if os.path.exists(ASSET):
        shutil.rmtree(ASSET)
    os.makedirs(ASSET)
    shutil.copy(os.path.join(work, "LemmyMark.pdf"), os.path.join(ASSET, "LemmyMark.pdf"))
    with open(os.path.join(ASSET, "Contents.json"), "w") as f:
        json.dump({"images": [{"filename": "LemmyMark.pdf", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1},
                   "properties": {"preserves-vector-representation": True,
                                  "template-rendering-intent": "template"}}, f, indent=2)
    shutil.copy(path, os.path.join(HERE, "logo", "lemmy-menu-mark.svg"))
    shutil.rmtree(work)
    print("wrote", os.path.normpath(ASSET))


if __name__ == "__main__":
    main()
