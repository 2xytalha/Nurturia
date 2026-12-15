import SwiftUI
import UIKit
import UserNotifications
import ImageIO
import WidgetKit

enum GardenRoute: Equatable, Identifiable {
    case today, settings, backup, plant(UUID), care(UUID), photo(UUID), qr, newPlant, statistics
    var id: String {
        switch self {
        case .today: "today"
        case .settings: "settings"
        case .backup: "backup"
        case .plant(let id): "plant-\(id)"
        case .care(let id): "care-\(id)"
        case .photo(let id): "photo-\(id)"
        case .qr: "qr"
        case .newPlant: "newPlant"
        case .statistics: "statistics"
        }
    }
}

@MainActor final class PlantStore: ObservableObject {
    @Published var pendingRoute: GardenRoute?
    static let shared = PlantStore()
    @Published private(set) var plants: [Plant] = []
    @Published var errorMessage: String?
    @Published private(set) var vacationUntil: Date? = UserDefaults.standard.object(forKey: "vacationUntil") as? Date
    var vacationActive: Bool { Vacation.active(until: vacationUntil) }
    func setVacation(until: Date?) {
        vacationUntil = until
        if let until { UserDefaults.standard.set(until, forKey: "vacationUntil") }
        else { UserDefaults.standard.removeObject(forKey: "vacationUntil") }
        refreshNotifications()
    }
    private let folder: URL
    private let imageCache = NSCache<NSString, UIImage>()
    private var snapshotDay: Date?
    private var file: URL { folder.appendingPathComponent("plants.json") }
    private var loadFailed = false
    init() {
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PlantCare", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                plants = try JSONDecoder().decode([Plant].self, from: Data(contentsOf: file))
            }
        } catch { loadFailed = true; errorMessage = L("Could not load your plants. Original data has been preserved.", "Bitkiler yüklenemedi. Orijinal veriler korundu.") }
        imageCache.totalCostLimit = 32 * 1024 * 1024
        imageCache.countLimit = 60
    }
    var activePlants: [Plant] { plants.filter(\.isActive) }
    var due: [Plant] { activePlants.filter { $0.isDue() }.sorted { $0.nextCheck < $1.nextCheck } }
    func plant(_ id: UUID) -> Plant? { plants.first { $0.id == id } }
    @discardableResult private func commit(_ updated: [Plant]) -> Bool {
        guard !loadFailed else { errorMessage = L("Storage is unavailable.", "Depolama kullanılamıyor."); return false }
        if !plants.isEmpty && UserDefaults.standard.bool(forKey: "automaticLocalBackup") { _ = snapshot() }
        do {
            try JSONEncoder().encode(updated).write(to: file, options: .atomic)
            plants = updated
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            refreshNotifications()
            return true
        } catch { errorMessage = L("Changes could not be saved.", "Değişiklikler kaydedilemedi."); return false }
    }
    @discardableResult func save(_ plant: Plant) -> Bool {
        let oldNames = Set(self.plant(plant.id).map { GardenBackup.photoNames([$0]) } ?? [])
        var updated = plants
        if let i = updated.firstIndex(where: { $0.id == plant.id }) { updated[i] = plant } else { updated.append(plant) }
        guard commit(updated) else { return false }
        discardUnusedPhotos(oldNames)
        return true
    }
    @discardableResult func bulkSchedule(_ ids: Set<UUID>, interval: Int, adaptive: Bool) -> Bool {
        guard !ids.isEmpty, (1...90).contains(interval) else { return false }
        var updated = plants
        for i in updated.indices where ids.contains(updated[i].id) && updated[i].isActive {
            updated[i].changeSchedule(interval: interval, adaptive: adaptive)
        }
        return commit(updated)
    }
    func waterSelected(_ ids: Set<UUID>) -> Bool {
        var updated = plants; let now = Date()
        for i in updated.indices where ids.contains(updated[i].id) && updated[i].isActive { updated[i].water(on: now) }
        return commit(updated)
    }
    func remove(_ id: UUID) {
        guard let old = plant(id), commit(plants.filter { $0.id != id }) else { return }
        let files = Set(([old.photo] + old.events.map(\.photo)).compactMap { $0 })
        discardUnusedPhotos(files)
    }
    private func discardUnusedPhotos(_ candidates: Set<String>) {
        let stillUsed = GardenBackup.photoNames(plants)
        for name in candidates.subtracting(stillUsed) where GardenBackup.validPhotoName(name) {
            imageCache.removeObject(forKey: name as NSString)
            imageCache.removeObject(forKey: (name + "-thumb") as NSString)
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
    @discardableResult func removePhoto(_ id: UUID, eventID: UUID?) -> Bool {
        guard var p = plant(id) else { return false }
        if let eventID {
            guard let index = p.events.firstIndex(where: { $0.id == eventID && $0.photo != nil }) else { return false }
            if p.events[index].kind == .photo { p.events.remove(at: index) }
            else { p.events[index].photo = nil }
        } else { p.photo = nil }
        return save(p)
    }
    @discardableResult func useCoverPhoto(_ id: UUID, eventID: UUID) -> Bool {
        guard var p = plant(id), let name = p.events.first(where: { $0.id == eventID })?.photo, photoURL(name) != nil else { return false }
        p.photo = name
        return save(p)
    }
    func water(_ id: UUID, milliliters: Double? = nil) { guard var p = plant(id), p.isActive else { return }; p.water(milliliters: milliliters); save(p) }
    func archive(_ id: UUID, reason: String) {
        guard var p = plant(id), p.isActive else { return }
        p.archivedAt = Date(); p.archiveReason = reason; save(p)
    }
    func activate(_ id: UUID) {
        guard var p = plant(id), !p.isActive else { return }; p.activate(); save(p)
    }
    func saveLight(_ id: UUID, observation: LightObservation) {
        guard var p = plant(id) else { return }; p.lightObservation = observation.rawValue; save(p)
    }
    @discardableResult func updateSelected(_ ids: Set<UUID>, room: String? = nil, archive: Bool = false) -> Bool {
        guard !ids.isEmpty else { return false }
        var updated = plants
        for i in updated.indices where ids.contains(updated[i].id) && updated[i].isActive {
            if let room { updated[i].room = room }
            if archive { updated[i].archivedAt = Date(); updated[i].archiveReason = "" }
        }
        return commit(updated)
    }
    // Reorder only active entries. Archived and wished plants retain their slots.
    func movePlant(_ source: UUID, beforeOrAfter target: UUID) {
        let active = activePlants
        guard source != target, let from = active.firstIndex(where: { $0.id == source }),
              let to = active.firstIndex(where: { $0.id == target }) else { return }
        moveActive(from: IndexSet(integer: from), to: from < to ? to + 1 : to)
    }
    func movePlant(_ id: UUID, offset: Int) {
        var active = activePlants
        guard let from = active.firstIndex(where: { $0.id == id }), active.indices.contains(from + offset) else { return }
        active.swapAt(from, from + offset)
        var iterator = active.makeIterator()
        _ = commit(plants.map { $0.isActive ? (iterator.next() ?? $0) : $0 })
    }
    func moveActive(from: IndexSet, to: Int) {
        var reordered = activePlants
        reordered.move(fromOffsets: from, toOffset: to)
        var iterator = reordered.makeIterator()
        let updated = plants.map { $0.isActive ? (iterator.next() ?? $0) : $0 }
        commit(updated)
    }
    func postpone(_ id: UUID, days: Int, moist: Bool) { guard var p = plant(id) else { return }; p.postpone(days: days, moist: moist); save(p) }
    func care(_ id: UUID, kind: CareKind) { guard var p = plant(id) else { return }; p.recordCare(kind); save(p) }
    func deferCare(_ id: UUID, kind: CareKind, days: Int) {
        guard var p = plant(id) else { return }; p.deferCare(kind, days: days); save(p)
    }
    func saveCarePlans(_ id: UUID, plans: [CarePlan], season: String) -> Bool {
        guard var p = plant(id) else { return false }
        p.carePlans = plans; p.seasonalMode = season; return save(p)
    }
    func measure(_ id: UUID, centimeters: Double) {
        guard centimeters.isFinite, (0.1...10000).contains(centimeters), var p = plant(id) else { return }
        p.recordCare(.measurement, note: String(centimeters)); save(p)
    }
    func move(from: IndexSet, to: Int) { var updated = plants; updated.move(fromOffsets: from, toOffset: to); commit(updated) }
    func storePhoto(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1200, kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.82) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do { try jpg.write(to: folder.appendingPathComponent(name), options: .atomic); return name }
        catch { errorMessage = L("Photo could not be saved.", "Fotoğraf kaydedilemedi."); return nil }
    }
    func photoURL(_ name: String) -> URL? {
        guard GardenBackup.validPhotoName(name) else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func image(_ name: String?, thumbnail: Bool = false) -> UIImage? {
        guard let name, let url = photoURL(name) else { return nil }
        let key = (name + (thumbnail ? "-thumb" : "")) as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        let loaded: UIImage?
        if thumbnail, let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 360] as CFDictionary) { loaded = UIImage(cgImage: cg) }
        else { loaded = UIImage(contentsOfFile: url.path) }
        guard let image = loaded else { return nil }
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        imageCache.setObject(image, forKey: key, cost: cost)
        return image
    }
    @discardableResult func correctCare(_ id: UUID, event: CareEvent, remove: Bool) -> Bool {
        guard var plant = plant(id), event.date <= Date() else { return false }
        plant.correctEvent(event, remove: remove)
        return save(plant)
    }
    func saveCustom(_ id: UUID, task: CustomCareTask) {
        guard var plant = plant(id), !task.title.isEmpty, (1...730).contains(task.interval) else { return }
        var tasks = plant.customTasks ?? []
        if let index = tasks.firstIndex(where: { $0.id == task.id }) { tasks[index] = task } else { tasks.append(task) }
        plant.customTasks = tasks; save(plant)
    }
    func removeCustom(_ id: UUID, taskID: UUID) {
        guard var plant = plant(id) else { return }
        plant.customTasks?.removeAll { $0.id == taskID }; save(plant)
    }
    func completeCustom(_ id: UUID, taskID: UUID) {
        guard var plant = plant(id), plant.isActive else { return }
        plant.completeCustom(taskID); save(plant)
    }
    private var snapshotFolder: URL { folder.appendingPathComponent("Snapshots", isDirectory: true) }
    var localSnapshots: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: snapshotFolder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    @discardableResult func snapshot(force: Bool = false) -> Bool {
        guard !loadFailed, !plants.isEmpty else { return false }
        let today = Calendar.current.startOfDay(for: Date())
        let name = Date().formatted(.iso8601.year().month().day()) + ".json"
        let url = snapshotFolder.appendingPathComponent(name)
        if !force && (snapshotDay == today || FileManager.default.fileExists(atPath: url.path)) { snapshotDay = today; return true }
        do {
            let data = try makeBackup()
            try FileManager.default.createDirectory(at: snapshotFolder, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            snapshotDay = today
            for old in localSnapshots.dropFirst(3) { try? FileManager.default.removeItem(at: old) }
            return true
        } catch { return false }
    }
    @discardableResult func addJournalPhoto(_ id: UUID, data: Data, date: Date = Date(), note: String = "") -> Bool {
        guard date <= Date(), var p = plant(id), p.isActive, let name = storePhoto(data) else { return false }
        p.events.append(.init(date: date, kind: .photo, photo: name, userNote: note.isEmpty ? nil : note))
        guard save(p) else { discardUnusedPhotos([name]); return false }
        return true
    }
    func makeBackup() throws -> Data {
        guard !loadFailed else { throw BackupError.invalidData }
        var images: [String: Data] = [:]
        var total = 0
        for name in GardenBackup.photoNames(plants) {
            guard GardenBackup.validPhotoName(name) else { throw BackupError.invalidData }
            let url = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw BackupError.missingPhoto }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= 10 * 1024 * 1024, total + size <= GardenBackup.maxBytes else { throw BackupError.tooLarge }
            let bytes = try Data(contentsOf: url)
            total += bytes.count
            images[name] = bytes
        }
        let backup = GardenBackup(plants: plants, photos: images)
        try backup.validate()
        let data = try JSONEncoder().encode(backup)
        guard data.count <= GardenBackup.maxBytes else { throw BackupError.tooLarge }
        return data
    }
    func importBackup(_ backup: GardenBackup, replace: Bool, updateExisting: Bool = false) throws -> Int {
        try backup.validate()
        guard !loadFailed else { throw BackupError.invalidData }
        let plan = GardenRestorePlan(backup: backup, existing: plants, replace: replace, updateExisting: updateExisting)
        let incoming = plan.incoming
        // A corrupt, empty, or demo-only backup must never erase an existing garden.
        if incoming.isEmpty { if replace { throw BackupError.invalidData }; return 0 }
        var mapping: [String: String] = [:]
        var written: [URL] = []
        let oldPhotos = GardenBackup.photoNames(plants)
        do {
            for name in GardenBackup.photoNames(incoming) {
                guard let bytes = backup.photos[name],
                      let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Int,
                      let height = properties[kCGImagePropertyPixelHeight] as? Int,
                      (1...6000).contains(width), (1...6000).contains(height),
                      CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: 120,
                          kCGImageSourceShouldCacheImmediately: true
                      ] as CFDictionary) != nil else { throw BackupError.invalidData }
                let newName = UUID().uuidString + ".jpg"
                let url = folder.appendingPathComponent(newName)
                try bytes.write(to: url, options: .atomic)
                written.append(url)
                mapping[name] = newName
            }
            let remapped = incoming.map { GardenBackup.remap($0, names: mapping) }
            guard commit(plan.retained + remapped) else { throw BackupError.invalidData }
        } catch {
            for url in written { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        if replace || updateExisting {
            imageCache.removeAllObjects()
            for name in oldPhotos.subtracting(GardenBackup.photoNames(plants)) where GardenBackup.validPhotoName(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
        return incoming.count
    }
    func applyQuickCare(action: String, plantID: UUID, expected: Date) {
        guard !vacationActive, let plant = plant(plantID), QuickCare.eligible(plant, expected: expected) else { return }
        if action == QuickCare.watered { water(plantID) }
        else if action == QuickCare.tomorrow { postpone(plantID, days: 1, moist: false) }
    }
    @discardableResult func eraseGarden() -> Bool {
        guard !loadFailed else { return false }
        let fm = FileManager.default
        do {
            try JSONEncoder().encode([Plant]()).write(to: file, options: .atomic)
            plants = []
            GardenWidgetStorage.clear()
            imageCache.removeAllObjects()
            for item in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where item != file {
                try fm.removeItem(at: item)
            }
            snapshotDay = nil
            setVacation(until: nil)
            for key in ["favoriteSpecies","lastExternalBackup","backupReminder","automaticLocalBackup"] { UserDefaults.standard.removeObject(forKey: key) }
            cleanExports(all: true)
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["nurturia.test","nurturia.backup"])
            refreshNotifications()
            return true
        } catch {
            errorMessage = L("Some local files could not be removed. Try again.", "Bazı yerel dosyalar silinemedi. Yeniden dene.")
            refreshNotifications()
            return false
        }
    }
    func cleanExports(all: Bool = false) {
        let fm = FileManager.default
        let now = Date()
        for url in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            guard url.lastPathComponent.hasPrefix("Nurturia-"), ["png","mp4","csv"].contains(url.pathExtension) else { continue }
            if all || now.timeIntervalSince((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now) > 86400 { try? fm.removeItem(at: url) }
        }
    }
    func publishWidgetSnapshot() {
        guard !loadFailed, GardenWidgetStorage.root != nil else { return }
        let active = activePlants.filter { !$0.isDemo }
        let data = GardenInsights(plants: plants.filter { !$0.isDemo }, period: 14)
        let snapshot = WidgetGardenSnapshot(
            generatedAt: Date(), language: AppLanguage.code,
            plants: active.enumerated().map { index, plant in
                WidgetPlantSnapshot(id: plant.id, name: plant.name, room: plant.room, health: plant.status.rawValue, favorite: plant.favorite == true,
                    nextCheck: plant.nextCheck, lastWatered: plant.lastWatered, pausedUntil: plant.pausedUntil,
                    nextCareDates: (plant.carePlans ?? []).map(\.next) + (plant.customTasks ?? []).map(\.next),
                    thumbnail: index < 40 ? image(plant.photo, thumbnail: true)?.jpegData(compressionQuality: 0.5) : nil)
            },
            days: data.buckets.map { WidgetGardenDay(date: $0.date, count: $0.count, ml: $0.ml) }, vacationUntil: vacationUntil
        )
        GardenWidgetStorage.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }
    func applyWidgetActions() {
        guard !loadFailed else { return }
        let queued = GardenWidgetStorage.actions()
        guard !queued.isEmpty else { return }
        var updated = plants
        var changed = false
        var handled: [URL] = []
        for (url, action) in queued {
            guard let index = updated.firstIndex(where: { $0.id == action.plantID }),
                  updated[index].isActive,
                  !updated[index].isDemo else { handled.append(url); continue }
            if updated[index].events.contains(where: { $0.id == action.id }) { handled.append(url); continue }
            guard action.date <= Date(),
                  updated[index].isDue(on: action.date),
                  abs(updated[index].nextCheck.timeIntervalSince(action.expected)) < 1 else { handled.append(url); continue }
            updated[index].water(on: action.date)
            if let last = updated[index].events.indices.last { updated[index].events[last].id = action.id }
            changed = true; handled.append(url)
        }
        if changed && !commit(updated) { return }
        for url in handled { try? FileManager.default.removeItem(at: url) }
        publishWidgetSnapshot()
    }
    private var notificationTask: Task<Void, Never>?
    func refreshNotifications() {
        publishWidgetSnapshot()
        let previous = notificationTask
        previous?.cancel()
        let snapshot = activePlants.filter(\.sendsReminders)
        let until = vacationUntil
        notificationTask = Task {
            // An in-flight notification add must finish before the next refresh removes stale requests.
            await previous?.value
            guard !Task.isCancelled else { return }
            await Reminders.refresh(plants: snapshot, vacationUntil: until)
        }
    }
}

@MainActor enum Reminders {
    static func registerActions() {
        let water = UNNotificationAction(identifier: QuickCare.watered, title: L("Already watered", "Suladım"), options: [.authenticationRequired])
        let tomorrow = UNNotificationAction(identifier: QuickCare.tomorrow, title: L("Check tomorrow", "Yarın kontrol et"), options: [.authenticationRequired])
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: QuickCare.category, actions: [water, tomorrow], intentIdentifiers: [])])
    }
    static func test() async -> Bool {
        guard await enable() else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Nurturia"
        content.body = L("Your test reminder is working.", "Test bildirimin çalışıyor.")
        content.sound = .default
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "nurturia.test", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
            return true
        } catch { return false }
    }
    static func backupReminder(enabled: Bool) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["nurturia.backup"])
        guard enabled, await enable() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Nurturia"
        content.body = L("Keep a fresh copy of your garden in Files.", "Bahçenin güncel bir kopyasını Dosyalar'da sakla.")
        content.sound = .default
        try? await center.add(UNNotificationRequest(identifier: "nurturia.backup", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 30 * 86400, repeats: true)))
    }
    static func enable() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false }
    static func refresh(plants: [Plant], vacationUntil: Date?) async {
        registerActions()
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard !Task.isCancelled else { return }
        let requests = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix("plantcare.") })
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral else { return }
        guard UserDefaults.standard.bool(forKey: "remindersEnabled") else { return }
        let cal = Calendar.current, now = Date()
        let hour = UserDefaults.standard.object(forKey: "reminderHour") as? Int ?? 9
        let today = cal.startOfDay(for: now)
        let todayReminder = cal.date(bySettingHour: hour, minute: 0, second: 0, of: today) ?? today
        let firstDay = todayReminder > now ? today : (cal.date(byAdding: .day, value: 1, to: today) ?? today)
        var waterCounts: [Date: Int] = [:]
        var waterPlants: [Date: [Plant]] = [:]
        var careCounts: [Date: Int] = [:]
        var carePlants: [Date: Set<UUID>] = [:]
        for p in plants {
            let waterDay = Vacation.notificationDay(p.scheduled(p.nextCheck, calendar: cal), earliest: firstDay, until: vacationUntil, calendar: cal)
            waterCounts[waterDay, default: 0] += 1
            waterPlants[waterDay, default: []].append(p)
            for plan in p.carePlans ?? [] {
                let day = Vacation.notificationDay(p.scheduled(plan.next, calendar: cal), earliest: firstDay, until: vacationUntil, calendar: cal)
                careCounts[day, default: 0] += 1
                carePlants[day, default: []].insert(p.id)
            }
            for task in p.customTasks ?? [] {
                let day = Vacation.notificationDay(p.scheduled(task.next, calendar: cal), earliest: firstDay, until: vacationUntil, calendar: cal)
                careCounts[day, default: 0] += 1
                carePlants[day, default: []].insert(p.id)
            }
        }
        for day in Set(waterCounts.keys).union(careCounts.keys).sorted().prefix(60) {
            guard !Task.isCancelled else { return }
            var parts = cal.dateComponents([.year,.month,.day], from: day); parts.hour = hour; parts.minute = 0
            let content = UNMutableNotificationContent()
            let water = waterCounts[day, default: 0], care = careCounts[day, default: 0]
            content.title = L("Your plant care round", "Bitki bakım turun")
            var messages: [String] = []
            if water > 0 { messages.append(L("\(water) soil checks", "\(water) toprak kontrolü")) }
            if care > 0 { messages.append(L("\(care) other care checks", "\(care) diğer bakım kontrolü")) }
            content.body = messages.joined(separator: " · ") + ". " + L("Act only if needed.", "Yalnızca ihtiyaç varsa bakım yap.")
            let ids = Set((waterPlants[day] ?? []).map(\.id)).union(carePlants[day] ?? [])
            content.userInfo = ["route": "today"]
            if ids.count == 1, let id = ids.first {
                content.userInfo = ["route": care > 0 ? "care" : "plant", "plantID": id.uuidString]
            }
            if water == 1 && care == 0, let plant = waterPlants[day]?.first {
                content.body = L("Check \(plant.name)'s soil. Record watering only if you already watered it.", "\(plant.name) bitkisinin toprağını kontrol et. Yalnızca gerçekten suladıysan kaydet.")
                content.categoryIdentifier = QuickCare.category
                content.userInfo = ["route": "plant", "plantID": plant.id.uuidString, "expected": plant.nextCheck.timeIntervalSince1970]
            }
            content.sound = .default
            let request = UNNotificationRequest(identifier: "plantcare.\(Int(day.timeIntervalSince1970))", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            do { try await center.add(request) } catch { /* iOS may deny or limit delivery. */ }
        }
    }
}


final class PlantNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let request = response.notification.request
        let identifier = request.identifier
        let id = (request.content.userInfo["plantID"] as? String).flatMap(UUID.init(uuidString:))
        let expected = request.content.userInfo["expected"] as? Double
        let route = request.content.userInfo["route"] as? String
        Task { @MainActor in
            defer { completionHandler() }
            let store = PlantStore.shared
            if action == UNNotificationDefaultActionIdentifier {
                switch identifier {
                case "nurturia.test": store.pendingRoute = .settings
                case "nurturia.backup": store.pendingRoute = .backup
                default:
                    if let id, store.plant(id)?.isActive == true { store.pendingRoute = route == "care" ? .care(id) : .plant(id) }
                    else { store.pendingRoute = .today }
                }
            } else if (action == QuickCare.watered || action == QuickCare.tomorrow), let id, let expected {
                store.applyQuickCare(action: action, plantID: id, expected: Date(timeIntervalSince1970: expected))
            }
        }
    }
}

@MainActor final class PlantAppDelegate: NSObject, UIApplicationDelegate {
    private let notificationDelegate = PlantNotificationDelegate()
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = notificationDelegate
        Reminders.registerActions()
        return true
    }
}
