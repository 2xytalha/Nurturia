#!/bin/bash
set -euo pipefail
umask 077
for name in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY APP_VERSION BUILD_NUMBER; do
  if [[ -z "${!name:-}" ]]; then echo "::error::Missing required secret or input: $name"; exit 1; fi
done
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
[[ "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]]
[[ "$ASC_ISSUER_ID" =~ ^[A-Fa-f0-9-]{36}$ ]]
[[ "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$BUILD_NUMBER" =~ ^[1-9][0-9]{0,3}$ ]]
WORK=$(mktemp -d "$RUNNER_TEMP/nurturia-auto.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
KEY="$WORK/Auth_$ASC_KEY_ID.p8"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$KEY"
unset ASC_PRIVATE_KEY
openssl pkey -in "$KEY" -noout >/dev/null
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
# Xcode may create or update signing assets. Never revoke existing certificates.
xcodebuild -project PlantCare.xcodeproj -scheme PlantCare -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -archivePath "$WORK/Nurturia.xcarchive" "${AUTH[@]}" CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$APPLE_TEAM_ID" SWIFT_ACTIVE_COMPILATION_CONDITIONS=APP_STORE MARKETING_VERSION="$APP_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" ARCHS=arm64 archive
APP="$WORK/Nurturia.xcarchive/Products/Applications/PlantCare.app"
test -f "$APP/PrivacyInfo.xcprivacy"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")" = com.talhaates.nurturia
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Info.plist")" = "$APP_VERSION"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Info.plist")" = "$BUILD_NUMBER"
python3 - "$WORK/ExportOptions.plist" <<'PY'
import os, sys, plistlib
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(method="app-store-connect", destination="upload", signingStyle="automatic", teamID=os.environ["APPLE_TEAM_ID"], manageAppVersionAndBuildNumber=False, uploadSymbols=True),f)
PY
# Automatic distribution signing and Apple's upload/validation flow.
xcodebuild -exportArchive -archivePath "$WORK/Nurturia.xcarchive" -exportPath "$WORK/export" -exportOptionsPlist "$WORK/ExportOptions.plist" "${AUTH[@]}"
echo "Xcode export/upload completed. Check Apple's processing and TestFlight in App Store Connect."
