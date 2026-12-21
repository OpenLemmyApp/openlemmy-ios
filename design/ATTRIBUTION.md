# Artwork attribution

The app icon (`OpenLemmy/Resources/AppIcon.icon`) is made from the Lemmy logo
by Andy Cuccaro, licensed under CC BY-SA 4.0
(https://creativecommons.org/licenses/by-sa/4.0/), from https://github.com/LemmyNet/lemmy.

Changes for OpenLemmy: split into layers (ears, head, whiskers, eyes, nose), outlines
removed, recoloured, Liquid Glass effects added in Icon Composer.

As the licence asks, the icon and its layers are shared under CC BY-SA 4.0 as well.
They are not covered by the app's GPL-3.0 licence. OpenLemmy is not made or endorsed by
the Lemmy project.

The alternate icons in `OpenLemmy/Resources/AlternateIcons` (colours, pride, wink, sleepy, bumped, terminal, amber) and their previews are made the same way and shared under the same licence.

`python3 make_icon.py` writes the icon in use, every alternate and the previews from the original paths; `make_icon.py v1 <out>` the first, flatter version, kept in `AppIcon-v1.icon`. Running it overwrites changes made in Icon Composer.

## Logos (`design/logo`)

The OpenLemmy logos (`openlemmy-horizontal-*`, `openlemmy-stacked-*`, SVG and PNG) put the
lemming from the app icon — and so from the Lemmy logo by Andy Cuccaro — beside the name.
They are licensed CC BY-SA 4.0 like the icons. Built by `design/make_logo.py`; render
PNGs with `swift design/svg_to_png.swift 2 design/logo/*.svg`.

The name is set in Inter (© The Inter Project Authors, SIL Open Font License 1.1, see
`design/fonts/OFL.txt`) and turned into outlines, so the files don't need the font.

## Lemmy menu mark (`Assets.xcassets/LemmyMark`)

The Lemmy logo by Andy Cuccaro (CC BY-SA 4.0), redrawn in one colour with thicker lines
so it sits beside SF Symbols in the side menu. CC BY-SA 4.0 as well. Built by
`design/make_menu_mark.py`; the SVG is `design/logo/lemmy-menu-mark.svg`.

## GitHub mark

`Assets.xcassets/GitHubMark` is `mark-github-24.svg` from GitHub's Octicons
(https://github.com/primer/octicons, MIT license). It links to the app's GitHub
organization, as GitHub's logo guidelines allow; GitHub and its logo are GitHub, Inc.'s.
