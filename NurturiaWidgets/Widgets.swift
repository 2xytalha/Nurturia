import WidgetKit
import SwiftUI
import AppIntents
import UIKit

private let gardenGreen = Color(red: 0.25, green: 0.42, blue: 0.31)
private let gardenCream = Color(red: 0.98, green: 0.96, blue: 0.92)
private let widgetTodayURL = URL(string: "nurturia://today")!
private let widgetStatisticsURL = URL(string: "nurturia://statistics")!

struct GardenWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetGardenSnapshot?
    let pending: Set<UUID>
    var favoriteID: UUID? = nil
    var language: String { snapshot?.language ?? String(Locale.preferredLanguages.first?.prefix(2) ?? "en") }
    func text(_ en: String, _ tr: String) -> String { AppLanguage.text(en, tr, language: language) }
    var due: [WidgetPlantSnapshot] { snapshot?.due(date) ?? [] }
    var favorite: WidgetPlantSnapshot? {
        guard let plants = snapshot?.plants else { return nil }
        if let favoriteID { return plants.first { $0.id == favoriteID } }
        return plants.first(where: \.favorite) ?? plants.first
    }
    static func current(favoriteID: UUID? = nil) -> Self {
        let snapshot = GardenWidgetStorage.read()
        return .init(date: Date(), snapshot: snapshot, pending: Set(GardenWidgetStorage.actions().map { $0.1.plantID }), favoriteID: favoriteID)
    }
    static var sample: Self {
        let now = Date()
        let plants = ["Monstera","Pothos","Ficus"].enumerated().map { index, name in
            WidgetPlantSnapshot(id: UUID(), name: name, room: "Living room", health: "healthy", favorite: index == 0, nextCheck: now, lastWatered: now.addingTimeInterval(-86400 * 6), pausedUntil: nil, nextCareDates: [], thumbnail: nil)
        }
        let days = (0..<7).map { index in WidgetGardenDay(date: Calendar.current.date(byAdding: .day, value: -index, to: now) ?? now, count: index + 1, ml: Double(index + 1) * 100) }
        return .init(date: now, snapshot: WidgetGardenSnapshot(generatedAt: now, language: "en", plants: plants, days: days, vacationUntil: nil), pending: [])
    }
    var nextRefresh: Date {
        min(date.addingTimeInterval(30 * 60), Calendar.current.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? date.addingTimeInterval(30 * 60))
    }
}

struct GardenWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> GardenWidgetEntry { .sample }
    func getSnapshot(in context: Context, completion: @escaping (GardenWidgetEntry) -> Void) { completion(context.isPreview ? .sample : .current()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GardenWidgetEntry>) -> Void) {
        let entry = GardenWidgetEntry.current()
        completion(Timeline(entries: [entry], policy: .after(entry.nextRefresh)))
    }
}

