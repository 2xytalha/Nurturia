#!/bin/bash
set -euo pipefail
umask 077
for name in APPLE_TEAM_ID APPLE_DISTRIBUTION_P12_BASE64 APPLE_DISTRIBUTION_P12_PASSWORD APPLE_APPSTORE_PROFILE_BASE64 ASC_KEY_ID ASC_ISSUER_ID ASC_PRIVATE_KEY APP_VERSION BUILD_NUMBER; do
  if [[ -z "${!name:-}" ]]; then echo "::error::Missing required input or secret: $name"; exit 1; fi
done
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
[[ "$ASC_KEY_ID" =~ ^[A-Za-z0-9]+$ ]]
[[ "$ASC_ISSUER_ID" =~ ^[A-Fa-f0-9-]{36}$ ]]
[[ "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$BUILD_NUMBER" =~ ^[1-9][0-9]{0,3}$ ]]
WORK=$(mktemp -d "$RUNNER_TEMP/nurturia-sign.XXXXXX")
KEYCHAIN="$WORK/signing.keychain-db"
PROFILE=""
PROFILE_ALT=""
KEY="$HOME/.appstoreconnect/private_keys/Auth_$ASC_KEY_ID.p8"
cleanup() {
  security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
  if [[ -n "$PROFILE" ]]; then rm -f "$PROFILE"; fi
  if [[ -n "$PROFILE_ALT" ]]; then rm -f "$PROFILE_ALT"; fi
  rm -f "$KEY"
  rm -rf "$WORK"
}
trap cleanup EXIT
# No credential output, no credential artifacts, no repository writes.
printf '%s' "$APPLE_DISTRIBUTION_P12_BASE64" | base64 -D > "$WORK/distribution.p12"
printf '%s' "$APPLE_APPSTORE_PROFILE_BASE64" | base64 -D > "$WORK/profile.mobileprovision"
security cms -D -i "$WORK/profile.mobileprovision" > "$WORK/profile.plist"
export PROFILE_PLIST="$WORK/profile.plist"
python3 - <<'PY'
import os, plistlib, datetime
p=plistlib.load(open(os.environ["PROFILE_PLIST"],"rb"))
team=os.environ["APPLE_TEAM_ID"]
assert team in p["TeamIdentifier"], "Profile team mismatch"
assert p["Entitlements"]["application-identifier"] == team+".com.talhaates.nurturia", "Profile bundle mismatch"
assert not p["Entitlements"].get("get-task-allow",False), "Development profile not accepted"
assert "ProvisionedDevices" not in p and not p.get("ProvisionsAllDevices",False), "App Store distribution profile required"
assert p["ExpirationDate"] > datetime.datetime.utcnow(), "Profile expired"
print("Provisioning profile checks passed")
PY
PROFILE_UUID=$(/usr/libexec/PlistBuddy -c 'Print UUID' "$WORK/profile.plist")
PROFILE_NAME=$(/usr/libexec/PlistBuddy -c 'Print Name' "$WORK/profile.plist")
mkdir -p "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"
PROFILE="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/$PROFILE_UUID.mobileprovision"
PROFILE_ALT="$HOME/Library/MobileDevice/Provisioning Profiles/$PROFILE_UUID.mobileprovision"
cp "$WORK/profile.mobileprovision" "$PROFILE"
cp "$WORK/profile.mobileprovision" "$PROFILE_ALT"
PASS=$(openssl rand -hex 32)
echo "::add-mask::$PASS"
security create-keychain -p "$PASS" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASS" "$KEYCHAIN"
security import "$WORK/distribution.p12" -k "$KEYCHAIN" -P "$APPLE_DISTRIBUTION_P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN"
security find-identity -v -p codesigning "$KEYCHAIN" > "$WORK/identities"
export IDENTITIES="$WORK/identities"
IDENTITY=$(python3 - <<'PY'
import os, re, hashlib, plistlib
p=plistlib.load(open(os.environ["PROFILE_PLIST"],"rb"))
certs={hashlib.sha1(c).hexdigest().upper() for c in p["DeveloperCertificates"]}
s=open(os.environ["IDENTITIES"]).read()
matches=[h for h in re.findall(r'([A-F0-9]{40})\s+"Apple Distribution:[^"]+"',s) if h in certs]
assert len(matches)==1, "Expected one Apple Distribution signing identity matching the profile"
print(matches[0])
PY
)
mkdir -p "$(dirname "$KEY")"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$KEY"
openssl pkey -in "$KEY" -noout >/dev/null
# The App Store build condition does not affect the unsigned sideload workflow.
xcodebuild -project PlantCare.xcodeproj -scheme PlantCare -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -archivePath "$WORK/Nurturia.xcarchive" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_IDENTITY="$IDENTITY" PROVISIONING_PROFILE_SPECIFIER="$PROFILE_NAME" SWIFT_ACTIVE_COMPILATION_CONDITIONS=APP_STORE MARKETING_VERSION="$APP_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" ARCHS=arm64 archive
export PROFILE_NAME
python3 - "$WORK/ExportOptions.plist" <<'PY'
import os, sys, plistlib
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(method="app-store-connect",destination="export",signingStyle="manual",teamID=os.environ["APPLE_TEAM_ID"],signingCertificate="Apple Distribution",provisioningProfiles={"com.talhaates.nurturia":os.environ["PROFILE_NAME"]},manageAppVersionAndBuildNumber=False,uploadSymbols=True),f)
PY
xcodebuild -exportArchive -archivePath "$WORK/Nurturia.xcarchive" -exportPath "$WORK/export" -exportOptionsPlist "$WORK/ExportOptions.plist"
IPA=$(find "$WORK/export" -maxdepth 1 -name '*.ipa' -type f | head -n 1)
test -n "$IPA"
unzip -q "$IPA" -d "$WORK/verify"
APP="$WORK/verify/Payload/PlantCare.app"
test -f "$APP/PrivacyInfo.xcprivacy"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")" = com.talhaates.nurturia
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Info.plist")" = "$APP_VERSION"
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Info.plist")" = "$BUILD_NUMBER"
codesign --verify --deep --strict "$APP"
xcrun altool --validate-app --type ios --file "$IPA" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
xcrun altool --upload-app --type ios --file "$IPA" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
echo "Upload request accepted. Apple processing and TestFlight availability must be checked in App Store Connect."
