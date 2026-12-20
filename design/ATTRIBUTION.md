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
