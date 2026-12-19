#!/bin/bash
# Builds Tor (with OpenSSL and libevent) from the projects' own signed source releases and
# packs it as OpenLemmyKit/Vendor/CTor.xcframework for iPhone, the iOS simulator and the Mac
# (the Mac slice lets `swift test` build the kit).
#
# Nothing prebuilt is downloaded. Every source archive must match both:
#   - the SHA-256 pinned below, and
#   - a signature made by one of the keys in scripts/tor/keys/ (fingerprints pinned below).
# If either check fails the script stops before compiling anything.
#
# How to update a version: see docs/TOR.md ("Updating Tor").
#
# Usage: scripts/tor/build-tor.sh          (from anywhere)
set -euo pipefail

# --- Pinned versions -----------------------------------------------------------------------
TOR_VERSION="0.4.9.18"
TOR_SHA256="d40321e3b9fadd8783e2c9d1606586592f2c65184b1c6e81d1fbe3fd586cdc59"
LIBEVENT_VERSION="2.1.13-stable"
LIBEVENT_SHA256="f7e9383b8c0baa81b687e5b5eecc01beefaf1b19b64151d95ed61647fe7a315c"
OPENSSL_VERSION="3.5.10"   # 3.5 is OpenSSL's long-term-support line (until April 2030).
OPENSSL_SHA256="809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"

# Primary key fingerprints allowed to sign each project. Checked from:
#   tor:      https://support.torproject.org/little-t-tor/verify-little-t-tor/
#   libevent: signed by Nick Mathewson (libevent maintainer, also a Tor signer)
#   OpenSSL:  https://openssl-library.org/source/
TOR_SIGNERS="2133BC600AB133E1D826D173FE43009C4607B1FB B74417EDDF22AC9F9E90F49142E86A2A11F48D36 1C1BC007A9F607AA8152C040BEA7B180B1491921"
LIBEVENT_SIGNERS="2133BC600AB133E1D826D173FE43009C4607B1FB"
OPENSSL_SIGNERS="B146647E45A7B33947AB226B2A2C87D161692D40"

# Lowest OS versions; keep in step with project.yml and OpenLemmyKit/Package.swift.
IOS_MIN="18.0"
MACOS_MIN="15.0"
# -------------------------------------------------------------------------------------------

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/build/tor"
SRC="$WORK/src"
OUT="$ROOT/OpenLemmyKit/Vendor/CTor.xcframework"
JOBS="$(sysctl -n hw.logicalcpu)"
mkdir -p "$SRC"

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# --- Download and verify -------------------------------------------------------------------
GNUPGHOME="$(mktemp -d "$WORK/gnupg.XXXXXX")"
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
chmod 700 "$GNUPGHOME"
gpg --quiet --import "$ROOT/scripts/tor/keys/tor-signers.asc" "$ROOT/scripts/tor/keys/openssl.asc" 2>/dev/null

fetch() { # url -> file in $SRC (kept between runs; always re-verified)
    local name; name="$(basename "$1")"
    if [ ! -f "$SRC/$name" ]; then
        curl --fail --location --silent --show-error --proto '=https' --tlsv1.2 \
            -o "$SRC/$name.part" "$1" || die "download failed: $1"
        mv "$SRC/$name.part" "$SRC/$name"
    fi
}

