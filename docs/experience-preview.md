# Nurturia 1.1.0 preview / cihaz testi

This is an unsigned, isolated pre-release. Export an in-app backup before replacing an existing installation. Preserve the existing bundle ID and signing team when possible. Signing tools must sign both the app and embedded NurturiaWidgets.appex; an App Group entitlement/profile for group.com.talhaates.nurturia is required for shared widget data. If unsupported, widget data will be unavailable, without moving the main app's database.

Test on the physical iPhone:
- Launch normally and from a scheduled single-plant and grouped notification, including after terminating the app. Test notification and backup reminder destinations.
- Restore a backup containing history and photos. Open a plant, switch the four sections, edit profile, view all history and statistics. Check archived plants.
- Tap cover and journal images, zoom/page, share, delete with confirmation, make journal image cover, add a gallery/camera photo, retake/discard, edit timestamp/note; export and restore again.
- Test combined filters, edit in grid/list, multi-select, change room, archive, reorder, QR and add buttons. Check dark/light, Reduce Motion, Dynamic Type.
- Run the nine shortcuts with a real plant; verify actual recorded actions in history. Check invalid/deleted plants.
- Add six home-screen widgets and Lock Screen variants; configure favorite; test iOS 18+ Control Center. Complete a watering from the task widget, then open the app to synchronize; verify no duplicate records.
- Test Turkish, English, German, Arabic/RTL, Japanese and other language choices. 113 species have new localized common names across ten additional languages; 59 use scientific names. The 98 new phrase entries do not constitute complete translation of all legacy strings, widget metadata or Siri phrases.
- If App Groups are unavailable with sideload signing, test in-app functions first. Before TestFlight, register the app group and widget identifier com.talhaates.nurturia.widgets and enable the same group on both App IDs. Use automatic signing or provide separate compatible provisioning profiles. Do not upload until owner approves.

Main branch and existing stable source stay unchanged. Preview is excluded from shared source (pre-release plus non-numeric tag). No App Store Connect upload in the preview workflow.
