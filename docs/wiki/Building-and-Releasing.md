# Building and releasing

## Requirements

- Xcode 26 or later. The minimum iOS is 18.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), only after changing `project.yml`. The
  generated `OpenLemmy.xcodeproj` is committed.
- Go, for the Tor bridge transports.
- Docker Desktop, only for the local test server.

## First build after cloning

```sh
scripts/tor/build-tor.sh        # Tor + OpenSSL + libevent from signed sources, ~5 minutes
scripts/tor/build-bridges.sh    # lyrebird (obfs4, Snowflake) from a signed tag, ~2 minutes
xcodegen generate               # only if project.yml changed
open OpenLemmy.xcodeproj
```

Without the two scripts, `OpenLemmyKit/Vendor/` is empty and the package does not resolve. The
xcframeworks are not in git on purpose: the repository holds the recipe (pinned versions,
checksums and signer keys), not binaries. See [[Tor]].

From the command line:

```sh
xcodebuild -project OpenLemmy.xcodeproj -scheme OpenLemmy -configuration Debug \
  -destination "id=<simulator UDID>" -derivedDataPath build/dd build
```

## `project.yml`

- Bundle id `com.openlemmy.app`, Swift 6, iOS 18. It was `me.arifcinartekin.openlemmy` until 2026-12-23, before the first
  upload; once a build is in App Store Connect it can't change any more.
- `INFOPLIST_FILE: OpenLemmy/Info.plist` holds only:
  - the App Transport Security exception for `.onion`;
  - the Photos *add-only* usage text;
  - the Face ID usage text.

  Everything else is generated.
- `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` lists the alternate icons, which must match
  `AppIconChoice`.
- **`ITSAppUsesNonExemptEncryption` is left out on purpose.** Tor and OpenSSL are built in, so
  App Store Connect has to ask about encryption for each build (`YES` is refused without a code from Apple): the answer is standard algorithms in addition to Apple's.
  France needs its own declaration. Details are in
  [docs/TOR.md](https://github.com/OpenLemmyApp/openlemmy-ios/blob/main/docs/TOR.md) and [[Maintenance]].
- The lowest OS versions are set in three places: `project.yml`, `OpenLemmyKit/Package.swift`
  and the Tor build script (`IOS_MIN`, `MACOS_MIN`). Keep them equal.

## Signing and installing on a phone

- The signing team is not in `project.yml`: pass your own with
  `DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates` to `xcodebuild`, or pick it in Xcode.
- After a profile change, do a clean build and check with `codesign --verify`: an incremental
  build may not re-sign with the new profile.
- Install on a connected phone with `xcrun devicectl device install app`.

## Design scripts (`design/`)

All artwork is generated from code, so it can be rebuilt and reviewed. Everything comes from
the Lemmy logo by Andy Cuccaro (CC BY-SA 4.0), so the artwork is CC BY-SA 4.0 too, not GPL.
See `design/ATTRIBUTION.md`.

| Script | Writes |
| --- | --- |
| `make_icon.py` | `OpenLemmy/Resources/AppIcon.icon`, every alternate icon in `Resources/AlternateIcons`, and their previews. **It overwrites changes made in Icon Composer** |
| `make_lemming.py app` / `web` / (none) | My Lemming's layers into `Assets.xcassets/Lemming`, heads for the website, or a parts sheet |
| `make_logo.py` | `design/logo/`: horizontal and stacked logos, SVG and PNG, with the text in Inter turned into outlines |
| `make_menu_mark.py` | `Assets.xcassets/LemmyMark`: the Lemmy logo as a one-colour template PDF for the side menu |
| `svg_to_pdf.swift`, `svg_to_png.swift`, `text_to_path.swift` | Helpers the scripts call |

The Inter font (SIL OFL 1.1) is in `design/fonts` and is used only for the logos.

## App Store

`store/APP_STORE.md` holds the English and Turkish texts, keywords, the privacy label (no data
collected), the age-rating answers (user-generated content with reporting and blocking) and
notes for App Review.

- **Screenshots** (`store/screenshots/iphone-6.9/`, 1320×2868): every name, post and picture
  in them is made up, served by a throwaway local mock server. No real person or account
  appears.
- App Review requirements the app meets: account deletion (5.1.1(v)); reporting, blocking and
  NSFW controls for user-generated content (1.2).

## Website

`website/` is a static page with no build step, frameworks, trackers, cookies or third-party
requests, deployed on Vercel with `website` as the root directory, at https://openlemmy.com
(`robots.txt` and `sitemap.xml` name that address). When the app is on the
App Store, put its link in `APP_STORE_URL` at the bottom of `index.html`. The page links to this
wiki. See `website/README.md`.

## Release checklist

1. Update Tor, OpenSSL, libevent, lyrebird and the built-in bridges if anything is due (see
   [[Maintenance]]).
2. `swift test`, the Tor live test, and a build on a real phone with Tor on and off.
3. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`, then run
   `xcodegen generate`.
4. Check that the translations are complete (see [[Localization]]).
5. Answer export compliance (above).
6. Archive in Xcode, upload, and fill in "What's New" from `store/APP_STORE.md`.
