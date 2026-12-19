#!/bin/bash
# Builds the bridge transports (obfs4 and Snowflake, from the Tor Project's lyrebird) as
# OpenLemmyKit/Vendor/CPT.xcframework for iPhone, the iOS simulator and the Mac.
#
# Nothing prebuilt is downloaded:
#   - lyrebird is cloned at a pinned tag, which must point at the pinned commit and carry a
#     good signature from one of the keys in scripts/tor/keys/anti-censorship.asc
#     (fingerprints pinned below). These are the tag, keys and version Tor Browser uses
#     (tor-browser-build: projects/lyrebird/config, keyring/anti-censorship.gpg).
#   - Go modules are fetched by the go tool and must match lyrebird's own go.sum, which is
#     part of the signed tag. -mod=readonly stops the build if anything would change.
# scripts/tor/pt/openlemmy_pt.go is copied into the checkout and built there.
#
# How to update: see docs/TOR.md ("Updating the bridge transports").
#
# Usage: scripts/tor/build-bridges.sh          (from anywhere; needs Go)
set -euo pipefail

# --- Pinned version ------------------------------------------------------------------------
LYREBIRD_TAG="0.10.1"
LYREBIRD_COMMIT="0332f937b7406783ce894a9e2d300333a82b4790"
LYREBIRD_URL="https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird.git"
# Tor Project anti-censorship team: Cecylia Bocovich (cohosh), Shelikhoo.
SIGNERS="5A618CE840883942BAF1334F009DE379FD9B7B90 40BBCBED223F5EB2A03EF657D7D7A110ABC79A6C"

# Lowest OS versions; keep in step with project.yml and OpenLemmyKit/Package.swift.
IOS_MIN="18.0"
MACOS_MIN="15.0"
# -------------------------------------------------------------------------------------------

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/build/pt"
SRC="$WORK/lyrebird"
OUT="$ROOT/OpenLemmyKit/Vendor/CPT.xcframework"
mkdir -p "$WORK"

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

command -v go >/dev/null || die "Go is needed (https://go.dev/dl/ or 'brew install go')"

say "Fetching lyrebird $LYREBIRD_TAG and checking its signature"
rm -rf "$SRC"
git -c advice.detachedHead=false clone --quiet --branch "$LYREBIRD_TAG" "$LYREBIRD_URL" "$SRC"
actual="$(git -C "$SRC" rev-parse "refs/tags/$LYREBIRD_TAG^{commit}")"
[ "$actual" = "$LYREBIRD_COMMIT" ] || die "tag $LYREBIRD_TAG is commit $actual, expected $LYREBIRD_COMMIT"

GNUPGHOME="$(mktemp -d "$WORK/gnupg.XXXXXX")"
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
chmod 700 "$GNUPGHOME"
gpg --quiet --import "$ROOT/scripts/tor/keys/anti-censorship.asc" 2>/dev/null
status="$(git -C "$SRC" verify-tag --raw "$LYREBIRD_TAG" 2>&1 || true)"
if grep -qE '^\[GNUPG:\] (BADSIG|EXPKEYSIG|REVKEYSIG|ERRSIG)' <<<"$status"; then
    die "bad or unverifiable signature on tag $LYREBIRD_TAG"