# signature file, signed file, allowed primary fingerprints. Every good signature must come
# from an allowed key, and there must be at least one.
verify_sig() {
    local status good=0
    status="$(gpg --status-fd 1 --verify "$1" "$2" 2>/dev/null || true)"
    if grep -qE '^\[GNUPG:\] (BADSIG|EXPKEYSIG|REVKEYSIG)' <<<"$status"; then
        die "bad signature on $(basename "$2")"
    fi
    # "[GNUPG:] VALIDSIG <key> <date> <time> <expires> <ver> <0> <algo> <hash> <class> <primary>"
    local primary
    for primary in $(awk '$2 == "VALIDSIG" { print $12 }' <<<"$status"); do
        [ ${#primary} -eq 40 ] && grep -qw "$primary" <<<"$3" \
            || die "$(basename "$2") is signed by an unexpected key '$primary'"
        good=$((good + 1))
    done
    [ "$good" -gt 0 ] || die "no valid signature on $(basename "$2")"
    echo "    signature OK ($good) for $(basename "$2")"
}

verify_sha() { # file, expected sha256
    local actual; actual="$(shasum -a 256 "$1" | cut -d' ' -f1)"
    [ "$actual" = "$2" ] || die "$(basename "$1"): SHA-256 is $actual, expected $2"
    echo "    SHA-256 OK for $(basename "$1")"
}

say "Downloading and verifying sources"
T="tor-$TOR_VERSION.tar.gz"
fetch "https://dist.torproject.org/$T"
fetch "https://dist.torproject.org/$T.sha256sum"
fetch "https://dist.torproject.org/$T.sha256sum.asc"
verify_sig "$SRC/$T.sha256sum.asc" "$SRC/$T.sha256sum" "$TOR_SIGNERS"
grep -q "^$TOR_SHA256 " "$SRC/$T.sha256sum" || die "signed tor checksum file does not list the pinned SHA-256"
verify_sha "$SRC/$T" "$TOR_SHA256"

L="libevent-$LIBEVENT_VERSION.tar.gz"
fetch "https://github.com/libevent/libevent/releases/download/release-$LIBEVENT_VERSION/$L"
fetch "https://github.com/libevent/libevent/releases/download/release-$LIBEVENT_VERSION/$L.asc"
verify_sig "$SRC/$L.asc" "$SRC/$L" "$LIBEVENT_SIGNERS"
verify_sha "$SRC/$L" "$LIBEVENT_SHA256"

O="openssl-$OPENSSL_VERSION.tar.gz"
fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/$O"
fetch "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VERSION/$O.asc"
verify_sig "$SRC/$O.asc" "$SRC/$O" "$OPENSSL_SIGNERS"
verify_sha "$SRC/$O" "$OPENSSL_SHA256"

# --- Build ---------------------------------------------------------------------------------
# One slice: name, SDK, clang target, OpenSSL Configure target.
build_slice() {
    local slice="$1" sdk="$2" target="$3" ossl_target="$4"
    local dir="$WORK/$slice" prefix="$WORK/$slice/prefix"
    local sysroot cc
    sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
    cc="$(xcrun --sdk "$sdk" --find clang) -target $target -isysroot $sysroot"
    rm -rf "$dir"; mkdir -p "$dir" "$prefix"
    local log="$dir/build.log"

    say "[$slice] OpenSSL $OPENSSL_VERSION"
    tar xzf "$SRC/$O" -C "$dir"
    ( cd "$dir/openssl-$OPENSSL_VERSION"
      ./Configure "$ossl_target" no-shared no-tests no-apps no-docs no-module no-legacy \
          no-async no-comp no-zlib no-dso no-engine no-ui-console no-quic \
          no-ssl3 no-tls1 no-tls1_1 no-dtls no-srp no-psk \
          --prefix="$prefix" --libdir=lib CC="$cc" >>"$log" 2>&1
      make -j"$JOBS" build_libs >>"$log" 2>&1
      make install_dev >>"$log" 2>&1 ) || die "OpenSSL build failed for $slice, see $log"

    say "[$slice] libevent $LIBEVENT_VERSION"
    tar xzf "$SRC/$L" -C "$dir"
    ( cd "$dir/libevent-$LIBEVENT_VERSION"
      ./configure --host=arm-apple-darwin --prefix="$prefix" \
          --disable-shared --enable-static --disable-openssl --disable-samples \
          --disable-libevent-regress --disable-debug-mode --disable-doxygen-html \
          CC="$cc" ac_cv_func_clock_gettime=no ac_cv_func_pipe2=no >>"$log" 2>&1
      make -j"$JOBS" >>"$log" 2>&1
      make install >>"$log" 2>&1 ) || die "libevent build failed for $slice, see $log"

    say "[$slice] tor $TOR_VERSION"
    tar xzf "$SRC/$T" -C "$dir"
    ( cd "$dir/tor-$TOR_VERSION"
      # Client only: no relay or directory-authority code. No compression libraries besides
      # the system zlib. The functions switched off below exist in the SDK headers but are
      # not usable (or not allowed) in iOS apps.
      ./configure --host=arm-apple-darwin --prefix="$prefix" \
          --enable-pic --disable-module-relay --disable-module-dirauth \
          --disable-unittests --disable-asciidoc --disable-manpage --disable-html-manual \
          --disable-system-torrc --disable-tool-name-check --disable-linker-hardening \
          --disable-gcc-warnings-advisory --disable-lzma --disable-zstd \
          --enable-static-openssl --with-openssl-dir="$prefix" \
          --enable-static-libevent --with-libevent-dir="$prefix" \
          CC="$cc" CPP="$cc -E" CPPFLAGS="-I$prefix/include" LDFLAGS="-L$prefix/lib -lz" \
          cross_compiling=yes \
          ac_cv_func__NSGetEnviron=no ac_cv_func_clock_gettime=no \
          ac_cv_func_getentropy=no ac_cv_func_pipe2=no >>"$log" 2>&1
      make -j"$JOBS" libtor.a >>"$log" 2>&1 ) || die "tor build failed for $slice, see $log"

    # One static library with tor, OpenSSL and libevent in it.
    mkdir -p "$dir/out/lib" "$dir/out/include"
    libtool -static -o "$dir/out/lib/libctor.a" \
        "$dir/tor-$TOR_VERSION/libtor.a" \
        "$prefix/lib/libssl.a" "$prefix/lib/libcrypto.a" \
        "$prefix/lib/libevent.a" "$prefix/lib/libevent_pthreads.a" 2>>"$log"
    cp "$dir/tor-$TOR_VERSION/src/feature/api/tor_api.h" "$dir/out/include/"
    cat > "$dir/out/include/module.modulemap" <<'EOF'
module CTor {
    header "tor_api.h"
    link "z"
    export *
}
EOF
}

build_slice ios-arm64           iphoneos        "arm64-apple-ios$IOS_MIN"           ios64-xcrun
build_slice ios-arm64-simulator iphonesimulator "arm64-apple-ios$IOS_MIN-simulator" iossimulator-arm64-xcrun
build_slice macos-arm64         macosx          "arm64-apple-macos$MACOS_MIN"       darwin64-arm64-cc

say "Packing $OUT"
rm -rf "$OUT"; mkdir -p "$(dirname "$OUT")"
args=()
for s in ios-arm64 ios-arm64-simulator macos-arm64; do
    args+=(-library "$WORK/$s/out/lib/libctor.a" -headers "$WORK/$s/out/include")
done
xcodebuild -create-xcframework "${args[@]}" -output "$OUT" >/dev/null

# Record exactly what went in, next to the framework.
cat > "$OUT/../CTor-versions.txt" <<EOF
tor       $TOR_VERSION      $TOR_SHA256
libevent  $LIBEVENT_VERSION $LIBEVENT_SHA256
openssl   $OPENSSL_VERSION  $OPENSSL_SHA256
built     $(date -u +%Y-%m-%dT%H:%MZ) with $(xcodebuild -version | head -1)
EOF
say "Done: $OUT"
cat "$OUT/../CTor-versions.txt"
