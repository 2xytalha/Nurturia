# App Store & TestFlight distribution

This pipeline is separate from the existing unsigned iPhone IPA / GitHub Releases workflow and the shared 2xytalha AltStore/SideStore catalog. The public sideload build still uses its original settings. The signed build uses the same app bundle identifier, `com.talhaates.nurturia`, and the `APP_STORE` compilation condition. Its source link opens the source tree rather than the distribution page. There is no in-app IPA updater or download/install mechanism in the inspected code. App Store updates use Apple's normal delivery.

## Phone-only setup (automatic signing)

If no Mac is available, use the workflow's default `signing: automatic` mode. It uses Xcode's automatic provisioning and App Store Connect API authentication for archive and distribution; no local .p12 or profile is required in this mode.

Set only `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY` as GitHub environment secrets. Create a **Team API Key** in App Store Connect with permissions for signing/provisioning and uploading; Admin is the practical role when distribution assets need to be created. Admin team keys are broad credentials: keep the key private, restrict the environment to main, require approval where available, and revoke the key if compromised. Developer-only upload permission may not suffice to create distribution assets.

Use `upload: true` and `signing: automatic` on main only after you are ready to upload. Xcode may create or update signing assets in your Apple account. This script does not revoke existing certificates. Apple account permissions, certificate limits, agreements or provisioning errors can prevent automatic signing; this path cannot be verified without the account credentials. If automatic signing fails, the existing manual mode below remains available.

## Manual certificate setup (alternative)

The following sections describe the original manual mode. Choose `signing: manual` when running the upload workflow if using all seven secrets.

## 1. Apple account setup (one time)

- Confirm the existing Nurturia app record uses explicit bundle ID `com.talhaates.nurturia` and your own Apple Developer team. Local notifications do not require a push notification entitlement.
- Create an **Apple Distribution** certificate with a CSR generated on a trusted computer, and export the certificate **with its matching private key** as a password-protected .p12. A .cer by itself is insufficient. Do not use a third-party sideload certificate.
- In Certificates, Identifiers & Profiles, create an App Store Connect distribution provisioning profile for this bundle ID and that certificate, download the .mobileprovision file.
- In App Store Connect → Users and Access → Integrations → App Store Connect API, request access if necessary. Create a team API key with Developer role (sufficient for build uploads), save its one-time .p8 download, Key ID and Issuer ID. Use the least privilege available. Keep a secure local copy. Never commit the private key or certificate.

Apple documentation: [CSR](https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request), [App Store profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile), [API](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api), [upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds).

## 2. GitHub Secrets

In this repository Settings → Environments, create the `app-store` environment; restrict deployments to main and configure approval where your plan supports it. Add the following environment secrets (repository Actions secrets also work, but the environment is preferable):

| Secret | Value |
| --- | --- |
| APPLE_TEAM_ID | 10-character Apple Developer team ID |
| APPLE_DISTRIBUTION_P12_BASE64 | Base64 of the password-protected .p12, one line |
| APPLE_DISTRIBUTION_P12_PASSWORD | Password used when exporting .p12 |
| APPLE_APPSTORE_PROFILE_BASE64 | Base64 of .mobileprovision, one line |
| ASC_KEY_ID | Team API Key ID |
| ASC_ISSUER_ID | Team API Issuer ID |
| ASC_PRIVATE_KEY | Entire original .p8 text, including BEGIN/END PRIVATE KEY |

