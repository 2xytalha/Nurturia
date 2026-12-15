import Foundation

enum CareKind: String, Codable, CaseIterable, Identifiable {
    case watering, fertilizing, pruning, moisture, photo, repotting, cleaning, rotating, measurement, custom
    var id: String { rawValue }
    var symbol: String {
        switch self { case .watering: "drop.fill"; case .fertilizing: "leaf.fill"; case .pruning: "scissors"; case .moisture: "humidity"; case .photo: "camera"; case .repotting: "arrow.triangle.2.circlepath"; case .cleaning: "sparkles"; case .rotating: "arrow.clockwise"; case .measurement: "ruler"; case .custom: "checkmark.circle" }
    }
    var title: String {
        switch self { case .watering: L("Watered", "Sulandı"); case .fertilizing: L("Fertilized", "Gübrelendi"); case .pruning: L("Pruned", "Budandı"); case .moisture: L("Soil still moist", "Toprak hâlâ nemli"); case .photo: L("Photo added", "Fotoğraf eklendi"); case .repotting: L("Repotted", "Saksı değişti"); case .cleaning: L("Leaves cleaned", "Yapraklar temizlendi"); case .rotating: L("Rotated", "Döndürüldü"); case .measurement: L("Height measured", "Boy ölçüldü"); case .custom: L("Custom care", "Özel bakım") }
    }
}
struct CareEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    var kind: CareKind
    var note: String = ""
    var photo: String? = nil
    var userNote: String? = nil
    var customTaskID: UUID? = nil
    var customTitle: String? = nil
    var displayTitle: String { customTitle ?? kind.title }
}
struct CarePlan: Codable, Equatable, Identifiable {
    var kind: CareKind
    var interval: Int
    var next: Date
    var id: CareKind { kind }
    static let kinds: [CareKind] = [.fertilizing, .repotting, .pruning, .cleaning, .rotating]
    static func defaultInterval(_ kind: CareKind) -> Int {
        switch kind { case .fertilizing: 30; case .repotting: 365; case .pruning: 90; default: 14 }
    }
    var title: String {
        switch kind {
        case .fertilizing: L("Fertilizer check", "Gübreleme kontrolü")
        case .repotting: L("Pot check", "Saksı kontrolü")
        case .pruning: L("Pruning check", "Budama kontrolü")
        case .cleaning: L("Leaf cleaning", "Yaprak temizliği")
        case .rotating: L("Rotate plant", "Bitkiyi döndür")
        default: kind.title
        }
    }
    func isDue(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: next) <= calendar.startOfDay(for: date)
    }
}
struct Plant: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var species: String = ""
    var room: String = ""
    var pot: String = ""
    var notes: String = ""
    var photo: String? = nil
    var interval: Int = 7
    var adaptive = true
    var createdAt = Date()
    var lastWatered: Date? = nil
    var nextCheck = Date()
    var events: [CareEvent] = []
    var observedIntervals: [Int] = []
    var pendingMoisture = false
    var explanation = ""
    var carePlans: [CarePlan]? = nil
    var seasonalMode: String? = nil
    var archivedAt: Date? = nil
    var archiveReason: String? = nil
    var wished: Bool? = nil
    var demo: Bool? = nil
    var lightObservation: String? = nil
    var customTasks: [CustomCareTask]? = nil
    var favorite: Bool? = nil
    var pinned: Bool? = nil
    var healthStatus: String? = nil
    var purchasedAt: Date? = nil
    var personalTags: [String]? = nil
    var pausedUntil: Date? = nil
    var notificationsDisabled: Bool? = nil
    var sendsReminders: Bool { isActive && !isDemo && notificationsDisabled != true }
    var status: GardenHealth { GardenHealth(rawValue: healthStatus ?? "") ?? .unknown }
    func scheduled(_ date: Date, calendar: Calendar = .current) -> Date {
        guard let pausedUntil else { return date }
        return max(date, calendar.startOfDay(for: pausedUntil))
    }
    func paused(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let pausedUntil else { return false }
        return calendar.startOfDay(for: date) < calendar.startOfDay(for: pausedUntil)
    }
    func matches(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ([name, species, room] + (personalTags ?? [])).contains { $0.localizedCaseInsensitiveContains(query) }
    }
    var isActive: Bool { archivedAt == nil && wished != true }
    var isDemo: Bool { demo == true }
    mutating func activate(on date: Date = Date()) {
        archivedAt = nil; archiveReason = nil; wished = false; pausedUntil = nil
        nextCheck = date
        pendingMoisture = false
    }
    var measuredWaterTotal: Double {
        events.filter { $0.kind == .watering }.compactMap { Double($0.note) }.filter { $0.isFinite && (0.1...100000).contains($0) }.reduce(0,+)
    }

    mutating func water(on date: Date = Date(), calendar: Calendar = .current, milliliters: Double? = nil) {
        // Only learn from real watering intervals with an explicit moist-soil observation.
        // A skipped notification alone is not evidence of moisture.
        if adaptive, pendingMoisture, let previous = lastWatered {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: previous), to: calendar.startOfDay(for: date)).day ?? 0
            if (1...90).contains(days) {
                observedIntervals.append(days)
                observedIntervals = Array(observedIntervals.suffix(5))
                let average = Double(observedIntervals.reduce(0,+)) / Double(observedIntervals.count)
                let old = interval
                // Gradual change, never more than two days per observation.
                let target = Int(average.rounded())
                interval = min(90, max(1, min(old + 2, max(old - 2, target))))
                explanation = old == interval ? "observedStable" : "observedAdjusted"
            }
        }
        lastWatered = date
        nextCheck = calendar.date(byAdding: .day, value: effectiveInterval(on: date, calendar: calendar), to: calendar.startOfDay(for: date)) ?? date
        pendingMoisture = false
        let amount = milliliters.flatMap { $0.isFinite && (0.1...100000).contains($0) ? $0 : nil }
        events.append(CareEvent(date: date, kind: .watering, note: amount.map { String($0) } ?? ""))
    }
    func effectiveInterval(on date: Date = Date(), calendar: Calendar = .current) -> Int {
        let month = calendar.component(.month, from: date)
        let winter = (seasonalMode == "north" && [12,1,2].contains(month)) || (seasonalMode == "south" && [6,7,8].contains(month))
        return min(90, max(1, interval + (winter ? 2 : 0)))
    }
    mutating func recordCare(_ kind: CareKind, on date: Date = Date(), note: String = "", calendar: Calendar = .current) {
        events.append(.init(date: date, kind: kind, note: note))
        deferCare(kind, days: carePlans?.first(where: { $0.kind == kind })?.interval ?? 1, on: date, calendar: calendar)
    }
    mutating func deferCare(_ kind: CareKind, days: Int, on date: Date = Date(), calendar: Calendar = .current) {
        guard var plans = carePlans, let i = plans.firstIndex(where: { $0.kind == kind }) else { return }
        plans[i].next = calendar.date(byAdding: .day, value: max(1, days), to: calendar.startOfDay(for: date)) ?? date
        carePlans = plans
    }
    mutating func postpone(days: Int, moist: Bool, on date: Date = Date(), calendar: Calendar = .current) {
        nextCheck = calendar.date(byAdding: .day, value: max(1, days), to: calendar.startOfDay(for: date)) ?? date
        if moist {
            pendingMoisture = true
            events.append(CareEvent(date: date, kind: .moisture, note: String(days)))
        }
    }
    mutating func changeSchedule(interval newInterval: Int, adaptive newAdaptive: Bool, calendar: Calendar = .current) {
        let newInterval = max(1, min(90, newInterval))
        if interval != newInterval || adaptive != newAdaptive {
            interval = newInterval; adaptive = newAdaptive
            pendingMoisture = false; observedIntervals = []; explanation = ""
            if let lastWatered { nextCheck = calendar.date(byAdding: .day, value: effectiveInterval(on: lastWatered, calendar: calendar), to: calendar.startOfDay(for: lastWatered)) ?? lastWatered }
        }
    }
    func isDue(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        isActive && !paused(on: date, calendar: calendar) && calendar.startOfDay(for: nextCheck) <= calendar.startOfDay(for: date)
    }
}
struct Species: Identifiable {
    let id: String
    let en: String
    let tr: String
    let scientific: String
    let lightEN: String
    let lightTR: String
    let checkDays: Int
    var name: String { localizedName(language: AppLanguage.code) }
    func localizedName(language: String) -> String {
        if language == "en" { return en }
        if language == "tr" { return tr }
        return AppLanguage.speciesNames[id]?[language] ?? scientific
    }
    var light: String { L(lightEN, lightTR) }
    var petWarning: Bool {
        ["monstera","snake","pothos","peace","zz","aglaonema","jade","dieffenbachia","philodendron","alocasia","caladium","anthurium","calla","colocasia"].contains(id)
    }
    var humidity: String {
        if ["boston","maidenhair","birdsnest","fittonia","calathea","maranta","alocasia","norfolk"].contains(id) {
            return L("Prefers stable humidity; avoid drying air.", "Dengeli nemi tercih eder; kurutucu havadan koru.")
        }
        return L("Observe leaf condition and indoor humidity.", "Yaprak durumunu ve ortam nemini gözlemle.")
    }
    static func match(_ scientific: String) -> Species? {
        all.first { $0.scientific.caseInsensitiveCompare(scientific) == .orderedSame }
    }
    static let all: [Species] = [
        .init(id: "monstera", en: "Monstera", tr: "Deve tabanı", scientific: "Monstera deliciosa", lightEN: "Bright, indirect light", lightTR: "Parlak, dolaylı ışık", checkDays: 7),
        .init(id: "snake", en: "Snake plant", tr: "Paşa kılıcı", scientific: "Dracaena trifasciata", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 14),
        .init(id: "pothos", en: "Pothos", tr: "Salon sarmaşığı", scientific: "Epipremnum aureum", lightEN: "Bright, indirect light", lightTR: "Parlak, dolaylı ışık", checkDays: 7),
        .init(id: "orchid", en: "Moth orchid", tr: "Orkide", scientific: "Phalaenopsis spp.", lightEN: "Bright, filtered light", lightTR: "Parlak, filtrelenmiş ışık", checkDays: 7),
        .init(id: "spider", en: "Spider plant", tr: "Kurdele çiçeği", scientific: "Chlorophytum comosum", lightEN: "Bright, indirect light", lightTR: "Parlak, dolaylı ışık", checkDays: 7),
        .init(id: "jade", en: "Jade plant", tr: "Para çiçeği", scientific: "Crassula ovata", lightEN: "Bright light", lightTR: "Aydınlık ortam", checkDays: 14),
        .init(id: "zz", en: "ZZ plant", tr: "Zamia", scientific: "Zamioculcas zamiifolia", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 14),
        .init(id: "peace", en: "Peace lily", tr: "Barış çiçeği", scientific: "Spathiphyllum spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 4),
        .init(id: "rubber", en: "Rubber plant", tr: "Kauçuk", scientific: "Ficus elastica", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "fiddle", en: "Fiddle-leaf fig", tr: "Keman yapraklı incir", scientific: "Ficus lyrata", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "palm", en: "Parlor palm", tr: "Dağ palmiyesi", scientific: "Chamaedorea elegans", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "peperomia", en: "Peperomia", tr: "Peperomya", scientific: "Peperomia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "aglaonema", en: "Chinese evergreen", tr: "Aglaonema", scientific: "Aglaonema spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "syngonium", en: "Arrowhead plant", tr: "Süngonyum", scientific: "Syngonium spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "hoya", en: "Wax plant", tr: "Mum çiçeği", scientific: "Hoya spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 10),
        .init(id: "schefflera", en: "Umbrella plant", tr: "Şeflera", scientific: "Schefflera spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "kalanchoe", en: "Kalanchoe", tr: "Kalanşo", scientific: "Kalanchoe spp.", lightEN: "Bright light", lightTR: "Aydınlık ortam", checkDays: 10),
        .init(id: "castiron", en: "Cast iron plant", tr: "Aspidistra", scientific: "Aspidistra spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 10),
        .init(id: "ponytail", en: "Ponytail palm", tr: "Fil ayağı", scientific: "Beaucarnea recurvata", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 14),
        .init(id: "dieffenbachia", en: "Dumb cane", tr: "Difenbahya", scientific: "Dieffenbachia spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "dracaena", en: "Dragon tree", tr: "Madagaskar ejder ağacı", scientific: "Dracaena marginata", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 10),
        .init(id: "ivy", en: "English ivy", tr: "Duvar sarmaşığı", scientific: "Hedera helix", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "kentia", en: "Kentia palm", tr: "Kentya palmiyesi", scientific: "Howea forsteriana", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "homalomena", en: "Homalomena", tr: "Homalomena", scientific: "Homalomena spp.", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "philodendron", en: "Heartleaf philodendron", tr: "Kalp yapraklı filodendron", scientific: "Philodendron hederaceum", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "rhapis", en: "Lady palm", tr: "Bambu palmiyesi", scientific: "Rhapis excelsa", lightEN: "Indirect light; tolerates lower light", lightTR: "Dolaylı ışık; az ışığa dayanabilir", checkDays: 7),
        .init(id: "amaryllis", en: "Amaryllis", tr: "Amarillis", scientific: "Hippeastrum spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "alocasia", en: "Elephant ear", tr: "Fil kulağı", scientific: "Alocasia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "norfolk", en: "Norfolk Island pine", tr: "Salon çamı", scientific: "Araucaria heterophylla", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "asparagus", en: "Asparagus fern", tr: "Kuşkonmaz eğreltisi", scientific: "Asparagus setaceus", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "boston", en: "Boston fern", tr: "Aşk merdiveni", scientific: "Nephrolepis exaltata", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "maidenhair", en: "Maidenhair fern", tr: "Baldırı kara", scientific: "Adiantum spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 3),
        .init(id: "birdsnest", en: "Bird's nest fern", tr: "Kuş yuvası eğreltisi", scientific: "Asplenium nidus", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "weepingfig", en: "Weeping fig", tr: "Benjamin", scientific: "Ficus benjamina", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "begonia", en: "Begonia", tr: "Begonya", scientific: "Begonia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 5),
        .init(id: "rex", en: "Rex begonia", tr: "Yaprak begonya", scientific: "Begonia rex-cultorum", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 5),
        .init(id: "cissus", en: "Grape ivy", tr: "Sarmaşık üzümü", scientific: "Cissus rhombifolia", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "aucuba", en: "Japanese laurel", tr: "Japon defnesi", scientific: "Aucuba japonica", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "croton", en: "Croton", tr: "Kroton", scientific: "Codiaeum variegatum", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 5),
        .init(id: "episcia", en: "Flame violet", tr: "Alev menekşesi", scientific: "Episcia cupreata", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "rope", en: "Hindu rope plant", tr: "Kıvrımlı mum çiçeği", scientific: "Hoya carnosa 'Compacta'", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 10),
        .init(id: "aloe", en: "Aloe vera", tr: "Aloe vera", scientific: "Aloe vera", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 14),
        .init(id: "echeveria", en: "Echeveria", tr: "Ekeverya", scientific: "Echeveria spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 14),
        .init(id: "haworthia", en: "Haworthia", tr: "Havortya", scientific: "Haworthia spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 14),
        .init(id: "mammillaria", en: "Pincushion cactus", tr: "Mammillaria kaktüsü", scientific: "Mammillaria spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 14),
        .init(id: "lemon", en: "Meyer lemon", tr: "Meyer limonu", scientific: "Citrus × meyeri", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 4),
        .init(id: "kumquat", en: "Kumquat", tr: "Kamkat", scientific: "Citrus japonica", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 4),
        .init(id: "calamondin", en: "Calamondin", tr: "Süs mandalinası", scientific: "Citrus × microcarpa", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 4),
        .init(id: "hibiscus", en: "Chinese hibiscus", tr: "Japon gülü", scientific: "Hibiscus rosa-sinensis", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 4),
        .init(id: "basil", en: "Basil", tr: "Fesleğen", scientific: "Ocimum basilicum", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 2),
        .init(id: "thyme", en: "Thyme", tr: "Kekik", scientific: "Thymus vulgaris", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 5),
        .init(id: "lavender", en: "Lavender", tr: "Lavanta", scientific: "Lavandula spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 7),
        .init(id: "cordyline", en: "Ti plant", tr: "Kordilin", scientific: "Cordyline fruticosa", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 7),
        .init(id: "epiphyllum", en: "Orchid cactus", tr: "Orkide kaktüsü", scientific: "Epiphyllum spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "gardenia", en: "Gardenia", tr: "Gardenya", scientific: "Gardenia jasminoides", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 4),
        .init(id: "jasmine", en: "Jasmine", tr: "Yasemin", scientific: "Jasminum spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 5),
        .init(id: "geranium", en: "Geranium", tr: "Sardunya", scientific: "Pelargonium spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 5),
        .init(id: "poinsettia", en: "Poinsettia", tr: "Atatürk çiçeği", scientific: "Euphorbia pulcherrima", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 5),
        .init(id: "azalea", en: "Azalea", tr: "Açelya", scientific: "Rhododendron spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 3),
        .init(id: "caladium", en: "Caladium", tr: "Kaladyum", scientific: "Caladium spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "anthurium", en: "Flamingo flower", tr: "Antoryum", scientific: "Anthurium spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 5),
        .init(id: "calla", en: "Calla lily", tr: "Kala çiçeği", scientific: "Zantedeschia spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık ortam; ışığa kademeli alıştır", checkDays: 5),
        .init(id: "colocasia", en: "Taro", tr: "Gölevez", scientific: "Colocasia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 3),
        .init(id: "africanviolet", en: "African violet", tr: "Afrika menekşesi", scientific: "Streptocarpus ionanthus", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 5),
        .init(id: "christmas", en: "Christmas cactus", tr: "Yılbaşı çiçeği", scientific: "Schlumbergera spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 7),
        .init(id: "fittonia", en: "Nerve plant", tr: "Fittonya", scientific: "Fittonia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 3),
        .init(id: "calathea", en: "Calathea", tr: "Dua çiçeği", scientific: "Goeppertia spp.", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "maranta", en: "Prayer plant", tr: "Maranta", scientific: "Maranta leuconeura", lightEN: "Medium to bright indirect light", lightTR: "Orta veya parlak dolaylı ışık", checkDays: 4),
        .init(id: "extra1", en: "Swiss cheese vine", tr: "Delikli deve tabanı", scientific: "Monstera adansonii", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra2", en: "Mini monstera", tr: "Mini deve tabanı", scientific: "Rhaphidophora tetrasperma", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra3", en: "Silver satin pothos", tr: "Gümüş sarmaşık", scientific: "Scindapsus pictus", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra4", en: "Velvet philodendron", tr: "Kadife filodendron", scientific: "Philodendron micans", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra5", en: "Pink princess", tr: "Pembe prenses", scientific: "Philodendron erubescens", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra6", en: "Split leaf philodendron", tr: "Parçalı yaprak filodendron", scientific: "Thaumatophyllum bipinnatifidum", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra7", en: "Silver sword", tr: "Gümüş kılıç", scientific: "Philodendron hastatum", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra8", en: "Chinese money plant", tr: "Çin para bitkisi", scientific: "Pilea peperomioides", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra9", en: "Aluminum plant", tr: "Alüminyum bitkisi", scientific: "Pilea cadierei", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra10", en: "Friendship plant", tr: "Dostluk çiçeği", scientific: "Pilea involucrata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra11", en: "Watermelon peperomia", tr: "Karpuz peperomya", scientific: "Peperomia argyreia", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra12", en: "Baby rubber plant", tr: "Bebek kauçuk", scientific: "Peperomia obtusifolia", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra13", en: "Ripple peperomia", tr: "Dalgalı peperomya", scientific: "Peperomia caperata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra14", en: "String of hearts", tr: "Kalp sarmaşığı", scientific: "Ceropegia woodii", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra15", en: "Goldfish plant", tr: "Japon balığı çiçeği", scientific: "Nematanthus gregarius", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra16", en: "Lipstick plant", tr: "Ruj çiçeği", scientific: "Aeschynanthus radicans", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra17", en: "Purple passion", tr: "Mor kadife", scientific: "Gynura aurantiaca", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra18", en: "Polka dot plant", tr: "Puantiyeli bitki", scientific: "Hypoestes phyllostachya", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra19", en: "Inch plant", tr: "Telgraf çiçeği", scientific: "Tradescantia zebrina", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra20", en: "Purple heart", tr: "Mor telgraf", scientific: "Tradescantia pallida", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra21", en: "Boat lily", tr: "Kayık çiçeği", scientific: "Tradescantia spathacea", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra22", en: "Bamboo palm", tr: "Bambu palmiyesi", scientific: "Chamaedorea seifrizii", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra23", en: "Areca palm", tr: "Areka palmiyesi", scientific: "Dypsis lutescens", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra24", en: "Fishtail palm", tr: "Balık kuyruğu palmiyesi", scientific: "Caryota mitis", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra25", en: "Lady fern", tr: "Dişi eğrelti", scientific: "Athyrium filix-femina", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra26", en: "Staghorn fern", tr: "Geyik boynuzu eğreltisi", scientific: "Platycerium bifurcatum", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra27", en: "Button fern", tr: "Düğme eğrelti", scientific: "Pellaea rotundifolia", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra28", en: "Rabbit foot fern", tr: "Tavşan ayağı eğreltisi", scientific: "Davallia fejeensis", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra29", en: "Blue star fern", tr: "Mavi yıldız eğreltisi", scientific: "Phlebodium aureum", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra30", en: "Zebra plant", tr: "Zebra çiçeği", scientific: "Aphelandra squarrosa", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra31", en: "Coffee plant", tr: "Kahve bitkisi", scientific: "Coffea arabica", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra32", en: "Money tree", tr: "Para ağacı", scientific: "Pachira aquatica", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra33", en: "Dwarf umbrella tree", tr: "Cüce şeflera", scientific: "Heptapleurum arboricola", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra34", en: "Ming aralia", tr: "Ming aralya", scientific: "Polyscias fruticosa", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra35", en: "False aralia", tr: "Yalancı aralya", scientific: "Plerandra elegantissima", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra36", en: "Corn plant", tr: "Mısır drasenası", scientific: "Dracaena fragrans", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra37", en: "Lucky bamboo", tr: "Şans bambusu", scientific: "Dracaena sanderiana", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra38", en: "Ti leaf", tr: "Ti yaprağı", scientific: "Cordyline australis", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra39", en: "Nerve orchid", tr: "Mücevher orkidesi", scientific: "Ludisia discolor", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra40", en: "Dendrobium orchid", tr: "Dendrobium orkidesi", scientific: "Dendrobium nobile", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra41", en: "Cattleya orchid", tr: "Cattleya orkidesi", scientific: "Cattleya labiata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra42", en: "Oncidium orchid", tr: "Dans eden orkide", scientific: "Oncidium spp.", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra43", en: "Bromeliad", tr: "Bromelya", scientific: "Guzmania lingulata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra44", en: "Silver vase plant", tr: "Gümüş vazo", scientific: "Aechmea fasciata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra45", en: "Flaming sword", tr: "Alev kılıcı", scientific: "Vriesea splendens", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra46", en: "Earth star", tr: "Toprak yıldızı", scientific: "Cryptanthus bivittatus", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra47", en: "Bird of paradise", tr: "Cennet kuşu", scientific: "Strelitzia reginae", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra48", en: "White bird of paradise", tr: "Beyaz cennet kuşu", scientific: "Strelitzia nicolai", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra49", en: "Banana plant", tr: "Muz bitkisi", scientific: "Musa acuminata", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra50", en: "African mask", tr: "Afrika maskesi", scientific: "Alocasia × amazonica", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra51", en: "Black velvet alocasia", tr: "Siyah kadife alokasya", scientific: "Alocasia reginula", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra52", en: "Rattlesnake plant", tr: "Çıngıraklı dua çiçeği", scientific: "Goeppertia insignis", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra53", en: "Peacock plant", tr: "Tavus kuşu bitkisi", scientific: "Goeppertia makoyana", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra54", en: "Triostar", tr: "Üç renkli stromanthe", scientific: "Stromanthe thalia", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra55", en: "Never never plant", tr: "Ktenanthe", scientific: "Ctenanthe setosa", lightEN: "Bright, indirect light as a starting point", lightTR: "Başlangıç için parlak dolaylı ışık", checkDays: 7),
        .init(id: "extra56", en: "String of pearls", tr: "İnci kolyesi", scientific: "Curio rowleyanus", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra57", en: "String of bananas", tr: "Muz kolyesi", scientific: "Curio radicans", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra58", en: "Burro tail", tr: "Eşek kuyruğu", scientific: "Sedum morganianum", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra59", en: "Jelly bean plant", tr: "Jelibon sukulent", scientific: "Sedum rubrotinctum", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra60", en: "Panda plant", tr: "Panda bitkisi", scientific: "Kalanchoe tomentosa", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra61", en: "Mother of thousands", tr: "Binlerce yavru", scientific: "Kalanchoe daigremontiana", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra62", en: "Flapjack", tr: "Yassı yaprak kalanşo", scientific: "Kalanchoe luciae", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra63", en: "Zebra haworthia", tr: "Zebra havortya", scientific: "Haworthiopsis attenuata", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra64", en: "Ox tongue", tr: "Öküz dili", scientific: "Gasteria bicolor", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra65", en: "Living stones", tr: "Canlı taşlar", scientific: "Lithops spp.", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra66", en: "Split rock", tr: "Yarık taş", scientific: "Pleiospilos nelii", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra67", en: "Ghost plant", tr: "Hayalet bitki", scientific: "Graptopetalum paraguayense", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra68", en: "Black rose", tr: "Siyah gül sukulent", scientific: "Aeonium arboreum", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra69", en: "Hens and chicks", tr: "Taş gülü", scientific: "Sempervivum tectorum", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra70", en: "Elephant bush", tr: "Fil çalısı", scientific: "Portulacaria afra", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra71", en: "Bunny ears cactus", tr: "Tavşan kulağı kaktüsü", scientific: "Opuntia microdasys", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra72", en: "Golden barrel cactus", tr: "Altın fıçı kaktüsü", scientific: "Echinocactus grusonii", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra73", en: "Moon cactus", tr: "Ay kaktüsü", scientific: "Gymnocalycium mihanovichii", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra74", en: "Star cactus", tr: "Yıldız kaktüsü", scientific: "Astrophytum asterias", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra75", en: "Fairy castle cactus", tr: "Peri kalesi kaktüsü", scientific: "Acanthocereus tetragonus", lightEN: "Bright light; acclimate gradually", lightTR: "Aydınlık; kademeli alıştır", checkDays: 10),
        .init(id: "extra76", en: "Fishbone cactus", tr: "Balık kılçığı kaktüsü", scientific: "Disocactus anguliger", lightEN: "Filtered bright light", lightTR: "Filtrelenmiş parlak ışık", checkDays: 10),
        .init(id: "extra77", en: "Mistletoe cactus", tr: "Ökse otu kaktüsü", scientific: "Rhipsalis baccifera", lightEN: "Filtered bright light", lightTR: "Filtrelenmiş parlak ışık", checkDays: 10),
        .init(id: "extra78", en: "Easter cactus", tr: "Paskalya kaktüsü", scientific: "Rhipsalidopsis gaertneri", lightEN: "Filtered bright light", lightTR: "Filtrelenmiş parlak ışık", checkDays: 10),
        .init(id: "extra79", en: "Rose", tr: "Gül", scientific: "Rosa spp.", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra80", en: "Hydrangea", tr: "Ortanca", scientific: "Hydrangea macrophylla", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra81", en: "Chrysanthemum", tr: "Kasımpatı", scientific: "Chrysanthemum × morifolium", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra82", en: "Marigold", tr: "Kadife çiçeği", scientific: "Tagetes erecta", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra83", en: "Petunia", tr: "Petunya", scientific: "Petunia × atkinsiana", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra84", en: "Pansy", tr: "Hercai menekşe", scientific: "Viola × wittrockiana", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra85", en: "Dahlia", tr: "Yıldız çiçeği", scientific: "Dahlia pinnata", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra86", en: "Zinnia", tr: "Kirli hanım çiçeği", scientific: "Zinnia elegans", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra87", en: "Sunflower", tr: "Ayçiçeği", scientific: "Helianthus annuus", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra88", en: "Snapdragon", tr: "Aslanağzı", scientific: "Antirrhinum majus", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra89", en: "Rosemary", tr: "Biberiye", scientific: "Salvia rosmarinus", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra90", en: "Mint", tr: "Nane", scientific: "Mentha spicata", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra91", en: "Parsley", tr: "Maydanoz", scientific: "Petroselinum crispum", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra92", en: "Sage", tr: "Adaçayı", scientific: "Salvia officinalis", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra93", en: "Oregano", tr: "Mercanköşk", scientific: "Origanum vulgare", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra94", en: "Strawberry", tr: "Çilek", scientific: "Fragaria × ananassa", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra95", en: "Tomato", tr: "Domates", scientific: "Solanum lycopersicum", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra96", en: "Pepper", tr: "Biber", scientific: "Capsicum annuum", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra97", en: "Olive", tr: "Zeytin", scientific: "Olea europaea", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra98", en: "Fig", tr: "İncir", scientific: "Ficus carica", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra99", en: "Bougainvillea", tr: "Begonvil", scientific: "Bougainvillea glabra", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra100", en: "Camellia", tr: "Kamelya", scientific: "Camellia japonica", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra101", en: "Fuchsia", tr: "Küpe çiçeği", scientific: "Fuchsia × hybrida", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra102", en: "Cyclamen", tr: "Siklamen", scientific: "Cyclamen persicum", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra103", en: "Daffodil", tr: "Nergis", scientific: "Narcissus spp.", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3),
        .init(id: "extra104", en: "Tulip", tr: "Lale", scientific: "Tulipa spp.", lightEN: "Outdoor light; check species and climate", lightTR: "Dış mekân ışığı; tür ve iklimi kontrol et", checkDays: 3)
    ]
}
enum AppLanguage {
    static let choices = ["system","en","tr","de","fr","es","it","pt","ru","ja","ko","zh","ar"]
    static var code: String {
        let selected = UserDefaults.standard.string(forKey: "appLanguage") ?? "system"
        let raw = selected == "system" ? (Locale.preferredLanguages.first ?? "en") : selected
        let code = String(raw.prefix(2))
        return choices.contains(code) ? code : "en"
    }
    static let translated: [String: [String: String]] = [
        "Show more": ["de": "Mehr anzeigen", "fr": "Voir plus", "es": "Ver más", "it": "Mostra altro", "pt": "Mostrar mais", "ru": "Показать ещё", "ja": "もっと見る", "ko": "더 보기", "zh": "显示更多", "ar": "عرض المزيد"],
        "Swipe between pages": ["de": "Zwischen Seiten wischen", "fr": "Balayer entre les pages", "es": "Deslizar entre páginas", "it": "Scorri tra le pagine", "pt": "Deslizar entre páginas", "ru": "Перелистывать страницы", "ja": "スワイプでページ移動", "ko": "밀어서 페이지 전환", "zh": "滑动切换页面", "ar": "التنقل بين الصفحات بالسحب"],
        "Drag to reorder": ["de": "Zum Sortieren ziehen", "fr": "Glisser pour réorganiser", "es": "Arrastra para reordenar", "it": "Trascina per riordinare", "pt": "Arrasta para reordenar", "ru": "Перетащить для сортировки", "ja": "ドラッグして並べ替え", "ko": "끌어서 순서 변경", "zh": "拖动以重新排序", "ar": "اسحب لإعادة الترتيب"],
        "Test notification": ["de": "Testbenachrichtigung", "fr": "Notification de test", "es": "Notificación de prueba", "it": "Notifica di prova", "pt": "Notificação de teste", "ru": "Тестовое уведомление", "ja": "テスト通知", "ko": "테스트 알림", "zh": "测试通知", "ar": "إشعار تجريبي"],
        "Monthly backup reminder": ["de": "Monatliche Sicherungserinnerung", "fr": "Rappel de sauvegarde mensuel", "es": "Recordatorio mensual de copia", "it": "Promemoria backup mensile", "pt": "Lembrete mensal de backup", "ru": "Ежемесячное напоминание о копии", "ja": "毎月のバックアップ通知", "ko": "월간 백업 알림", "zh": "每月备份提醒", "ar": "تذكير شهري بالنسخ الاحتياطي"],
        "Plant notifications": ["de": "Pflanzenbenachrichtigungen", "fr": "Notifications de plante", "es": "Notificaciones de planta", "it": "Notifiche della pianta", "pt": "Notificações da planta", "ru": "Уведомления растения", "ja": "植物の通知", "ko": "식물 알림", "zh": "植物通知", "ar": "إشعارات النبات"],
        "Restore an older backup": ["de": "Alte Sicherung wiederherstellen", "fr": "Restaurer une ancienne sauvegarde", "es": "Restaurar copia anterior", "it": "Ripristina backup precedente", "pt": "Restaurar backup anterior", "ru": "Восстановить старую копию", "ja": "以前のバックアップを復元", "ko": "이전 백업 복원", "zh": "恢复旧备份", "ar": "استعادة نسخة احتياطية سابقة"],
        "Export CSV": ["de": "CSV exportieren", "fr": "Exporter CSV", "es": "Exportar CSV", "it": "Esporta CSV", "pt": "Exportar CSV", "ru": "Экспорт CSV", "ja": "CSVを書き出す", "ko": "CSV 내보내기", "zh": "导出 CSV", "ar": "تصدير CSV"],
        "Privacy policy": ["de": "Datenschutzrichtlinie", "fr": "Politique de confidentialité", "es": "Política de privacidad", "it": "Informativa sulla privacy", "pt": "Política de privacidade", "ru": "Политика конфиденциальности", "ja": "プライバシーポリシー", "ko": "개인정보 처리방침", "zh": "隐私政策", "ar": "سياسة الخصوصية"],
        "Help": ["de": "Hilfe", "fr": "Aide", "es": "Ayuda", "it": "Aiuto", "pt": "Ajuda", "ru": "Помощь", "ja": "ヘルプ", "ko": "도움말", "zh": "帮助", "ar": "مساعدة"],
        "Help and FAQ": ["de": "Hilfe und FAQ", "fr": "Aide et FAQ", "es": "Ayuda y preguntas frecuentes", "it": "Aiuto e FAQ", "pt": "Ajuda e FAQ", "ru": "Помощь и вопросы", "ja": "ヘルプとFAQ", "ko": "도움말 및 FAQ", "zh": "帮助与常见问题", "ar": "المساعدة والأسئلة الشائعة"],
        "Feedback and bugs": ["de": "Feedback und Fehler", "fr": "Avis et bugs", "es": "Comentarios y errores", "it": "Feedback e bug", "pt": "Feedback e erros", "ru": "Отзывы и ошибки", "ja": "フィードバックと不具合", "ko": "피드백 및 버그", "zh": "反馈与错误", "ar": "ملاحظات وأخطاء"],
        "Erase local garden data": ["de": "Lokale Gartendaten löschen", "fr": "Effacer les données locales", "es": "Borrar datos locales", "it": "Elimina dati locali", "pt": "Apagar dados locais", "ru": "Удалить локальные данные", "ja": "庭のローカルデータを削除", "ko": "로컬 정원 데이터 삭제", "zh": "删除本地花园数据", "ar": "مسح بيانات الحديقة المحلية"],
        "Filters": ["de": "Filter", "fr": "Filtres", "es": "Filtros", "it": "Filtri", "pt": "Filtros", "ru": "Фильтры", "ja": "フィルター", "ko": "필터", "zh": "筛选", "ar": "عوامل التصفية"],
        "Care type": ["de": "Pflegeart", "fr": "Type de soin", "es": "Tipo de cuidado", "it": "Tipo di cura", "pt": "Tipo de cuidado", "ru": "Тип ухода", "ja": "ケアの種類", "ko": "관리 유형", "zh": "养护类型", "ar": "نوع العناية"],
        "Create garden summary": ["de": "Gartenübersicht erstellen", "fr": "Créer le résumé du jardin", "es": "Crear resumen del jardín", "it": "Crea riepilogo del giardino", "pt": "Criar resumo do jardim", "ru": "Создать сводку сада", "ja": "庭の概要を作成", "ko": "정원 요약 만들기", "zh": "创建花园摘要", "ar": "إنشاء ملخص الحديقة"],
        "Share garden summary": ["de": "Gartenübersicht teilen", "fr": "Partager le résumé du jardin", "es": "Compartir resumen del jardín", "it": "Condividi riepilogo", "pt": "Compartilhar resumo do jardim", "ru": "Поделиться сводкой сада", "ja": "庭の概要を共有", "ko": "정원 요약 공유", "zh": "分享花园摘要", "ar": "مشاركة ملخص الحديقة"],
        "Let's grow together.": ["de": "Lass uns gemeinsam wachsen.", "fr": "Grandissons ensemble.", "es": "Crezcamos juntos.", "it": "Cresciamo insieme.", "pt": "Vamos crescer juntos.", "ru": "Давайте расти вместе.", "ja": "一緒に育てよう。", "ko": "함께 자라요.", "zh": "一起成长吧。", "ar": "لننمُ معًا."],
        "A little care, a little joy.": ["de": "Etwas Pflege, etwas Freude.", "fr": "Un peu de soin, un peu de joie.", "es": "Un poco de cuidado, un poco de alegría.", "it": "Un po’ di cura, un po’ di gioia.", "pt": "Um pouco de cuidado, um pouco de alegria.", "ru": "Немного заботы, немного радости.", "ja": "少しのケア、少しの喜び。", "ko": "작은 돌봄, 작은 기쁨.", "zh": "一点关爱，一点快乐。", "ar": "قليل من العناية، قليل من الفرح."],
        "Start care": ["de": "Pflege starten", "fr": "Commencer les soins", "es": "Iniciar cuidados", "it": "Inizia la cura", "pt": "Iniciar cuidados", "ru": "Начать уход", "ja": "ケアを始める", "ko": "관리 시작", "zh": "开始养护", "ar": "ابدأ العناية"],
        "Photo": ["de": "Foto", "fr": "Photo", "es": "Foto", "it": "Foto", "pt": "Foto", "ru": "Фото", "ja": "写真", "ko": "사진", "zh": "照片", "ar": "صورة"],
        "Scan": ["de": "Scannen", "fr": "Scanner", "es": "Escanear", "it": "Scansiona", "pt": "Digitalizar", "ru": "Сканировать", "ja": "スキャン", "ko": "스캔", "zh": "扫描", "ar": "مسح"],
        "Guide": ["de": "Ratgeber", "fr": "Guide", "es": "Guía", "it": "Guida", "pt": "Guia", "ru": "Руководство", "ja": "ガイド", "ko": "가이드", "zh": "指南", "ar": "دليل"],
        "Paused": ["de": "Pausiert", "fr": "En pause", "es": "En pausa", "it": "In pausa", "pt": "Em pausa", "ru": "Приостановлено", "ja": "一時停止中", "ko": "일시 중지됨", "zh": "已暂停", "ar": "متوقف مؤقتًا"],
        "No results": ["de": "Keine Ergebnisse", "fr": "Aucun résultat", "es": "Sin resultados", "it": "Nessun risultato", "pt": "Sem resultados", "ru": "Нет результатов", "ja": "結果なし", "ko": "검색 결과 없음", "zh": "无结果", "ar": "لا نتائج"],
        "No records yet": ["de": "Noch keine Einträge", "fr": "Aucun enregistrement", "es": "Sin registros", "it": "Nessun registro", "pt": "Sem registros", "ru": "Нет записей", "ja": "記録なし", "ko": "기록 없음", "zh": "暂无记录", "ar": "لا سجلات بعد"],
        "Plant statistics": ["de": "Pflanzenstatistik", "fr": "Statistiques de la plante", "es": "Estadísticas de planta", "it": "Statistiche della pianta", "pt": "Estatísticas da planta", "ru": "Статистика растения", "ja": "植物の統計", "ko": "식물 통계", "zh": "植物统计", "ar": "إحصاءات النبات"],
        "Health status": ["de": "Gesundheitszustand", "fr": "État de santé", "es": "Estado de salud", "it": "Stato di salute", "pt": "Estado de saúde", "ru": "Состояние здоровья", "ja": "健康状態", "ko": "건강 상태", "zh": "健康状态", "ar": "الحالة الصحية"],
        "Resume on": ["de": "Fortsetzen am", "fr": "Reprendre le", "es": "Reanudar el", "it": "Riprendi il", "pt": "Retomar em", "ru": "Возобновить", "ja": "再開日", "ko": "재개일", "zh": "恢复日期", "ar": "تاريخ الاستئناف"],
        "Last exported backup": ["de": "Letzte exportierte Sicherung", "fr": "Dernière sauvegarde exportée", "es": "Última copia exportada", "it": "Ultimo backup esportato", "pt": "Último backup exportado", "ru": "Последняя экспортированная копия", "ja": "最終バックアップ出力", "ko": "마지막 백업 내보내기", "zh": "上次导出备份", "ar": "آخر نسخة احتياطية مصدّرة"],
        "Care reference (RHS)": ["de": "Pflegequelle (RHS)", "fr": "Référence (RHS)", "es": "Referencia (RHS)", "it": "Fonte (RHS)", "pt": "Referência (RHS)", "ru": "Источник (RHS)", "ja": "ケア資料 (RHS)", "ko": "관리 자료 (RHS)", "zh": "养护参考 (RHS)", "ar": "مرجع العناية (RHS)"],
        "Erase garden": ["de": "Garten löschen", "fr": "Effacer le jardin", "es": "Borrar jardín", "it": "Elimina giardino", "pt": "Apagar jardim", "ru": "Удалить сад", "ja": "庭を削除", "ko": "정원 삭제", "zh": "删除花园", "ar": "مسح الحديقة"],
        "Your garden at a glance": ["de": "Dein Garten im Überblick", "fr": "Votre jardin en un coup d’œil", "es": "Tu jardín de un vistazo", "it": "Il tuo giardino in breve", "pt": "Seu jardim em resumo", "ru": "Ваш сад в цифрах", "ja": "庭の概要", "ko": "정원 한눈에 보기", "zh": "花园概览", "ar": "حديقتك في لمحة"],
        "Quick actions": ["de": "Schnellaktionen", "fr": "Actions rapides", "es": "Acciones rápidas", "it": "Azioni rapide", "pt": "Ações rápidas", "ru": "Быстрые действия", "ja": "クイック操作", "ko": "빠른 작업", "zh": "快捷操作", "ar": "إجراءات سريعة"],
        "Search": ["de": "Suche", "fr": "Recherche", "es": "Buscar", "it": "Cerca", "pt": "Pesquisar", "ru": "Поиск", "ja": "検索", "ko": "검색", "zh": "搜索", "ar": "بحث"],
        "Pinned plants": ["de": "Angeheftete Pflanzen", "fr": "Plantes épinglées", "es": "Plantas fijadas", "it": "Piante fissate", "pt": "Plantas fixadas", "ru": "Закреплённые растения", "ja": "固定した植物", "ko": "고정한 식물", "zh": "置顶植物", "ar": "النباتات المثبتة"],
        "Recent activity": ["de": "Letzte Aktivitäten", "fr": "Activité récente", "es": "Actividad reciente", "it": "Attività recente", "pt": "Atividade recente", "ru": "Недавняя активность", "ja": "最近の活動", "ko": "최근 활동", "zh": "最近活动", "ar": "النشاط الأخير"],
        "Healthy": ["de": "Gesund", "fr": "En bonne santé", "es": "Saludable", "it": "Sana", "pt": "Saudável", "ru": "Здоровое", "ja": "健康", "ko": "건강함", "zh": "健康", "ar": "صحي"],
        "Watching": ["de": "Beobachten", "fr": "À surveiller", "es": "En observación", "it": "Da osservare", "pt": "Em observação", "ru": "Наблюдение", "ja": "経過観察", "ko": "관찰 중", "zh": "观察中", "ar": "تحت المراقبة"],
        "Needs care": ["de": "Pflege nötig", "fr": "Soins nécessaires", "es": "Necesita cuidados", "it": "Richiede cure", "pt": "Precisa de cuidados", "ru": "Нужен уход", "ja": "ケアが必要", "ko": "관리 필요", "zh": "需要养护", "ar": "يحتاج عناية"],
        "Not assessed": ["de": "Nicht bewertet", "fr": "Non évalué", "es": "Sin evaluar", "it": "Non valutato", "pt": "Não avaliado", "ru": "Не оценено", "ja": "未評価", "ko": "평가 안 됨", "zh": "未评估", "ar": "لم يتم التقييم"],
        "Plant profile": ["de": "Pflanzenprofil", "fr": "Profil de plante", "es": "Perfil de planta", "it": "Profilo pianta", "pt": "Perfil da planta", "ru": "Профиль растения", "ja": "植物プロフィール", "ko": "식물 프로필", "zh": "植物档案", "ar": "ملف النبات"],
        "Pause reminders": ["de": "Erinnerungen pausieren", "fr": "Suspendre les rappels", "es": "Pausar recordatorios", "it": "Sospendi promemoria", "pt": "Pausar lembretes", "ru": "Приостановить напоминания", "ja": "通知を一時停止", "ko": "알림 일시 중지", "zh": "暂停提醒", "ar": "إيقاف التذكيرات مؤقتًا"],
        "Resume reminders": ["de": "Erinnerungen fortsetzen", "fr": "Reprendre les rappels", "es": "Reanudar recordatorios", "it": "Riprendi promemoria", "pt": "Retomar lembretes", "ru": "Возобновить напоминания", "ja": "通知を再開", "ko": "알림 재개", "zh": "恢复提醒", "ar": "استئناف التذكيرات"],
        "All time": ["de": "Gesamter Zeitraum", "fr": "Depuis le début", "es": "Todo el tiempo", "it": "Da sempre", "pt": "Todo o período", "ru": "За всё время", "ja": "全期間", "ko": "전체 기간", "zh": "全部时间", "ar": "كل الوقت"],
        "This month": ["de": "Diesen Monat", "fr": "Ce mois-ci", "es": "Este mes", "it": "Questo mese", "pt": "Este mês", "ru": "В этом месяце", "ja": "今月", "ko": "이번 달", "zh": "本月", "ar": "هذا الشهر"],
        "Water usage": ["de": "Wasserverbrauch", "fr": "Consommation d’eau", "es": "Consumo de agua", "it": "Consumo d’acqua", "pt": "Consumo de água", "ru": "Расход воды", "ja": "水の使用量", "ko": "물 사용량", "zh": "用水量", "ar": "استهلاك المياه"],
        "Care activity": ["de": "Pflegeaktivität", "fr": "Activité de soins", "es": "Actividad de cuidados", "it": "Attività di cura", "pt": "Atividade de cuidados", "ru": "Активность ухода", "ja": "ケア活動", "ko": "관리 활동", "zh": "养护活动", "ar": "نشاط العناية"],
        "Care types": ["de": "Pflegearten", "fr": "Types de soins", "es": "Tipos de cuidado", "it": "Tipi di cura", "pt": "Tipos de cuidado", "ru": "Виды ухода", "ja": "ケアの種類", "ko": "관리 유형", "zh": "养护类型", "ar": "أنواع العناية"],
        "Rooms": ["de": "Räume", "fr": "Pièces", "es": "Habitaciones", "it": "Stanze", "pt": "Cômodos", "ru": "Комнаты", "ja": "部屋", "ko": "방", "zh": "房间", "ar": "الغرف"],
        "Favorite": ["de": "Favorit", "fr": "Favori", "es": "Favorita", "it": "Preferita", "pt": "Favorita", "ru": "Избранное", "ja": "お気に入り", "ko": "즐겨찾기", "zh": "收藏", "ar": "مفضلة"],
        "Pin to home": ["de": "An Startseite anheften", "fr": "Épingler à l’accueil", "es": "Fijar al inicio", "it": "Fissa alla home", "pt": "Fixar no início", "ru": "Закрепить на главной", "ja": "ホームに固定", "ko": "홈에 고정", "zh": "置顶到首页", "ar": "تثبيت في الرئيسية"],
        "Purchase date": ["de": "Kaufdatum", "fr": "Date d’achat", "es": "Fecha de compra", "it": "Data di acquisto", "pt": "Data de compra", "ru": "Дата покупки", "ja": "購入日", "ko": "구매일", "zh": "购买日期", "ar": "تاريخ الشراء"],
        "Tags": ["de": "Tags", "fr": "Étiquettes", "es": "Etiquetas", "it": "Tag", "pt": "Etiquetas", "ru": "Метки", "ja": "タグ", "ko": "태그", "zh": "标签", "ar": "الوسوم"],
        "Share plant card": ["de": "Pflanzenkarte teilen", "fr": "Partager la fiche", "es": "Compartir tarjeta", "it": "Condividi scheda", "pt": "Compartilhar cartão", "ru": "Поделиться карточкой", "ja": "植物カードを共有", "ko": "식물 카드 공유", "zh": "分享植物卡片", "ar": "مشاركة بطاقة النبات"],
        "Monthly photos": ["de": "Monatsfotos", "fr": "Photos du mois", "es": "Fotos del mes", "it": "Foto del mese", "pt": "Fotos do mês", "ru": "Фото за месяц", "ja": "月別写真", "ko": "월별 사진", "zh": "月度照片", "ar": "صور الشهر"],
        "Bulk schedule": ["de": "Mehrere Pläne ändern", "fr": "Modifier plusieurs plans", "es": "Cambiar varios planes", "it": "Modifica più piani", "pt": "Alterar vários planos", "ru": "Массовое изменение", "ja": "一括スケジュール", "ko": "일괄 일정 변경", "zh": "批量计划", "ar": "تعديل الجداول دفعة واحدة"],
        "Today": ["de": "Heute", "fr": "Aujourd’hui", "es": "Hoy", "it": "Oggi", "pt": "Hoje", "ru": "Сегодня", "ja": "今日", "ko": "오늘", "zh": "今天", "ar": "اليوم"],
        "My plants": ["de": "Meine Pflanzen", "fr": "Mes plantes", "es": "Mis plantas", "it": "Le mie piante", "pt": "Minhas plantas", "ru": "Мои растения", "ja": "植物一覧", "ko": "내 식물", "zh": "我的植物", "ar": "نباتاتي"],
        "Calendar": ["de": "Kalender", "fr": "Calendrier", "es": "Calendario", "it": "Calendario", "pt": "Calendário", "ru": "Календарь", "ja": "カレンダー", "ko": "달력", "zh": "日历", "ar": "التقويم"],
        "Settings": ["de": "Einstellungen", "fr": "Réglages", "es": "Ajustes", "it": "Impostazioni", "pt": "Configurações", "ru": "Настройки", "ja": "設定", "ko": "설정", "zh": "设置", "ar": "الإعدادات"],
        "Language": ["de": "Sprache", "fr": "Langue", "es": "Idioma", "it": "Lingua", "pt": "Idioma", "ru": "Язык", "ja": "言語", "ko": "언어", "zh": "语言", "ar": "اللغة"],
        "System": ["de": "System", "fr": "Système", "es": "Sistema", "it": "Sistema", "pt": "Sistema", "ru": "Система", "ja": "システム", "ko": "시스템", "zh": "系统", "ar": "النظام"],
        "Save": ["de": "Speichern", "fr": "Enregistrer", "es": "Guardar", "it": "Salva", "pt": "Salvar", "ru": "Сохранить", "ja": "保存", "ko": "저장", "zh": "保存", "ar": "حفظ"],
        "Cancel": ["de": "Abbrechen", "fr": "Annuler", "es": "Cancelar", "it": "Annulla", "pt": "Cancelar", "ru": "Отмена", "ja": "キャンセル", "ko": "취소", "zh": "取消", "ar": "إلغاء"],
        "Done": ["de": "Fertig", "fr": "Terminé", "es": "Listo", "it": "Fine", "pt": "Concluído", "ru": "Готово", "ja": "完了", "ko": "완료", "zh": "完成", "ar": "تم"],
        "Delete": ["de": "Löschen", "fr": "Supprimer", "es": "Eliminar", "it": "Elimina", "pt": "Excluir", "ru": "Удалить", "ja": "削除", "ko": "삭제", "zh": "删除", "ar": "حذف"],
        "Edit": ["de": "Bearbeiten", "fr": "Modifier", "es": "Editar", "it": "Modifica", "pt": "Editar", "ru": "Изменить", "ja": "編集", "ko": "편집", "zh": "编辑", "ar": "تعديل"],
        "Add plant": ["de": "Pflanze hinzufügen", "fr": "Ajouter une plante", "es": "Añadir planta", "it": "Aggiungi pianta", "pt": "Adicionar planta", "ru": "Добавить растение", "ja": "植物を追加", "ko": "식물 추가", "zh": "添加植物", "ar": "إضافة نبات"],
        "Plant library": ["de": "Pflanzenbibliothek", "fr": "Bibliothèque de plantes", "es": "Biblioteca de plantas", "it": "Libreria delle piante", "pt": "Biblioteca de plantas", "ru": "Каталог растений", "ja": "植物図鑑", "ko": "식물 도감", "zh": "植物图鉴", "ar": "مكتبة النباتات"],
        "Garden statistics": ["de": "Gartenstatistik", "fr": "Statistiques du jardin", "es": "Estadísticas del jardín", "it": "Statistiche del giardino", "pt": "Estatísticas do jardim", "ru": "Статистика сада", "ja": "庭の統計", "ko": "정원 통계", "zh": "花园统计", "ar": "إحصاءات الحديقة"],
        "Care journal": ["de": "Pflegetagebuch", "fr": "Journal de soins", "es": "Diario de cuidados", "it": "Diario di cura", "pt": "Diário de cuidados", "ru": "Журнал ухода", "ja": "ケア日記", "ko": "관리 일지", "zh": "养护日志", "ar": "سجل العناية"],
        "Watering": ["de": "Gießen", "fr": "Arrosage", "es": "Riego", "it": "Irrigazione", "pt": "Rega", "ru": "Полив", "ja": "水やり", "ko": "물주기", "zh": "浇水", "ar": "الري"],
        "I watered it": ["de": "Ich habe gegossen", "fr": "J’ai arrosé", "es": "He regado", "it": "Ho annaffiato", "pt": "Reguei", "ru": "Я полил", "ja": "水やり済み", "ko": "물을 줬어요", "zh": "已浇水", "ar": "سقيت النبات"],
        "Soil is still moist": ["de": "Erde noch feucht", "fr": "Terre encore humide", "es": "Tierra aún húmeda", "it": "Terreno ancora umido", "pt": "Solo ainda úmido", "ru": "Почва ещё влажная", "ja": "土がまだ湿っている", "ko": "흙이 아직 촉촉해요", "zh": "土壤仍湿润", "ar": "التربة ما زالت رطبة"],
        "Care plans": ["de": "Pflegepläne", "fr": "Plans de soins", "es": "Planes de cuidado", "it": "Piani di cura", "pt": "Planos de cuidados", "ru": "Планы ухода", "ja": "ケア計画", "ko": "관리 계획", "zh": "养护计划", "ar": "خطط العناية"],
        "Notifications": ["de": "Mitteilungen", "fr": "Notifications", "es": "Notificaciones", "it": "Notifiche", "pt": "Notificações", "ru": "Уведомления", "ja": "通知", "ko": "알림", "zh": "通知", "ar": "الإشعارات"],
        "Appearance": ["de": "Darstellung", "fr": "Apparence", "es": "Apariencia", "it": "Aspetto", "pt": "Aparência", "ru": "Внешний вид", "ja": "外観", "ko": "모양", "zh": "外观", "ar": "المظهر"],
        "Theme": ["de": "Design", "fr": "Thème", "es": "Tema", "it": "Tema", "pt": "Tema", "ru": "Тема", "ja": "テーマ", "ko": "테마", "zh": "主题", "ar": "السمة"],
        "Light": ["de": "Hell", "fr": "Clair", "es": "Claro", "it": "Chiaro", "pt": "Claro", "ru": "Светлая", "ja": "ライト", "ko": "라이트", "zh": "浅色", "ar": "فاتح"],
        "Dark": ["de": "Dunkel", "fr": "Sombre", "es": "Oscuro", "it": "Scuro", "pt": "Escuro", "ru": "Тёмная", "ja": "ダーク", "ko": "다크", "zh": "深色", "ar": "داكن"],
        "About": ["de": "Über", "fr": "À propos", "es": "Acerca de", "it": "Informazioni", "pt": "Sobre", "ru": "О приложении", "ja": "情報", "ko": "정보", "zh": "关于", "ar": "حول"],
        "Developer": ["de": "Entwickler", "fr": "Développeur", "es": "Desarrollador", "it": "Sviluppatore", "pt": "Desenvolvedor", "ru": "Разработчик", "ja": "開発者", "ko": "개발자", "zh": "开发者", "ar": "المطور"],
        "Version": ["de": "Version", "fr": "Version", "es": "Versión", "it": "Versione", "pt": "Versão", "ru": "Версия", "ja": "バージョン", "ko": "버전", "zh": "版本", "ar": "الإصدار"],
        "Notes": ["de": "Notizen", "fr": "Notes", "es": "Notas", "it": "Note", "pt": "Notas", "ru": "Заметки", "ja": "メモ", "ko": "메모", "zh": "备注", "ar": "ملاحظات"],
        "Favorites": ["de": "Favoriten", "fr": "Favoris", "es": "Favoritos", "it": "Preferiti", "pt": "Favoritos", "ru": "Избранное", "ja": "お気に入り", "ko": "즐겨찾기", "zh": "收藏", "ar": "المفضلة"],
        "Indoor": ["de": "Innen", "fr": "Intérieur", "es": "Interior", "it": "Interno", "pt": "Interior", "ru": "Комнатные", "ja": "室内", "ko": "실내", "zh": "室内", "ar": "داخلية"],
        "Outdoor": ["de": "Außen", "fr": "Extérieur", "es": "Exterior", "it": "Esterno", "pt": "Exterior", "ru": "Уличные", "ja": "屋外", "ko": "실외", "zh": "室外", "ar": "خارجية"],
        "Succulents": ["de": "Sukkulenten", "fr": "Succulentes", "es": "Suculentas", "it": "Succulente", "pt": "Suculentas", "ru": "Суккуленты", "ja": "多肉植物", "ko": "다육식물", "zh": "多肉植物", "ar": "عصاريات"],
        "Cacti": ["de": "Kakteen", "fr": "Cactus", "es": "Cactus", "it": "Cactus", "pt": "Cactos", "ru": "Кактусы", "ja": "サボテン", "ko": "선인장", "zh": "仙人掌", "ar": "صبار"],
        "All": ["de": "Alle", "fr": "Tous", "es": "Todos", "it": "Tutti", "pt": "Todos", "ru": "Все", "ja": "すべて", "ko": "전체", "zh": "全部", "ar": "الكل"],
        "Search plants": ["de": "Pflanzen suchen", "fr": "Rechercher des plantes", "es": "Buscar plantas", "it": "Cerca piante", "pt": "Buscar plantas", "ru": "Поиск растений", "ja": "植物を検索", "ko": "식물 검색", "zh": "搜索植物", "ar": "البحث عن نباتات"],
        "Watered": ["de": "Gegossen", "fr": "Arrosée", "es": "Regada", "it": "Annaffiata", "pt": "Regada", "ru": "Полито", "ja": "水やり済み", "ko": "물주기 완료", "zh": "已浇水", "ar": "تم الري"],
        "Growth": ["de": "Wachstum", "fr": "Croissance", "es": "Crecimiento", "it": "Crescita", "pt": "Crescimento", "ru": "Рост", "ja": "成長", "ko": "성장", "zh": "生长", "ar": "النمو"],
        "Photo timeline": ["de": "Fotoverlauf", "fr": "Chronologie photo", "es": "Cronología de fotos", "it": "Cronologia foto", "pt": "Linha do tempo de fotos", "ru": "История фото", "ja": "写真の履歴", "ko": "사진 타임라인", "zh": "照片时间线", "ar": "الجدول الزمني للصور"],
        "Backup": ["de": "Sicherung", "fr": "Sauvegarde", "es": "Copia de seguridad", "it": "Backup", "pt": "Backup", "ru": "Резервная копия", "ja": "バックアップ", "ko": "백업", "zh": "备份", "ar": "النسخ الاحتياطي"],
        "Health checklist": ["de": "Gesundheitscheck", "fr": "Bilan de santé", "es": "Control de salud", "it": "Controllo salute", "pt": "Verificação de saúde", "ru": "Проверка здоровья", "ja": "健康チェック", "ko": "건강 확인", "zh": "健康检查", "ar": "فحص الصحة"],
        "QR plant label": ["de": "QR-Pflanzenetikett", "fr": "Étiquette QR", "es": "Etiqueta QR", "it": "Etichetta QR", "pt": "Etiqueta QR", "ru": "QR-этикетка", "ja": "QRラベル", "ko": "QR 라벨", "zh": "二维码标签", "ar": "ملصق QR"],
        "Room": ["de": "Raum", "fr": "Pièce", "es": "Habitación", "it": "Stanza", "pt": "Cômodo", "ru": "Комната", "ja": "部屋", "ko": "방", "zh": "房间", "ar": "الغرفة"],
        "Plant name": ["de": "Pflanzenname", "fr": "Nom de la plante", "es": "Nombre de planta", "it": "Nome pianta", "pt": "Nome da planta", "ru": "Название растения", "ja": "植物名", "ko": "식물 이름", "zh": "植物名称", "ar": "اسم النبات"],
        "New plant": ["de": "Neue Pflanze", "fr": "Nouvelle plante", "es": "Nueva planta", "it": "Nuova pianta", "pt": "Nova planta", "ru": "Новое растение", "ja": "新しい植物", "ko": "새 식물", "zh": "新植物", "ar": "نبات جديد"],
        "Edit plant": ["de": "Pflanze bearbeiten", "fr": "Modifier la plante", "es": "Editar planta", "it": "Modifica pianta", "pt": "Editar planta", "ru": "Изменить растение", "ja": "植物を編集", "ko": "식물 편집", "zh": "编辑植物", "ar": "تعديل النبات"],
        "Care history": ["de": "Pflegeverlauf", "fr": "Historique des soins", "es": "Historial de cuidados", "it": "Cronologia cure", "pt": "Histórico de cuidados", "ru": "История ухода", "ja": "ケア履歴", "ko": "관리 기록", "zh": "养护历史", "ar": "سجل العناية"],
        "Other care": ["de": "Andere Pflege", "fr": "Autres soins", "es": "Otros cuidados", "it": "Altre cure", "pt": "Outros cuidados", "ru": "Другой уход", "ja": "その他のケア", "ko": "기타 관리", "zh": "其他养护", "ar": "عناية أخرى"],
        "Wishlist": ["de": "Wunschliste", "fr": "Liste de souhaits", "es": "Lista de deseos", "it": "Lista desideri", "pt": "Lista de desejos", "ru": "Список желаний", "ja": "欲しい植物", "ko": "위시리스트", "zh": "心愿单", "ar": "قائمة الرغبات"],
        "Plant archive": ["de": "Pflanzenarchiv", "fr": "Archives des plantes", "es": "Archivo de plantas", "it": "Archivio piante", "pt": "Arquivo de plantas", "ru": "Архив растений", "ja": "植物アーカイブ", "ko": "식물 보관함", "zh": "植物档案", "ar": "أرشيف النباتات"],
        "Shortcuts": ["de": "Kurzbefehle", "fr": "Raccourcis", "es": "Atajos", "it": "Comandi rapidi", "pt": "Atalhos", "ru": "Команды", "ja": "ショートカット", "ko": "단축어", "zh": "快捷指令", "ar": "الاختصارات"],
        "Explore": ["de": "Entdecken", "fr": "Explorer", "es": "Explorar", "it": "Esplora", "pt": "Explorar", "ru": "Обзор", "ja": "探索", "ko": "탐색", "zh": "探索", "ar": "استكشف"],
        "Privacy": ["de": "Datenschutz", "fr": "Confidentialité", "es": "Privacidad", "it": "Privacy", "pt": "Privacidade", "ru": "Конфиденциальность", "ja": "プライバシー", "ko": "개인정보", "zh": "隐私", "ar": "الخصوصية"],
        "Show less": ["de": "Weniger anzeigen", "fr": "Voir moins", "es": "Ver menos", "it": "Mostra meno", "pt": "Mostrar menos", "ru": "Свернуть", "ja": "閉じる", "ko": "접기", "zh": "收起", "ar": "عرض أقل"],
        "Select": ["de": "Auswählen", "fr": "Choisir", "es": "Seleccionar", "it": "Seleziona", "pt": "Selecionar", "ru": "Выбрать", "ja": "選択", "ko": "선택", "zh": "选择", "ar": "اختيار"]
    ]
    // Complete library guidance and new experience controls. Scientific names are never translated.
    // Local common names where available; otherwise the internationally stable scientific name.
    static let speciesNames: [String: [String: String]] = [
        "monstera": ["de": "Monstera", "fr": "Monstéra", "es": "Monstera", "it": "Monstera", "pt": "Monstera", "ru": "Монстера", "ja": "モンステラ", "ko": "몬스테라", "zh": "龟背竹", "ar": "مونستيرا"],
        "snake": ["de": "Bogenhanf", "fr": "Sansevière", "es": "Lengua de suegra", "it": "Sansevieria", "pt": "Espada-de-são-jorge", "ru": "Сансевиерия", "ja": "サンスベリア", "ko": "산세베리아", "zh": "虎尾兰", "ar": "لسان الحماة"],
        "pothos": ["de": "Efeutute", "fr": "Pothos", "es": "Poto", "it": "Pothos", "pt": "Jiboia", "ru": "Эпипремнум", "ja": "ポトス", "ko": "스킨답서스", "zh": "绿萝", "ar": "بوتس"],
        "orchid": ["de": "Schmetterlingsorchidee", "fr": "Orchidée papillon", "es": "Orquídea mariposa", "it": "Orchidea falena", "pt": "Orquídea-borboleta", "ru": "Фаленопсис", "ja": "コチョウラン", "ko": "호접란", "zh": "蝴蝶兰", "ar": "أوركيد الفراشة"],
        "spider": ["de": "Grünlilie", "fr": "Chlorophytum", "es": "Cinta", "it": "Falangio", "pt": "Clorofito", "ru": "Хлорофитум", "ja": "オリヅルラン", "ko": "접란", "zh": "吊兰", "ar": "نبات العنكبوت"],
        "jade": ["de": "Geldbaum", "fr": "Arbre de jade", "es": "Árbol de jade", "it": "Albero di giada", "pt": "Planta-jade", "ru": "Толстянка", "ja": "カネノナルキ", "ko": "염좌", "zh": "玉树", "ar": "نبات اليشم"],
        "zz": ["de": "Glücksfeder", "fr": "Zamioculcas", "es": "Zamioculca", "it": "Zamioculcas", "pt": "Zamioculca", "ru": "Замиокулькас", "ja": "ザミオクルカス", "ko": "금전수", "zh": "金钱树", "ar": "زاميوكولكاس"],
        "peace": ["de": "Einblatt", "fr": "Spathiphyllum", "es": "Espatifilo", "it": "Spathiphyllum", "pt": "Lírio-da-paz", "ru": "Спатифиллум", "ja": "スパティフィラム", "ko": "스파티필름", "zh": "白掌", "ar": "زنبق السلام"],
        "rubber": ["de": "Gummibaum", "fr": "Ficus caoutchouc", "es": "Árbol del caucho", "it": "Ficus elastica", "pt": "Figueira-borracha", "ru": "Фикус каучуконосный", "ja": "インドゴムノキ", "ko": "인도고무나무", "zh": "橡皮树", "ar": "شجرة المطاط"],
        "fiddle": ["de": "Geigenfeige", "fr": "Figuier lyre", "es": "Higuera lira", "it": "Ficus lyrata", "pt": "Figueira-lira", "ru": "Фикус лировидный", "ja": "カシワバゴムノキ", "ko": "떡갈고무나무", "zh": "琴叶榕", "ar": "فيكس ليراتا"],
        "palm": ["de": "Bergpalme", "fr": "Palmier nain", "es": "Palmera de salón", "it": "Camedorea", "pt": "Palmeira-chamaedórea", "ru": "Хамедорея", "ja": "テーブルヤシ", "ko": "테이블야자", "zh": "袖珍椰子", "ar": "نخيل الصالون"],
        "peperomia": ["de": "Zwergpfeffer", "fr": "Pépéromia", "es": "Peperomia", "it": "Peperomia", "pt": "Peperômia", "ru": "Пеперомия", "ja": "ペペロミア", "ko": "페페로미아", "zh": "椒草", "ar": "بيبيروميا"],
        "aglaonema": ["de": "Kolbenfaden", "fr": "Aglaonéma", "es": "Aglaonema", "it": "Aglaonema", "pt": "Aglaonema", "ru": "Аглаонема", "ja": "アグラオネマ", "ko": "아글라오네마", "zh": "粗肋草", "ar": "أجلونيما"],
        "syngonium": ["de": "Syngonium", "fr": "Syngonium", "es": "Singonio", "it": "Singonio", "pt": "Singônio", "ru": "Сингониум", "ja": "シンゴニウム", "ko": "싱고니움", "zh": "合果芋", "ar": "سينغونيوم"],
        "hoya": ["de": "Wachsblume", "fr": "Fleur de cire", "es": "Flor de cera", "it": "Fiore di cera", "pt": "Flor-de-cera", "ru": "Хойя", "ja": "サクララン", "ko": "호야", "zh": "球兰", "ar": "هويا"],
        "schefflera": ["de": "Strahlenaralie", "fr": "Scheffléra", "es": "Cheflera", "it": "Schefflera", "pt": "Cheflera", "ru": "Шеффлера", "ja": "シェフレラ", "ko": "쉐플레라", "zh": "鹅掌柴", "ar": "شيفليرا"],
        "kalanchoe": ["de": "Kalanchoe", "fr": "Kalanchoé", "es": "Kalanchoe", "it": "Kalanchoe", "pt": "Calanchoê", "ru": "Каланхоэ", "ja": "カランコエ", "ko": "칼랑코에", "zh": "长寿花", "ar": "كالانشو"],
        "castiron": ["de": "Schusterpalme", "fr": "Aspidistra", "es": "Aspidistra", "it": "Aspidistra", "pt": "Aspidistra", "ru": "Аспидистра", "ja": "ハラン", "ko": "엽란", "zh": "一叶兰", "ar": "أسبيدسترا"],
        "ponytail": ["de": "Elefantenfuß", "fr": "Pied d’éléphant", "es": "Pata de elefante", "it": "Pianta mangiafumo", "pt": "Pata-de-elefante", "ru": "Нолина", "ja": "トックリラン", "ko": "덕구리란", "zh": "酒瓶兰", "ar": "قدم الفيل"],
        "dieffenbachia": ["de": "Dieffenbachie", "fr": "Dieffenbachia", "es": "Dieffenbachia", "it": "Dieffenbachia", "pt": "Comigo-ninguém-pode", "ru": "Диффенбахия", "ja": "ディフェンバキア", "ko": "디펜바키아", "zh": "花叶万年青", "ar": "ديفنباخيا"],
        "dracaena": ["de": "Drachenbaum", "fr": "Dragonnier", "es": "Drácena", "it": "Dracena", "pt": "Dracena", "ru": "Драцена", "ja": "ドラセナ", "ko": "드라세나", "zh": "龙血树", "ar": "دراسينا"],
        "ivy": ["de": "Efeu", "fr": "Lierre", "es": "Hiedra", "it": "Edera", "pt": "Hera", "ru": "Плющ", "ja": "アイビー", "ko": "아이비", "zh": "常春藤", "ar": "لبلاب"],
        "kentia": ["de": "Kentia-Palme", "fr": "Kentia", "es": "Kentia", "it": "Kenzia", "pt": "Palmeira-kentia", "ru": "Кентия", "ja": "ケンチャヤシ", "ko": "켄차야자", "zh": "肯氏椰子", "ar": "نخيل كنتيا"],
        "homalomena": ["de": "Homalomena", "fr": "Homaloména", "es": "Homalomena", "it": "Homalomena", "pt": "Homalomena", "ru": "Хомаломена", "ja": "ホマロメナ", "ko": "호말로메나", "zh": "千年健", "ar": "هومالومينا"],
        "philodendron": ["de": "Herzblatt-Philodendron", "fr": "Philodendron grimpant", "es": "Filodendro de corazón", "it": "Filodendro a cuore", "pt": "Filodendro-coração", "ru": "Филодендрон сердцелистный", "ja": "ヒメカズラ", "ko": "하트잎 필로덴드론", "zh": "心叶蔓绿绒", "ar": "فيلوديندرون قلبي"],
        "rhapis": ["de": "Steckenpalme", "fr": "Palmier bambou", "es": "Palmera rafis", "it": "Palma rapis", "pt": "Palmeira-ráfis", "ru": "Рапис", "ja": "カンノンチク", "ko": "관음죽", "zh": "棕竹", "ar": "نخيل رافيس"],
        "amaryllis": ["de": "Amaryllis", "fr": "Amaryllis", "es": "Amarilis", "it": "Amarillide", "pt": "Amarílis", "ru": "Амариллис", "ja": "アマリリス", "ko": "아마릴리스", "zh": "朱顶红", "ar": "أمارلس"],
        "alocasia": ["de": "Alokasie", "fr": "Alocasia", "es": "Alocasia", "it": "Alocasia", "pt": "Alocásia", "ru": "Алоказия", "ja": "クワズイモ", "ko": "알로카시아", "zh": "海芋", "ar": "ألوكاسيا"],
        "norfolk": ["de": "Zimmertanne", "fr": "Araucaria de Norfolk", "es": "Araucaria de Norfolk", "it": "Araucaria di Norfolk", "pt": "Pinheiro-de-norfolk", "ru": "Араукария", "ja": "シマナンヨウスギ", "ko": "아라우카리아", "zh": "异叶南洋杉", "ar": "أروكاريا"],
        "asparagus": ["de": "Zierspargel", "fr": "Asparagus d’ornement", "es": "Esparraguera ornamental", "it": "Asparago ornamentale", "pt": "Aspargo ornamental", "ru": "Аспарагус", "ja": "アスパラガス", "ko": "아스파라거스", "zh": "武竹", "ar": "هليون زينة"],
        "boston": ["de": "Schwertfarn", "fr": "Fougère de Boston", "es": "Helecho de Boston", "it": "Felce di Boston", "pt": "Samambaia", "ru": "Нефролепис", "ja": "タマシダ", "ko": "보스턴고사리", "zh": "肾蕨", "ar": "سرخس بوسطن"],
        "maidenhair": ["de": "Frauenhaarfarn", "fr": "Capillaire", "es": "Culantrillo", "it": "Capelvenere", "pt": "Avenca", "ru": "Адиантум", "ja": "アジアンタム", "ko": "아디안텀", "zh": "铁线蕨", "ar": "كزبرة البئر"],
        "birdsnest": ["de": "Nestfarn", "fr": "Fougère nid-d’oiseau", "es": "Helecho nido de ave", "it": "Felce a nido d’uccello", "pt": "Asplênio", "ru": "Асплениум гнездовой", "ja": "オオタニワタリ", "ko": "아스플레니움", "zh": "鸟巢蕨", "ar": "سرخس عش الطائر"],
        "weepingfig": ["de": "Birkenfeige", "fr": "Ficus pleureur", "es": "Ficus benjamina", "it": "Fico beniamino", "pt": "Ficus-benjamim", "ru": "Фикус Бенджамина", "ja": "ベンジャミン", "ko": "벤자민고무나무", "zh": "垂叶榕", "ar": "فيكس بنجامينا"],
        "begonia": ["de": "Begonie", "fr": "Bégonia", "es": "Begonia", "it": "Begonia", "pt": "Begônia", "ru": "Бегония", "ja": "ベゴニア", "ko": "베고니아", "zh": "秋海棠", "ar": "بيغونيا"],
        "rex": ["de": "Königsbegonie", "fr": "Bégonia rex", "es": "Begonia rex", "it": "Begonia rex", "pt": "Begônia rex", "ru": "Бегония рекс", "ja": "レックスベゴニア", "ko": "렉스베고니아", "zh": "彩叶秋海棠", "ar": "بيغونيا ريكس"],
        "cissus": ["de": "Klimme", "fr": "Cissus", "es": "Ciso", "it": "Cisso", "pt": "Cisso", "ru": "Циссус", "ja": "シッサス", "ko": "시서스", "zh": "白粉藤", "ar": "سيسوس"],
        "aucuba": ["de": "Aukube", "fr": "Aucuba du Japon", "es": "Aucuba japonesa", "it": "Aucuba giapponese", "pt": "Aucuba", "ru": "Аукуба", "ja": "アオキ", "ko": "식나무", "zh": "桃叶珊瑚", "ar": "أوكوبا"],
        "croton": ["de": "Kroton", "fr": "Croton", "es": "Crotón", "it": "Croton", "pt": "Cróton", "ru": "Кротон", "ja": "クロトン", "ko": "크로톤", "zh": "变叶木", "ar": "كروتون"],
        "episcia": ["de": "Episzie", "fr": "Épiscia", "es": "Episcia", "it": "Episcia", "pt": "Episcia", "ru": "Эписция", "ja": "エピスシア", "ko": "에피스시아", "zh": "喜荫花", "ar": "إبيسيا"],
        "rope": ["de": "Kräuselige Wachsblume", "fr": "Hoya compacta", "es": "Hoya compacta", "it": "Hoya compacta", "pt": "Hoya compacta", "ru": "Хойя компакта", "ja": "ホヤ コンパクタ", "ko": "호야 콤팩타", "zh": "卷叶球兰", "ar": "هويا كومباكتا"],
        "aloe": ["de": "Echte Aloe", "fr": "Aloès vera", "es": "Aloe vera", "it": "Aloe vera", "pt": "Babosa", "ru": "Алоэ вера", "ja": "アロエベラ", "ko": "알로에 베라", "zh": "库拉索芦荟", "ar": "ألوفيرا"],
        "echeveria": ["de": "Echeverie", "fr": "Échevéria", "es": "Echeveria", "it": "Echeveria", "pt": "Echevéria", "ru": "Эхеверия", "ja": "エケベリア", "ko": "에케베리아", "zh": "拟石莲花", "ar": "إشيفيريا"],
        "haworthia": ["de": "Haworthie", "fr": "Haworthia", "es": "Haworthia", "it": "Haworthia", "pt": "Haworthia", "ru": "Хавортия", "ja": "ハオルチア", "ko": "하월시아", "zh": "瓦苇", "ar": "هاوورثيا"],
        "mammillaria": ["de": "Warzenkaktus", "fr": "Mammillaria", "es": "Mammillaria", "it": "Mammillaria", "pt": "Mammillaria", "ru": "Маммиллярия", "ja": "マミラリア", "ko": "마밀라리아", "zh": "乳突球属", "ar": "ماميلاريا"],
        "lemon": ["de": "Meyer-Zitrone", "fr": "Citronnier Meyer", "es": "Limón Meyer", "it": "Limone Meyer", "pt": "Limão Meyer", "ru": "Лимон Мейера", "ja": "マイヤーレモン", "ko": "메이어 레몬", "zh": "迈耶柠檬", "ar": "ليمون ماير"],
        "kumquat": ["de": "Kumquat", "fr": "Kumquat", "es": "Kumquat", "it": "Kumquat", "pt": "Kumquat", "ru": "Кумкват", "ja": "キンカン", "ko": "금귤", "zh": "金橘", "ar": "كمكوات"],
        "calamondin": ["de": "Calamondinorange", "fr": "Calamondin", "es": "Calamondín", "it": "Calamondino", "pt": "Calamondim", "ru": "Каламондин", "ja": "カラマンシー", "ko": "깔라만시", "zh": "四季橘", "ar": "كالاموندين"],
        "hibiscus": ["de": "Chinesischer Roseneibisch", "fr": "Hibiscus de Chine", "es": "Hibisco chino", "it": "Ibisco cinese", "pt": "Hibisco", "ru": "Гибискус китайский", "ja": "ハイビスカス", "ko": "하이비스커스", "zh": "扶桑", "ar": "كركديه صيني"],
        "basil": ["de": "Basilikum", "fr": "Basilic", "es": "Albahaca", "it": "Basilico", "pt": "Manjericão", "ru": "Базилик", "ja": "バジル", "ko": "바질", "zh": "罗勒", "ar": "ريحان"],
        "thyme": ["de": "Thymian", "fr": "Thym", "es": "Tomillo", "it": "Timo", "pt": "Tomilho", "ru": "Тимьян", "ja": "タイム", "ko": "타임", "zh": "百里香", "ar": "زعتر"],
        "lavender": ["de": "Lavendel", "fr": "Lavande", "es": "Lavanda", "it": "Lavanda", "pt": "Lavanda", "ru": "Лаванда", "ja": "ラベンダー", "ko": "라벤더", "zh": "薰衣草", "ar": "لافندر"],
        "cordyline": ["de": "Keulenlilie", "fr": "Cordyline", "es": "Cordiline", "it": "Cordilinea", "pt": "Cordiline", "ru": "Кордилина", "ja": "コルジリネ", "ko": "코르딜리네", "zh": "朱蕉", "ar": "كورديلين"],
        "epiphyllum": ["de": "Blattkaktus", "fr": "Cactus orchidée", "es": "Cactus orquídea", "it": "Cactus orchidea", "pt": "Cacto-orquídea", "ru": "Эпифиллум", "ja": "クジャクサボテン", "ko": "공작선인장", "zh": "昙花属", "ar": "إبيفيلوم"],
        "gardenia": ["de": "Gardenie", "fr": "Gardénia", "es": "Gardenia", "it": "Gardenia", "pt": "Gardênia", "ru": "Гардения", "ja": "クチナシ", "ko": "치자나무", "zh": "栀子", "ar": "غاردينيا"],
        "jasmine": ["de": "Jasmin", "fr": "Jasmin", "es": "Jazmín", "it": "Gelsomino", "pt": "Jasmim", "ru": "Жасмин", "ja": "ジャスミン", "ko": "재스민", "zh": "茉莉", "ar": "ياسمين"],
        "geranium": ["de": "Geranie", "fr": "Géranium", "es": "Geranio", "it": "Geranio", "pt": "Gerânio", "ru": "Герань", "ja": "ゼラニウム", "ko": "제라늄", "zh": "天竺葵", "ar": "إبرة الراعي"],
        "poinsettia": ["de": "Weihnachtsstern", "fr": "Poinsettia", "es": "Flor de Pascua", "it": "Stella di Natale", "pt": "Bico-de-papagaio", "ru": "Пуансеттия", "ja": "ポインセチア", "ko": "포인세티아", "zh": "一品红", "ar": "نجمة الميلاد"],
        "azalea": ["de": "Azalee", "fr": "Azalée", "es": "Azalea", "it": "Azalea", "pt": "Azaleia", "ru": "Азалия", "ja": "アザレア", "ko": "아잘레아", "zh": "杜鹃花", "ar": "أزاليا"],
        "caladium": ["de": "Kaladie", "fr": "Caladium", "es": "Caladio", "it": "Caladio", "pt": "Caládio", "ru": "Каладиум", "ja": "カラジウム", "ko": "칼라디움", "zh": "彩叶芋", "ar": "كالاديوم"],
        "anthurium": ["de": "Flamingoblume", "fr": "Anthurium", "es": "Anturio", "it": "Anturio", "pt": "Antúrio", "ru": "Антуриум", "ja": "アンスリウム", "ko": "안스리움", "zh": "花烛", "ar": "أنثوريوم"],
        "calla": ["de": "Calla", "fr": "Arum d’Éthiopie", "es": "Cala", "it": "Calla", "pt": "Copo-de-leite", "ru": "Калла", "ja": "カラー", "ko": "칼라", "zh": "马蹄莲", "ar": "كالا"],
        "colocasia": ["de": "Taro", "fr": "Taro", "es": "Taro", "it": "Taro", "pt": "Inhame", "ru": "Таро", "ja": "サトイモ", "ko": "토란", "zh": "芋头", "ar": "قلقاس"],
        "africanviolet": ["de": "Usambaraveilchen", "fr": "Violette africaine", "es": "Violeta africana", "it": "Violetta africana", "pt": "Violeta-africana", "ru": "Сенполия", "ja": "セントポーリア", "ko": "아프리칸 바이올렛", "zh": "非洲紫罗兰", "ar": "البنفسج الأفريقي"],
        "christmas": ["de": "Weihnachtskaktus", "fr": "Cactus de Noël", "es": "Cactus de Navidad", "it": "Cactus di Natale", "pt": "Flor-de-maio", "ru": "Декабрист", "ja": "シャコバサボテン", "ko": "게발선인장", "zh": "蟹爪兰", "ar": "صبار عيد الميلاد"],
        "fittonia": ["de": "Fittonie", "fr": "Fittonia", "es": "Fitonia", "it": "Fittonia", "pt": "Fitônia", "ru": "Фиттония", "ja": "フィットニア", "ko": "핏토니아", "zh": "网纹草", "ar": "فيتونيا"],
        "calathea": ["de": "Korbmarante", "fr": "Calathéa", "es": "Calatea", "it": "Calatea", "pt": "Calatéia", "ru": "Калатея", "ja": "カラテア", "ko": "칼라테아", "zh": "竹芋", "ar": "كالاتيا"],
        "maranta": ["de": "Maranta", "fr": "Maranta", "es": "Maranta", "it": "Maranta", "pt": "Maranta", "ru": "Маранта", "ja": "マランタ", "ko": "마란타", "zh": "祈祷竹芋", "ar": "مارانتا"],
        "extra8": ["de": "Ufopflanze", "fr": "Plante à monnaie chinoise", "es": "Planta del dinero china", "it": "Pianta delle monete cinesi", "pt": "Planta-do-dinheiro-chinesa", "ru": "Пилея пеперомиевидная", "ja": "ピレア・ペペロミオイデス", "ko": "필레아 페페로미오이데스", "zh": "圆叶冷水花", "ar": "نبات النقود الصيني"],
        "extra22": ["de": "Bambuspalme", "fr": "Palmier bambou", "es": "Palmera bambú", "it": "Palma bambù", "pt": "Palmeira-bambu", "ru": "Бамбуковая пальма", "ja": "バンブーパーム", "ko": "대나무야자", "zh": "竹茎椰子", "ar": "نخيل الخيزران"],
        "extra23": ["de": "Goldfruchtpalme", "fr": "Palmier aréca", "es": "Palmera areca", "it": "Palma areca", "pt": "Palmeira-areca", "ru": "Арека", "ja": "アレカヤシ", "ko": "아레카야자", "zh": "散尾葵", "ar": "نخيل أريكا"],
        "extra31": ["de": "Kaffeepflanze", "fr": "Caféier", "es": "Cafeto", "it": "Pianta del caffè", "pt": "Cafeeiro", "ru": "Кофейное дерево", "ja": "コーヒーノキ", "ko": "커피나무", "zh": "咖啡树", "ar": "شجرة القهوة"],
        "extra32": ["de": "Glückskastanie", "fr": "Pachira", "es": "Pachira", "it": "Pachira", "pt": "Pachira", "ru": "Пахира", "ja": "パキラ", "ko": "파키라", "zh": "发财树", "ar": "باشيرا"],
        "extra37": ["de": "Glücksbambus", "fr": "Bambou de la chance", "es": "Bambú de la suerte", "it": "Bambù della fortuna", "pt": "Bambu-da-sorte", "ru": "Счастливый бамбук", "ja": "ミリオンバンブー", "ko": "개운죽", "zh": "富贵竹", "ar": "بامبو الحظ"],
        "extra40": ["de": "Dendrobium-Orchidee", "fr": "Orchidée dendrobium", "es": "Orquídea dendrobium", "it": "Orchidea dendrobium", "pt": "Orquídea dendrobium", "ru": "Дендробиум", "ja": "デンドロビウム", "ko": "덴드로비움", "zh": "石斛兰", "ar": "أوركيد ديندروبيوم"],
        "extra41": ["de": "Cattleya-Orchidee", "fr": "Orchidée cattleya", "es": "Orquídea cattleya", "it": "Orchidea cattleya", "pt": "Orquídea cattleya", "ru": "Каттлея", "ja": "カトレア", "ko": "카틀레야", "zh": "卡特兰", "ar": "أوركيد كاتليا"],
        "extra42": ["de": "Oncidium-Orchidee", "fr": "Orchidée oncidium", "es": "Orquídea oncidium", "it": "Orchidea oncidium", "pt": "Orquídea oncidium", "ru": "Онцидиум", "ja": "オンシジューム", "ko": "온시디움", "zh": "文心兰", "ar": "أوركيد أونسيديوم"],
        "extra43": ["de": "Bromelie", "fr": "Broméliacée", "es": "Bromelia", "it": "Bromelia", "pt": "Bromélia", "ru": "Бромелия", "ja": "ブロメリア", "ko": "브로멜리아", "zh": "凤梨科植物", "ar": "بروميليا"],
        "extra47": ["de": "Paradiesvogelblume", "fr": "Oiseau de paradis", "es": "Ave del paraíso", "it": "Uccello del paradiso", "pt": "Ave-do-paraíso", "ru": "Стрелиция", "ja": "ストレリチア", "ko": "극락조화", "zh": "鹤望兰", "ar": "عصفور الجنة"],
        "extra49": ["de": "Bananenpflanze", "fr": "Bananier", "es": "Bananera", "it": "Banano", "pt": "Bananeira", "ru": "Банан", "ja": "バナナ", "ko": "바나나", "zh": "香蕉", "ar": "موز"],
        "extra56": ["de": "Erbsenpflanze", "fr": "Collier de perles", "es": "Rosario", "it": "Pianta del rosario", "pt": "Colar-de-pérolas", "ru": "Крестовник Роули", "ja": "グリーンネックレス", "ko": "녹영", "zh": "佛珠", "ar": "سلسلة اللؤلؤ"],
        "extra58": ["de": "Affenschwanz", "fr": "Queue d’âne", "es": "Cola de burro", "it": "Coda d’asino", "pt": "Rabo-de-burro", "ru": "Очиток Моргана", "ja": "ビアホップ", "ko": "청옥", "zh": "玉缀", "ar": "ذيل الحمار"],
        "extra65": ["de": "Lebende Steine", "fr": "Pierres vivantes", "es": "Piedras vivas", "it": "Pietre viventi", "pt": "Pedras-vivas", "ru": "Литопсы", "ja": "リトープス", "ko": "리톱스", "zh": "生石花", "ar": "الحجارة الحية"],
        "extra70": ["de": "Elefantenbusch", "fr": "Pourpier en arbre", "es": "Portulacaria", "it": "Portulacaria", "pt": "Portulacária", "ru": "Портулакария", "ja": "ポーチュラカリア", "ko": "아악무", "zh": "马齿苋树", "ar": "شجيرة الفيل"],
        "extra71": ["de": "Hasenohrkaktus", "fr": "Oreilles de lapin", "es": "Orejas de conejo", "it": "Orecchie di coniglio", "pt": "Orelha-de-coelho", "ru": "Опунция мелковолосистая", "ja": "バニーカクタス", "ko": "토끼귀선인장", "zh": "白桃扇", "ar": "صبار أذن الأرنب"],
        "extra72": ["de": "Goldkugelkaktus", "fr": "Coussin de belle-mère", "es": "Asiento de suegra", "it": "Cuscino della suocera", "pt": "Cadeira-de-sogra", "ru": "Эхинокактус Грузона", "ja": "キンシャチ", "ko": "금호선인장", "zh": "金琥", "ar": "الصبار البرميلي الذهبي"],
        "extra73": ["de": "Mondkaktus", "fr": "Cactus lune", "es": "Cactus luna", "it": "Cactus luna", "pt": "Cacto-lua", "ru": "Лунный кактус", "ja": "ヒボタン", "ko": "비모란", "zh": "绯牡丹", "ar": "صبار القمر"],
        "extra79": ["de": "Rose", "fr": "Rose", "es": "Rosa", "it": "Rosa", "pt": "Rosa", "ru": "Роза", "ja": "バラ", "ko": "장미", "zh": "月季", "ar": "ورد"],
        "extra80": ["de": "Hortensie", "fr": "Hortensia", "es": "Hortensia", "it": "Ortensia", "pt": "Hortênsia", "ru": "Гортензия", "ja": "アジサイ", "ko": "수국", "zh": "绣球", "ar": "كوبية"],
        "extra81": ["de": "Chrysantheme", "fr": "Chrysanthème", "es": "Crisantemo", "it": "Crisantemo", "pt": "Crisântemo", "ru": "Хризантема", "ja": "キク", "ko": "국화", "zh": "菊花", "ar": "أقحوان"],
        "extra82": ["de": "Studentenblume", "fr": "Œillet d’Inde", "es": "Tagete", "it": "Tagete", "pt": "Tagetes", "ru": "Бархатцы", "ja": "マリーゴールド", "ko": "메리골드", "zh": "万寿菊", "ar": "قطيفة"],
        "extra83": ["de": "Petunie", "fr": "Pétunia", "es": "Petunia", "it": "Petunia", "pt": "Petúnia", "ru": "Петуния", "ja": "ペチュニア", "ko": "페튜니아", "zh": "矮牵牛", "ar": "بيتونيا"],
        "extra84": ["de": "Stiefmütterchen", "fr": "Pensée", "es": "Pensamiento", "it": "Viola del pensiero", "pt": "Amor-perfeito", "ru": "Анютины глазки", "ja": "パンジー", "ko": "팬지", "zh": "三色堇", "ar": "زهرة الثالوث"],
        "extra85": ["de": "Dahlie", "fr": "Dahlia", "es": "Dalia", "it": "Dalia", "pt": "Dália", "ru": "Георгин", "ja": "ダリア", "ko": "달리아", "zh": "大丽花", "ar": "داليا"],
        "extra86": ["de": "Zinnie", "fr": "Zinnia", "es": "Zinnia", "it": "Zinnia", "pt": "Zínia", "ru": "Цинния", "ja": "ジニア", "ko": "백일홍", "zh": "百日菊", "ar": "زينيا"],
        "extra87": ["de": "Sonnenblume", "fr": "Tournesol", "es": "Girasol", "it": "Girasole", "pt": "Girassol", "ru": "Подсолнечник", "ja": "ヒマワリ", "ko": "해바라기", "zh": "向日葵", "ar": "دوار الشمس"],
        "extra88": ["de": "Löwenmäulchen", "fr": "Muflier", "es": "Boca de dragón", "it": "Bocca di leone", "pt": "Boca-de-leão", "ru": "Львиный зев", "ja": "キンギョソウ", "ko": "금어초", "zh": "金鱼草", "ar": "فم السمكة"],
        "extra89": ["de": "Rosmarin", "fr": "Romarin", "es": "Romero", "it": "Rosmarino", "pt": "Alecrim", "ru": "Розмарин", "ja": "ローズマリー", "ko": "로즈마리", "zh": "迷迭香", "ar": "إكليل الجبل"],
        "extra90": ["de": "Minze", "fr": "Menthe", "es": "Menta", "it": "Menta", "pt": "Hortelã", "ru": "Мята", "ja": "ミント", "ko": "민트", "zh": "薄荷", "ar": "نعناع"],
        "extra91": ["de": "Petersilie", "fr": "Persil", "es": "Perejil", "it": "Prezzemolo", "pt": "Salsa", "ru": "Петрушка", "ja": "パセリ", "ko": "파슬리", "zh": "欧芹", "ar": "بقدونس"],
        "extra92": ["de": "Salbei", "fr": "Sauge", "es": "Salvia", "it": "Salvia", "pt": "Sálvia", "ru": "Шалфей", "ja": "セージ", "ko": "세이지", "zh": "鼠尾草", "ar": "مريمية"],
        "extra93": ["de": "Oregano", "fr": "Origan", "es": "Orégano", "it": "Origano", "pt": "Orégano", "ru": "Душица", "ja": "オレガノ", "ko": "오레가노", "zh": "牛至", "ar": "أوريغانو"],
        "extra94": ["de": "Erdbeere", "fr": "Fraisier", "es": "Fresa", "it": "Fragola", "pt": "Morangueiro", "ru": "Земляника", "ja": "イチゴ", "ko": "딸기", "zh": "草莓", "ar": "فراولة"],
        "extra95": ["de": "Tomate", "fr": "Tomate", "es": "Tomate", "it": "Pomodoro", "pt": "Tomate", "ru": "Томат", "ja": "トマト", "ko": "토마토", "zh": "番茄", "ar": "طماطم"],
        "extra96": ["de": "Paprika", "fr": "Poivron", "es": "Pimiento", "it": "Peperone", "pt": "Pimentão", "ru": "Перец", "ja": "ピーマン", "ko": "고추", "zh": "辣椒", "ar": "فلفل"],
        "extra97": ["de": "Olivenbaum", "fr": "Olivier", "es": "Olivo", "it": "Olivo", "pt": "Oliveira", "ru": "Олива", "ja": "オリーブ", "ko": "올리브", "zh": "油橄榄", "ar": "زيتون"],
        "extra98": ["de": "Feigenbaum", "fr": "Figuier", "es": "Higuera", "it": "Fico", "pt": "Figueira", "ru": "Инжир", "ja": "イチジク", "ko": "무화과", "zh": "无花果", "ar": "تين"],
        "extra99": ["de": "Drillingsblume", "fr": "Bougainvillier", "es": "Buganvilla", "it": "Bougainvillea", "pt": "Primavera", "ru": "Бугенвиллея", "ja": "ブーゲンビリア", "ko": "부겐빌레아", "zh": "三角梅", "ar": "جهنمية"],
        "extra100": ["de": "Kamelie", "fr": "Camélia", "es": "Camelia", "it": "Camelia", "pt": "Camélia", "ru": "Камелия", "ja": "ツバキ", "ko": "동백나무", "zh": "山茶花", "ar": "كاميليا"],
        "extra101": ["de": "Fuchsie", "fr": "Fuchsia", "es": "Fucsia", "it": "Fucsia", "pt": "Brinco-de-princesa", "ru": "Фуксия", "ja": "フクシア", "ko": "푸크시아", "zh": "倒挂金钟", "ar": "فوشيا"],
        "extra102": ["de": "Alpenveilchen", "fr": "Cyclamen", "es": "Ciclamen", "it": "Ciclamino", "pt": "Ciclame", "ru": "Цикламен", "ja": "シクラメン", "ko": "시클라멘", "zh": "仙客来", "ar": "سيكلامين"],
        "extra103": ["de": "Narzisse", "fr": "Narcisse", "es": "Narciso", "it": "Narciso", "pt": "Narciso", "ru": "Нарцисс", "ja": "スイセン", "ko": "수선화", "zh": "水仙", "ar": "نرجس"],
        "extra104": ["de": "Tulpe", "fr": "Tulipe", "es": "Tulipán", "it": "Tulipano", "pt": "Tulipa", "ru": "Тюльпан", "ja": "チューリップ", "ko": "튤립", "zh": "郁金香", "ar": "توليب"]
    ]
    static let experienceTranslations: [String: [String: String]] = [
        "Plant guide": ["de": "Pflanzenratgeber", "fr": "Guide de la plante", "es": "Guía de la planta", "it": "Guida della pianta", "pt": "Guia da planta", "ru": "Справочник растения", "ja": "植物ガイド", "ko": "식물 가이드", "zh": "植物指南", "ar": "دليل النبات"],
        "Soil checks": ["de": "Bodenprüfungen", "fr": "Contrôles du sol", "es": "Revisiones del suelo", "it": "Controlli del terreno", "pt": "Verificações do solo", "ru": "Проверки почвы", "ja": "土壌確認", "ko": "흙 확인", "zh": "土壤检查", "ar": "فحوصات التربة"],
        "Today's care": ["de": "Heutige Pflege", "fr": "Soins du jour", "es": "Cuidados de hoy", "it": "Cure di oggi", "pt": "Cuidados de hoje", "ru": "Уход на сегодня", "ja": "今日のケア", "ko": "오늘의 관리", "zh": "今日养护", "ar": "عناية اليوم"],
        "No soil checks due": ["de": "Keine Bodenprüfung fällig", "fr": "Aucun contrôle du sol prévu", "es": "No hay revisiones pendientes", "it": "Nessun controllo in scadenza", "pt": "Sem verificações pendentes", "ru": "Нет ожидающих проверок", "ja": "確認待ちなし", "ko": "예정된 흙 확인 없음", "zh": "暂无待检查土壤", "ar": "لا توجد فحوصات مستحقة"],
        "Open Nurturia": ["de": "Nurturia öffnen", "fr": "Ouvrir Nurturia", "es": "Abrir Nurturia", "it": "Apri Nurturia", "pt": "Abrir Nurturia", "ru": "Открыть Nurturia", "ja": "Nurturiaを開く", "ko": "Nurturia 열기", "zh": "打开 Nurturia", "ar": "افتح Nurturia"],
        "Pending sync": ["de": "Synchronisierung ausstehend", "fr": "Synchronisation en attente", "es": "Sincronización pendiente", "it": "Sincronizzazione in attesa", "pt": "Sincronização pendente", "ru": "Ожидает синхронизации", "ja": "同期保留中", "ko": "동기화 대기 중", "zh": "等待同步", "ar": "بانتظار المزامنة"],
        "Open app to sync": ["de": "App zum Synchronisieren öffnen", "fr": "Ouvrir l’app pour synchroniser", "es": "Abre la app para sincronizar", "it": "Apri l’app per sincronizzare", "pt": "Abra o app para sincronizar", "ru": "Откройте приложение для синхронизации", "ja": "アプリを開いて同期", "ko": "앱을 열어 동기화", "zh": "打开应用以同步", "ar": "افتح التطبيق للمزامنة"],
        "Refresh your garden to see its data.": ["de": "Garten aktualisieren, um Daten zu sehen.", "fr": "Actualiser le jardin pour afficher ses données.", "es": "Actualiza el jardín para ver sus datos.", "it": "Aggiorna il giardino per vedere i dati.", "pt": "Atualize o jardim para ver os dados.", "ru": "Обновите сад для просмотра данных.", "ja": "庭を更新してデータを表示。", "ko": "정원을 새로 고쳐 데이터를 확인하세요.", "zh": "刷新花园以查看数据。", "ar": "حدّث حديقتك لعرض بياناتها."],
        "Check the soil": ["de": "Erde prüfen", "fr": "Vérifier le sol", "es": "Revisar el suelo", "it": "Controlla il terreno", "pt": "Verificar o solo", "ru": "Проверить почву", "ja": "土を確認", "ko": "흙 확인", "zh": "检查土壤", "ar": "افحص التربة"],
        "Already watered": ["de": "Schon gegossen", "fr": "Déjà arrosée", "es": "Ya regada", "it": "Già annaffiata", "pt": "Já regada", "ru": "Уже полито", "ja": "水やり済み", "ko": "이미 물줌", "zh": "已浇水", "ar": "تم الري"],
        "Last watered": ["de": "Zuletzt gegossen", "fr": "Dernier arrosage", "es": "Último riego", "it": "Ultima annaffiatura", "pt": "Última rega", "ru": "Последний полив", "ja": "最終水やり", "ko": "마지막 물주기", "zh": "上次浇水", "ar": "آخر ري"],
        "Widgets": ["de": "Widgets", "fr": "Widgets", "es": "Widgets", "it": "Widget", "pt": "Widgets", "ru": "Виджеты", "ja": "ウィジェット", "ko": "위젯", "zh": "小组件", "ar": "الأدوات"],
        "No plants": ["de": "Keine Pflanzen", "fr": "Aucune plante", "es": "Sin plantas", "it": "Nessuna pianta", "pt": "Sem plantas", "ru": "Нет растений", "ja": "植物なし", "ko": "식물 없음", "zh": "暂无植物", "ar": "لا توجد نباتات"],
        "Vacation mode": ["de": "Urlaubsmodus", "fr": "Mode vacances", "es": "Modo vacaciones", "it": "Modalità vacanza", "pt": "Modo férias", "ru": "Режим отпуска", "ja": "休暇モード", "ko": "휴가 모드", "zh": "假期模式", "ar": "وضع العطلة"],
        "Bright, indirect light": ["de": "Helles, indirektes Licht", "fr": "Lumière vive indirecte", "es": "Luz brillante indirecta", "it": "Luce intensa indiretta", "pt": "Luz intensa indireta", "ru": "Яркий рассеянный свет", "ja": "明るい間接光", "ko": "밝은 간접광", "zh": "明亮的散射光", "ar": "ضوء ساطع غير مباشر"],
        "Indirect light; tolerates lower light": ["de": "Indirektes Licht; verträgt wenig Licht", "fr": "Lumière indirecte; tolère la pénombre", "es": "Luz indirecta; tolera poca luz", "it": "Luce indiretta; tollera poca luce", "pt": "Luz indireta; tolera pouca luz", "ru": "Рассеянный свет; переносит затенение", "ja": "間接光。弱い光にも耐える", "ko": "간접광, 약한 빛도 견딤", "zh": "散射光，耐较弱光照", "ar": "ضوء غير مباشر؛ يتحمل الإضاءة الضعيفة"],
        "Bright, filtered light": ["de": "Helles, gefiltertes Licht", "fr": "Lumière vive filtrée", "es": "Luz brillante filtrada", "it": "Luce intensa filtrata", "pt": "Luz intensa filtrada", "ru": "Яркий фильтрованный свет", "ja": "明るい遮光された光", "ko": "밝은 여과광", "zh": "明亮的过滤光", "ar": "ضوء ساطع مرشح"],
        "Bright light": ["de": "Helles Licht", "fr": "Lumière vive", "es": "Luz brillante", "it": "Luce intensa", "pt": "Luz intensa", "ru": "Яркий свет", "ja": "明るい光", "ko": "밝은 빛", "zh": "明亮光照", "ar": "ضوء ساطع"],
        "Medium to bright indirect light": ["de": "Mittleres bis helles indirektes Licht", "fr": "Lumière indirecte moyenne à vive", "es": "Luz indirecta media a brillante", "it": "Luce indiretta da moderata a intensa", "pt": "Luz indireta média a intensa", "ru": "Умеренный или яркий рассеянный свет", "ja": "中程度から明るい間接光", "ko": "중간에서 밝은 간접광", "zh": "中等至明亮的散射光", "ar": "ضوء غير مباشر متوسط إلى ساطع"],
        "Bright light; acclimate gradually": ["de": "Helles Licht; langsam gewöhnen", "fr": "Lumière vive; acclimater progressivement", "es": "Luz brillante; aclimatar gradualmente", "it": "Luce intensa; acclimatare gradualmente", "pt": "Luz intensa; aclimatar gradualmente", "ru": "Яркий свет; приучать постепенно", "ja": "明るい光に徐々に慣らす", "ko": "밝은 빛에 서서히 적응", "zh": "明亮光照，逐步适应", "ar": "ضوء ساطع؛ عوّدها تدريجيًا"],
        "Bright, indirect light as a starting point": ["de": "Zunächst helles, indirektes Licht", "fr": "Commencer par une lumière vive indirecte", "es": "Comenzar con luz brillante indirecta", "it": "Iniziare con luce intensa indiretta", "pt": "Começar com luz intensa indireta", "ru": "Начните с яркого рассеянного света", "ja": "まず明るい間接光から", "ko": "우선 밝은 간접광", "zh": "初期采用明亮散射光", "ar": "ابدأ بضوء ساطع غير مباشر"],
        "Filtered bright light": ["de": "Helles, gefiltertes Licht", "fr": "Lumière vive filtrée", "es": "Luz brillante filtrada", "it": "Luce intensa filtrata", "pt": "Luz intensa filtrada", "ru": "Яркий фильтрованный свет", "ja": "明るい遮光された光", "ko": "밝은 여과광", "zh": "明亮的过滤光", "ar": "ضوء ساطع مرشح"],
        "Outdoor light; check species and climate": ["de": "Licht im Freien; Art und Klima beachten", "fr": "Lumière extérieure; vérifier l’espèce et le climat", "es": "Luz exterior; comprobar especie y clima", "it": "Luce esterna; verificare specie e clima", "pt": "Luz exterior; verificar espécie e clima", "ru": "Уличное освещение; учитывайте вид и климат", "ja": "屋外光。種類と気候を確認", "ko": "실외광, 종과 기후 확인", "zh": "室外光照，核对品种和气候", "ar": "ضوء خارجي؛ تحقق من النوع والمناخ"],
        "Prefers stable humidity; avoid drying air.": ["de": "Bevorzugt gleichmäßige Luftfeuchte; trockene Luft vermeiden.", "fr": "Préfère une humidité stable; éviter l’air desséchant.", "es": "Prefiere humedad estable; evitar el aire seco.", "it": "Preferisce umidità stabile; evitare l’aria secca.", "pt": "Prefere umidade estável; evite ar seco.", "ru": "Предпочитает стабильную влажность; избегайте сухого воздуха.", "ja": "安定した湿度を好む。乾燥した風を避ける。", "ko": "안정적인 습도를 선호하며 건조한 바람을 피하세요.", "zh": "喜欢稳定湿度，避免干燥气流。", "ar": "تفضل رطوبة مستقرة؛ تجنب الهواء الجاف."],
        "Observe leaf condition and indoor humidity.": ["de": "Blattzustand und Raumluftfeuchte beobachten.", "fr": "Observer l’état des feuilles et l’humidité intérieure.", "es": "Observar el estado de las hojas y la humedad interior.", "it": "Osservare le foglie e l’umidità interna.", "pt": "Observe as folhas e a umidade interna.", "ru": "Наблюдайте за листьями и влажностью в помещении.", "ja": "葉の状態と室内湿度を観察する。", "ko": "잎 상태와 실내 습도를 관찰하세요.", "zh": "观察叶片状态和室内湿度。", "ar": "راقب حالة الأوراق ورطوبة المكان."],
        "Generally forgiving": ["de": "Meist pflegeleicht", "fr": "Généralement facile", "es": "Generalmente resistente", "it": "Generalmente facile", "pt": "Geralmente resistente", "ru": "Обычно неприхотливое", "ja": "比較的丈夫", "ko": "대체로 관리하기 쉬움", "zh": "通常较易养护", "ar": "عادة سهلة العناية"],
        "More attentive care": ["de": "Aufmerksamere Pflege", "fr": "Soins plus attentifs", "es": "Cuidados más atentos", "it": "Cure più attente", "pt": "Cuidados mais atentos", "ru": "Требует внимания", "ja": "丁寧な管理が必要", "ko": "세심한 관리 필요", "zh": "需要更细心的养护", "ar": "تحتاج إلى عناية أدق"],
        "Variable by conditions": ["de": "Je nach Bedingungen", "fr": "Selon les conditions", "es": "Depende de las condiciones", "it": "Dipende dalle condizioni", "pt": "Depende das condições", "ru": "Зависит от условий", "ja": "環境によって異なる", "ko": "환경에 따라 다름", "zh": "视条件而定", "ar": "تختلف حسب الظروف"],
        "Fast-draining mix; check dryness before watering.": ["de": "Schnell drainierendes Substrat; vor dem Gießen Trockenheit prüfen.", "fr": "Substrat très drainant; vérifier le séchage avant d’arroser.", "es": "Sustrato de drenaje rápido; comprobar sequedad antes de regar.", "it": "Substrato drenante; controllare l’asciugatura prima di annaffiare.", "pt": "Substrato de drenagem rápida; verifique se está seco antes de regar.", "ru": "Быстро дренируемый субстрат; проверяйте сухость перед поливом.", "ja": "水はけの良い用土。水やり前に乾きを確認。", "ko": "배수가 빠른 흙, 물주기 전 건조 상태 확인.", "zh": "排水快的基质，浇水前检查干燥程度。", "ar": "خليط سريع التصريف؛ تحقق من الجفاف قبل الري."],
        "Use a species-appropriate draining mix; desert and forest cacti differ.": ["de": "Artgerechtes, drainierendes Substrat; Wüsten- und Waldkakteen unterscheiden sich.", "fr": "Substrat drainant adapté à l’espèce; les cactus du désert et de forêt diffèrent.", "es": "Sustrato drenante adecuado; los cactus de desierto y bosque difieren.", "it": "Substrato drenante adatto alla specie; i cactus desertici e forestali differiscono.", "pt": "Substrato drenante adequado à espécie; cactos do deserto e da floresta diferem.", "ru": "Дренируемый субстрат по виду; пустынные и лесные кактусы различаются.", "ja": "種類に合う排水性の用土。砂漠性と森林性のサボテンは異なる。", "ko": "종에 맞는 배수성 흙, 사막과 숲 선인장은 다릅니다.", "zh": "使用适合品种的排水基质，沙漠和森林仙人掌需求不同。", "ar": "استخدم خليطًا مناسبًا جيد التصريف؛ يختلف صبار الصحراء عن صبار الغابات."],
        "Choose soil for the species and local climate; ensure drainage.": ["de": "Erde nach Art und Klima wählen; Drainage sicherstellen.", "fr": "Choisir un sol adapté à l’espèce et au climat; assurer le drainage.", "es": "Elegir suelo según especie y clima; garantizar drenaje.", "it": "Scegliere il terreno per specie e clima; garantire drenaggio.", "pt": "Escolha o solo para a espécie e o clima; garanta drenagem.", "ru": "Подбирайте грунт по виду и климату; обеспечьте дренаж.", "ja": "種類と気候に合う土を選び、排水性を確保。", "ko": "종과 기후에 맞는 흙과 배수 확보.", "zh": "根据品种和当地气候选土，确保排水。", "ar": "اختر تربة تناسب النوع والمناخ المحلي؛ تأكد من التصريف."],
        "Use species-appropriate potting medium and drainage; epiphytes may need specialized mix.": ["de": "Artgerechtes Substrat und Drainage; Epiphyten brauchen ggf. Spezialsubstrat.", "fr": "Substrat et drainage adaptés; les épiphytes peuvent nécessiter un mélange spécial.", "es": "Sustrato y drenaje adecuados; las epífitas pueden necesitar mezcla especial.", "it": "Substrato e drenaggio adatti; le epifite possono richiedere miscele specifiche.", "pt": "Substrato e drenagem adequados; epífitas podem precisar de mistura especial.", "ru": "Подходящий субстрат и дренаж; эпифитам может требоваться особая смесь.", "ja": "種類に合う用土と排水性。着生植物は専用用土が必要な場合がある。", "ko": "종에 맞는 흙과 배수, 착생식물은 전용 배합토가 필요할 수 있음.", "zh": "使用适合品种的基质并确保排水，附生植物可能需专用基质。", "ar": "استخدم وسط زراعة وتصريفًا مناسبين؛ قد تحتاج النباتات الهوائية إلى خليط خاص."],
        "Check local frost and heat tolerance for this species.": ["de": "Frost- und Hitzetoleranz der Art vor Ort prüfen.", "fr": "Vérifier la tolérance locale au gel et à la chaleur.", "es": "Comprobar tolerancia local al frío y calor.", "it": "Verificare la tolleranza locale al gelo e al caldo.", "pt": "Verifique a tolerância local à geada e ao calor.", "ru": "Проверяйте устойчивость вида к местным морозам и жаре.", "ja": "地域の霜や暑さへの耐性を確認。", "ko": "지역의 서리와 더위에 대한 내성을 확인하세요.", "zh": "核对该品种对当地霜冻和高温的耐受性。", "ar": "تحقق من تحمل النوع للصقيع والحرارة المحلية."],
        "Avoid abrupt temperature changes; check species-specific limits.": ["de": "Plötzliche Temperaturwechsel vermeiden; artspezifische Grenzen prüfen.", "fr": "Éviter les variations brusques; vérifier les limites de l’espèce.", "es": "Evitar cambios bruscos; comprobar límites de la especie.", "it": "Evitare sbalzi termici; verificare i limiti della specie.", "pt": "Evite mudanças bruscas; verifique os limites da espécie.", "ru": "Избегайте резких перепадов; учитывайте пределы вида.", "ja": "急激な温度変化を避け、種類ごとの限界を確認。", "ko": "급격한 온도 변화를 피하고 종별 한계를 확인하세요.", "zh": "避免温度骤变，核对品种的耐受范围。", "ar": "تجنب التغير المفاجئ في الحرارة؛ تحقق من حدود النوع."],
        "A draining, mildly acidic to neutral potting mix; let it approach dryness before watering.": ["de": "Drainierendes, leicht saures bis neutrales Substrat; vor dem Gießen fast trocknen lassen.", "fr": "Substrat drainant légèrement acide à neutre; laisser presque sécher avant d’arroser.", "es": "Sustrato drenante de ligeramente ácido a neutro; dejar casi secar antes de regar.", "it": "Substrato drenante da leggermente acido a neutro; lasciare quasi asciugare prima di annaffiare.", "pt": "Substrato drenante levemente ácido a neutro; deixe quase secar antes de regar.", "ru": "Дренируемый слабокислый или нейтральный грунт; дайте почти просохнуть перед поливом.", "ja": "弱酸性から中性の排水性用土。水やり前にほぼ乾かす。", "ko": "약산성~중성 배수성 흙, 물주기 전 거의 마를 때까지 기다리세요.", "zh": "排水良好的微酸性至中性基质，接近干燥时再浇水。", "ar": "خليط جيد التصريف حمضي قليلًا إلى متعادل؛ اتركه يقترب من الجفاف قبل الري."],
        "Open orchid bark mix rather than ordinary potting soil.": ["de": "Lockeres Orchideenrindensubstrat statt normaler Blumenerde.", "fr": "Mélange aéré d’écorce pour orchidées plutôt que terreau ordinaire.", "es": "Mezcla aireada de corteza para orquídeas en vez de tierra común.", "it": "Miscela ariosa di corteccia per orchidee, non terriccio comune.", "pt": "Mistura arejada de casca para orquídeas em vez de terra comum.", "ru": "Рыхлая кора для орхидей вместо обычного грунта.", "ja": "普通の土ではなく通気性の良いラン用樹皮。", "ko": "일반 흙 대신 통기성 좋은 난용 바크.", "zh": "使用透气兰花树皮基质，而非普通盆土。", "ar": "خليط لحاء الأوركيد المسامي بدلًا من تربة الأصص العادية."],
        "Outdoor summer nights: keep above ": ["de": "Sommernächte im Freien: über ", "fr": "Nuits d’été dehors: maintenir au-dessus de ", "es": "Noches de verano al exterior: mantener por encima de ", "it": "Notti estive all’aperto: mantenere sopra ", "pt": "Noites de verão ao ar livre: manter acima de ", "ru": "Летние ночи на улице: выше ", "ja": "夏の屋外の夜間温度は次以上: ", "ko": "여름 야외 야간 온도는 다음 이상: ", "zh": "夏季室外夜间温度保持高于 ", "ar": "ليالي الصيف في الخارج: حافظ على حرارة أعلى من "],
        "Open, draining organic mix; avoid prolonged complete dryness.": ["de": "Lockeres, drainierendes organisches Substrat; nicht lange völlig austrocknen lassen.", "fr": "Mélange organique aéré et drainant; éviter un dessèchement prolongé.", "es": "Mezcla orgánica aireada y drenante; evitar sequedad completa prolongada.", "it": "Miscela organica ariosa e drenante; evitare siccità completa prolungata.", "pt": "Mistura orgânica arejada e drenante; evite secura total prolongada.", "ru": "Рыхлый органический субстрат с дренажем; не пересушивайте надолго.", "ja": "通気・排水性の良い有機用土。長時間の完全乾燥を避ける。", "ko": "통기성·배수성 유기토, 장기간 완전 건조 피하기.", "zh": "疏松排水的有机基质，避免长期完全干燥。", "ar": "خليط عضوي مسامي جيد التصريف؛ تجنب الجفاف التام لفترة طويلة."],
        "Airy orchid bark mix; do not pack roots in ordinary soil.": ["de": "Luftiges Orchideenrindensubstrat; Wurzeln nicht in normaler Erde verdichten.", "fr": "Écorce aérée pour orchidées; ne pas tasser les racines dans du terreau ordinaire.", "es": "Mezcla aireada de corteza para orquídeas; no compactar raíces en tierra común.", "it": "Corteccia ariosa per orchidee; non comprimere le radici in terra comune.", "pt": "Casca arejada para orquídeas; não compacte raízes em terra comum.", "ru": "Воздушная кора для орхидей; не уплотняйте корни обычной землёй.", "ja": "通気性の良いラン用樹皮。普通の土で根を圧迫しない。", "ko": "통기성 좋은 난용 바크, 일반 흙으로 뿌리를 다지지 마세요.", "zh": "透气的兰花树皮基质，不要用普通土压实根系。", "ar": "خليط لحاء أوركيد جيد التهوية؛ لا تحشر الجذور في تربة عادية."],
        "Airy organic mix with drainage.": ["de": "Luftiges organisches Substrat mit Drainage.", "fr": "Mélange organique aéré et drainant.", "es": "Mezcla orgánica aireada con drenaje.", "it": "Miscela organica ariosa e drenante.", "pt": "Mistura orgânica arejada com drenagem.", "ru": "Воздушный органический субстрат с дренажем.", "ja": "排水性の良い通気性有機用土。", "ko": "통기성과 배수성이 좋은 유기토.", "zh": "透气且排水良好的有机基质。", "ar": "خليط عضوي جيد التهوية والتصريف."],
        "Open organic growing medium with excellent drainage.": ["de": "Lockeres organisches Substrat mit sehr guter Drainage.", "fr": "Substrat organique aéré très drainant.", "es": "Sustrato orgánico aireado con excelente drenaje.", "it": "Substrato organico arioso con ottimo drenaggio.", "pt": "Substrato orgânico arejado com excelente drenagem.", "ru": "Рыхлый органический субстрат с отличным дренажем.", "ja": "通気性と排水性に優れた有機用土。", "ko": "통기성과 배수성이 뛰어난 유기 배양토.", "zh": "疏松有机基质，排水性能优良。", "ar": "وسط زراعة عضوي مسامي ممتاز التصريف."],
        "Moisture-retentive but airy mix; avoid standing water.": ["de": "Feuchtespeicherndes, luftiges Substrat; Staunässe vermeiden.", "fr": "Mélange aéré retenant l’humidité; éviter l’eau stagnante.", "es": "Mezcla aireada que retenga humedad; evitar agua estancada.", "it": "Miscela ariosa che trattenga umidità; evitare ristagni.", "pt": "Mistura arejada que retém umidade; evite água parada.", "ru": "Влагоёмкая, воздушная смесь; избегайте застоя воды.", "ja": "保水性と通気性のある用土。水たまりを避ける。", "ko": "보습성과 통기성이 좋은 흙, 물 고임 방지.", "zh": "保湿但透气的基质，避免积水。", "ar": "خليط يحتفظ بالرطوبة وجيد التهوية؛ تجنب تجمع الماء."],
        "No potting soil. Allow airflow and dry after watering.": ["de": "Keine Blumenerde. Luftzirkulation und Trocknung nach dem Wässern ermöglichen.", "fr": "Pas de terreau. Aérer et laisser sécher après arrosage.", "es": "Sin tierra. Permitir circulación de aire y secar tras regar.", "it": "Niente terriccio. Consentire circolazione d’aria e asciugatura dopo l’acqua.", "pt": "Sem terra. Permita circulação de ar e secagem após regar.", "ru": "Грунт не нужен. Обеспечьте воздух и просыхание после полива.", "ja": "土は不要。風通しを確保し、水やり後に乾かす。", "ko": "흙 불필요, 통풍을 확보하고 물주기 후 말리세요.", "zh": "无需盆土，保持通风并在浇水后晾干。", "ar": "لا تحتاج إلى تربة أصص؛ وفر تهوية واتركها تجف بعد الري."],
        "Gritty mineral-rich medium; seasonal watering needs differ.": ["de": "Körniges mineralreiches Substrat; Wasserbedarf je nach Jahreszeit.", "fr": "Substrat granuleux riche en minéraux; besoins en eau saisonniers.", "es": "Sustrato granular rico en minerales; riego según temporada.", "it": "Substrato granuloso ricco di minerali; esigenze idriche stagionali.", "pt": "Substrato granular rico em minerais; rega varia conforme a estação.", "ru": "Зернистый минеральный субстрат; сезонные потребности в воде различаются.", "ja": "粒状で鉱物質の多い用土。季節で水やりが異なる。", "ko": "입자가 굵은 무기질 흙, 계절별 물주기 요구량이 다름.", "zh": "颗粒状富含矿物质的基质，季节性需水量不同。", "ar": "وسط حبيبي غني بالمعادن؛ تختلف احتياجات الري حسب الموسم."],
        "Airy, free-draining medium appropriate to the growth habit.": ["de": "Luftiges, frei drainierendes Substrat passend zur Wuchsform.", "fr": "Substrat aéré et drainant adapté au mode de croissance.", "es": "Sustrato aireado y drenante adecuado al hábito de crecimiento.", "it": "Substrato arioso e drenante adatto al portamento.", "pt": "Substrato arejado e drenante adequado ao hábito de crescimento.", "ru": "Воздушный дренируемый субстрат по характеру роста.", "ja": "生育形態に合う通気・排水性の良い用土。", "ko": "생육 형태에 맞는 통기성·배수성 흙.", "zh": "适合生长习性的透气排水基质。", "ar": "وسط جيد التهوية والتصريف يناسب نمط النمو."],
        "Filtered light; avoid strong midday sun.": ["de": "Gefiltertes Licht; starke Mittagssonne vermeiden.", "fr": "Lumière filtrée; éviter le soleil fort de midi.", "es": "Luz filtrada; evitar sol intenso del mediodía.", "it": "Luce filtrata; evitare il forte sole di mezzogiorno.", "pt": "Luz filtrada; evite sol forte do meio-dia.", "ru": "Фильтрованный свет; избегайте полуденного солнца.", "ja": "遮光された光。強い真昼の直射日光を避ける。", "ko": "여과광, 강한 한낮 햇빛을 피하세요.", "zh": "过滤光照，避免强烈午间阳光。", "ar": "ضوء مرشح؛ تجنب شمس الظهيرة القوية."],
        "Maintain humidity with ventilation; avoid stagnant wet foliage.": ["de": "Luftfeuchte und Belüftung erhalten; dauerhaft nasse Blätter vermeiden.", "fr": "Maintenir l’humidité et la ventilation; éviter les feuilles constamment mouillées.", "es": "Mantener humedad con ventilación; evitar hojas permanentemente mojadas.", "it": "Mantenere umidità e ventilazione; evitare foglie sempre bagnate.", "pt": "Mantenha umidade com ventilação; evite folhas sempre molhadas.", "ru": "Поддерживайте влажность и вентиляцию; избегайте постоянно мокрых листьев.", "ja": "湿度と通風を保つ。葉が濡れたままにならないようにする。", "ko": "습도와 통풍을 유지하고 잎이 계속 젖어 있지 않게 하세요.", "zh": "保持湿度和通风，避免叶片持续湿润。", "ar": "حافظ على الرطوبة والتهوية؛ تجنب بقاء الأوراق مبللة."],
        "Good airflow; avoid persistently humid, stagnant conditions.": ["de": "Gute Luftzirkulation; dauerhaft feuchte, stehende Luft vermeiden.", "fr": "Bonne circulation d’air; éviter l’humidité stagnante prolongée.", "es": "Buena circulación de aire; evitar humedad estancada persistente.", "it": "Buona circolazione d’aria; evitare umidità stagnante persistente.", "pt": "Boa circulação de ar; evite umidade estagnada persistente.", "ru": "Хорошая вентиляция; избегайте постоянной сырости и застоя воздуха.", "ja": "風通しを良くし、湿った空気がこもらないようにする。", "ko": "통풍을 확보하고 지속적으로 습하고 정체된 환경을 피하세요.", "zh": "良好通风，避免持续潮湿不流通的环境。", "ar": "تهوية جيدة؛ تجنب الرطوبة المستمرة والهواء الراكد."],
        "Keep above ": ["de": "Über ", "fr": "Maintenir au-dessus de ", "es": "Mantener por encima de ", "it": "Mantenere sopra ", "pt": "Manter acima de ", "ru": "Поддерживайте выше ", "ja": "次の温度以上: ", "ko": "다음 온도 이상 유지: ", "zh": "保持高于 ", "ar": "حافظ على حرارة أعلى من "],
        "Guidance by growth habit; confirm exact needs for your species and conditions.": ["de": "Orientierung nach Wuchsform; genaue Bedürfnisse von Art und Standort prüfen.", "fr": "Conseils selon le port; confirmer les besoins précis de l’espèce et des conditions.", "es": "Guía según hábito de crecimiento; confirmar necesidades de especie y condiciones.", "it": "Guida per portamento; verificare le esigenze precise della specie e delle condizioni.", "pt": "Orientação por hábito de crescimento; confirme as necessidades da espécie e condições.", "ru": "Рекомендации по характеру роста; уточните потребности вида и условий.", "ja": "生育形態に基づく目安。種類と環境に合う必要条件を確認。", "ko": "생육 형태에 따른 안내, 종과 환경에 맞는 정확한 요구를 확인하세요.", "zh": "按生长习性提供指导，请核实品种和环境的具体需求。", "ar": "إرشادات حسب نمط النمو؛ تحقق من احتياجات النوع والظروف بدقة."],
        "Toxicity concern for pets": ["de": "Mögliche Giftigkeit für Haustiere", "fr": "Risque de toxicité pour les animaux", "es": "Riesgo de toxicidad para mascotas", "it": "Rischio di tossicità per animali domestici", "pt": "Risco de toxicidade para animais de estimação", "ru": "Риск токсичности для питомцев", "ja": "ペットへの毒性に注意", "ko": "반려동물 독성 우려", "zh": "宠物中毒风险", "ar": "خطر السمية للحيوانات الأليفة"],
        "Keep away from pets. Contact a veterinarian if ingested.": ["de": "Von Haustieren fernhalten. Bei Aufnahme Tierarzt kontaktieren.", "fr": "Tenir hors de portée des animaux. Contacter un vétérinaire en cas d’ingestion.", "es": "Mantener lejos de mascotas. Contactar al veterinario si se ingiere.", "it": "Tenere lontano dagli animali. Contattare un veterinario in caso di ingestione.", "pt": "Mantenha longe dos animais. Contate um veterinário se ingerido.", "ru": "Держите вдали от питомцев. При проглатывании обратитесь к ветеринару.", "ja": "ペットから離す。食べた場合は獣医師に相談。", "ko": "반려동물에게서 멀리 두고 먹었을 경우 수의사에게 연락하세요.", "zh": "远离宠物，误食时联系兽医。", "ar": "أبعدها عن الحيوانات الأليفة؛ اتصل بطبيب بيطري عند الابتلاع."],
        "Pet toxicity not verified": ["de": "Giftigkeit für Haustiere nicht geprüft", "fr": "Toxicité animale non vérifiée", "es": "Toxicidad para mascotas no verificada", "it": "Tossicità per animali non verificata", "pt": "Toxicidade para animais não verificada", "ru": "Токсичность для питомцев не проверена", "ja": "ペットへの毒性は未確認", "ko": "반려동물 독성 미확인", "zh": "宠物毒性未经核实", "ar": "لم يتم التحقق من السمية للحيوانات"],
        "Find your plant": ["de": "Finde deine Pflanze", "fr": "Trouvez votre plante", "es": "Encuentra tu planta", "it": "Trova la tua pianta", "pt": "Encontre sua planta", "ru": "Найдите своё растение", "ja": "植物を探す", "ko": "내 식물 찾기", "zh": "查找你的植物", "ar": "اعثر على نباتك"],
        "Starting intervals are reminders to inspect the soil, not fixed watering prescriptions.": ["de": "Anfangsintervalle erinnern an die Bodenprüfung und sind keine festen Gießvorgaben.", "fr": "Les intervalles initiaux invitent à vérifier le sol, pas à arroser systématiquement.", "es": "Los intervalos iniciales recuerdan revisar la tierra, no indican riego fijo.", "it": "Gli intervalli iniziali ricordano di controllare il terreno, non di annaffiare a scadenza fissa.", "pt": "Os intervalos iniciais lembram de verificar o solo, não são regras fixas de rega.", "ru": "Начальные интервалы напоминают проверять почву, а не поливать по жёсткому графику.", "ja": "初期の間隔は土の確認の目安であり、固定の水やり指示ではありません。", "ko": "초기 간격은 흙 확인 알림이며 고정 물주기 지시가 아닙니다.", "zh": "初始间隔用于提醒检查土壤，并非固定浇水指令。", "ar": "الفترات الأولية تذكير بفحص التربة وليست مواعيد ري ثابتة."],
        "Category": ["de": "Kategorie", "fr": "Catégorie", "es": "Categoría", "it": "Categoria", "pt": "Categoria", "ru": "Категория", "ja": "カテゴリー", "ko": "카테고리", "zh": "类别", "ar": "الفئة"],
        "Try another search.": ["de": "Andere Suche versuchen.", "fr": "Essayer une autre recherche.", "es": "Prueba otra búsqueda.", "it": "Prova un’altra ricerca.", "pt": "Tente outra busca.", "ru": "Попробуйте другой поиск.", "ja": "別の検索を試す。", "ko": "다른 검색어로 시도하세요.", "zh": "尝试其他搜索。", "ar": "جرب بحثًا آخر."],
        "plants": ["de": "Pflanzen", "fr": "plantes", "es": "plantas", "it": "piante", "pt": "plantas", "ru": "растений", "ja": "種類", "ko": "종", "zh": "种植物", "ar": "نباتات"],
        "Initial soil check": ["de": "Erste Bodenprüfung", "fr": "Premier contrôle du sol", "es": "Primera revisión del suelo", "it": "Primo controllo del terreno", "pt": "Primeira verificação do solo", "ru": "Первая проверка почвы", "ja": "初回土壌確認", "ko": "첫 흙 확인", "zh": "首次土壤检查", "ar": "الفحص الأول للتربة"],
        "days": ["de": "Tage", "fr": "jours", "es": "días", "it": "giorni", "pt": "dias", "ru": "дней", "ja": "日", "ko": "일", "zh": "天", "ar": "أيام"],
        "Learn more": ["de": "Mehr erfahren", "fr": "En savoir plus", "es": "Más información", "it": "Scopri di più", "pt": "Saiba mais", "ru": "Подробнее", "ja": "詳しく見る", "ko": "자세히 보기", "zh": "了解更多", "ar": "معرفة المزيد"],
        "Name or scientific name": ["de": "Name oder botanischer Name", "fr": "Nom ou nom scientifique", "es": "Nombre o nombre científico", "it": "Nome o nome scientifico", "pt": "Nome ou nome científico", "ru": "Название или научное название", "ja": "名前または学名", "ko": "이름 또는 학명", "zh": "名称或学名", "ar": "الاسم أو الاسم العلمي"],
        "Toggle favorite": ["de": "Favorit ändern", "fr": "Changer le favori", "es": "Cambiar favorito", "it": "Cambia preferito", "pt": "Alterar favorito", "ru": "Изменить избранное", "ja": "お気に入り切替", "ko": "즐겨찾기 변경", "zh": "切换收藏", "ar": "تبديل المفضلة"],
        "Houseplant lighting • UMN Extension": ["de": "Licht für Zimmerpflanzen • UMN Extension", "fr": "Éclairage des plantes • UMN Extension", "es": "Luz para plantas de interior • UMN Extension", "it": "Luce per piante da interno • UMN Extension", "pt": "Luz para plantas de interior • UMN Extension", "ru": "Освещение комнатных растений • UMN Extension", "ja": "観葉植物の光 • UMN Extension", "ko": "실내식물 조명 • UMN Extension", "zh": "室内植物光照 • UMN Extension", "ar": "إضاءة النباتات المنزلية • UMN Extension"],
        "Watering houseplants • UMN Extension": ["de": "Zimmerpflanzen gießen • UMN Extension", "fr": "Arrosage des plantes • UMN Extension", "es": "Riego de plantas de interior • UMN Extension", "it": "Annaffiare piante da interno • UMN Extension", "pt": "Rega de plantas de interior • UMN Extension", "ru": "Полив комнатных растений • UMN Extension", "ja": "観葉植物の水やり • UMN Extension", "ko": "실내식물 물주기 • UMN Extension", "zh": "室内植物浇水 • UMN Extension", "ar": "ري النباتات المنزلية • UMN Extension"],
        "Pet toxicity database • ASPCA": ["de": "Giftigkeitsdatenbank für Haustiere • ASPCA", "fr": "Base de toxicité animale • ASPCA", "es": "Base de toxicidad para mascotas • ASPCA", "it": "Banca dati tossicità animale • ASPCA", "pt": "Base de toxicidade para animais • ASPCA", "ru": "База токсичности для питомцев • ASPCA", "ja": "ペット毒性データベース • ASPCA", "ko": "반려동물 독성 데이터베이스 • ASPCA", "zh": "宠物毒性数据库 • ASPCA", "ar": "قاعدة سمية الحيوانات الأليفة • ASPCA"],
        "Overview": ["de": "Übersicht", "fr": "Aperçu", "es": "Resumen", "it": "Panoramica", "pt": "Visão geral", "ru": "Обзор", "ja": "概要", "ko": "개요", "zh": "概览", "ar": "نظرة عامة"],
        "Care": ["de": "Pflege", "fr": "Soins", "es": "Cuidados", "it": "Cura", "pt": "Cuidados", "ru": "Уход", "ja": "ケア", "ko": "관리", "zh": "养护", "ar": "العناية"],
        "Details": ["de": "Details", "fr": "Détails", "es": "Detalles", "it": "Dettagli", "pt": "Detalhes", "ru": "Подробности", "ja": "詳細", "ko": "상세정보", "zh": "详情", "ar": "التفاصيل"],
        "Filter": ["de": "Filtern", "fr": "Filtrer", "es": "Filtrar", "it": "Filtra", "pt": "Filtrar", "ru": "Фильтр", "ja": "絞り込み", "ko": "필터", "zh": "筛选", "ar": "تصفية"],
        "Sort": ["de": "Sortieren", "fr": "Trier", "es": "Ordenar", "it": "Ordina", "pt": "Ordenar", "ru": "Сортировать", "ja": "並べ替え", "ko": "정렬", "zh": "排序", "ar": "ترتيب"],
        "All rooms": ["de": "Alle Räume", "fr": "Toutes les pièces", "es": "Todas las habitaciones", "it": "Tutte le stanze", "pt": "Todos os cômodos", "ru": "Все комнаты", "ja": "すべての部屋", "ko": "모든 방", "zh": "全部房间", "ar": "كل الغرف"],
        "All species": ["de": "Alle Arten", "fr": "Toutes les espèces", "es": "Todas las especies", "it": "Tutte le specie", "pt": "Todas as espécies", "ru": "Все виды", "ja": "すべての種類", "ko": "모든 종", "zh": "全部品种", "ar": "كل الأنواع"],
        "All health states": ["de": "Alle Zustände", "fr": "Tous les états", "es": "Todos los estados", "it": "Tutti gli stati", "pt": "Todos os estados", "ru": "Все состояния", "ja": "すべての健康状態", "ko": "모든 건강 상태", "zh": "全部健康状态", "ar": "كل الحالات الصحية"],
        "Reset filters": ["de": "Filter zurücksetzen", "fr": "Réinitialiser les filtres", "es": "Restablecer filtros", "it": "Azzera filtri", "pt": "Limpar filtros", "ru": "Сбросить фильтры", "ja": "フィルターをリセット", "ko": "필터 초기화", "zh": "重置筛选", "ar": "إعادة ضبط التصفية"],
        "Species": ["de": "Art", "fr": "Espèce", "es": "Especie", "it": "Specie", "pt": "Espécie", "ru": "Вид", "ja": "種類", "ko": "종", "zh": "品种", "ar": "النوع"],
        "Health": ["de": "Gesundheit", "fr": "Santé", "es": "Salud", "it": "Salute", "pt": "Saúde", "ru": "Здоровье", "ja": "健康", "ko": "건강", "zh": "健康", "ar": "الصحة"],
        "Summary": ["de": "Zusammenfassung", "fr": "Résumé", "es": "Resumen", "it": "Riepilogo", "pt": "Resumo", "ru": "Сводка", "ja": "概要", "ko": "요약", "zh": "摘要", "ar": "الملخص"],
        "Water": ["de": "Wasser", "fr": "Eau", "es": "Agua", "it": "Acqua", "pt": "Água", "ru": "Вода", "ja": "水", "ko": "물", "zh": "水", "ar": "الماء"],
        "Breakdown": ["de": "Aufschlüsselung", "fr": "Répartition", "es": "Distribución", "it": "Ripartizione", "pt": "Distribuição", "ru": "Распределение", "ja": "内訳", "ko": "분포", "zh": "分布", "ar": "التوزيع"],
        "View photo": ["de": "Foto anzeigen", "fr": "Voir la photo", "es": "Ver foto", "it": "Visualizza foto", "pt": "Ver foto", "ru": "Посмотреть фото", "ja": "写真を見る", "ko": "사진 보기", "zh": "查看照片", "ar": "عرض الصورة"],
        "Add journal photo": ["de": "Tagebuchfoto hinzufügen", "fr": "Ajouter une photo de suivi", "es": "Añadir foto al diario", "it": "Aggiungi foto al diario", "pt": "Adicionar foto ao diário", "ru": "Добавить фото в журнал", "ja": "記録写真を追加", "ko": "일지 사진 추가", "zh": "添加日记照片", "ar": "إضافة صورة للسجل"],
        "Delete photo": ["de": "Foto löschen", "fr": "Supprimer la photo", "es": "Eliminar foto", "it": "Elimina foto", "pt": "Excluir foto", "ru": "Удалить фото", "ja": "写真を削除", "ko": "사진 삭제", "zh": "删除照片", "ar": "حذف الصورة"],
        "Delete this photo?": ["de": "Dieses Foto löschen?", "fr": "Supprimer cette photo ?", "es": "¿Eliminar esta foto?", "it": "Eliminare questa foto?", "pt": "Excluir esta foto?", "ru": "Удалить это фото?", "ja": "この写真を削除しますか？", "ko": "이 사진을 삭제할까요?", "zh": "删除此照片？", "ar": "حذف هذه الصورة؟"],
        "Use as cover": ["de": "Als Titelbild verwenden", "fr": "Utiliser comme couverture", "es": "Usar como portada", "it": "Usa come copertina", "pt": "Usar como capa", "ru": "Сделать обложкой", "ja": "カバーに設定", "ko": "커버로 사용", "zh": "设为封面", "ar": "استخدام كصورة غلاف"],
        "Cover photo": ["de": "Titelbild", "fr": "Photo de couverture", "es": "Foto de portada", "it": "Foto di copertina", "pt": "Foto de capa", "ru": "Обложка", "ja": "カバー写真", "ko": "커버 사진", "zh": "封面照片", "ar": "صورة الغلاف"],
        "No photos": ["de": "Keine Fotos", "fr": "Aucune photo", "es": "Sin fotos", "it": "Nessuna foto", "pt": "Sem fotos", "ru": "Нет фото", "ja": "写真なし", "ko": "사진 없음", "zh": "暂无照片", "ar": "لا توجد صور"],
        "Choose a photo": ["de": "Foto auswählen", "fr": "Choisir une photo", "es": "Elegir foto", "it": "Scegli foto", "pt": "Escolher foto", "ru": "Выбрать фото", "ja": "写真を選択", "ko": "사진 선택", "zh": "选择照片", "ar": "اختيار صورة"],
        "Take photo": ["de": "Foto aufnehmen", "fr": "Prendre une photo", "es": "Tomar foto", "it": "Scatta foto", "pt": "Tirar foto", "ru": "Сделать фото", "ja": "写真を撮る", "ko": "사진 찍기", "zh": "拍照", "ar": "التقاط صورة"],
        "Retake photo": ["de": "Foto erneut aufnehmen", "fr": "Reprendre la photo", "es": "Volver a tomar foto", "it": "Scatta di nuovo", "pt": "Tirar foto novamente", "ru": "Переснять фото", "ja": "撮り直す", "ko": "다시 찍기", "zh": "重新拍照", "ar": "إعادة التقاط الصورة"],
        "Discard photo": ["de": "Foto verwerfen", "fr": "Annuler la photo", "es": "Descartar foto", "it": "Scarta foto", "pt": "Descartar foto", "ru": "Отменить фото", "ja": "写真を破棄", "ko": "사진 버리기", "zh": "放弃照片", "ar": "تجاهل الصورة"],
        "Photo could not be saved.": ["de": "Foto konnte nicht gespeichert werden.", "fr": "Impossible d’enregistrer la photo.", "es": "No se pudo guardar la foto.", "it": "Impossibile salvare la foto.", "pt": "Não foi possível salvar a foto.", "ru": "Не удалось сохранить фото.", "ja": "写真を保存できませんでした。", "ko": "사진을 저장할 수 없습니다.", "zh": "无法保存照片。", "ar": "تعذر حفظ الصورة."],
        "Date": ["de": "Datum", "fr": "Date", "es": "Fecha", "it": "Data", "pt": "Data", "ru": "Дата", "ja": "日付", "ko": "날짜", "zh": "日期", "ar": "التاريخ"],
        "Close": ["de": "Schließen", "fr": "Fermer", "es": "Cerrar", "it": "Chiudi", "pt": "Fechar", "ru": "Закрыть", "ja": "閉じる", "ko": "닫기", "zh": "关闭", "ar": "إغلاق"],
        "Change room": ["de": "Raum ändern", "fr": "Changer de pièce", "es": "Cambiar habitación", "it": "Cambia stanza", "pt": "Alterar cômodo", "ru": "Изменить комнату", "ja": "部屋を変更", "ko": "방 변경", "zh": "更改房间", "ar": "تغيير الغرفة"],
        "Actions": ["de": "Aktionen", "fr": "Actions", "es": "Acciones", "it": "Azioni", "pt": "Ações", "ru": "Действия", "ja": "操作", "ko": "작업", "zh": "操作", "ar": "الإجراءات"],
        "Upcoming care": ["de": "Anstehende Pflege", "fr": "Soins à venir", "es": "Cuidados próximos", "it": "Cure imminenti", "pt": "Próximos cuidados", "ru": "Предстоящий уход", "ja": "今後のケア", "ko": "예정된 관리", "zh": "即将到来的养护", "ar": "العناية القادمة"],
        "All care": ["de": "Alle Pflegeaufgaben", "fr": "Tous les soins", "es": "Todos los cuidados", "it": "Tutte le cure", "pt": "Todos os cuidados", "ru": "Весь уход", "ja": "すべてのケア", "ko": "모든 관리", "zh": "全部养护", "ar": "كل أعمال العناية"]
    ]
    static func text(_ en: String, _ tr: String, language: String) -> String {
        if language == "tr" { return tr }
        return experienceTranslations[en]?[language] ?? translated[en]?[language] ?? en
    }
}
func L(_ en: String, _ tr: String) -> String { AppLanguage.text(en, tr, language: AppLanguage.code) }

// Explicit formatting is necessary even when SwiftUI's environment locale is set.
extension Date {
    func gardenFormatted(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle, language: String = AppLanguage.code) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: Locale(identifier: language)))
    }
}



enum BackupError: Error { case unsupported, invalidData, tooLarge, missingPhoto }
struct GardenBackup: Codable {
    var version = 1
    var exportedAt = Date()
    var plants: [Plant]
    var photos: [String: Data]
    static let maxBytes = 100 * 1024 * 1024
    static func decodePortable(_ bytes: Data) throws -> GardenBackup {
        guard bytes.count <= maxBytes else { throw BackupError.tooLarge }
        let json = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? Data(bytes.dropFirst(3)) : bytes
        let backup = try JSONDecoder().decode(GardenBackup.self, from: json)
        try backup.validate()
        return backup
    }
    func removingDemoRecords() -> GardenBackup {
        var result = self
        result.plants = plants.filter { !$0.isDemo }
        let referenced = Self.photoNames(result.plants)
        result.photos = photos.filter { referenced.contains($0.key) }
        return result
    }
    static func validPhotoName(_ name: String) -> Bool {
        name.hasSuffix(".jpg") && UUID(uuidString: String(name.dropLast(4))) != nil
    }
    static func photoNames(_ plants: [Plant]) -> Set<String> {
        Set(plants.flatMap { p in ([p.photo] + p.events.map(\.photo)).compactMap { $0 } })
    }
    func validate() throws {
        guard version == 1 else { throw BackupError.unsupported }
        guard plants.count <= 10000, Set(plants.map(\.id)).count == plants.count else { throw BackupError.invalidData }
        let names = Self.photoNames(plants)
        guard names == Set(photos.keys), names.allSatisfy(Self.validPhotoName) else { throw BackupError.invalidData }
        var total = 0
        for bytes in photos.values {
            guard !bytes.isEmpty, bytes.count <= 10 * 1024 * 1024 else { throw BackupError.invalidData }
            total += bytes.count
            guard total <= Self.maxBytes else { throw BackupError.tooLarge }
        }
        for plant in plants {
            let plans = plant.carePlans ?? []
            guard !plant.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  (1...90).contains(plant.interval),
                  Set(plant.events.map(\.id)).count == plant.events.count,
                  Set(plans.map(\.kind)).count == plans.count,
                  plans.allSatisfy({ CarePlan.kinds.contains($0.kind) && (1...730).contains($0.interval) }),
                  Set((plant.customTasks ?? []).map(\.id)).count == (plant.customTasks ?? []).count,
                  (plant.customTasks ?? []).allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...730).contains($0.interval) })
            else { throw BackupError.invalidData }
        }
    }
    func newPlants(excluding existing: [Plant]) -> [Plant] {
        let ids = Set(existing.map(\.id))
        return plants.filter { !ids.contains($0.id) }
    }
    static func remap(_ plant: Plant, names: [String: String]) -> Plant {
        var result = plant
        result.photo = plant.photo.flatMap { names[$0] }
        for i in result.events.indices {
            result.events[i].photo = result.events[i].photo.flatMap { names[$0] }
        }
        return result
    }
}

enum Vacation {
    // The selected return day is the first day notifications resume.
    static func active(until: Date?, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let until else { return false }
        return calendar.startOfDay(for: until) > calendar.startOfDay(for: now)
    }
    static func notificationDay(_ original: Date, earliest: Date, until: Date?, calendar: Calendar = .current) -> Date {
        let day = max(calendar.startOfDay(for: original), calendar.startOfDay(for: earliest))
        return until.map { max(day, calendar.startOfDay(for: $0)) } ?? day
    }
    static func handoff(plants: [Plant], through: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let end = calendar.startOfDay(for: through)
        let today = calendar.startOfDay(for: now)
        var lines = [L("Plant care checklist", "Bitki bakım listesi"), L("Through ", "Dönüş tarihi: ") + through.gardenFormatted(date: .abbreviated, time: .omitted), L("Inspect before acting; only water or perform care when needed. These are current scheduled checks, not forecasts of later care.", "Bakım öncesi kontrol et; yalnızca gerektiğinde sula veya bakım yap. Bunlar mevcut kontrol tarihleri, sonraki bakımların tahmini değildir."), ""]
        for p in plants where p.isActive {
            var items: [(Date, String)] = []
            if calendar.startOfDay(for: p.scheduled(p.nextCheck, calendar: calendar)) <= end {
                items.append((max(today, calendar.startOfDay(for: p.scheduled(p.nextCheck, calendar: calendar))), L("Check soil", "Toprağı kontrol et")))
            }
            for plan in p.carePlans ?? [] where calendar.startOfDay(for: p.scheduled(plan.next, calendar: calendar)) <= end {
                items.append((max(today, calendar.startOfDay(for: p.scheduled(plan.next, calendar: calendar))), plan.title))
            }
            for task in p.customTasks ?? [] where calendar.startOfDay(for: p.scheduled(task.next, calendar: calendar)) <= end {
                items.append((max(today, calendar.startOfDay(for: p.scheduled(task.next, calendar: calendar))), task.title))
            }
            if !items.isEmpty {
                lines.append(p.name + (p.room.isEmpty ? "" : " · " + p.room))
                for item in items.sorted(by: { $0.0 < $1.0 }) {
                    lines.append("• " + item.0.gardenFormatted(date: .abbreviated, time: .omitted) + " — " + item.1)
                }
                lines.append("")
            }
        }
        if lines.count == 4 { lines.append(L("No currently scheduled checks in this period.", "Bu dönemde şu an planlanmış kontrol yok.")) }
        return lines.joined(separator: "\n")
    }
}


enum LightObservation: String, CaseIterable, Identifiable {
    case direct, brightIndirect, moderate, low
    var id: String { rawValue }
    var title: String {
        switch self {
        case .direct: L("Direct sun", "Doğrudan güneş")
        case .brightIndirect: L("Bright indirect", "Parlak dolaylı ışık")
        case .moderate: L("Moderate indirect", "Orta dolaylı ışık")
        case .low: L("Low light", "Az ışık")
        }
    }
    var explanation: String {
        switch self {
        case .direct: L("Sunbeams reach the leaves. Check the species' needs and introduce stronger light gradually.", "Güneş ışınları yapraklara ulaşıyor. Türün ihtiyacını kontrol et; daha güçlü ışığa kademeli alıştır.")
        case .brightIndirect: L("A bright spot without direct rays on the leaves. Compare with the species guide.", "Yapraklara doğrudan güneş gelmeyen aydınlık bir yer. Tür rehberiyle karşılaştır.")
        case .moderate: L("Daylight is present but less intense. Observe new growth and compare with species needs.", "Gün ışığı var ancak daha zayıf. Yeni büyümeyi gözlemle ve türün ihtiyaçlarıyla karşılaştır.")
        case .low: L("Very little daylight. Check whether the species can tolerate this location; a brighter spot may be needed.", "Gün ışığı çok az. Türün bu ortamı tolere edip edemediğini kontrol et; daha aydınlık bir yer gerekebilir.")
        }
    }
}


struct GardenStatistics {
    struct Day: Identifiable {
        let date: Date
        var total: Int
        var id: Date { date }
    }
    var days: [Day]
    var waterings = 0
    var otherCare = 0
    var measuredCount = 0
    var liters: Double = 0
    var photos = 0
    var measurements = 0
    var activeCount: Int
    init(plants: [Plant], days count: Int, now: Date = Date(), calendar: Calendar = .current) {
        let count = max(1, min(366, count))
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(count - 1), to: today) ?? today
        activeCount = plants.filter(\.isActive).count
        var daily: [Date: Int] = [:]
        for plant in plants {
            for event in plant.events where event.date >= start && event.date <= now {
                if event.kind == .watering {
                    waterings += 1
                    if let ml = Double(event.note), ml.isFinite, (0.1...100000).contains(ml) {
                        measuredCount += 1; liters += ml / 1000
                    }
                } else if event.kind == .custom || CarePlan.kinds.contains(event.kind) { otherCare += 1 }
                if event.kind == .measurement { measurements += 1 }
                if event.photo != nil { photos += 1 }
                if event.kind == .watering || event.kind == .custom || CarePlan.kinds.contains(event.kind) {
                    daily[calendar.startOfDay(for: event.date), default: 0] += 1
                }
            }
        }
        days = (0..<count).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return Day(date: day, total: daily[day, default: 0])
        }
    }
}


enum PlantLabel {
    static func payload(_ id: UUID) -> String { "plantcare://plant/" + id.uuidString }
    static func parse(_ value: String) -> UUID? {
        let prefix = "plantcare://plant/"
        guard value.hasPrefix(prefix) else { return nil }
        let raw = String(value.dropFirst(prefix.count))
        guard raw.count == 36 else { return nil }
        return UUID(uuidString: raw)
    }
}

enum QuickCare {
    static let category = "plantcare.single"
    static let watered = "plantcare.watered"
    static let tomorrow = "plantcare.tomorrow"
    static func eligible(_ plant: Plant, expected: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        plant.sendsReminders && plant.nextCheck == expected && plant.isDue(on: now, calendar: calendar)
    }
}

enum PlantSymptom: String, CaseIterable, Identifiable {
    case yellow, wilt, brownTips, spots, pests, weakGrowth, leafDrop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .yellow: L("Yellow leaves", "Sararan yapraklar")
        case .wilt: L("Wilting", "Solma")
        case .brownTips: L("Brown leaf tips", "Kahverengi yaprak uçları")
        case .spots: L("Leaf spots", "Yaprak lekeleri")
        case .pests: L("Visible pests or webbing", "Görünen zararlılar veya ağlar")
        case .weakGrowth: L("Weak or stretched growth", "Zayıf veya uzayan büyüme")
        case .leafDrop: L("Leaf drop", "Yaprak dökülmesi")
        }
    }
    var symbol: String {
        switch self {
        case .yellow: "leaf.fill"
        case .wilt: "arrow.down"
        case .brownTips: "leaf"
        case .spots: "circle.dotted"
        case .pests: "ladybug"
        case .weakGrowth: "arrow.up.right"
        case .leafDrop: "wind"
        }
    }
    var causes: String {
        switch self {
        case .yellow: L("Excess moisture, inadequate light, nutrient stress or normal aging.", "Fazla nem, yetersiz ışık, besin stresi veya doğal yaşlanma.")
        case .wilt: L("Dry soil, excessive moisture or damaged roots.", "Kuru toprak, aşırı nem veya hasarlı kökler.")
        case .brownTips: L("Dry conditions, accumulated salts or restricted roots.", "Kuru koşullar, birikmiş tuzlar veya sıkışmış kökler.")
        case .spots: L("Sun injury, physical damage, pests or leaf disease.", "Güneş yanığı, fiziksel hasar, zararlılar veya yaprak hastalığı.")
        case .pests: L("Mites, aphids, scale or other insects may be present.", "Akarlar, yaprak bitleri, kabuklu bitler veya başka böcekler olabilir.")
        case .weakGrowth: L("Insufficient light, unsuitable temperature or root stress.", "Yetersiz ışık, uygun olmayan sıcaklık veya kök stresi.")
        case .leafDrop: L("Environmental change, moisture stress or pests.", "Ortam değişikliği, nem stresi veya zararlılar.")
        }
    }
    var checks: [String] {
        switch self {
        case .yellow, .wilt:
            [L("Check moisture below the surface before watering.", "Sulamadan önce yüzeyin altındaki nemi kontrol et."), L("Check drainage and look for soft or dark roots if the problem persists.", "Drenajı kontrol et; sorun sürerse yumuşak veya koyu renkli köklere bak.")]
        case .brownTips:
            [L("Review humidity, watering consistency and fertilizer use.", "Nem, sulama düzeni ve gübre kullanımını gözden geçir."), L("Check whether roots have outgrown the pot.", "Köklerin saksıya sığıp sığmadığını kontrol et.")]
        case .spots, .pests:
            [L("Inspect leaf undersides and stems closely; separate affected plants when pests or spreading spots are suspected.", "Yaprak altlarını ve gövdeleri incele; zararlı veya yayılan leke şüphesinde bitkiyi ayır."), L("Avoid applying pesticides or fertilizers until the cause is clearer.", "Neden netleşmeden ilaç veya gübre uygulama.")]
        case .weakGrowth, .leafDrop:
            [L("Compare the location with the species' light preference.", "Konumu türün ışık tercihiyle karşılaştır."), L("Review recent moves, temperature changes and watering habits.", "Son yer değişikliklerini, sıcaklığı ve sulama alışkanlıklarını gözden geçir.")]
        }
    }
}


struct CustomCareTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var interval: Int
    var next: Date
    func isDue(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: next) <= calendar.startOfDay(for: date)
    }
}
extension Plant {
    mutating func completeCustom(_ id: UUID, on date: Date = Date(), note: String = "", calendar: Calendar = .current) {
        guard var tasks = customTasks, let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let task = tasks[index]
        events.append(CareEvent(date: date, kind: .custom, userNote: note, customTaskID: id, customTitle: task.title))
        tasks[index].next = calendar.date(byAdding: .day, value: task.interval, to: calendar.startOfDay(for: date)) ?? date
        customTasks = tasks
    }
    mutating func correctEvent(_ event: CareEvent, remove: Bool = false, calendar: Calendar = .current) {
        let previous = events.first(where: { $0.id == event.id })
        let oldLatestWater = events.filter { $0.kind == .watering }.max { $0.date < $1.date }
        if remove { events.removeAll { $0.id == event.id } }
        else if let index = events.firstIndex(where: { $0.id == event.id }) { events[index] = event }
        else { events.append(event) }
        let newLatestWater = events.filter { $0.kind == .watering }.max { $0.date < $1.date }
        if event.kind == .watering || previous?.kind == .watering {
            if oldLatestWater?.id != newLatestWater?.id || oldLatestWater?.date != newLatestWater?.date {
                lastWatered = newLatestWater?.date
                let base = newLatestWater?.date ?? Date()
                nextCheck = calendar.date(byAdding: .day, value: newLatestWater == nil ? 0 : effectiveInterval(on: base, calendar: calendar), to: calendar.startOfDay(for: base)) ?? base
                observedIntervals = []; pendingMoisture = false; explanation = ""
            }
        }
        // Other reminder dates are intentional settings and are not rewritten by journal corrections.
    }
}
enum CareUnits {
    static var american: Bool { UserDefaults.standard.string(forKey: "careUnits") == "us" }
    static func water(_ ml: Double) -> String {
        (american ? ml / 29.5735295625 : ml).formatted(.number.precision(.fractionLength(0...1))) + (american ? " fl oz" : " mL")
    }
    static func height(_ cm: Double) -> String {
        (american ? cm / 2.54 : cm).formatted(.number.precision(.fractionLength(0...1))) + (american ? " in" : " cm")
    }
    static func toML(_ amount: Double, american: Bool) -> Double { american ? amount * 29.5735295625 : amount }
    static func toCM(_ amount: Double, american: Bool) -> Double { american ? amount * 2.54 : amount }
}


enum PlantCategory: String, CaseIterable, Identifiable {
    case indoor, outdoor, succulent, cactus
    var id: String { rawValue }
    var title: String {
        switch self { case .indoor: L("Indoor", "İç mekân"); case .outdoor: L("Outdoor", "Dış mekân"); case .succulent: L("Succulents", "Sukulent"); case .cactus: L("Cacti", "Kaktüs") }
    }
}
extension Species {
    var category: PlantCategory {
        if let value = Self.extraCategories[id], let category = PlantCategory(rawValue: value) { return category }
        if ["mammillaria","epiphyllum","christmas"].contains(id) { return .cactus }
        if ["jade","aloe","echeveria","haworthia","kalanchoe","ponytail"].contains(id) { return .succulent }
        if ["lemon","kumquat","calamondin","hibiscus","basil","thyme","lavender","gardenia","jasmine","geranium","azalea"].contains(id) { return .outdoor }
        return .indoor
    }
    var difficulty: String {
        if ["snake","zz","pothos","spider","castiron","jade"].contains(id) { return L("Generally forgiving", "Genellikle dayanıklı") }
        if ["maidenhair","calathea","maranta","gardenia","alocasia","orchid"].contains(id) { return L("More attentive care", "Daha dikkatli bakım") }
        return L("Variable by conditions", "Koşullara göre değişir")
    }
    var soil: String {
        switch category {
        case .succulent: L("Fast-draining mix; check dryness before watering.", "Hızlı drene olan karışım; sulamadan önce kuruluğu kontrol et.")
        case .cactus: L("Use a species-appropriate draining mix; desert and forest cacti differ.", "Türe uygun geçirgen karışım; çöl ve orman kaktüsleri farklıdır.")
        case .outdoor: L("Choose soil for the species and local climate; ensure drainage.", "Türe ve yerel iklime uygun toprak seç; drenaj sağla.")
        case .indoor: L("Use species-appropriate potting medium and drainage; epiphytes may need specialized mix.", "Türe uygun saksı harcı ve drenaj; epifitler özel karışım isteyebilir.")
        }
    }
    var temperature: String {
        category == .outdoor ? L("Check local frost and heat tolerance for this species.", "Türün yerel don ve sıcaklık dayanımını kontrol et.") : L("Avoid abrupt temperature changes; check species-specific limits.", "Ani sıcaklık değişimlerinden kaçın; türe özel sınırları kontrol et.")
    }
    private static let extraCategories: [String: String] = [
        "extra1": "indoor",
        "extra2": "indoor",
        "extra3": "indoor",
        "extra4": "indoor",
        "extra5": "indoor",
        "extra6": "indoor",
        "extra7": "indoor",
        "extra8": "indoor",
        "extra9": "indoor",
        "extra10": "indoor",
        "extra11": "indoor",
        "extra12": "indoor",
        "extra13": "indoor",
        "extra14": "indoor",
        "extra15": "indoor",
        "extra16": "indoor",
        "extra17": "indoor",
        "extra18": "indoor",
        "extra19": "indoor",
        "extra20": "indoor",
        "extra21": "indoor",
        "extra22": "indoor",
        "extra23": "indoor",
        "extra24": "indoor",
        "extra25": "indoor",
        "extra26": "indoor",
        "extra27": "indoor",
        "extra28": "indoor",
        "extra29": "indoor",
        "extra30": "indoor",
        "extra31": "indoor",
        "extra32": "indoor",
        "extra33": "indoor",
        "extra34": "indoor",
        "extra35": "indoor",
        "extra36": "indoor",
        "extra37": "indoor",
        "extra38": "indoor",
        "extra39": "indoor",
        "extra40": "indoor",
        "extra41": "indoor",
        "extra42": "indoor",
        "extra43": "indoor",
        "extra44": "indoor",
        "extra45": "indoor",
        "extra46": "indoor",
        "extra47": "indoor",
        "extra48": "indoor",
        "extra49": "indoor",
        "extra50": "indoor",
        "extra51": "indoor",
        "extra52": "indoor",
        "extra53": "indoor",
        "extra54": "indoor",
        "extra55": "indoor",
        "extra56": "succulent",
        "extra57": "succulent",
        "extra58": "succulent",
        "extra59": "succulent",
        "extra60": "succulent",
        "extra61": "succulent",
        "extra62": "succulent",
        "extra63": "succulent",
        "extra64": "succulent",
        "extra65": "succulent",
        "extra66": "succulent",
        "extra67": "succulent",
        "extra68": "succulent",
        "extra69": "succulent",
        "extra70": "succulent",
        "extra71": "cactus",
        "extra72": "cactus",
        "extra73": "cactus",
        "extra74": "cactus",
        "extra75": "cactus",
        "extra76": "cactus",
        "extra77": "cactus",
        "extra78": "cactus",
        "extra79": "outdoor",
        "extra80": "outdoor",
        "extra81": "outdoor",
        "extra82": "outdoor",
        "extra83": "outdoor",
        "extra84": "outdoor",
        "extra85": "outdoor",
        "extra86": "outdoor",
        "extra87": "outdoor",
        "extra88": "outdoor",
        "extra89": "outdoor",
        "extra90": "outdoor",
        "extra91": "outdoor",
        "extra92": "outdoor",
        "extra93": "outdoor",
        "extra94": "outdoor",
        "extra95": "outdoor",
        "extra96": "outdoor",
        "extra97": "outdoor",
        "extra98": "outdoor",
        "extra99": "outdoor",
        "extra100": "outdoor",
        "extra101": "outdoor",
        "extra102": "outdoor",
        "extra103": "outdoor",
        "extra104": "outdoor"
    ]
}


enum GardenHealth: String, CaseIterable, Identifiable {
    case unknown, healthy, watching, needsCare
    var id: String { rawValue }
    var title: String {
        switch self {
        case .unknown: L("Not assessed", "Değerlendirilmedi")
        case .healthy: L("Healthy", "Sağlıklı")
        case .watching: L("Watching", "Gözlem altında")
        case .needsCare: L("Needs care", "Bakım gerekli")
        }
    }
    var symbol: String {
        switch self { case .unknown: "questionmark.circle"; case .healthy: "heart.fill"; case .watching: "eye"; case .needsCare: "exclamationmark.circle" }
    }
}
struct GardenActivity: Identifiable {
    let plant: Plant
    let event: CareEvent
    var id: UUID { event.id }
}
struct GardenInsights {
    struct Bucket: Identifiable {
        let date: Date
        var count: Int = 0
        var ml: Double = 0
        var id: Date { date }
    }
    struct Group: Identifiable {
        let title: String
        let count: Int
        var id: String { title }
    }
    let activities: [GardenActivity]
    let buckets: [Bucket]
    let groups: [Group]
    let rooms: [Group]
    let waterings: Int
    let waterML: Double
    let measured: Int
    let photos: Int
    let active: Int
    let monthly: Int
    init(plants: [Plant], period: Int, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        let month = calendar.dateInterval(of: .month, for: now)?.start ?? today
        let start = period > 0 ? (calendar.date(byAdding: .day, value: -(period - 1), to: today) ?? today) : Date.distantPast
        let all = plants.flatMap { p in p.events.filter { $0.date <= now }.map { GardenActivity(plant: p, event: $0) } }
        func isCare(_ event: CareEvent) -> Bool { event.kind == .watering || event.kind == .custom || CarePlan.kinds.contains(event.kind) }
        func ml(_ event: CareEvent) -> Double? {
            guard event.kind == .watering, let amount = Double(event.note), amount.isFinite, (0.1...100000).contains(amount) else { return nil }
            return amount
        }
        let scoped = all.filter { $0.event.date >= start }
        let care = scoped.filter { isCare($0.event) }
        activities = scoped.sorted { $0.event.date > $1.event.date }
        waterings = care.filter { $0.event.kind == .watering }.count
        let amounts = care.compactMap { ml($0.event) }
        measured = amounts.count; waterML = amounts.reduce(0,+)
        photos = scoped.filter { $0.event.photo != nil }.count
        let live = plants.filter(\.isActive)
        active = live.count
        monthly = all.filter { $0.event.date >= month && isCare($0.event) }.count
        groups = Dictionary(grouping: care, by: { $0.event.kind }).map { Group(title: $0.key.title, count: $0.value.count) }.sorted { $0.count > $1.count }
        rooms = Dictionary(grouping: live, by: { $0.room.isEmpty ? L("No room", "Oda belirtilmedi") : $0.room }).map { Group(title: $0.key, count: $0.value.count) }.sorted { $0.count > $1.count }
        var byDate: [Date: Bucket] = [:]
        if period > 0 {
            for i in 0..<period {
                if let d = calendar.date(byAdding: .day, value: i, to: start) { byDate[d] = Bucket(date: d) }
            }
        }
        for entry in care {
            let day = period == 0 ? (calendar.dateInterval(of: .month, for: entry.event.date)?.start ?? calendar.startOfDay(for: entry.event.date)) : calendar.startOfDay(for: entry.event.date)
            var bucket = byDate[day] ?? Bucket(date: day)
            bucket.count += 1; bucket.ml += ml(entry.event) ?? 0
            byDate[day] = bucket
        }
        buckets = byDate.values.sorted { $0.date < $1.date }
    }
}
extension CareUnits {
    static func volume(_ ml: Double) -> String {
        american ? (ml / 3785.411784).formatted(.number.precision(.fractionLength(0...2))) + " gal" : (ml / 1000).formatted(.number.precision(.fractionLength(0...2))) + " L"
    }
    static func temperature(_ c: Double) -> String {
        (american ? c * 1.8 + 32 : c).formatted(.number.precision(.fractionLength(0...0))) + (american ? " °F" : " °C")
    }
}
extension Species {
    // RHS sources are documented in docs/CARE-SOURCES.md. Only these entries have a specific source.
    var verifiedSoil: String? {
        switch id {
        case "monstera": L("A draining, mildly acidic to neutral potting mix; let it approach dryness before watering.", "Geçirgen, hafif asidik veya nötr saksı harcı; sulamadan önce kuruluğa yaklaşmasını bekle.")
        case "orchid": L("Open orchid bark mix rather than ordinary potting soil.", "Normal saksı toprağı yerine havadar orkide kabuğu karışımı.")
        default: nil
        }
    }
    var verifiedTemperature: String? {
        let minimum: Double
        switch id {
        case "peace","philodendron","snake","rex": minimum = 13
        case "calathea","maranta": minimum = 15
        case "orchid": minimum = 18
        default: return nil
        }
        return L("Outdoor summer nights: keep above ", "Yazın dış mekânda gece sıcaklığı şu değerin üzerinde olsun: ") + CareUnits.temperature(minimum)
    }
}


enum GardenExport {
    static func field(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = ["=", "+", "-", "@", "\t", "\r", "\n"].contains(where: { trimmed.hasPrefix($0) || value.hasPrefix($0) }) ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    static func csv(_ plants: [Plant]) -> String {
        let iso = ISO8601DateFormatter()
        var rows = [["plant_id","plant","species","room","state","care_date","care_type","water_ml","height_cm","note"].map(field).joined(separator: ",")]
        for p in plants where !p.isDemo {
            let base = [p.id.uuidString,p.name,p.species,p.room,p.isActive ? "active" : p.wished == true ? "wishlist" : "archived"]
            if p.events.isEmpty { rows.append((base + ["","","","",""]).map(field).joined(separator: ",")) }
            for e in p.events.sorted(by: { $0.date > $1.date }) {
                rows.append((base + [iso.string(from: e.date),e.customTitle ?? e.kind.rawValue,e.kind == .watering ? e.note : "",e.kind == .measurement ? e.note : "",e.userNote ?? ""]).map(field).joined(separator: ","))
            }
        }
        return "\u{FEFF}" + rows.joined(separator: "\r\n")
    }
}
enum GardenHistoryFilter {
    static func events(_ events: [CareEvent], kind: CareKind?, period: Int, now: Date = Date(), calendar: Calendar = .current) -> [CareEvent] {
        let start = period > 0 ? calendar.date(byAdding: .day, value: -(period - 1), to: calendar.startOfDay(for: now)) ?? now : Date.distantPast
        return events.filter { $0.date >= start && $0.date <= now && (kind == nil || $0.kind == kind) }.sorted { $0.date > $1.date }
    }
}
extension Species {
    var careProfile: String {
        if ["epiphyllum","christmas","extra76","extra77","extra78"].contains(id) { return "forestCactus" }
        if ["orchid","extra40","extra41","extra42"].contains(id) { return "epiphyticOrchid" }
        if id == "extra39" { return "terrestrialOrchid" }
        if ["extra26","extra28","extra29","birdsnest"].contains(id) { return "epiphyticFern" }
        if ["boston","maidenhair","extra25","extra27"].contains(id) { return "fern" }
        if ["calathea","maranta","extra52","extra53","extra54","extra55","fittonia"].contains(id) { return "humidity" }
        if ["extra43","extra44","extra45","extra46"].contains(id) { return "bromeliad" }
        if scientific.hasPrefix("Tillandsia") { return "airPlant" }
        if ["extra65","extra66"].contains(id) { return "livingStone" }
        if category == .cactus || category == .succulent { return "dry" }
        if category == .outdoor { return "outdoor" }
        return "foliage"
    }
    var sourceURL: String {
        switch careProfile {
        case "forestCactus","dry","livingStone": "https://www.rhs.org.uk/plants/types/cacti-succulents/houseplants/growing-guide"
        case "epiphyticFern": "https://www.rhs.org.uk/plants/epiphytic-ferns/how-to-grow-epiphytic-ferns"
        case "airPlant": "https://www.rhs.org.uk/plants/types/houseplants/air-plants"
        case "outdoor": "https://www.rhs.org.uk/plants/search-form"
        default: "https://www.rhs.org.uk/plants/types/houseplants/growing-guide"
        }
    }
    var refinedSoil: String {
        switch careProfile {
        case "forestCactus": L("Open, draining organic mix; avoid prolonged complete dryness.", "Havadar, geçirgen organik harç; uzun süre tamamen kuru bırakma.")
        case "epiphyticOrchid": L("Airy orchid bark mix; do not pack roots in ordinary soil.", "Havadar orkide kabuğu harcı; kökleri normal toprakta sıkıştırma.")
        case "terrestrialOrchid": L("Airy organic mix with drainage.", "Havadar, organik ve geçirgen karışım.")
        case "epiphyticFern": L("Open organic growing medium with excellent drainage.", "Havadar, organik ve iyi drene olan yetiştirme ortamı.")
        case "fern","humidity": L("Moisture-retentive but airy mix; avoid standing water.", "Nem tutan ama havadar harç; su birikmesinden kaçın.")
        case "airPlant": L("No potting soil. Allow airflow and dry after watering.", "Saksı toprağı gerekmez. Hava akımı sağlayıp sulama sonrası kurut.")
        case "livingStone": L("Gritty mineral-rich medium; seasonal watering needs differ.", "Geçirgen, mineral ağırlıklı harç; mevsimsel sulama ihtiyacı değişir.")
        case "bromeliad": L("Airy, free-draining medium appropriate to the growth habit.", "Büyüme biçimine uygun, havadar ve geçirgen ortam.")
        default: verifiedSoil ?? soil
        }
    }
    var refinedLight: String { careProfile == "forestCactus" ? L("Filtered light; avoid strong midday sun.", "Filtreli ışık; güçlü öğle güneşinden kaçın.") : light }
    var refinedHumidity: String {
        switch careProfile {
        case "forestCactus","fern","epiphyticFern","humidity","epiphyticOrchid","terrestrialOrchid": L("Maintain humidity with ventilation; avoid stagnant wet foliage.", "Havalandırmayla birlikte nemi koru; yaprakların sürekli ıslak kalmasını önle.")
        case "dry","livingStone": L("Good airflow; avoid persistently humid, stagnant conditions.", "İyi hava akımı; sürekli nemli ve havasız ortamdan kaçın.")
        default: humidity
        }
    }
    var refinedTemperature: String {
        if careProfile == "airPlant" { return L("Keep above ", "Şu sıcaklığın üzerinde tut: ") + CareUnits.temperature(12) }
        return verifiedTemperature ?? temperature
    }
}


// One shared plan drives both the visible preview and the actual storage transaction.
struct GardenRestorePlan {
    let incoming: [Plant]
    let retained: [Plant]
    let newCount: Int
    let matchingCount: Int
    init(backup: GardenBackup, existing: [Plant], replace: Bool = false, updateExisting: Bool = false) {
        let real = backup.removingDemoRecords().plants
        let oldIDs = Set(existing.map(\.id))
        let incomingIDs = Set(real.map(\.id))
        newCount = real.filter { !oldIDs.contains($0.id) }.count
        matchingCount = real.count - newCount
        incoming = replace || updateExisting ? real : real.filter { !oldIDs.contains($0.id) }
        if replace { retained = [] }
        else if updateExisting { retained = existing.filter { !incomingIDs.contains($0.id) } }
        else { retained = existing }
    }
}


// A stable set of phrase IDs shared across all twelve supported languages.
enum GardenGreeting {
    static let phrases: [String: [String]] = [
        "en": ["Let's grow together.","Make a little time for green.","Every leaf tells a story.","A beautiful shade of green.","Growth takes time.","Small touches, lovely changes.","A little nature, a little peace.","Welcome to your garden.","Every day is a new beginning.","Make room for green.","Follow nature's rhythm.","Take root, sprout, grow.","Every plant grows at its own pace.","Let's grow a little more today.","Enjoy the process of growing.","A little nature at home.","The quiet of a leaf.","A moment with nature.","Hello, green day.","A garden grown with love.","Every sprout begins a story.","A little patience, a little love.","Nature finds its own way.","A lovely day in your garden.","Your little green world.","Stay close to nature today.","Growth is beautiful in the details.","Discover the calm of green.","Every root has a beginning.","Nature's little wonders.","Greener together.","Grow at your own pace.","Discover your garden's rhythm.","Peace comes in green.","New leaves, new days.","A lovely moment with nature."],
        "tr": ["Birlikte büyüyelim.","Bugün yeşile biraz zaman ayır.","Her yaprak bir hikâye.","Yeşilin en güzel hali.","Büyümek zaman ister.","Küçük dokunuşlar, güzel değişimler.","Biraz doğa, biraz huzur.","Bahçene hoş geldin.","Her gün yeni bir başlangıç.","Yeşile yer aç.","Doğanın ritmine eşlik et.","Kök sal, filizlen, büyü.","Her bitki kendi hızında büyür.","Bugün de birlikte yeşerelim.","Büyümenin tadını çıkar.","Evindeki küçük doğa.","Bir yaprak kadar huzur.","Doğaya küçük bir mola.","Yeşil bir güne merhaba.","Sevgiyle büyüyen bir bahçe.","Her filiz yeni bir hikâye.","Biraz sabır, biraz sevgi.","Doğa kendi yolunu bulur.","Bahçende güzel bir gün.","Küçük bir yeşil dünya.","Bugün doğaya yakın ol.","Büyümenin güzelliği ayrıntılarda.","Yeşilin sakinliğini keşfet.","Her kökün bir başlangıcı var.","Doğanın küçük mucizeleri.","Birlikte daha yeşiliz.","Kendi hızında büyü.","Bahçenin ritmini keşfet.","Yeşille gelen huzur.","Yeni yapraklara, yeni günlere.","Doğayla güzel bir an."],
        "de": ["Lass uns gemeinsam wachsen.","Nimm dir Zeit fürs Grüne.","Jedes Blatt erzählt eine Geschichte.","Grün von seiner schönsten Seite.","Wachsen braucht Zeit.","Kleine Gesten, schöne Veränderungen.","Ein bisschen Natur, ein bisschen Ruhe.","Willkommen in deinem Garten.","Jeder Tag ist ein neuer Anfang.","Mach Platz für Grün.","Folge dem Rhythmus der Natur.","Wurzeln schlagen, sprießen, wachsen.","Jede Pflanze wächst in ihrem Tempo.","Wachsen wir heute ein Stück weiter.","Genieße das Wachsen.","Ein Stück Natur zu Hause.","Die Ruhe eines Blattes.","Ein Moment mit der Natur.","Hallo, grüner Tag.","Ein Garten, der mit Liebe wächst.","Jeder Trieb beginnt eine Geschichte.","Ein bisschen Geduld, ein bisschen Liebe.","Die Natur findet ihren Weg.","Ein schöner Tag in deinem Garten.","Deine kleine grüne Welt.","Sei der Natur heute nah.","Die Schönheit des Wachsens liegt im Detail.","Entdecke die Ruhe des Grüns.","Jede Wurzel hat einen Anfang.","Die kleinen Wunder der Natur.","Gemeinsam grüner.","Wachse in deinem eigenen Tempo.","Entdecke den Rhythmus deines Gartens.","Grün bringt Ruhe.","Neue Blätter, neue Tage.","Ein schöner Moment mit der Natur."],
        "fr": ["Grandissons ensemble.","Accorde un peu de temps au vert.","Chaque feuille raconte une histoire.","Le vert sous son plus beau jour.","Grandir prend du temps.","Petits gestes, beaux changements.","Un peu de nature, un peu de paix.","Bienvenue dans ton jardin.","Chaque jour est un nouveau départ.","Fais place au vert.","Suis le rythme de la nature.","Prendre racine, germer, grandir.","Chaque plante grandit à son rythme.","Grandissons encore un peu aujourd'hui.","Savoure le plaisir de grandir.","Un coin de nature chez toi.","Le calme d'une feuille.","Un instant avec la nature.","Bonjour, journée verte.","Un jardin qui grandit avec amour.","Chaque pousse commence une histoire.","Un peu de patience, un peu d'amour.","La nature trouve son chemin.","Une belle journée dans ton jardin.","Ton petit monde vert.","Rapproche-toi de la nature aujourd'hui.","La beauté de la croissance est dans les détails.","Découvre la sérénité du vert.","Chaque racine a un début.","Les petits miracles de la nature.","Plus verts ensemble.","Grandis à ton rythme.","Découvre le rythme de ton jardin.","Le vert apporte la paix.","De nouvelles feuilles, de nouveaux jours.","Un beau moment avec la nature."],
        "es": ["Crezcamos juntos.","Dedica un momento al verde.","Cada hoja cuenta una historia.","El verde en su mejor versión.","Crecer lleva tiempo.","Pequeños gestos, hermosos cambios.","Un poco de naturaleza, un poco de calma.","Te damos la bienvenida a tu jardín.","Cada día es un nuevo comienzo.","Haz espacio para el verde.","Sigue el ritmo de la naturaleza.","Echar raíces, brotar, crecer.","Cada planta crece a su ritmo.","Crezcamos un poco más hoy.","Disfruta del proceso de crecer.","Un rincón de naturaleza en casa.","La calma de una hoja.","Un momento con la naturaleza.","Hola, día verde.","Un jardín que crece con amor.","Cada brote inicia una historia.","Un poco de paciencia, un poco de amor.","La naturaleza encuentra su camino.","Un día bonito en tu jardín.","Tu pequeño mundo verde.","Acércate a la naturaleza hoy.","La belleza de crecer está en los detalles.","Descubre la serenidad del verde.","Toda raíz tiene un comienzo.","Las pequeñas maravillas de la naturaleza.","Más verdes juntos.","Crece a tu propio ritmo.","Descubre el ritmo de tu jardín.","La paz llega en verde.","Nuevas hojas, nuevos días.","Un momento bonito con la naturaleza."],
        "it": ["Cresciamo insieme.","Dedica un po' di tempo al verde.","Ogni foglia racconta una storia.","Il verde nella sua forma più bella.","Crescere richiede tempo.","Piccoli gesti, bei cambiamenti.","Un po' di natura, un po' di pace.","Benvenuto nel tuo giardino.","Ogni giorno è un nuovo inizio.","Fai spazio al verde.","Segui il ritmo della natura.","Mettere radici, germogliare, crescere.","Ogni pianta cresce al suo ritmo.","Cresciamo ancora un po' oggi.","Goditi il piacere di crescere.","Un angolo di natura in casa.","La quiete di una foglia.","Un momento con la natura.","Ciao, giornata verde.","Un giardino che cresce con amore.","Ogni germoglio inizia una storia.","Un po' di pazienza, un po' d'amore.","La natura trova la sua strada.","Una bella giornata nel tuo giardino.","Il tuo piccolo mondo verde.","Avvicinati alla natura oggi.","La bellezza della crescita è nei dettagli.","Scopri la serenità del verde.","Ogni radice ha un inizio.","Le piccole meraviglie della natura.","Più verdi insieme.","Cresci al tuo ritmo.","Scopri il ritmo del tuo giardino.","Il verde porta pace.","Nuove foglie, nuovi giorni.","Un bel momento con la natura."],
        "pt": ["Vamos crescer juntos.","Dedica um momento ao verde.","Cada folha conta uma história.","O verde na sua forma mais bonita.","Crescer leva tempo.","Pequenos gestos, belas mudanças.","Um pouco de natureza, um pouco de paz.","Bem-vindo ao teu jardim.","Cada dia é um novo começo.","Abre espaço para o verde.","Segue o ritmo da natureza.","Criar raízes, brotar, crescer.","Cada planta cresce ao seu ritmo.","Vamos crescer mais um pouco hoje.","Desfruta do processo de crescer.","Um cantinho de natureza em casa.","A calma de uma folha.","Um momento com a natureza.","Olá, dia verde.","Um jardim que cresce com amor.","Cada rebento começa uma história.","Um pouco de paciência, um pouco de amor.","A natureza encontra o seu caminho.","Um belo dia no teu jardim.","O teu pequeno mundo verde.","Aproxima-te da natureza hoje.","A beleza do crescimento está nos detalhes.","Descobre a serenidade do verde.","Cada raiz tem um começo.","As pequenas maravilhas da natureza.","Mais verdes juntos.","Cresce ao teu próprio ritmo.","Descobre o ritmo do teu jardim.","O verde traz paz.","Novas folhas, novos dias.","Um belo momento com a natureza."],
        "ru": ["Давай расти вместе.","Удели немного времени зелени.","У каждого листа своя история.","Зелень во всей красе.","Для роста нужно время.","Маленькие шаги, прекрасные перемены.","Немного природы, немного покоя.","Добро пожаловать в свой сад.","Каждый день — новое начало.","Освободи место для зелени.","Следуй ритму природы.","Пускай корни, прорастай, расти.","Каждое растение растёт в своём темпе.","Давай сегодня станем чуть зеленее.","Наслаждайся процессом роста.","Уголок природы дома.","Тишина одного листа.","Мгновение наедине с природой.","Здравствуй, зелёный день.","Сад, растущий с любовью.","У каждого ростка своя история.","Немного терпения, немного любви.","Природа находит свой путь.","Прекрасный день в твоём саду.","Твой маленький зелёный мир.","Будь сегодня ближе к природе.","Красота роста — в деталях.","Открой спокойствие зелени.","У каждого корня есть начало.","Маленькие чудеса природы.","Вместе зеленее.","Расти в своём темпе.","Почувствуй ритм своего сада.","Зелень приносит покой.","Новые листья, новые дни.","Прекрасное мгновение с природой."],
        "ja": ["一緒に育てよう。","緑に少し時間を。","一枚の葉にも物語がある。","緑の美しさを感じよう。","成長には時間がかかる。","小さな手入れが素敵な変化に。","自然と、ひとときの安らぎ。","あなたの庭へようこそ。","毎日が新しい始まり。","緑のための場所をつくろう。","自然のリズムに寄り添おう。","根を張り、芽吹き、育つ。","植物はそれぞれのペースで育つ。","今日も一緒に育とう。","成長する楽しさを味わおう。","おうちの小さな自然。","一枚の葉のような静けさ。","自然と過ごすひととき。","緑の一日へようこそ。","愛情で育つ庭。","芽吹きから始まる物語。","少しの忍耐と、少しの愛情。","自然は自分の道を見つける。","庭で素敵な一日を。","あなただけの小さな緑の世界。","今日は自然のそばに。","成長の美しさは細部に宿る。","緑の安らぎを見つけよう。","どんな根にも始まりがある。","自然の小さな奇跡。","一緒にもっと緑豊かに。","自分のペースで育とう。","庭のリズムを感じよう。","緑がもたらす安らぎ。","新しい葉、新しい日々。","自然と素敵なひとときを。"],
        "ko": ["함께 자라요.","오늘은 초록에 잠시 시간을 내요.","모든 잎에는 이야기가 있어요.","가장 아름다운 초록의 모습.","성장에는 시간이 필요해요.","작은 손길, 아름다운 변화.","조금의 자연, 조금의 평온.","당신의 정원에 오신 것을 환영해요.","매일이 새로운 시작이에요.","초록을 위한 자리를 만들어요.","자연의 리듬을 따라가요.","뿌리내리고, 싹트고, 자라요.","모든 식물은 저마다의 속도로 자라요.","오늘도 함께 초록을 키워요.","자라는 즐거움을 느껴요.","집 안의 작은 자연.","잎사귀처럼 고요한 순간.","자연과 함께하는 잠깐의 휴식.","초록빛 하루에 인사해요.","사랑으로 자라는 정원.","모든 새싹은 새로운 이야기예요.","조금의 인내, 조금의 사랑.","자연은 스스로 길을 찾아요.","정원에서 아름다운 하루를.","나만의 작은 초록 세상.","오늘은 자연 가까이 있어요.","성장의 아름다움은 작은 곳에 있어요.","초록의 고요함을 발견해요.","모든 뿌리에는 시작이 있어요.","자연의 작은 기적들.","함께라서 더 푸르게.","나만의 속도로 자라요.","정원의 리듬을 느껴요.","초록이 주는 평온.","새로운 잎, 새로운 하루.","자연과 함께하는 아름다운 순간."],
        "zh": ["让我们一起成长。","今天留一点时间给绿色。","每一片叶子都有自己的故事。","绿色最美的模样。","成长需要时间。","小小的用心，美好的改变。","一点自然，一点宁静。","欢迎来到你的花园。","每一天都是新的开始。","给绿色留个位置。","跟随自然的节奏。","扎根、发芽、成长。","每株植物都有自己的生长节奏。","今天也一起绿意盎然。","享受成长的过程。","家中的一角自然。","一片叶子的宁静。","与自然共度片刻。","你好，绿色的一天。","用爱培育的花园。","每一株新芽都是新的故事。","一点耐心，一点爱。","自然会找到自己的路。","在花园里度过美好的一天。","你的小小绿色世界。","今天与自然更近一点。","成长之美藏在细节里。","发现绿色带来的平静。","每一条根都有起点。","大自然的小小奇迹。","一起更绿意盎然。","按自己的节奏成长。","感受花园的节奏。","绿色带来宁静。","新叶，新的一天。","与自然共度美好时光。"],
        "ar": ["لننمُ معًا.","خصص قليلًا من الوقت للخضرة اليوم.","لكل ورقة حكاية.","الخضرة في أجمل صورها.","النمو يحتاج إلى وقت.","لمسات صغيرة، وتغييرات جميلة.","قليل من الطبيعة، وقليل من السكينة.","مرحبًا بك في حديقتك.","كل يوم بداية جديدة.","أفسح مكانًا للخضرة.","واكب إيقاع الطبيعة.","تجذّر وأنبت وانمُ.","كل نبتة تنمو بإيقاعها الخاص.","لنزدد خضرة معًا اليوم.","استمتع برحلة النمو.","ركن صغير من الطبيعة في بيتك.","هدوء يشبه ورقة شجر.","لحظة مع الطبيعة.","مرحبًا بيوم أخضر.","حديقة تنمو بالحب.","كل برعم بداية حكاية.","قليل من الصبر، وقليل من الحب.","الطبيعة تجد طريقها.","يوم جميل في حديقتك.","عالمك الأخضر الصغير.","اقترب من الطبيعة اليوم.","جمال النمو يكمن في التفاصيل.","اكتشف سكينة الخضرة.","لكل جذر بداية.","عجائب الطبيعة الصغيرة.","معًا نكون أكثر خضرة.","انمُ على وتيرتك الخاصة.","اكتشف إيقاع حديقتك.","الخضرة تجلب السكينة.","أوراق جديدة وأيام جديدة.","لحظة جميلة مع الطبيعة."]
    ]
    static let count = 36
    static func text(_ index: Int, language: String = AppLanguage.code) -> String {
        let values = phrases[language] ?? phrases["en"]!
        return values[values.indices.contains(index) ? index : 0]
    }
    static func next(defaults: UserDefaults = .standard) -> Int {
        let previous = defaults.object(forKey: "gardenGreetingLast") as? Int
        var bag = (defaults.array(forKey: "gardenGreetingBag") as? [Int] ?? []).filter { (0..<count).contains($0) }
        if bag.isEmpty {
            bag = Array(0..<count).shuffled()
            if bag.last == previous { bag.swapAt(0, bag.count - 1) }
        }
        let result = bag.removeLast()
        defaults.set(result, forKey: "gardenGreetingLast")
        defaults.set(bag, forKey: "gardenGreetingBag")
        return result
    }
}
