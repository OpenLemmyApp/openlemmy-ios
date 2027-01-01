# Localization

The app is in **English** (the source language) and **Turkish**. It follows the phone's language,
or the one chosen in iOS Settings → OpenLemmy → Language.

## One catalog

Every string is in `OpenLemmy/Localizable.xcstrings`.

- **App strings** are added by Xcode when the app is built in Xcode, from `Text("…")`,
  `LocalizedStringKey` and `String(localized:)`.
- **Kit strings** use `String(localized:)`, which looks them up in the *app's* bundle, so they
  live in the same catalog. Xcode cannot find them, so they are marked
  `extractionState: manual`. **Add new kit strings by hand.**
- When the catalog is edited with a script, keep Xcode's formatting:
  `json.dumps(indent=2, ensure_ascii=False)`, without re-sorting keys. Otherwise every save in
  Xcode produces a huge diff.

To list every string, for example to find untranslated ones:

```sh
xcodebuild -exportLocalizations -project OpenLemmy.xcodeproj -localizationPath build/loc -exportLanguage tr
```

To see the app in Turkish in the simulator without changing the simulator's language, launch it
with `-AppleLanguages "(tr)"`.

## Rules for strings

- **Plurals need their own words for one.** A compact count such as "12K" is text, so the
  catalog can't choose the plural from it. `Int.compactLabel(one:other:)` passes a separate key
  for one ("1 member").
- **Verbatim text** (`Text(verbatim:)`) is used for anything that is the user's own or comes
  from the server: names, addresses, bios, notes, keywords, device names. Otherwise SwiftUI
  would try to translate it, and would turn `@` addresses into email links.
- **Report reasons are sent in English** whatever the app's language, so every moderator can
  read them. Only the label on screen is translated.
- Short ages ("5m", "3h", "2d", "4mo", "1y") are localized strings too.
- Write UI text plainly and honestly. Say what a switch does *and* what it doesn't, for
  example "this phone only, not the website".

## Adding a language

1. In Xcode, open the catalog and add the language.
2. Translate every entry, including the manual kit entries.
3. Ask the maintainer for the store listing's texts if you want to translate those too.
4. Check that long words fit, especially in the tab bar, chips and buttons.
