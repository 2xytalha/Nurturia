## 1.1.1 — Fluid Experience

- EN: Fluid Experience: 36 rotating welcome messages in all 12 languages, explicit localized dates in the dashboard, history, charts and widgets, three visible attention tasks with expandable remaining tasks, native long-press drag-and-drop ordering in both collection layouts, optional edge-swipe navigation for main tabs and plant sections, and more responsive native motion. Existing data and backup formats are unchanged.
- TR: Fluid Experience: 12 dilde 36 dönüşümlü karşılama metni, ana ekran, geçmiş, grafik ve widget tarihlerinde seçilen dilin kullanılması, ilk üç bakım görevi ve genişletilebilir kalan görevler, liste ve kart görünümünde basılı tutarak sürükle-bırak sıralama, ana sekmeler ve bitki bölümlerinde isteğe bağlı kenardan kaydırmalı gezinme ve daha akıcı native hareketler. Mevcut veriler ve yedek formatı değişmedi.
- TestFlight candidate; unsigned preview remains separate from the stable shared source. Device verification and Apple processing are required. / TestFlight adayı; imzasız ön sürüm ortak kararlı kaynaktan ayrı tutulur. Cihaz doğrulaması ve Apple işlemesi gereklidir.

## 1.1.0 — Experience Update (preview)

- EN: A redesigned plant detail with Overview, Care, Growth and Info; full-screen photo journal, preview, retake and safe deletion; unified collection filters, editing and matching backgrounds; animated statistics; notification navigation; nine shortcuts; six widgets, Lock Screen variants and Control Center controls; expanded localization.
- TR: Genel, Bakım, Gelişim ve Bilgi bölümleriyle yeni bitki detayı; tam ekran fotoğraf günlüğü, önizleme, yeniden çekme ve güvenli silme; birleşik filtreler, düzenleme ve tutarlı arka planlar; animasyonlu istatistikler; bildirim yönlendirmeleri; dokuz kestirme; altı widget, kilit ekranı ve Denetim Merkezi kontrolleri; genişletilmiş çeviriler.
- Preview only: physical device verification required. App Group support depends on signing. Widget watering actions sync when the app next opens. Remaining legacy strings and unverified regional plant names are not fully localized (scientific-name fallback).
- No TestFlight upload or stable source update for this preview.

## 1.1.0 — Experience Update (device-test candidate)
- Experience update: reorganized plant details, compact library and statistics screens, unified plant filters, grid/list editing, photo previews and journal management, notification routing, nine Shortcuts, six home-screen widget types with lock-screen sizes and Control Center controls, and expanded plant-library translations. Physical device validation is required. Widget data requires App Groups; the other ten languages still have some English fallbacks.
- Deneyim güncellemesi: dört bölümlü bitki detayları, daha düzenli kütüphane ve istatistikler, birleşik filtreleme, kart/liste düzenleme, fotoğraf önizleme ve günlük yönetimi, bildirim yönlendirmesi, dokuz kestirme, altı ana ekran widget türü, kilit ekranı ve Denetim Merkezi kontrolleri, genişletilmiş bitki kütüphanesi çevirileri. Gerçek cihaz testi gereklidir. Widget verileri App Groups yetkisi gerektirir; diğer on dilde bazı İngilizce geri dönüşler devam eder.
- Original garden database, backup format, bundle ID and QR payload retained. No TestFlight upload until device-test approval.

## 1.0.3
- Smoother native animations and button feedback. A clearer empty garden and zero-care dashboard. Expanded five-page welcome guide. New QR label tutorial for creating, printing and scanning your own labels, with replay in Settings. Improved QR error messages, FAQ and developer profile.
- Daha akıcı native animasyonlar ve buton geri bildirimleri. Boş bahçe ve sıfır bakım durumları daha anlaşılır. Beş sayfalık karşılama rehberi. Kendi QR etiketini oluşturmayı, yazdırmayı ve taramayı öğreten, Ayarlar'dan tekrar açılabilen yeni rehber. QR hata mesajları, SSS ve geliştirici profili iyileştirildi.
- Same bundle ID, local data format and QR payload compatibility. Native spring motion respects Reduce Motion. Existing welcome completion is preserved; first-use QR guide has its own flag.

## 1.0.2
- Present UIKit document picker directly from the current controller. Capture bounded file bytes in the delegate; no SwiftUI onDismiss dependency.
- Restore feedback and preview above exports; automatically import valid real records into an empty garden; explicit merge, matching-ID recovery or whole-garden replacement for nonempty gardens. Show when a backup has zero new records. Old demo records may be explicitly converted to normal plants without restoring the DEBUG generator.
- Shared restore plan for UI and disk transaction, additional tests for empty/matching/replace cases. Same bundle ID and iOS 26 build. Real device picker/import still needs verification.

## 1.0.1
- Replace SwiftUI file importer with native UIKit document picker accepting JSON and generic data, including copied cloud files. Single export presenter, explicit filename extensions, bounded background reads, validated preview, BOM support and actionable errors.
- Require Xcode 26 and iOS 26 SDK in CI; verify linked SDK in arm64 binary. Native system glass tab bar stays visible, with selection haptics; iOS 17–18 fallback retained.
- Same bundle identifier and backup schema. Device picker behavior and visual appearance require physical iPhone verification.

## 1.0.0
- Bundle ID com.talhaates.nurturia; welcome backup restore; old QR scheme preserved. Demo code and flags removed; demo records omitted on import.
- Launch screen, dark/tinted icon variants, icon structural checks, unified empty states, reduced-motion onboarding.
- Per-plant notifications, notification test, monthly backup reminder, CSV, journal filters, summary image, FAQ, privacy policy, confirmed garden deletion.
- ImageIO downsampling and temporary export cleanup; expanded core and resource tests.
- Additional translations and growth-habit care profiles. Full language coverage and individual species verification are not certified; device testing outstanding.
- Normal GitHub release on successful unsigned arm64 build.

