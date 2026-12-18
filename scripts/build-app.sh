#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
swift build -c "$configuration" --product Volley
bin="$(swift build -c "$configuration" --show-bin-path)"
mkdir -p "$PWD/dist"
stage="$(mktemp -d "${TMPDIR:-/tmp}/volley.XXXXXXXX")"
app="$stage/Volley.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/Volley" "$app/Contents/MacOS/Volley"
ditto --norsrc --noextattr extension "$app/Contents/Resources/Volley for Gmail"
if [[ -n "${VOLLEY_GOOGLE_CLIENT:-}" ]]; then
  # Only copy a desktop client ID and optional public-client secret. Never bundle a token.
  /usr/bin/plutil -extract installed.client_id raw "$VOLLEY_GOOGLE_CLIENT" | grep -Eq '^[a-zA-Z0-9-]+\.apps\.googleusercontent\.com$'
  client="$stage/client.plist"
  /usr/bin/plutil -create xml1 "$client"
  /usr/bin/plutil -insert installed -dictionary "$client"
  /usr/bin/plutil -insert installed.client_id -string "$(/usr/bin/plutil -extract installed.client_id raw "$VOLLEY_GOOGLE_CLIENT")" "$client"
  if /usr/bin/plutil -extract installed.client_secret raw "$VOLLEY_GOOGLE_CLIENT" >/dev/null 2>&1; then
    /usr/bin/plutil -insert installed.client_secret -string "$(/usr/bin/plutil -extract installed.client_secret raw "$VOLLEY_GOOGLE_CLIENT")" "$client"
  fi
  /usr/bin/plutil -convert json -o "$app/Contents/Resources/GoogleDesktop.json" "$client"
fi
cp scripts/Info.plist "$app/Contents/Info.plist"
swift scripts/icon.swift .build/Volley.iconset
iconutil -c icns .build/Volley.iconset -o "$app/Contents/Resources/Volley.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$PWD/dist/Volley.zip"
if [[ -f "$PWD/dist/Volley.app/Contents/Resources/GoogleDesktop.json" && ! -f "$app/Contents/Resources/GoogleDesktop.json" ]]; then
  mv "$PWD/dist/Volley.app/Contents/Resources/GoogleDesktop.json" "$stage/previous-client.json"
fi
ditto --norsrc --noextattr "$app" "$PWD/dist/Volley.app"
# Synced folders may attach FinderInfo after delivery. The ZIP stays clean.
xattr -d com.apple.FinderInfo "$PWD/dist/Volley.app" 2>/dev/null || true
ditto -x -k "$PWD/dist/Volley.zip" "$stage/check"
codesign --verify --strict --verbose=2 "$stage/check/Volley.app"
ditto -c -k --norsrc --noextattr --keepParent "$app/Contents/Resources/Volley for Gmail" "$PWD/dist/Volley-Gmail.zip"
echo "$PWD/dist/Volley.app"
echo "$PWD/dist/Volley.zip"
