#!/bin/bash
set -euo pipefail
XCODE=$(python3 - <<'PY'
import glob,re
choices = []
for path in glob.glob("/Applications/Xcode*.app"):
    m = re.fullmatch(r"/Applications/Xcode_(\d+(?:\.\d+)*)\.app", path)
    if m:
        v = tuple(map(int,m.group(1).split(".")))
        if v[0] >= 26: choices.append((v,path))
if not choices: raise SystemExit("No stable Xcode 26+ installed")
print(max(choices)[1])
PY
)
sudo xcode-select -s "$XCODE/Contents/Developer"
xcodebuild -version
SDK=$(xcrun --sdk iphoneos --show-sdk-version)
echo "iOS SDK: $SDK"
[[ "${SDK%%.*}" -ge 26 ]]
