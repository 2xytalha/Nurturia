<div align="center">

<img src="docs/brand/readme-banner.svg" width="100%" alt="Nurturia — Grow together, naturally">

**Grow together, naturally.**

A private, native iPhone plant care companion built with SwiftUI.

[![iOS](https://img.shields.io/badge/iOS-17%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/ios/)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&logoColor=white)](https://developer.apple.com/swiftui/)
[![Release](https://img.shields.io/github/v/release/2xytalha/Nurturia?color=416B50&label=release)](https://github.com/2xytalha/Nurturia/releases/latest)
[![Build](https://github.com/2xytalha/Nurturia/actions/workflows/ios-build.yml/badge.svg)](https://github.com/2xytalha/Nurturia/actions/workflows/ios-build.yml)

[**Join TestFlight**](https://testflight.apple.com/join/ZvdME6Wb) · [Changelog](CHANGELOG.md) · [Türkçe](README.tr.md)

</div>

## Overview

Nurturia brings your plants, care schedules and growth memories together in one calm, botanical workspace. Check what needs attention today, record care, and follow how your indoor garden changes over time.

**No accounts. No subscriptions. No ads. No analytics.** Garden data is stored on your device, and the core experience works offline.

| 172 plant entries | 12 language choices | 0 ads |
| :---: | :---: | :---: |
| Offline plant library | Switch inside the app | Free, no account required |

## Meet Nurturia

Discover a calmer way to care for your plants in our official introduction film, **Grow Together, Naturally**.

https://github.com/user-attachments/assets/47c1e74f-cb5e-4f60-a21d-f648a0f943aa

## Fluid Experience (1.1.1 beta candidate)

36 rotating welcome messages in all 12 language choices, localized dates, a compact attention queue, drag-to-reorder in both collection layouts, optional edge-swipe navigation and refined native animations. Includes the Experience Update’s photo journal, four-section plant detail, widgets and Shortcuts. TestFlight availability depends on Apple processing.

## How it works

| Screen | What you can do |
| :--- | :--- |
| Today | Review soil checks and other care tasks, pinned plants and garden activity. |
| My plants | Organize by room, search, filter, pin and favorite plants. |
| Plant details | Record watering, photos, height, notes and recurring care; manage individual reminders. |
| Calendar | See upcoming and completed care by date. |
| Settings | Change language and units, manage notifications and export or restore your garden. |

Nurturia reminds you to **check the soil**, not to water automatically. Adjust schedules to the plant and its environment; adaptive intervals use your recorded observations.

## Features

| | |
| :--- | :--- |
| **Smart plant care** <br> Adaptive soil checks, seasonal adjustments, recurring fertilizing, pruning and custom tasks. | **Organize your garden** <br> Rooms, personal tags, favorites, pins, archive, wishlist and bulk scheduling. |
| **Growth journal** <br> Photos, height measurements, watering history, measured water volumes, photo comparison and growth videos. | **Garden insights** <br> 7/30/90-day and all-time charts, per-plant reports, room distributions and shareable cards. |
| **Plant library** <br> 172 plant entries, light and humidity guidance, offline seven-symptom inspection guide and QR labels. | **Care reminders** <br> Grouped notifications, per-plant settings, vacation mode and temporary care pauses. |
| **Made for iPhone** <br> Native SwiftUI, Liquid Glass on iOS 26+, light/dark appearance, haptics, dark and tinted icon assets. | **Your data, your way** <br> JSON backups with photos, automatic local snapshots, CSV export, monthly backup reminder and unit options. |

Care guidance is educational, not a diagnosis or individually verified species-specific prescription. Icon appearance support depends on iOS and signing.

## Languages

| | | |
| :--- | :--- | :--- |
| 🇹🇷 Türkçe | 🇬🇧 English | 🇩🇪 Deutsch |
| 🇫🇷 Français | 🇪🇸 Español | 🇮🇹 Italiano |
| 🇵🇹 Português | 🇷🇺 Русский | 🇯🇵 日本語 |
| 🇰🇷 한국어 | 🇨🇳 简体中文 | 🇸🇦 العربية |

The app offers 12 language choices. English and Turkish are the primary languages; untranslated strings in other languages fall back to English.

## Public beta — now live

**Grow with us on TestFlight! 🌱**

Nurturia's public beta is now open. Join for free on your iPhone and help shape the app with your feedback.

[**Join the TestFlight beta**](https://testflight.apple.com/join/ZvdME6Wb)

## Backup and migration

**Moving from PlantCare 0.x?** Nurturia 1.x uses the new bundle identifier `com.talhaates.nurturia`, so it installs separately from the older app.

1. Export a JSON backup from the old app to Files or iCloud Drive.
2. Install Nurturia 1.0.2 or newer and open its backup screen.
3. Select the JSON file. A valid real-plant backup is imported automatically into an empty garden. For a nonempty garden, choose how to restore: add new plants, restore matching records too, or confirm full replacement.
4. Verify plants, care history and photos before uninstalling the older app.

Backups include garden records and photos, not every app preference. The JSON is unencrypted (100 MB limit); store it privately. CSV is for spreadsheets, not restoration. Earlier synthetic test records are excluded by default and can be explicitly included as ordinary plants.

Manual Files/iCloud Drive export is **not automatic cloud synchronization**.

## Build from source

On macOS with Xcode 26:

```bash
git clone https://github.com/2xytalha/Nurturia.git
cd Nurturia
open PlantCare.xcodeproj
```

Choose a signing team and provisioning configuration in Xcode for device installation. The internal project and scheme retain the historical PlantCare name.

To run model tests:

```bash
swiftc PlantCare/Models.swift Tests/CoreTests.swift -o /tmp/nurturia-tests
/tmp/nurturia-tests
```

The [GitHub Actions workflow](.github/workflows/ios-build.yml) runs core tests, checks brand/privacy resources, builds against the iOS 26 SDK and packages a verified ARM64 unsigned IPA. Passing automated tests does not replace real-device testing.

## Privacy

Garden records, photos and settings remain local. No app backend, advertising or analytics service is used. External files and links are governed by their destination and system settings. You control exports and sharing.

See the [privacy policy](PRIVACY.md), [user guide](docs/USER-GUIDE.md), [care sources](docs/CARE-SOURCES.md) and [brand identity](docs/brand/README.md).

## Feedback

Open an [issue](https://github.com/2xytalha/Nurturia/issues) with your iOS version, app version and reproduction steps. Never attach private plant photos, backup files or signing credentials to a public issue.

## Developer

**Talha Ateş**

[GitHub](https://github.com/2xytalha) · [Website](https://talhaates.qd.je)

---

<div align="center">Made for iPhone. A little care, every day. 🌿</div>