fi
good=0
for primary in $(awk '$2 == "VALIDSIG" { print $12 }' <<<"$status"); do
    [ ${#primary} -eq 40 ] && grep -qw "$primary" <<<"$SIGNERS" \
        || die "tag $LYREBIRD_TAG is signed by an unexpected key '$primary'"
    good=$((good + 1))
done
[ "$good" -gt 0 ] || die "no valid signature on tag $LYREBIRD_TAG"
echo "    signature OK, commit $LYREBIRD_COMMIT"

mkdir -p "$SRC/cmd/openlemmy-pt"
cp "$ROOT/scripts/tor/pt/openlemmy_pt.go" "$SRC/cmd/openlemmy-pt/"

# One slice: name, SDK, clang target, GOOS.
build_slice() {
    local slice="$1" sdk="$2" target="$3" goos="$4"
    local dir="$WORK/$slice" sysroot clang
    sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
    clang="$(xcrun --sdk "$sdk" --find clang)"
    # Headers in a folder of their own: CTor's module map sits at the top of the include path.
    rm -rf "$dir"; mkdir -p "$dir/include/CPT"
    say "[$slice] building"
    ( cd "$SRC"
      GOOS="$goos" GOARCH=arm64 CGO_ENABLED=1 GOFLAGS=-mod=readonly \
      CC="$clang -target $target -isysroot $sysroot" \
      go build -buildmode=c-archive -trimpath \
          -ldflags "-s -w -X main.lyrebirdVersion=$LYREBIRD_TAG" \
          -o "$dir/libcpt.a" ./cmd/openlemmy-pt ) || die "build failed for $slice"
    mv "$dir/libcpt.h" "$dir/include/CPT/openlemmy_pt.h"
    cat > "$dir/include/CPT/module.modulemap" <<'MAP'
module CPT {
    header "openlemmy_pt.h"
    link framework "CoreFoundation"
    link framework "Security"
    link "resolv"
    export *
}
MAP
}

build_slice ios-arm64           iphoneos        "arm64-apple-ios$IOS_MIN"           ios
build_slice ios-arm64-simulator iphonesimulator "arm64-apple-ios$IOS_MIN-simulator" ios
build_slice macos-arm64         macosx          "arm64-apple-macos$MACOS_MIN"       darwin

say "Packing $OUT"
rm -rf "$OUT"; mkdir -p "$(dirname "$OUT")"
args=()
for s in ios-arm64 ios-arm64-simulator macos-arm64; do
    args+=(-library "$WORK/$s/libcpt.a" -headers "$WORK/$s/include")
done
xcodebuild -create-xcframework "${args[@]}" -output "$OUT" >/dev/null

# Licence texts that go into the app (Settings → About OpenLemmy → Licences). Every module
# that is linked in, plus Go's own (its runtime and standard library are in the binary).
say "Collecting licences"
LICENSES="$ROOT/OpenLemmy/Resources/Licenses/bridges.txt"
{
    echo "obfs4 and Snowflake are the Tor Project's lyrebird $LYREBIRD_TAG, built with Go."
    echo "Below are the licences of lyrebird, Go and every module linked into the app."
    print_license() { # title, folder
        local file
        file="$(find "$2" -maxdepth 1 -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' -o -iname 'LICENCE*' \) | sort | head -1)"
        [ -n "$file" ] || die "no licence file for $1"
        printf '\n\n===== %s =====\n\n' "$1"
        cat "$file"
    }
    print_license "lyrebird $LYREBIRD_TAG" "$SRC"
    # Homebrew keeps Go's LICENSE one folder above GOROOT.
    goroot="$(go env GOROOT)"
    [ -f "$goroot/LICENSE" ] || goroot="$(dirname "$goroot")"
    print_license "Go $(go version | cut -d' ' -f3)" "$goroot"
    ( cd "$SRC"
      GOOS=ios GOARCH=arm64 CGO_ENABLED=1 GOFLAGS=-mod=readonly go list -deps \
          -f '{{if .Module}}{{if not .Module.Main}}{{.Module.Path}} {{.Module.Version}} {{.Module.Dir}}{{end}}{{end}}' \
          ./cmd/openlemmy-pt | sort -u ) | while read -r path version dir; do
        print_license "$path $version" "$dir"
    done
} > "$LICENSES"
echo "    $(grep -c '^===== ' "$LICENSES") licences in $LICENSES"

cat > "$OUT/../CPT-versions.txt" <<VERS
lyrebird  $LYREBIRD_TAG  $LYREBIRD_COMMIT
go.sum    $(shasum -a 256 "$SRC/go.sum" | cut -d' ' -f1)
built     $(date -u +%Y-%m-%dT%H:%MZ) with $(go version | cut -d' ' -f3) and $(xcodebuild -version | head -1)
VERS
say "Done: $OUT"
cat "$OUT/../CPT-versions.txt"