For binary files on macOS or Linux: `base64 < distribution.p12 | tr -d '\n'` and `base64 < profile.mobileprovision | tr -d '\n'`. On Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes('C:\path\distribution.p12'))`. Do not use an online encoder, chat, repository file, or issue to transmit secrets. Never expose key material in logs.

## 3. Build and upload

1. Open Actions → App Store & TestFlight → Run workflow, branch main.
2. Run with upload unchecked to perform unsigned App Store preflight; no secrets required.
3. Once preflight passes, run with upload checked, version `1.0.2` (or the version of the App Store Connect record) and build number `13` (or a higher unused number). Increment build number on each new upload; this does not alter the sideload project version or published IPAs.
4. The manual job validates team/profile/certificate, archives with Apple Distribution, exports the App Store IPA, checks the signature and metadata, validates and uploads with altool and the API key. Credentials and signed IPA are not published as GitHub artifacts or Releases. The temporary keychain and files are deleted. Xcode 26+ and iOS SDK 26+ are enforced, minimum device OS remains iOS 17.
5. After Apple's processing, check TestFlight, complete export compliance if prompted, add yourself to an internal testing group and install the build. External beta testing may require Beta App Review. This workflow never submits for public App Review or releases automatically.

## 4. Review checklist (account owner)

- Public privacy URL: https://github.com/2xytalha/Nurturia/blob/main/PRIVACY.md
- Support URL: https://github.com/2xytalha/Nurturia/issues
- Pricing: Free. No in-app purchases, ads or subscriptions. Complete App Store Connect agreements and territory availability, age rating, content rights, export compliance and applicable EU trader status yourself. For export compliance verify the final build uses only exempt platform cryptography before answering the questionnaire. Do not assume a legal status.
- Privacy answers: based on the inspected app's on-device-only design and absence of analytics/advertising SDKs, "Data Not Collected" is the expected answer; confirm against the final build, including any feedback or optional services you add. User-initiated external links and exports are described in policy. Camera is optional; photo access uses the system picker. No sign-in is required. Privacy manifest includes UserDefaults CA92.1 and sandbox file timestamp C617.1. No push service.
- English and Turkish are primary. The other ten in-app languages are partial (some English fallback and dynamic strings); don't claim 12 fully translated locales. Use the generated localization audit report to prioritize missing keys. Review camera purpose strings on EN/TR devices; only advertise verified languages in marketing. 
- Provide real, unaltered app screenshots in the required iPhone display sizes, name/subtitle/description/keywords, support contact, review notes, copyright, age rating and category. Choose Manual Release after approval if desired.
- Review notes suggestion: "Nurturia is a fully free, offline plant-care app. No login is required. Add a plant manually to explore soil-check reminders, growth journal, plant library and backups. Camera and notification permissions are optional. Data remains local. There are no in-app purchases."
- Public source is available, but no standard LICENSE file was found in the inspected root. Choose an explicit open-source license before describing it as legally open-source; do not assume the code is licensed solely because it is public.
- If moving from a sideloaded build signed by a different team, export JSON first and verify its contents. Same bundle ID alone does not guarantee cross-team upgrade or data retention. Never uninstall until a usable backup is saved externally.

## 5. Test matrix

Automated preflight: Swift model tests (watering intervals, moist feedback, vacation/archival, quick action eligibility, JSON/BOM, restore planning, CSV), manifest and brand checks, localization audit, unsigned App Store device build, isolated simulator disk persistence/backup/restore harness. The harness never ships in the production binary.

Required physical iPhone TestFlight checks before review:
- Fresh install, onboarding (skip permissions), manual plant creation, library, camera denied/allowed, PhotosPicker and QR scanning.
- Enable reminders, five-second test notification in foreground/background, per-plant switch, global toggle, vacation/resume, change reminder time, actual watering resets date, stale quick actions; app closed/locked and Focus enabled. Notification delivery depends on iOS settings.
- Export a JSON backup with journal photos, restore into empty and nonempty gardens, merge, matching-ID recovery and confirmed replacement. Cancel picker, reject malformed/missing/oversized image files and verify current records survive. Verify CSV is not accepted for restore.
- Reopen after force quit, upgrade from an earlier TestFlight build with same team and bundle ID, verify photos/history, local snapshots and explicit erase confirmation. Never test destructive actions on irreplaceable data.
- English, Turkish, dark mode, Dynamic Type, VoiceOver, Arabic RTL and English fallback; verify actual support links and screenshots.
- Check airplane mode, no unintended network calls, and Apple's processed build warnings before App Review.

Apple requirements: [SDK minimum](https://developer.apple.com/support/upcoming-requirements/), [review guidelines](https://developer.apple.com/app-store/review/guidelines/), [privacy details](https://developer.apple.com/app-store/app-privacy-details/).
