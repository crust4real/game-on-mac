#!/bin/sh
# Installs Game on Mac on a Mac. Run this in Terminal:
#
#   curl -fsSL https://crust4real.github.io/game-on-mac/install.sh | sh
#
# It picks the build for your chip (Apple chip or Intel), downloads it from the official GitHub
# release, checks it against the published SHA-256 checksum, puts "Game on Mac" in Applications
# (or ~/Applications if you can't write to Applications), then opens it. Run it again to update.
#
# Testing switches (environment variables):
#   GAMEONMAC_SITE         portal URL that has downloads.json
#   GAMEONMAC_RELEASE      base URL of the release downloads (the version folder is added to it)
#   GAMEONMAC_INSTALL_DIR  install somewhere else
#   GAMEONMAC_NO_LAUNCH=1  don't open the app at the end

set -eu

main() {
  SITE="${GAMEONMAC_SITE:-https://crust4real.github.io/game-on-mac}"
  RELEASE="${GAMEONMAC_RELEASE:-https://github.com/crust4real/game-on-mac/releases/download}"
  APP="Game on Mac.app"

  [ "$(uname -s)" = Darwin ] || fail "this installer is for a Mac. On Windows, use the PowerShell command at $SITE"

  # 1. Which chip? sysctl gives the real answer even when Terminal runs under Rosetta 2.
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then
    FILE=GameOnMac-mac-apple-silicon.zip; CHIP="an Apple chip"
  else
    FILE=GameOnMac-mac-intel.zip; CHIP="an Intel processor"
  fi
  say "Game on Mac installer: this Mac has $CHIP."

  WORK="$(mktemp -d "${TMPDIR:-/tmp}/GameOnMac.XXXXXX")"
  trap 'rm -rf "$WORK"' EXIT

  # 2. Version and checksum.
  curl -fsSL -H 'Cache-Control: no-cache' "$SITE/downloads.json" -o "$WORK/downloads.json" \
    || fail "couldn't reach $SITE"
  VERSION="$(sed -n 's/^ *"version": *"\([0-9][0-9A-Za-z.-]*\)".*/\1/p' "$WORK/downloads.json" | head -n 1)"
  EXPECTED="$(sed -n "s/^ *\"$FILE\": *\"\([0-9a-fA-F]\{64\}\)\".*/\1/p" "$WORK/downloads.json" | head -n 1)"
  [ -n "$VERSION" ] || fail "the download list has no valid version."
  [ -n "$EXPECTED" ] || fail "the download list has no checksum for $FILE."

  # 3. Download and check it.
  say "Downloading Game on Mac $VERSION ($FILE)..."
  curl -fL --progress-bar "$RELEASE/v$VERSION/$FILE" -o "$WORK/$FILE" || fail "the download failed."
  ACTUAL="$(shasum -a 256 "$WORK/$FILE" | awk '{print $1}')"
  [ "$(lower "$ACTUAL")" = "$(lower "$EXPECTED")" ] \
    || fail "the download doesn't match the official checksum, so it was thrown away. Try again later."
  say "Checksum OK."

  ditto -x -k "$WORK/$FILE" "$WORK/unpacked"
  [ -d "$WORK/unpacked/$APP" ] || fail "the download has no $APP in it."

  # 4. Install.
  if [ -n "${GAMEONMAC_INSTALL_DIR:-}" ]; then
    DEST="$GAMEONMAC_INSTALL_DIR"
  elif [ -w /Applications ]; then
    DEST=/Applications
  else
    DEST="$HOME/Applications"
  fi
  mkdir -p "$DEST"

  if pgrep -x GameOnMac >/dev/null 2>&1; then
    say "Closing the open Game on Mac to update it..."
    pkill -x GameOnMac || true
    sleep 1
  fi
  rm -rf "$DEST/$APP"
  ditto "$WORK/unpacked/$APP" "$DEST/$APP"
  say "Installed Game on Mac $VERSION to $DEST/$APP"
  say "Open it any time from Launchpad or Spotlight. To remove it, drag it from $DEST to the Trash."

  if [ "${GAMEONMAC_NO_LAUNCH:-}" != 1 ]; then
    say "Opening Game on Mac..."
    open "$DEST/$APP"
  fi
}

say() { printf '%s\n' "$*"; }
fail() { printf "Game on Mac wasn't installed: %s\n" "$*" >&2; exit 1; }
lower() { printf '%s' "$1" | tr 'A-F' 'a-f'; }

main "$@"
