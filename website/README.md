# OpenLemmy website

A static page: no build step, no frameworks, no trackers, no cookies, no third-party requests.

## Put it on Vercel

1. New Project → import the repository.
2. **Root Directory:** `website`. **Framework Preset:** Other. Leave the build command empty.
3. Deploy.

To try it locally: `python3 -m http.server 8000 --bind 127.0.0.1` inside this folder, then
open http://127.0.0.1:8000.

## When the app is on the App Store

Put its link in `APP_STORE_URL` at the bottom of `index.html` (until then the button opens
the GitHub repository), and use the same address as the Marketing URL in App Store Connect.

## Files

- `lemmings/` — the changing heads, drawn by `python3 design/make_lemming.py web`
- `shots/` — two app screenshots (made-up data, see `store/screenshots`)
- `logo.svg`, `favicon.svg` — from `design/logo`
- `app-store-badge.svg` — Apple's official "Download on the App Store" badge, from
  Apple's Marketing Resources; use it unchanged, as Apple's guidelines ask

The lemming artwork is CC BY-SA 4.0 (based on the Lemmy logo by Andy Cuccaro); see
`ACKNOWLEDGEMENTS.md`.
