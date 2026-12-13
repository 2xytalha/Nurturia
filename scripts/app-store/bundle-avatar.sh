#!/bin/bash
set -euo pipefail
TMP="$RUNNER_TEMP/nurturia-avatar"
ASSET="PlantCare/Assets.xcassets/DeveloperAvatar.imageset"
if curl --fail --location --silent --show-error --max-time 20 'https://github.com/2xytalha.png?size=256' -o "$TMP" && sips -s format png -Z 256 "$TMP" --out "$TMP.png" >/dev/null; then
  mkdir -p "$ASSET"
  cp "$TMP.png" "$ASSET/Avatar.png"
  printf '%s\n' '{"images":[{"filename":"Avatar.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$ASSET/Contents.json"
  echo "Bundled public GitHub developer avatar"
else
  echo "::warning::Public GitHub avatar unavailable; offline initials fallback retained."
fi
rm -f "$TMP" "$TMP.png"
