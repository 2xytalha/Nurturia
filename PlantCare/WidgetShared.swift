import Foundation
import AppIntents

// A derived snapshot, never the canonical garden database. The original app sandbox
// and JSON backup format remain unchanged even when App Groups are unavailable.
struct WidgetPlantSnapshot: Codable, Identifiable {
    let id: UUID
    let name: String
    let room: String
    let health: String
    let favorite: Bool
    let nextCheck: Date
    let lastWatered: Date?
    let pausedUntil: Date?
    let nextCareDates: [Date]
    let thumbnail: Data?
    func isPaused(_ date: Date, calendar: Calendar = .current) -> Bool {
        pausedUntil.map { calendar.startOfDay(for: $0) > calendar.startOfDay(for: date) } ?? false
    }
    func due(_ date: Date, calendar: Calendar = .current) -> Bool {
        !isPaused(date, calendar: calendar) && calendar.startOfDay(for: nextCheck) <= calendar.startOfDay(for: date)
    }
    func otherDue(_ date: Date, calendar: Calendar = .current) -> Int {
        isPaused(date, calendar: calendar) ? 0 : nextCareDates.filter { calendar.startOfDay(for: $0) <= calendar.startOfDay(for: date) }.count
    }
    var url: URL { URL(string: "nurturia://plant/\(id.uuidString)")! }
}
struct WidgetGardenDay: Codable, Identifiable {
    let date: Date
    let count: Int
    let ml: Double
    var id: Date { date }
}
struct WidgetGardenSnapshot: Codable {
    let generatedAt: Date
    let language: String
    let plants: [WidgetPlantSnapshot]
    let days: [WidgetGardenDay]
    let vacationUntil: Date?
    var isVacation: Bool {
        vacationUntil.map { Calendar.current.startOfDay(for: $0) > Calendar.current.startOfDay(for: Date()) } ?? false
    }
    func due(_ date: Date) -> [WidgetPlantSnapshot] { plants.filter { $0.due(date) }.sorted { $0.nextCheck < $1.nextCheck } }
    func otherDue(_ date: Date) -> Int { plants.reduce(0) { $0 + $1.otherDue(date) } }
    func recent(_ date: Date) -> [WidgetGardenDay] {
        let calendar = Calendar.current
        return (0..<7).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: date)) else { return nil }
            return days.first { calendar.isDate($0.date, inSameDayAs: day) } ?? WidgetGardenDay(date: day, count: 0, ml: 0)
        }
    }
}

struct WidgetWaterAction: Codable, Identifiable {
    let id: UUID
    let plantID: UUID
    let expected: Date
    let date: Date
}

enum GardenWidgetStorage {
    static let group = "group.com.talhaates.nurturia"
    static var root: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    static var file: URL? { root?.appendingPathComponent("garden-widget-v1.json") }
    static var queue: URL? { root?.appendingPathComponent("WidgetCareQueue", isDirectory: true) }
    static func read() -> WidgetGardenSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetGardenSnapshot.self, from: data)
    }
    static func write(_ snapshot: WidgetGardenSnapshot) {
        guard let file, let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: file, options: .atomic)
    }
    static func actions() -> [(URL, WidgetWaterAction)] {
        guard let queue else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: queue, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let action = try? JSONDecoder().decode(WidgetWaterAction.self, from: data) else { return nil }
            return (url, action)
        }.sorted { $0.1.date < $1.1.date }
    }
    static func enqueue(plantID: UUID, expected: Date) throws {
        guard let queue, let snapshot = read(), let plant = snapshot.plants.first(where: { $0.id == plantID }),
              plant.due(Date()), abs(plant.nextCheck.timeIntervalSince(expected)) < 1 else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: queue, withIntermediateDirectories: true)
        // One immutable action for each plant and scheduled check. Repeated taps cannot duplicate it.
        let key = plantID.uuidString + "-" + String(Int(expected.timeIntervalSince1970)) + ".json"
        let file = queue.appendingPathComponent(key)
        if FileManager.default.fileExists(atPath: file.path) { return }
        let action = WidgetWaterAction(id: UUID(), plantID: plantID, expected: expected, date: Date())
        do { try JSONEncoder().encode(action).write(to: file, options: .withoutOverwriting) }
        catch {
            if !FileManager.default.fileExists(atPath: file.path) { throw error }
        }
    }
    static func clear() {
        if let file { try? FileManager.default.removeItem(at: file) }
        if let queue { try? FileManager.default.removeItem(at: queue) }
    }
}

struct WidgetRecordWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Record completed watering"
    static var description = IntentDescription("Save an already-completed watering for the next garden sync.")
    @Parameter(title: "Plant identifier") var plantID: String
    @Parameter(title: "Expected check") var expected: Double
    init() {}
    init(plant: WidgetPlantSnapshot) {
        plantID = plant.id.uuidString
        expected = plant.nextCheck.timeIntervalSince1970
    }
    @MainActor func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: plantID), expected.isFinite else { throw CocoaError(.fileWriteUnknown) }
        try GardenWidgetStorage.enqueue(plantID: id, expected: Date(timeIntervalSince1970: expected))
        #if !NURTURIA_WIDGET
        PlantStore.shared.applyWidgetActions()
        #endif
        return .result()
    }
}

struct WidgetQRControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan plant label"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        #if !NURTURIA_WIDGET
        PlantStore.shared.pendingRoute = .qr
        #endif
        return .result()
    }
}
struct WidgetCareControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Open today's care"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        #if !NURTURIA_WIDGET
        PlantStore.shared.pendingRoute = .today
        #endif
        return .result()
    }
}