enum GardenWidgetKind { case daily, overview, tasks, weekly, panel, favorite }
struct GardenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme
    let entry: GardenWidgetEntry
    let kind: GardenWidgetKind
    private var accent: Color { colorScheme == .dark ? Color(red: 0.68, green: 0.82, blue: 0.65) : gardenGreen }
    private var isAccessory: Bool { family == .accessoryCircular || family == .accessoryRectangular }
    private var background: Color { colorScheme == .dark ? Color(red: 0.10, green: 0.16, blue: 0.12) : gardenCream }
    var body: some View {
        Group {
            if entry.snapshot == nil {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "leaf.fill").foregroundStyle(accent)
                    Text(entry.text("Open Nurturia", "Nurturia'yı aç")).font(.headline)
                    if !isAccessory { Text(entry.text("Refresh your garden to see its data.", "Bahçe verilerini görmek için uygulamayı aç.")).font(.caption).foregroundStyle(.secondary) }
                }
            } else {
                switch kind {
                case .daily: daily
                case .overview: overview
                case .tasks: tasks
                case .weekly: weekly
                case .panel: panel
                case .favorite: favorite
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAccessory ? .center : .leading)
        .containerBackground(for: .widget) { background }
        .widgetURL(kind == .weekly ? widgetStatisticsURL : kind == .favorite ? entry.favorite?.url ?? widgetTodayURL : widgetTodayURL)
    }
    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "leaf.fill").font(.caption.weight(.semibold)).foregroundStyle(accent)
            Text("Nurturia").font(.caption.weight(.semibold))
            Spacer(minLength: 0)
        }
    }
    @ViewBuilder private var daily: some View {
        if family == .accessoryCircular {
            VStack(spacing: 1) {
                Image(systemName: "drop").font(.caption)
                Text("\(entry.due.count)").font(.system(.title2, design: .rounded, weight: .bold)).widgetAccentable()
            }.accessibilityLabel(entry.text("Soil checks", "Toprak kontrolü") + ": \(entry.due.count)")
        } else if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text("Nurturia").font(.headline)
                Text("\(entry.due.count) " + entry.text("Soil checks", "Toprak kontrolü")).font(.subheadline)
                Text("\(entry.snapshot?.otherDue(entry.date) ?? 0) " + entry.text("Other care", "Diğer bakım")).font(.caption)
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                header
                Spacer(minLength: 0)
                Text("\(entry.due.count)").font(.system(size: 42, weight: .bold, design: .rounded)).foregroundStyle(accent)
                Text(entry.text("Soil checks", "Toprak kontrolü")).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("\(entry.snapshot?.otherDue(entry.date) ?? 0) " + entry.text("Other care", "Diğer bakım")).font(.caption).foregroundStyle(.secondary)
                if entry.snapshot?.isVacation == true { Label(entry.text("Vacation mode", "Tatil modu"), systemImage: "suitcase.rolling").font(.caption2) }
                if !entry.pending.isEmpty { Text(entry.text("Pending sync", "Eşitleme bekliyor")).font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
    private var overview: some View {
        let plants = entry.snapshot?.plants ?? []
        return VStack(alignment: .leading, spacing: 7) {
            header
            Spacer(minLength: 0)
            Text("\(plants.count)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(accent)
            Text(entry.text("My plants", "Bitkilerim")).font(.subheadline.weight(.semibold))
            HStack(spacing: 5) {
                Image(systemName: "heart.fill").foregroundStyle(accent)
                Text("\(plants.filter { $0.health == "healthy" }.count) " + entry.text("Healthy", "Sağlıklı"))
            }.font(.caption)
            Text("\(plants.filter { $0.health == "needsCare" }.count) " + entry.text("Needs care", "Bakım gerekli")).font(.caption).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var tasks: some View {
        VStack(alignment: .leading, spacing: 7) {
            header
            Text(entry.text("Today's care", "Bugünkü bakım")).font(.headline)
            if entry.due.isEmpty {
                Label(entry.text("No soil checks due", "Bekleyen toprak kontrolü yok"), systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(accent)
            } else {
                ForEach(Array(entry.due.prefix(family == .systemLarge ? 5 : 2))) { plant in
                    HStack(spacing: 8) {
                        Link(destination: plant.url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plant.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(entry.pending.contains(plant.id) ? entry.text("Pending sync", "Eşitleme bekliyor") : entry.text("Check the soil", "Toprağını kontrol et")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if entry.pending.contains(plant.id) {
                            Image(systemName: "clock").foregroundStyle(.secondary)
                        } else {
                            Button(intent: WidgetRecordWaterIntent(plant: plant)) { Image(systemName: "drop.fill").font(.subheadline).padding(6) }
                                .buttonStyle(.bordered).tint(accent).accessibilityLabel(entry.text("Already watered", "Suladım"))
                        }
                    }
                }
            }
            if !entry.pending.isEmpty { Text(entry.text("Open app to sync", "Eşitlemek için uygulamayı aç")).font(.caption2).foregroundStyle(.secondary) }
            else if entry.snapshot?.otherDue(entry.date) ?? 0 > 0 {
                Text("\(entry.snapshot?.otherDue(entry.date) ?? 0) " + entry.text("Other care", "Diğer bakım")).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
    private var weekly: some View {
        let days = entry.snapshot?.recent(entry.date) ?? []
        let total = days.reduce(0) { $0 + $1.count }
        let water = days.reduce(0) { $0 + $1.ml }
        let peak = max(1, days.map(\.count).max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(total)").font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(accent)
                    Text(entry.text("Care activity", "Bakım aktivitesi")).font(.caption.weight(.semibold))
                    Text(String(format: "%.1f L", water / 1000)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days) { day in
                        VStack(spacing: 2) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3).fill(accent.opacity(0.75)).frame(height: max(2, CGFloat(day.count) / CGFloat(peak) * 44))
                            Text(day.date.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: entry.language)))).font(.system(size: 9)).foregroundStyle(.secondary)
                        }.frame(maxWidth: 15)
                    }
                }.frame(height: 60)
            }
        }
    }
    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(spacing: 10) {
                VStack(alignment: .leading) {
                    Text("\(entry.snapshot?.plants.count ?? 0)").font(.largeTitle.bold()).foregroundStyle(accent)
                    Text(entry.text("My plants", "Bitkilerim")).font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading) {
                    Text("\(entry.due.count)").font(.largeTitle.bold()).foregroundStyle(accent)
                    Text(entry.text("Soil checks", "Toprak kontrolü")).font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            tasks
            Divider()
            weekly
        }
    }
    @ViewBuilder private var favorite: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if let plant = entry.favorite {
                HStack {
                    if let data = plant.thumbnail, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))
                    } else { Image(systemName: "leaf.fill").font(.title2).foregroundStyle(accent) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(plant.name).font(.headline).lineLimit(2)
                        if !plant.room.isEmpty { Text(plant.room).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                Spacer(minLength: 0)
                Label(plant.due(entry.date) ? entry.text("Check the soil", "Toprağını kontrol et") : plant.nextCheck.gardenFormatted(date: .abbreviated, time: .omitted, language: entry.language), systemImage: "drop").font(.caption.weight(.semibold)).foregroundStyle(accent)
                if family == .systemMedium, let last = plant.lastWatered { Text(entry.text("Last watered", "Son sulama") + ": " + last.gardenFormatted(date: .abbreviated, time: .omitted, language: entry.language)).font(.caption2).foregroundStyle(.secondary) }
            } else {
                Text(entry.text("No plants", "Bitki bulunamadı")).font(.subheadline)
            }
        }
    }
}

struct DailyGardenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nurturia.daily", provider: GardenWidgetProvider()) { GardenWidgetView(entry: $0, kind: .daily) }
            .configurationDisplayName("Daily care").description("Soil checks and care reminders.").supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
struct OverviewGardenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nurturia.overview", provider: GardenWidgetProvider()) { GardenWidgetView(entry: $0, kind: .overview) }
            .configurationDisplayName("Garden overview").description("Your plants and their health.").supportedFamilies([.systemSmall, .systemMedium])
    }
}
struct TaskGardenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nurturia.tasks", provider: GardenWidgetProvider()) { GardenWidgetView(entry: $0, kind: .tasks) }
            .configurationDisplayName("Care list").description("Open a plant or record completed watering for sync.").supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct WeeklyGardenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nurturia.weekly", provider: GardenWidgetProvider()) { GardenWidgetView(entry: $0, kind: .weekly) }
            .configurationDisplayName("Weekly care").description("Seven days of care and recorded water.").supportedFamilies([.systemMedium, .systemLarge])
    }
}
struct PanelGardenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nurturia.panel", provider: GardenWidgetProvider()) { GardenWidgetView(entry: $0, kind: .panel) }
            .configurationDisplayName("Garden panel").description("A large overview of your garden.").supportedFamilies([.systemLarge])
    }
}
struct FavoriteWidgetPlant: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Plant"
    static var defaultQuery = FavoriteWidgetPlantQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}
struct FavoriteWidgetPlantQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [FavoriteWidgetPlant] {
        (GardenWidgetStorage.read()?.plants ?? []).filter { identifiers.contains($0.id) }.map { FavoriteWidgetPlant(id: $0.id, name: $0.name) }
    }
    func suggestedEntities() async throws -> [FavoriteWidgetPlant] {
        (GardenWidgetStorage.read()?.plants ?? []).map { FavoriteWidgetPlant(id: $0.id, name: $0.name) }
    }
}
struct FavoriteWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose plant"
    static var description = IntentDescription("Choose the plant to show.")
    @Parameter(title: "Plant") var plant: FavoriteWidgetPlant?
}
struct FavoriteWidgetProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> GardenWidgetEntry { .sample }
    func snapshot(for configuration: FavoriteWidgetConfiguration, in context: Context) async -> GardenWidgetEntry { context.isPreview ? .sample : .current(favoriteID: configuration.plant?.id) }
    func timeline(for configuration: FavoriteWidgetConfiguration, in context: Context) async -> Timeline<GardenWidgetEntry> {
        let entry = GardenWidgetEntry.current(favoriteID: configuration.plant?.id)
        return Timeline(entries: [entry], policy: .after(entry.nextRefresh))
    }
}
struct FavoriteGardenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "nurturia.favorite", intent: FavoriteWidgetConfiguration.self, provider: FavoriteWidgetProvider()) { GardenWidgetView(entry: $0, kind: .favorite) }
            .configurationDisplayName("Favorite plant").description("Choose a plant and see its next check.").supportedFamilies([.systemSmall, .systemMedium])
    }
}
@available(iOS 18.0, *)
struct GardenQRControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "nurturia.control.qr") {
            ControlWidgetButton(action: WidgetQRControlIntent()) { Label("Scan QR", systemImage: "qrcode.viewfinder") }
        }.displayName("Plant QR").description("Open the plant label scanner.")
    }
}
@available(iOS 18.0, *)
struct GardenCareControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "nurturia.control.care") {
            ControlWidgetButton(action: WidgetCareControlIntent()) { Label("Today's care", systemImage: "drop.fill") }
        }.displayName("Plant care").description("Open today's garden care.")
    }
}
@main struct NurturiaWidgetBundle: WidgetBundle {
    var body: some Widget {
        DailyGardenWidget()
        OverviewGardenWidget()
        TaskGardenWidget()
        WeeklyGardenWidget()
        PanelGardenWidget()
        FavoriteGardenWidget()
        if #available(iOS 18.0, *) {
            GardenQRControl()
            GardenCareControl()
        }
    }
}
