import SwiftUI
import UIKit

// Standalone simulator-only harness. CI substitutes this file in a temporary copy,
// never in the production target. Uses its own bundle ID and data container.
@main struct StoreIntegrationApp: App {
    var body: some Scene {
        WindowGroup { Text("Nurturia storage integration tests").task { await run() } }
    }
    @MainActor private func run() async {
        let report = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("store-test-result.txt")
        if FileManager.default.fileExists(atPath: report.path) { return }
        do {
            try exercise()
            try "PASS: disk persistence, JPEG backup round trip, merge, matching-ID recovery, invalid-image rollback, empty replacement rejection, corrupt storage protection, erase\n".write(to: report, atomically: true, encoding: .utf8)
        } catch {
            try? "FAIL: \(error)\n".write(to: report, atomically: true, encoding: .utf8)
        }
    }
    private struct Failure: Error, CustomStringConvertible { let description: String }
    private func check(_ condition: Bool, _ detail: String) throws {
        if !condition { throw Failure(description: detail) }
    }
    @MainActor private func exercise() throws {
        let store = PlantStore()
        try check(store.plants.isEmpty, "test container must be fresh")
        UserDefaults.standard.set(false, forKey: "automaticLocalBackup")
        UserDefaults.standard.set(false, forKey: "remindersEnabled")
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { ctx in
            UIColor.green.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        guard let data = image.jpegData(compressionQuality: 0.9), let photo = store.storePhoto(data) else { throw Failure(description: "photo creation") }
        var first = Plant(name: "Integration fern")
        first.photo = photo
        first.water()
        try check(store.save(first), "initial save")
        let reopened = PlantStore()
        try check(reopened.plants == [first], "reload from disk")
        let original = try GardenBackup.decodePortable(reopened.makeBackup())
        try check(original.plants == [first] && original.photos.count == 1, "export records and photo")
        var second = Plant(name: "New plant")
        second.photo = photo
        let merge = GardenBackup(plants: [first,second], photos: original.photos)
        let merged = try reopened.importBackup(merge, replace: false)
        try check(merged == 1 && reopened.plants.count == 2, "merge leaves existing plant alone")
        var changed = first; changed.name = "Restored name"
        let recovery = GardenBackup(plants: [changed], photos: original.photos)
        let updated = try reopened.importBackup(recovery, replace: false, updateExisting: true)
        try check(updated == 1 && reopened.plants.count == 2 && reopened.plant(first.id)?.name == changed.name, "same ID recovery")
        // Matching-ID recovery appends remapped entries after retained entries.
        // Assert the actual starting order, then test both drag directions and disk persistence.
        let initialOrder = reopened.activePlants.map(\.id)
        try check(initialOrder == [second.id, first.id], "matching-ID recovery order")
        let swappedOrder = Array(initialOrder.reversed())
        reopened.movePlant(initialOrder[1], beforeOrAfter: initialOrder[0])
        try check(reopened.activePlants.map(\.id) == swappedOrder, "drag reorder upward")
        try check(PlantStore().activePlants.map(\.id) == swappedOrder, "drag order persisted")
        reopened.movePlant(initialOrder[1], beforeOrAfter: initialOrder[0])
        try check(reopened.activePlants.map(\.id) == initialOrder, "drag reorder downward")
        try check(PlantStore().activePlants.map(\.id) == initialOrder, "restored order persisted")
        let before = reopened.plants
        let beforeBytes = try reopened.makeBackup()
        var badPlant = Plant(name: "Bad image")
        badPlant.photo = photo
        let bad = GardenBackup(plants: [badPlant], photos: [photo: Data([1,2,3])])
        do { _ = try reopened.importBackup(bad, replace: true); throw Failure(description: "invalid image accepted") } catch BackupError.invalidData {}
        try check(reopened.plants == before, "rollback preserves garden")
        let afterBackup = try GardenBackup.decodePortable(reopened.makeBackup())
        let beforeBackup = try GardenBackup.decodePortable(beforeBytes)
        try check(afterBackup.photos == beforeBackup.photos, "rollback preserves photos")
        do { _ = try reopened.importBackup(GardenBackup(plants: [], photos: [:]), replace: true); throw Failure(description: "empty replacement accepted") } catch BackupError.invalidData {}
        try check(PlantStore().plants == before, "failed restores preserve disk")
        let replaced = try reopened.importBackup(recovery, replace: true)
        try check(replaced == 1 && reopened.plants.count == 1 && reopened.plant(first.id)?.name == changed.name, "confirmed replace")
        try check(reopened.image(reopened.plants.first?.photo) != nil, "restored photo is readable")
        // A cover and a journal entry can reference the same JPEG. Removing either
        // must not delete a file still referenced by the other.
        try check(reopened.addJournalPhoto(first.id, data: data, note: "New leaf"), "journal photo save")
        guard let journal = reopened.plant(first.id)?.events.last(where: { $0.kind == .photo }), let journalName = journal.photo else { throw Failure(description: "journal reference") }
        try check(reopened.useCoverPhoto(first.id, eventID: journal.id), "use journal as cover")
        try check(reopened.removePhoto(first.id, eventID: nil), "remove cover only")
        try check(reopened.image(journalName) != nil, "shared journal photo retained")
        try check(reopened.useCoverPhoto(first.id, eventID: journal.id), "restore shared cover")
        try check(reopened.removePhoto(first.id, eventID: journal.id), "remove journal entry")
        try check(reopened.image(journalName) != nil, "shared cover retained")
        try check(reopened.removePhoto(first.id, eventID: nil), "remove final reference")
        try check(reopened.photoURL(journalName) == nil, "unreferenced JPEG cleaned up")
        let afterPhotoRemoval = try GardenBackup.decodePortable(reopened.makeBackup())
        try check(afterPhotoRemoval.photos.isEmpty && afterPhotoRemoval.plants.count == 1, "backup remains valid after deletion")
        try check(reopened.updateSelected([first.id], room: "Sunroom"), "bulk room change")
        try check(PlantStore().plant(first.id)?.room == "Sunroom", "bulk room persisted")
        try check(reopened.addJournalPhoto(first.id, data: data, note: "Shared cover test"), "journal photo save")
        guard let event = reopened.plant(first.id)?.events.last, let sharedPhoto = event.photo else { throw Failure(description: "journal image missing") }
        try check(reopened.useCoverPhoto(first.id, eventID: event.id), "use journal as cover")
        try check(reopened.removePhoto(first.id, eventID: event.id), "delete journal photo")
        try check(reopened.plant(first.id)?.photo == sharedPhoto && reopened.image(sharedPhoto) != nil, "shared cover remains")
        try check(reopened.removePhoto(first.id, eventID: nil), "remove cover")
        try check(reopened.plant(first.id)?.photo == nil && reopened.image(sharedPhoto) == nil, "unreferenced photo removed")
        _ = try GardenBackup.decodePortable(reopened.makeBackup())
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PlantCare")
        let file = folder.appendingPathComponent("plants.json")
        let intact = try Data(contentsOf: file)
        let corrupt = Data("invalid JSON".utf8)
        try corrupt.write(to: file, options: .atomic)
        let failedLoad = PlantStore()
        try check(!failedLoad.save(Plant(name:"Must not overwrite")), "failed load blocks save")
        let preserved = try Data(contentsOf: file)
        try check(preserved == corrupt, "corrupt original bytes preserved")
        try intact.write(to: file, options: .atomic)
        let finalStore = PlantStore()
        try check(finalStore.eraseGarden(), "confirmed erase")
        try check(PlantStore().plants.isEmpty, "erase persisted")
    }
}