## 0.8.0 — Nurturia
- New heart/leaf identity, native tab bar, warm cards, guarded iOS 26 glass and older-OS material fallback.
- Prominent dashboard stats, per-plant and lifetime analytics, monthly counts, chart selection, measured-water and group distributions.
- Favorites, pins, manual status, purchase date, personal tags, per-plant reminder pauses, bulk soil-check schedule, search, quick photo, share image and monthly photo filter.
- Removed streak UI and alternate themes/icons. Preserved bundle ID, storage directory and QR protocol. DEBUG retained.
- Added 25 common translations; full localization and full species-by-species verification remain pending. Selected RHS-backed guidance added. Native device behavior and branding shelf tests remain unverified.

# Changelog

## 0.7.0
- 172 library entries, category filters, favorites, broad category-level soil/temperature guidance; species-specific ranges remain unverified.
- Language selector, 12 supported language options with common navigation translations for 10 new languages and English fallback; Arabic RTL; complete localization pending.
- Metric/US display and entry conversions (journal correction uses explicit mL), accent colors, alternate Ocean icon, dashboard toggles and collection sorting/filtering.
- Custom recurring tasks, notification summaries, calendar and Today integration. Journal correction, backdated care, notes, deletion and in-session undo. Latest watering corrections recompute soil check; other care schedule stays unchanged.
- Care milestones exclude demos. Camera, photo comparison, silent 720p growth MP4 (max 30 photos), bounded image cache, opt-in three-day local snapshots, accessibility labels and reduced-motion journal expansion.
- DEBUG remains enabled. Device checks of camera, icon, video, notifications and UI pending.

## 0.6.1
- Local UUID-based QR plant labels, PNG share/print, camera scanner and photo barcode scanner. Other URL schemes are not opened.
- Offline seven-symptom health checklist with possible causes and inspection steps, not diagnosis. Sources: https://www.extension.umd.edu/resource/diagnose-indoor-plant-problems and https://extension.umn.edu/garden-and-home/yard-and-garden/yard-and-garden-insects/insects-on-indoor-plants
- Authenticated watering/tomorrow quick actions only for single-plant soil notifications without other care tasks; stale schedules, demo records, archived plants and vacation mode are checked before changes.
- Camera permission added. Physical device checks of scanning and notifications pending. Full localization and 150+ species expansion remain planned.

## 0.6.0
- Compact expandable journals: latest three events, inline show more/show less in plant, calendar and other-care history.
- Compact Shortcuts row and developer profile links.
- 7/30/90-day garden activity reports, measured water totals, growth and photo counts; optional exclusion of demo data.
- Successful main-branch pre-release builds automatically publish the unsigned IPA with the repository release token; existing tags remain unchanged.
- Full 12-language localization, expanded 150+ library, QR scanning, symptom guide and interactive notifications are still planned.

## 0.5.0
- Plant archive/memorial with retained history and suspended reminders; wishlist with conversion to active plants.
- Optional measured watering volume in mL with history and totals; qualitative light assessment, not a lux meter or recommended dose.
- Temporary compile-flagged DEBUG tools: generate 10 clearly marked synthetic plants (8 active, 1 archived, 1 wishlist), history, growth data and 24 illustrated demo photos; remove only flagged records and unreferenced photos. Demo plants do not schedule notifications. Remove PLANTCARE_DEMO_TOOLS from project and CI before release.
- AI identification, disease diagnosis, live weather and calibrated light meter deferred; no API or new signing entitlement.

## 0.4.0
- Portable JSON backup including photos, history, plant care plans; validated import preview, merge new IDs or confirmed replacement. Photos get fresh file names; failed imports clean up staged files. 100 MB maximum; unencrypted files.
- Vacation reminder pause until return date without changing actual care dates. Share current scheduled care checklist using the iOS share sheet.
- Read-only Garden Status App Intent and App Shortcut (device/Siri verification pending).
- Files/iCloud Drive manual backup, not automatic CloudKit synchronization. Live widgets deferred because App Groups and extension signing require matching provisioning profiles.

## 0.3.0
- 68 searchable plant entries; light/humidity guidance and conservative pet toxicity warnings. Unverified taxa explicitly marked unknown. Default intervals are editable estimates.
- Recurring care inspection plans, grouped notifications, Today and Calendar integration.
- Height measurements, growth chart, journal photo timeline and optional winter adjustment.
- Compatible JSON storage and original bundle ID. Unsigned physical iPhone IPA only.
- Sources: https://www.aspca.org/news/these-houseplants-can-cause-trouble-for-your-pets ; https://www.aspca.org/pet-care/aspca-poison-control/toxic-and-non-toxic-plants/snake-plant ; https://www.aspca.org/news/houseplant-safe-your-pets ; https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/lighting-for-indoor-plants ; https://extension.umn.edu/about/our-stories/news/winter-houseplant-tips

## 0.2.0
- New botanical app icon, welcome guide with opt-in notifications, polished daily dashboard, collection grid and list, upcoming soil checks and daily counts.
- Searchable 18-plant starter library, with external University of Minnesota Extension references; check intervals are editable defaults, not watering advice.
- Repotting, cleaning and rotation care records; gentle haptic feedback after successful saves.
- Maintains existing bundle ID and JSON storage. Turkish and English; iOS 17+.
- Simulator and unsigned physical-device arm64 IPA CI. No App Store signing is configured.

Sources: https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/lighting-for-indoor-plants and https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/watering-houseplants
