#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
swift build -c "$configuration" --product Volley
bin="$(swift build -c "$configuration" --show-bin-path)"
output="${VOLLEY_OUTPUT_DIR:-$PWD/dist}"
mkdir -p "$output"
stage="$(mktemp -d "${TMPDIR:-/tmp}/volley.XXXXXXXX")"
app="$stage/Volley.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin/Volley" "$app/Contents/MacOS/Volley"
ditto --norsrc --noextattr scripts/google-sign-in "$app/Contents/Resources/google-sign-in"
ditto --norsrc --noextattr extension "$app/Contents/Resources/Volley for Gmail"
if [[ -n "${VOLLEY_GOOGLE_CLIENT:-}" ]]; then
  swift scripts/desktop-client.swift "$VOLLEY_GOOGLE_CLIENT" "$app/Contents/Resources/GoogleDesktop.json"
fi
cp scripts/Info.plist "$app/Contents/Info.plist"
if [[ "${VOLLEY_REVIEW_PROFILE:-0}" == 1 ]]; then
  [[ -n "${VOLLEY_GOOGLE_CLIENT:-}" && -n "${VOLLEY_OUTPUT_DIR:-}" ]] || exit 2
  plutil -insert VolleyReviewProfile -bool true "$app/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string app.volley.mail.review "$app/Contents/Info.plist"
fi
swift scripts/icon.swift .build/Volley.iconset
iconutil -c icns .build/Volley.iconset -o "$app/Contents/Resources/Volley.icns"
codesign --force --sign "${VOLLEY_SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$output/Volley.zip"
if [[ -f "$output/Volley.app/Contents/Resources/GoogleDesktop.json" && ! -f "$app/Contents/Resources/GoogleDesktop.json" ]]; then
  mv "$output/Volley.app/Contents/Resources/GoogleDesktop.json" "$stage/previous-client.json"
fi
ditto --norsrc --noextattr "$app" "$output/Volley.app"
# Synced folders may attach FinderInfo after delivery. The ZIP stays clean.
xattr -d com.apple.FinderInfo "$output/Volley.app" 2>/dev/null || true
ditto -x -k "$output/Volley.zip" "$stage/check"
codesign --verify --strict --verbose=2 "$stage/check/Volley.app"
ditto -c -k --norsrc --noextattr --keepParent "$app/Contents/Resources/Volley for Gmail" "$output/Volley-Gmail.zip"
echo "$output/Volley.app"
echo "$output/Volley.zip"
