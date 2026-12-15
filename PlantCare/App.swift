import SwiftUI
import UIKit
import PhotosUI
import Charts
import UniformTypeIdentifiers
import AppIntents
import CoreImage.CIFilterBuiltins
import VisionKit
import Vision
import AVFoundation
import ImageIO

@main struct NurturiaApp: App {
    @UIApplicationDelegateAdaptor(PlantAppDelegate.self) private var appDelegate
    @StateObject private var store = PlantStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("careUnits") private var units = "metric"
    @State private var greetingIndex = 0
    @State private var greetingNeedsRefresh = true
    var body: some Scene {
        WindowGroup {
            RootView(greetingIndex: greetingIndex).environmentObject(store)
                .id(language + units)
                .environment(\.locale, Locale(identifier: AppLanguage.code))
                .environment(\.layoutDirection, AppLanguage.code == "ar" ? .rightToLeft : .leftToRight)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .onChange(of: language) { _, _ in store.publishWidgetSnapshot() }
                .onOpenURL { url in
                    guard url.scheme?.lowercased() == "nurturia", let host = url.host?.lowercased() else { return }
                    store.applyWidgetActions()
                    switch host {
                    case "today": store.pendingRoute = .today
                    case "statistics": store.pendingRoute = .statistics
                    case "qr": store.pendingRoute = .qr
                    case "plant":
                        if let id = UUID(uuidString: url.lastPathComponent) { store.pendingRoute = .plant(id) }
                        else { store.pendingRoute = .today }
                    default: break
                    }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .background { greetingNeedsRefresh = true }
                    if phase == .active {
                        if greetingNeedsRefresh {
                            greetingIndex = GardenGreeting.next()
                            greetingNeedsRefresh = false
                        }
                        store.applyWidgetActions()
                        store.refreshNotifications()
                        store.cleanExports()
                        if UserDefaults.standard.bool(forKey: "automaticLocalBackup") { _ = store.snapshot() }
                    }
                }
        }
    }
}
let forest = Color(red: 0.24, green: 0.40, blue: 0.29)
let cream = Color(red: 0.98, green: 0.96, blue: 0.91)
let leaf = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(red: 0.68, green: 0.81, blue: 0.66, alpha: 1) : UIColor(red: 0.24, green: 0.40, blue: 0.29, alpha: 1)
})
let gardenBackground = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark ? UIColor(red: 0.09, green: 0.13, blue: 0.11, alpha: 1) : UIColor(red: 0.98, green: 0.96, blue: 0.92, alpha: 1)
})
struct GardenCard<Content: View>: View {
    var tint: Color = .clear
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: 24).fill(Color(uiColor: .secondarySystemGroupedBackground)).overlay { RoundedRectangle(cornerRadius: 24).fill(tint.opacity(0.12)) } }
    }
}
struct GardenGlass: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else { content.background(.regularMaterial, in: Capsule()) }
        #else
        content.background(.regularMaterial, in: Capsule())
        #endif
    }
}
// D3 Motion-inspired spring presets, implemented natively (no web runtime).
private enum GardenMotion {
    static let soft = Animation.interpolatingSpring(stiffness: 260, damping: 24)
    static let settle = Animation.interpolatingSpring(stiffness: 280, damping: 22)
    static let pop = Animation.interpolatingSpring(stiffness: 520, damping: 16)
    static let fade = Animation.interpolatingSpring(stiffness: 420, damping: 32)
}
private struct GardenPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : GardenMotion.settle, value: configuration.isPressed)
    }
}
private struct GuideProgress: View {
    let page: Int
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(i == page ? leaf : leaf.opacity(0.2))
                    .frame(width: i == page ? 24 : 7, height: 7)
            }
        }.animation(reduceMotion ? nil : GardenMotion.soft, value: page)
            .accessibilityLabel(L("Page \(page + 1) of \(count)", "\(count) sayfadan \(page + 1). sayfa"))
    }
}
struct BrandMark: View {
    var size: CGFloat = 48
    var body: some View {
        Image("NurtureHeart").resizable().renderingMode(.template).foregroundStyle(leaf).scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct RootView: View {
    let greetingIndex: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var store: PlantStore
    @AppStorage("hasOnboardedV2") private var hasOnboarded = false
    @State private var activeTab = 0
    @State private var routed: GardenRoute?
    @State private var settingsRevision = UUID()
    @State private var todayRevision = UUID()
    var body: some View {
        TabView(selection: $activeTab) {
            TodayView(greetingIndex: greetingIndex).id(todayRevision).tabItem { Label(L("Today", "Bugün"), systemImage: "house.fill") }.tag(0)
            CollectionView().tabItem { Label(L("My plants", "Bitkilerim"), systemImage: "leaf.fill") }.tag(1)
            ScheduleView().tabItem { Label(L("Calendar", "Takvim"), systemImage: "calendar") }.tag(2)
            SettingsView().id(settingsRevision).tabItem { Label(L("Settings", "Ayarlar"), systemImage: "gearshape") }.tag(3)
        }
        .tint(leaf)
        .modifier(NativeGardenTabs())
        .environment(\.gardenTabStep, { delta in
            let next = activeTab + delta
            guard (0..<4).contains(next), routed == nil, hasOnboarded else { return }
            withAnimation(reduceMotion ? nil : GardenMotion.settle) { activeTab = next }
        })
        .sensoryFeedback(.selection, trigger: activeTab)
        .onChange(of: store.pendingRoute, initial: true) { _, _ in consumeRoute() }
        .onChange(of: hasOnboarded) { _, _ in consumeRoute() }
        .sheet(item: $routed) { route in
            switch route {
            case .newPlant: PlantEditor(plant: nil)
            default:
                NavigationStack {
                    Group {
                        switch route {
                        case .plant(let id): PlantDetail(id: id)
                        case .care(let id): PlantDetail(id: id, initialSection: "care")
                        case .photo(let id): JournalPhotoComposer(plantID: id)
                        case .backup: BackupView()
                        case .qr: PlantLabelScanner()
                        case .statistics: GardenStatsView()
                        default: EmptyView()
                        }
                    }.toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Done", "Bitti")) { routed = nil } } }
                }
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !hasOnboarded }, set: { if !$0 { hasOnboarded = true } })) { OnboardingView() }
        .alert(L("Something went wrong", "Bir sorun oluştu"), isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) { Button("OK") { store.errorMessage = nil } } message: { Text(store.errorMessage ?? "") }
    }
    private func consumeRoute() {
        guard hasOnboarded, let route = store.pendingRoute else { return }
        store.pendingRoute = nil
        switch route {
        case .today:
            routed = nil; todayRevision = UUID(); activeTab = 0
        case .settings:
            routed = nil; settingsRevision = UUID(); activeTab = 3
        case .plant(let id), .care(let id), .photo(let id):
            if store.plant(id)?.isActive == true { activeTab = 1; routed = route }
            else { routed = nil; todayRevision = UUID(); activeTab = 0 }
        default: routed = route
        }
    }
}
struct PlantThumb: View {
    @EnvironmentObject var store: PlantStore
    let photo: String?
    var size: CGFloat = 60
    var body: some View {
        Group {
            if let img = store.image(photo, thumbnail: true) { Image(uiImage: img).resizable().scaledToFill() }
            else { ZStack { RoundedRectangle(cornerRadius: 14).fill(leaf.opacity(0.13)); Image(systemName: "leaf.fill").font(.system(size: size * 0.35)).foregroundStyle(leaf) } }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
struct PlantRow: View {
    let plant: Plant
    var body: some View {
        HStack(spacing: 12) {
            PlantThumb(photo: plant.photo)
            VStack(alignment: .leading, spacing: 5) {
                Text(plant.name).font(.headline)
                Text(plant.room.isEmpty ? L("No room", "Oda belirtilmedi") : plant.room).font(.subheadline).foregroundStyle(.secondary)
                Text(plant.paused() ? L("Paused", "Duraklatıldı") : plant.isDue() ? L("Check the soil", "Toprağını kontrol et") : plant.scheduled(plant.nextCheck).gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(plant.isDue() ? Color.orange : leaf)
            }
            Spacer()
        }.padding(.vertical, 4)
    }
}
struct TodayView: View {
    let greetingIndex: Int
    @State private var attentionExpanded = false
    @State private var selectedSection = "overview"
    @EnvironmentObject var store: PlantStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var add = false
    @State private var selected: Plant?
    @State private var bulk = false
    @State private var search = false
    @State private var scan = false
    @State private var library = false
    @State private var photo = false
    @AppStorage("dashboardUpcoming") private var dashboardUpcoming = true
    private var otherDue: [PlannedCare] {
        store.activePlants.filter { !$0.paused() }.flatMap { plant in
            (plant.carePlans ?? []).filter { $0.isDue() }.map { PlannedCare(plant: plant, plan: $0) }
        }.sorted { $0.plan.next < $1.plan.next }
    }
    private var customDue: [Plant] { store.activePlants.filter { !$0.paused() && ($0.customTasks ?? []).contains { $0.isDue() } } }
    private struct Attention: Identifiable {
        let plant: Plant
        let kind: String
        let title: String
        let symbol: String
        let date: Date
        var id: String { plant.id.uuidString + "." + kind }
        var watering: Bool { kind == "watering" }
    }
    private var attention: [Attention] {
        let water = store.due.map { Attention(plant: $0, kind: "watering", title: "", symbol: "drop", date: $0.nextCheck) }
        let plans = otherDue.map { Attention(plant: $0.plant, kind: $0.plan.kind.rawValue, title: $0.plan.title, symbol: $0.plan.kind.symbol, date: $0.plan.next) }
        let custom = customDue.flatMap { plant in
            (plant.customTasks ?? []).filter { $0.isDue() }.map { task in
                Attention(plant: plant, kind: "custom." + task.id.uuidString, title: task.title, symbol: "checklist", date: task.next)
            }
        }
        return (water + plans + custom).sorted { lhs, rhs in
            lhs.date == rhs.date ? lhs.id < rhs.id : lhs.date < rhs.date
        }
    }
    private var upcoming: [Plant] { Array(store.activePlants.filter { !$0.isDue() && !$0.paused() }.sorted { $0.nextCheck < $1.nextCheck }.prefix(4)) }
    private var recent: [GardenActivity] {
        Array(store.plants.flatMap { p in p.events.map { GardenActivity(plant: p, event: $0) } }.sorted { $0.event.date > $1.event.date }.prefix(3))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: AppLanguage.code)))).font(.subheadline).foregroundStyle(.secondary)
                        GardenWelcomeCard(index: greetingIndex)
                    }
                    hero
                    overview
                    if store.activePlants.isEmpty { emptyGardenCard.transition(.opacity.combined(with: .scale(scale: 0.98))) }
                    Text(L("Quick actions", "Hızlı işlemler")).font(.title2.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 10) {
                        quick("plus", L("Add plant", "Bitki ekle")) { add = true }
                        quick("camera", L("Photo", "Fotoğraf")) { photo = true }
                        quick("qrcode.viewfinder", L("Scan", "Tara")) { scan = true }
                        quick("book.closed", L("Guide", "Rehber")) { library = true }
                    }
                    if store.vacationActive, let until = store.vacationUntil {
                        NavigationLink { VacationView() } label: {
                            GardenCard(tint: .orange) {
                                Label(L("Vacation mode", "Tatil modu") + " · " + until.gardenFormatted(date: .abbreviated, time: .omitted), systemImage: "suitcase.rolling").font(.subheadline.bold()).foregroundStyle(.primary)
                            }
                        }.buttonStyle(.plain)
                    }
                    let pinned = store.activePlants.filter { $0.pinned == true }
                    if !pinned.isEmpty {
                        Text(L("Pinned plants", "Sabitlenen bitkiler")).font(.title2.bold())
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) { ForEach(pinned) { plant in
                                Button { selectedSection = "overview"; selected = plant } label: { PlantTile(plant: plant).frame(width: 150) }.buttonStyle(.plain)
                            } }
                        }
                    }
                    if !store.activePlants.isEmpty {
                        HStack {
                            Text(L("Needs attention", "İlgi bekleyenler")).font(.title2.bold())
                            Spacer()
                            if !store.due.isEmpty { Button { bulk = true } label: { Image(systemName: "checklist").padding(12).modifier(GardenGlass()) }.accessibilityLabel(L("Log multiple waterings", "Toplu sulama kaydet")) }
                        }
                        if store.due.isEmpty && otherDue.isEmpty && customDue.isEmpty {
                            GardenCard(tint: leaf) { Label(L("All caught up for today", "Bugün tüm kontroller tamam"), systemImage: "checkmark.seal").foregroundStyle(leaf) }
                        }
                        let tasks = attention
                        ForEach(attentionExpanded ? tasks : Array(tasks.prefix(3))) { item in
                            attentionCard(item)
                                .transition(reduceMotion ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity.combined(with: .scale(scale: 0.94))))
                        }
                        if tasks.count > 3 {
                            Button {
                                withAnimation(reduceMotion ? nil : GardenMotion.soft) { attentionExpanded.toggle() }
                            } label: {
                                HStack {
                                    Spacer()
                                    Text(attentionExpanded ? L("Show less", "Daha az göster") : L("Show more", "Dahasını göster") + " (\(tasks.count - 3))")
                                    Image(systemName: attentionExpanded ? "chevron.up" : "chevron.down")
                                    Spacer()
                                }.font(.subheadline.weight(.semibold)).foregroundStyle(leaf)
                                    .padding(12).background(leaf.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(GardenPressStyle())
                        }
                        if dashboardUpcoming && !upcoming.isEmpty {
                            Text(L("Coming up", "Yaklaşan kontroller")).font(.title2.bold())
                            ForEach(upcoming) { plantCard($0) }
                        }
                    }
                    if !recent.isEmpty {
                        Text(L("Recent activity", "Son bakım hareketleri")).font(.title2.bold())
                        GardenCard {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(recent) { item in
                                    Button { selectedSection = "care"; selected = item.plant } label: { CareEventRow(event: item.event, plantName: item.plant.name, plantID: item.plant.id) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }.padding(18)
            }.background(gardenBackground)
            .navigationTitle("Nurturia").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { search = true } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel(L("Search", "Ara")) } }
            .sheet(isPresented: $add) { PlantEditor(plant: nil) }
            .sheet(isPresented: $bulk) { BulkCareView() }
            .sheet(isPresented: $search) { NavigationStack { GardenSearchView() } }
            .sheet(isPresented: $scan) { NavigationStack { PlantLabelScanner() } }
            .sheet(isPresented: $library) { NavigationStack { LibraryView().toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done", "Bitti")) { library = false } } } } }
            .sheet(isPresented: $photo) { NavigationStack { QuickPhotoView() } }
            .sheet(item: $selected) { p in NavigationStack { PlantDetail(id: p.id, initialSection: selectedSection).toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Done", "Bitti")) { selected = nil } } } } }
            .animation(reduceMotion ? nil : GardenMotion.soft, value: attention.map(\.id))
            .animation(reduceMotion ? nil : GardenMotion.soft, value: store.activePlants.isEmpty)
            .onChange(of: attention.count) { _, count in if count <= 3 { attentionExpanded = false } }
            .modifier(GardenRootSwipe(enabled: !add && !bulk && !search && !scan && !library && !photo && selected == nil))
        }
    }
    private var emptyGardenCard: some View {
        GardenCard(tint: leaf) {
            VStack(alignment: .leading, spacing: 12) {
                BrandMark(size: 48)
                Text(L("Your garden starts here", "Bahçen burada başlıyor")).font(.title2.bold())
                Text(L("Add your first plant and build a care routine that suits it.", "İlk bitkini ekle ve ona uygun bir bakım düzeni oluştur.")).foregroundStyle(.secondary)
                Button(L("Add my first plant", "İlk bitkimi ekle")) { add = true }.buttonStyle(.borderedProminent)
            }
        }
    }
    private var hero: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                VStack(alignment: .leading, spacing: 7) {
                    Text(L("YOUR CARE ROUND", "BUGÜNKÜ BAKIM")).font(.caption.weight(.semibold)).tracking(1.3)
                    Text("\(store.due.count)").font(.system(.largeTitle, design: .rounded, weight: .heavy)).monospacedDigit().contentTransition(reduceMotion ? .identity : .numericText())
                    Text(store.due.isEmpty ? (store.activePlants.isEmpty ? L("Your first plant awaits", "İlk bitkin seni bekliyor") : L("No soil checks due", "Bekleyen toprak kontrolü yok")) : L("Soil checks due", "Toprak kontrolü bekliyor")).font(.headline)
                }
                Spacer()
                Image(systemName: store.due.isEmpty && !store.activePlants.isEmpty ? "checkmark.seal.fill" : "heart.circle.fill").font(.system(size: 54)).foregroundStyle(cream.opacity(0.85)).contentTransition(reduceMotion ? .identity : .symbolEffect(.replace)).symbolEffect(.bounce, value: reduceMotion ? 0 : store.due.count).accessibilityHidden(true)
            }
            Group {
                if store.activePlants.isEmpty {
                    Text(L("Add a plant to start your own care routine.", "İlk bitkini ekle, bakım düzenini oluştur."))
                } else if store.due.isEmpty {
                    Text(otherDue.isEmpty && customDue.isEmpty
                         ? L("All caught up! Enjoy a little time with your garden.", "Bugünkü bakımlar tamam! Bahçenle güzel bir gün geçir.")
                         : L("No watering checks due. Other care tasks are listed below.", "Sulama kontrolü beklemiyor. Diğer bakım görevlerin aşağıda."))
                } else {
                    Text(L("Check the soil first. Water only when needed.", "Önce toprağı kontrol et. Yalnızca ihtiyaç varsa sula."))
                }
            }.font(.subheadline).contentTransition(.opacity)
            if let first = store.due.first {
                Button { selectedSection = "overview"; selected = first } label: { Label(L("Start care", "Bakıma başla"), systemImage: "arrow.right").font(.headline).frame(maxWidth: .infinity).padding(12).modifier(GardenGlass()) }.buttonStyle(.plain)
            }
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white)
            .background { RoundedRectangle(cornerRadius: 30).fill(LinearGradient(colors: [forest, Color(red: 0.32, green: 0.48, blue: 0.32)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
    }
    private var overview: some View {
        let stats = GardenInsights(plants: store.plants, period: 7)
        return NavigationLink { GardenStatsView() } label: {
            GardenCard(tint: leaf) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(L("Your garden at a glance", "Bahçen bir bakışta")).font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(leaf)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 85))], spacing: 8) {
                        GardenMetric(title: L("My plants", "Bitkilerim"), value: "\(stats.active)", symbol: "leaf.fill", tint: leaf)
                        GardenMetric(title: L("Care · 7 days", "Bakım · 7 gün"), value: "\(stats.buckets.reduce(0) { $0 + $1.count })", symbol: "checkmark.circle", tint: .orange)
                        GardenMetric(title: L("Water · 7 days", "Su · 7 gün"), value: CareUnits.volume(stats.waterML), symbol: "drop.fill", tint: .blue)
                    }
                    if stats.buckets.reduce(0, { $0 + $1.count }) == 0 {
                        Text(L("No care recorded in the last 7 days. New entries will appear here.", "Son 7 günde bakım kaydı yok. Yeni kayıtların burada görünecek.")).font(.caption).foregroundStyle(.secondary)
                    }
                    Label(L("Garden statistics", "Bahçe istatistikleri"), systemImage: "chart.bar.xaxis").font(.subheadline.bold()).foregroundStyle(leaf)
                }.foregroundStyle(.primary)
            }
        }.buttonStyle(.plain)
    }
    private func quick(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).foregroundStyle(leaf).frame(width: 48, height: 48).modifier(GardenGlass())
                Text(label).font(.caption.weight(.medium)).multilineTextAlignment(.center).foregroundStyle(.primary)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(GardenPressStyle())
    }
    private func attentionCard(_ item: Attention) -> some View {
        Button { selectedSection = item.watering ? "overview" : "care"; selected = item.plant } label: {
            GardenCard(tint: item.watering ? leaf : .orange) {
                HStack {
                    if item.watering { PlantRow(plant: item.plant) }
                    else {
                        PlantThumb(photo: item.plant.photo, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.plant.name).font(.headline)
                            Label(item.title, systemImage: item.symbol).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.foregroundStyle(.primary)
            }
        }.buttonStyle(GardenPressStyle())
    }
    private func plantCard(_ p: Plant) -> some View {
        Button { selectedSection = "overview"; selected = p } label: { GardenCard { HStack { PlantRow(plant: p); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain)
    }
}


struct CollectionView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanLabel = false
    @State private var add = false
    @State private var query = ""
    @State private var room: String?
    @AppStorage("collectionGrid") private var grid = true
    @AppStorage("collectionSort") private var sort = "manual"
    @State private var dueOnly = false
    @State private var favoriteOnly = false
    @State private var species: String?
    @State private var health: String?
    @State private var bulkSchedule = false
    @State private var editing = false
    @State private var selected: Set<UUID> = []
    @State private var archive = false
    @State private var changeRoom = false
    @State private var roomName = ""
    @State private var water = false
    private var rooms: [String] { Array(Set(store.activePlants.map(\.room).filter { !$0.isEmpty })).sorted() }
    private var speciesNames: [String] { Array(Set(store.activePlants.map(\.species).filter { !$0.isEmpty })).sorted() }
    private var filterCount: Int { [room != nil, species != nil, health != nil, dueOnly, favoriteOnly, sort != "manual"].filter { $0 }.count }
    private var canReorder: Bool { filterCount == 0 && query.isEmpty }
    private var filtered: [Plant] {
        let values = store.activePlants.filter { p in
            (!dueOnly || p.isDue()) && (!favoriteOnly || p.favorite == true) &&
            (room == nil || p.room == room) && (species == nil || p.species == species) &&
            (health == nil || p.status.rawValue == health) && p.matches(query)
        }
        switch sort {
        case "name": return values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "due": return values.sorted { $0.nextCheck < $1.nextCheck }
        case "new": return values.sorted { $0.createdAt > $1.createdAt }
        default: return values
        }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                controls.padding(.horizontal, 16).padding(.vertical, 10)
                if editing && canReorder {
                    Label(L("Drag to reorder", "Sürükleyerek sırala"), systemImage: "hand.draw")
                        .font(.caption).foregroundStyle(.secondary).padding(.bottom, 5)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if filtered.isEmpty { GardenEmpty(symbol: "leaf", title: L("No plants", "Bitki bulunamadı"), message: L("Add a plant or change your filters.", "Bitki ekle veya filtreleri değiştir.")) }
                        if grid {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 14)], spacing: 14) {
                                ForEach(filtered) { plant in plantItem(plant) }
                            }
                        } else {
                            LazyVStack(spacing: 10) { ForEach(filtered) { plant in plantItem(plant) } }
                        }
                    }.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, editing ? 80 : 142)
                }
                .overlay(alignment: .bottomTrailing) {
                    if !editing {
                        VStack(spacing: 12) {
                            Button { scanLabel = true } label: {
                                Image(systemName: "qrcode.viewfinder").font(.title2.weight(.semibold)).frame(width: 48, height: 48)
                                    .foregroundStyle(leaf).background(.regularMaterial, in: Circle())
                            }.accessibilityLabel(L("Scan plant label", "Bitki etiketi tara"))
                            Button { add = true } label: {
                                Image(systemName: "plus").font(.title.weight(.semibold)).frame(width: 56, height: 56)
                                    .foregroundStyle(.white).background(forest, in: Circle())
                            }.accessibilityLabel(L("Add plant", "Bitki ekle"))
                        }.buttonStyle(GardenPressStyle()).padding(18)
                    }
                }
                if editing {
                    HStack {
                        Text(L("\(selected.count) selected", "\(selected.count) seçildi")).font(.subheadline.weight(.semibold))
                        Spacer()
                        Menu {
                            Button(L("Record watering", "Sulamayı kaydet")) { water = true }
                            Button(L("Change room", "Odayı değiştir")) { roomName = ""; changeRoom = true }
                            Button(L("Bulk schedule", "Toplu plan düzenleme")) { bulkSchedule = true }
                            Button(L("Archive plant", "Bitkiyi arşivle"), role: .destructive) { archive = true }
                        } label: { Label(L("Actions", "İşlemler"), systemImage: "ellipsis.circle") }.disabled(selected.isEmpty)
                    }.padding(16).background(.regularMaterial)
                }
            }.background(gardenBackground).modifier(GardenRootSwipe(enabled: !editing && !add && !scanLabel && !bulkSchedule && query.isEmpty)).navigationTitle(L("My plants", "Bitkilerim"))
                .searchable(text: $query, prompt: L("Search plants", "Bitki ara"))
                .animation(reduceMotion ? nil : GardenMotion.soft, value: grid)
                .animation(reduceMotion ? nil : GardenMotion.soft, value: filtered.map(\.id))
                .onChange(of: filtered.map(\.id)) { _, ids in selected.formIntersection(Set(ids)) }
                .sheet(isPresented: $add) { PlantEditor(plant: nil) }
                .sheet(isPresented: $scanLabel) { NavigationStack { PlantLabelScanner() } }
                .sheet(isPresented: $bulkSchedule) { NavigationStack { BulkScheduleView() } }
                .alert(L("Change room", "Odayı değiştir"), isPresented: $changeRoom) {
                    TextField(L("Room", "Oda"), text: $roomName)
                    Button(L("Save", "Kaydet")) {
                        if store.updateSelected(selected, room: roomName.trimmingCharacters(in: .whitespacesAndNewlines)) { finishEditing() }
                    }
                    Button(L("Cancel", "İptal"), role: .cancel) {}
                }
                .confirmationDialog(L("Have you already watered these plants?", "Bu bitkileri suladın mı?"), isPresented: $water, titleVisibility: .visible) {
                    Button(L("Yes, record watering", "Evet, sulamayı kaydet")) { if store.waterSelected(selected) { finishEditing() } }
                }
                .confirmationDialog(L("Archive selected plants?", "Seçili bitkiler arşivlensin mi?"), isPresented: $archive, titleVisibility: .visible) {
                    Button(L("Archive", "Arşivle"), role: .destructive) { if store.updateSelected(selected, archive: true) { finishEditing() } }
                } message: { Text(L("History and photos are kept, but reminders stop.", "Geçmiş ve fotoğraflar korunur, bildirimler durur.")) }
        }
    }
    private var controls: some View {
        HStack(spacing: 12) {
            Menu {
                Picker(L("Room", "Oda"), selection: $room) {
                    Text(L("All rooms", "Tüm odalar")).tag(String?.none)
                    ForEach(rooms, id: \.self) { Text($0).tag(Optional($0)) }
                }
                Picker(L("Species", "Tür"), selection: $species) {
                    Text(L("All species", "Tüm türler")).tag(String?.none)
                    ForEach(speciesNames, id: \.self) { Text($0).tag(Optional($0)) }
                }
                Picker(L("Health", "Sağlık"), selection: $health) {
                    Text(L("All health states", "Tüm sağlık durumları")).tag(String?.none)
                    ForEach(GardenHealth.allCases) { Text($0.title).tag(Optional($0.rawValue)) }
                }
                Picker(L("Sort", "Sırala"), selection: $sort) {
                    Text(L("Manual", "Manuel")).tag("manual")
                    Text(L("Name", "İsim")).tag("name")
                    Text(L("Next check", "Sonraki kontrol")).tag("due")
                    Text(L("Newest", "En yeni")).tag("new")
                }
                Toggle(L("Due only", "Yalnızca bekleyenler"), isOn: $dueOnly)
                Toggle(L("Favorites", "Favoriler"), isOn: $favoriteOnly)
                Button(L("Bulk schedule", "Toplu plan düzenleme")) { bulkSchedule = true }
                Button(L("Reset filters", "Filtreleri sıfırla")) { room = nil; species = nil; health = nil; sort = "manual"; dueOnly = false; favoriteOnly = false }
            } label: {
                Label(filterCount == 0 ? L("Filter", "Filtrele") : L("Filter", "Filtrele") + " (\(filterCount))", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { grid.toggle() } label: { Image(systemName: grid ? "list.bullet" : "square.grid.2x2").font(.title3).frame(width: 36, height: 36) }
                .accessibilityLabel(grid ? L("List view", "Liste görünümü") : L("Grid view", "Kart görünümü"))
            Button(editing ? L("Done", "Bitti") : L("Edit", "Düzenle")) {
                withAnimation(reduceMotion ? nil : GardenMotion.soft) { if editing { finishEditing() } else { editing = true } }
            }.font(.subheadline.weight(.semibold))
        }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(leaf)
    }
    @ViewBuilder private func plantItem(_ plant: Plant) -> some View {
        if editing {
            Button {
                if selected.contains(plant.id) { selected.remove(plant.id) } else { selected.insert(plant.id) }
            } label: {
                tile(plant).overlay(alignment: .topTrailing) {
                    Image(systemName: selected.contains(plant.id) ? "checkmark.circle.fill" : "circle")

                        .font(.title2).foregroundStyle(leaf).padding(8).background(.regularMaterial, in: Circle()).padding(6)
                }
            }.buttonStyle(.plain)
                .modifier(GardenReorderTarget(id: plant.id, enabled: canReorder) { source in
                    guard canReorder else { return }
                    withAnimation(reduceMotion ? nil : GardenMotion.settle) { store.movePlant(source, beforeOrAfter: plant.id) }
                })
                .accessibilityActions {
                    if canReorder {
                        Button(L("Move earlier", "Yukarı taşı")) { store.movePlant(plant.id, offset: -1) }
                        Button(L("Move later", "Aşağı taşı")) { store.movePlant(plant.id, offset: 1) }
                    }
                }
                .accessibilityAddTraits(selected.contains(plant.id) ? .isSelected : [])
        } else {
            NavigationLink { PlantDetail(id: plant.id) } label: { tile(plant) }.buttonStyle(GardenPressStyle())
        }
    }
    @ViewBuilder private func tile(_ plant: Plant) -> some View {
        if grid { PlantTile(plant: plant).foregroundStyle(.primary) }
        else { PlantRow(plant: plant).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: RoundedRectangle(cornerRadius: 18)).foregroundStyle(.primary) }
    }
    private func finishEditing() { editing = false; selected.removeAll() }
}
struct PlantTile: View {
    @EnvironmentObject var store: PlantStore
    let plant: Plant
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .bottomLeading) {
                GeometryReader { geo in
                    if let photo = store.image(plant.photo, thumbnail: true) { Image(uiImage: photo).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped() }
                    else { ZStack { Rectangle().fill(leaf.opacity(0.13)); Image(systemName: "leaf.fill").font(.system(size: 46, weight: .light)).foregroundStyle(leaf) } }
                }.frame(height: 130)
                if plant.isDue() { Label(L("Check", "Kontrol et"), systemImage: "drop").font(.caption2.weight(.semibold)).padding(7).background(.regularMaterial, in: Capsule()).padding(8) }
            }.clipShape(RoundedRectangle(cornerRadius: 15))
            HStack { Text(plant.name).font(.headline).lineLimit(2); Spacer(minLength: 0); if plant.favorite == true { Image(systemName: "heart.fill").foregroundStyle(leaf).accessibilityLabel(L("Favorite", "Favori")) } }
            Text(plant.room.isEmpty ? (plant.species.isEmpty ? L("My plant", "Bitkim") : plant.species) : plant.room).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(plant.paused() ? L("Paused", "Duraklatıldı") : plant.scheduled(plant.nextCheck).gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption2.weight(.medium)).foregroundStyle(leaf)
            if plant.status != .unknown { Label(plant.status.title, systemImage: plant.status.symbol).font(.caption2).foregroundStyle(.secondary) }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: RoundedRectangle(cornerRadius: 21)).accessibilityElement(children: .combine)
    }
}
struct PlantEditor: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var draft: Plant
    @State private var desiredInterval: Int
    @State private var desiredAdaptive: Bool
    @State private var item: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var loading = false
    @State private var library = false
    @State private var camera = false
    let editing: Bool
    init(plant: Plant?, wishlist: Bool = false) {
        var p = plant ?? Plant(name: "")
        if plant == nil && wishlist { p.wished = true }
        _draft = State(initialValue: p); _desiredInterval = State(initialValue: p.interval); _desiredAdaptive = State(initialValue: p.adaptive); editing = plant != nil
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $item, matching: .images) {
                        HStack {
                            if let photoData, let img = UIImage(data: photoData) { Image(uiImage: img).resizable().scaledToFill().frame(width: 70, height: 70).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
                            else { PlantThumb(photo: draft.photo, size: 70) }
                            Text(L("Choose a photo", "Fotoğraf seç"))
                        }
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button { camera = true } label: { Label(photoData == nil ? L("Take photo", "Fotoğraf çek") : L("Retake photo", "Yeniden çek"), systemImage: "camera") } }
                    if draft.photo != nil || photoData != nil {
                        Button(role: .destructive) { photoData = nil; item = nil; draft.photo = nil } label: { Label(L("Delete photo", "Fotoğrafı sil"), systemImage: "trash") }
                    }
                    if draft.wished == true { Label(L("Wishlist entry", "İstek listesi kaydı"), systemImage: "heart").foregroundStyle(leaf) }
                    TextField(L("Plant name", "Bitki adı"), text: $draft.name)
                    TextField(L("Species (optional)", "Tür (isteğe bağlı)"), text: $draft.species)
                    Button(L("Choose from library", "Kütüphaneden seç")) { library = true }
                    TextField(L("Room", "Oda"), text: $draft.room)
                    TextField(L("Pot / drainage", "Saksı / drenaj"), text: $draft.pot)
                }
                Section(L("Watering schedule", "Sulama planı")) {
                    Stepper(L("Check every \(desiredInterval) days", "Her \(desiredInterval) günde kontrol et"), value: $desiredInterval, in: 1...90)
                    Toggle(L("Learn from moisture feedback", "Nem geri bildiriminden öğren"), isOn: $desiredAdaptive)
                    if !editing { DatePicker(L("First soil check", "İlk toprak kontrolü"), selection: $draft.nextCheck, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date) }
                    Text(L("A check date is not a watering instruction.", "Kontrol tarihi, sulama talimatı değildir.")).font(.caption).foregroundStyle(.secondary)
                }
                Section(L("Notes", "Notlar")) { TextField(L("Care notes", "Bakım notları"), text: $draft.notes, axis: .vertical).lineLimit(3...6) }
            }.navigationTitle(editing ? L("Edit plant", "Bitkiyi düzenle") : L("New plant", "Yeni bitki"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(L("Save", "Kaydet")) {
                        if editing && store.plant(draft.id) == nil { return }
                        var saved = editing ? (store.plant(draft.id) ?? draft) : draft
                        saved.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.room = draft.room.trimmingCharacters(in: .whitespacesAndNewlines)
                        saved.species = draft.species; saved.pot = draft.pot; saved.notes = draft.notes
                        if let photoData { guard let name = store.storePhoto(photoData) else { return }; saved.photo = name }
                        else { saved.photo = draft.photo }
                        saved.changeSchedule(interval: desiredInterval, adaptive: desiredAdaptive)
                        if store.save(saved) { dismiss() }
                    }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loading) }
                }
                .task(id: item) { guard let item else { return }; loading = true; defer { loading = false }; if let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled { photoData = data } }
                .sheet(isPresented: $camera) { GardenCamera { image in photoData = image.jpegData(compressionQuality: 0.9); camera = false } }
                .sheet(isPresented: $library) { NavigationStack { LibraryView { species in draft.species = species.scientific; if draft.name.isEmpty { draft.name = species.name }; desiredInterval = species.checkDays; library = false }.toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { library = false } } } } }
        }
    }
}
struct PlantDetail: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    let id: UUID
    @State private var edit = false
    @State private var wet = false
    @State private var confirmWater = false
    @State private var waterAmount = false
    @State private var amount = ""
    @State private var archiveSheet = false
    @State private var reason = ""
    @State private var delete = false
    @State private var editingPlan = false
    @State private var measuring = false
    @State private var height = ""
    @State private var historyEditor = false
    @State private var customEditor = false
    @State private var postponeEditor = false
    @State private var postponeDays = 1
    @State private var profile = false
    @State private var section: String
    @AppStorage("gardenSwipeEnabled") private var swipeEnabled = true
    @State private var coverPreview = false
    @State private var composePhoto = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(id: UUID, initialSection: String = "overview") {
        self.id = id
        _section = State(initialValue: initialSection)
    }
    var body: some View {
        Group {
            if let p = store.plant(id) {
                List {
                    Section {
                        HStack(spacing: 16) {
                            Button { coverPreview = true } label: { PlantThumb(photo: p.photo, size: 88) }
                                .buttonStyle(.plain).disabled(p.photo == nil).accessibilityLabel(L("View photo", "Fotoğrafı görüntüle"))
                            VStack(alignment: .leading, spacing: 7) {
                                Text(p.name).font(.title2.bold())
                                if !p.species.isEmpty { Text(p.species).font(.subheadline).italic() }
                                if !p.room.isEmpty { Label(p.room, systemImage: "house") }
                                if section == "info" && !p.pot.isEmpty { Text(p.pot).font(.caption) }
                            }.foregroundStyle(.primary)
                        }
                        HStack {
                            Label(p.status.title, systemImage: p.status.symbol).font(.subheadline).foregroundStyle(leaf)
                            Spacer()
                            if p.favorite == true { Image(systemName: "heart.fill").foregroundStyle(leaf) }
                            if p.pinned == true { Image(systemName: "pin.fill").foregroundStyle(leaf) }
                        }
                        Picker(L("Plant sections", "Bitki bölümleri"), selection: $section) {
                            Text(L("Overview", "Genel")).tag("overview")
                            Text(L("Care", "Bakım")).tag("care")
                            Text(L("Growth", "Gelişim")).tag("growth")
                            Text(L("Details", "Bilgiler")).tag("info")
                        }.pickerStyle(.segmented).listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
                    }
                    if section == "info" {
                        Section(L("Plant profile", "Bitki profili")) {
                            if !p.notes.isEmpty { Text(p.notes).font(.subheadline) }
                            if let purchase = p.purchasedAt { LabeledContent(L("Purchase date", "Satın alma tarihi"), value: purchase.gardenFormatted(date: .abbreviated, time: .omitted)) }
                            if let tags = p.personalTags, !tags.isEmpty { Text(tags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                            if p.paused(), let until = p.pausedUntil { Label(L("Paused until", "Duraklatıldı:") + " " + until.gardenFormatted(date: .abbreviated, time: .omitted), systemImage: "pause.circle").foregroundStyle(.orange) }
                            Button { profile = true } label: { Label(L("Plant profile", "Bitki profili"), systemImage: "slider.horizontal.3") }
                            NavigationLink { PlantShareView(plant: p) } label: { Label(L("Share plant card", "Bitki kartını paylaş"), systemImage: "square.and.arrow.up") }
                        }
                    }
                    if !p.isActive {
                        Section {
                            Label(p.wished == true ? L("Wishlist", "İstek listesi") : L("Archived plant", "Arşivlenen bitki"), systemImage: p.wished == true ? "heart" : "archivebox").foregroundStyle(.secondary)
                            if let reason = p.archiveReason, !reason.isEmpty { Text(reason).font(.subheadline) }
                            Button(L("Move to my plants", "Bitkilerime taşı")) { store.activate(id) }
                        }
                    }
                    if section == "info", let species = Species.match(p.species) {
                        Section(L("Plant guide", "Bitki rehberi")) { SpeciesGuide(species: species) }
                    }
                    if p.isActive {
                    if section == "overview" {
                    Section(L("Watering", "Sulama")) {
                        LabeledContent(L("Next soil check", "Sonraki toprak kontrolü"), value: p.scheduled(p.nextCheck).gardenFormatted(date: .abbreviated, time: .omitted))
                        LabeledContent(L("Last watered", "Son sulama"), value: p.lastWatered?.gardenFormatted(date: .abbreviated, time: .omitted) ?? L("Not recorded", "Kayıt yok"))
                        LabeledContent(L("Check interval", "Kontrol aralığı"), value: L("\(p.interval) days", "\(p.interval) gün"))
                        if p.seasonalMode == "north" || p.seasonalMode == "south" {
                            LabeledContent(L("Seasonal interval", "Mevsimsel aralık"), value: L("\(p.effectiveInterval()) days", "\(p.effectiveInterval()) gün"))
                        }
                        if !p.explanation.isEmpty { Text(p.explanation == "observedAdjusted" ? L("Adjusted from observed watering intervals after moist-soil feedback.", "Nem geri bildirimi sonrası ölçülen sulama aralıklarına göre güncellendi.") : L("Recent observations support your current interval.", "Son gözlemler mevcut kontrol aralığını destekliyor.")).font(.caption).foregroundStyle(.secondary) }
                        Button { confirmWater = true } label: { Label(L("I watered it", "Suladım"), systemImage: "drop.fill") }
                        Button { amount = ""; waterAmount = true } label: { Label(L("Log measured water amount", "Ölçülen sulama miktarını kaydet"), systemImage: "drop.circle") }
                        if p.measuredWaterTotal > 0 {
                            LabeledContent(L("Total recorded water", "Toplam kayıtlı su"), value: CareUnits.water(p.measuredWaterTotal))
                        }
                        Button { wet = true } label: { Label(L("Soil is still moist", "Toprak hâlâ nemli"), systemImage: "humidity") }
                        Button { store.postpone(id, days: 1, moist: false) } label: { Label(L("Remind me tomorrow", "Yarın hatırlat"), systemImage: "clock") }
                        DisclosureGroup(L("More options", "Diğer seçenekler")) {
                            Button { postponeDays = 1; postponeEditor = true } label: { Label(L("Choose delay", "Erteleme süresi seç"), systemImage: "clock.badge") }
                        }
                    }
                    }
                    if section == "care" {
                    Section(L("Care plans", "Bakım planları")) {
                        ForEach(p.carePlans ?? []) { plan in
                            VStack(alignment: .leading, spacing: 9) {
                                Label(plan.title, systemImage: plan.kind.symbol).font(.headline)
                                Text(p.scheduled(plan.next).gardenFormatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(plan.isDue() && !p.paused() ? Color.orange : Color.secondary)
                                if plan.isDue() && !p.paused() {
                                    HStack {
                                        Button(L("Record care", "Bakımı kaydet")) { store.care(id, kind: plan.kind) }.buttonStyle(.borderedProminent)
                                        Button(L("Check in 7 days", "7 gün ertele")) { store.deferCare(id, kind: plan.kind, days: 7) }.buttonStyle(.bordered)
                                    }
                                }
                            }.padding(.vertical, 5)
                        }
                        Button { editingPlan = true } label: { Label(L("Manage reminders", "Bakım hatırlatıcılarını düzenle"), systemImage: "calendar.badge.plus") }
                    }
                    }
                    if section == "care" {
                    Section(L("Custom care", "Özel bakım")) {
                        ForEach(p.customTasks ?? []) { task in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(task.title).font(.headline)
                                Text(p.scheduled(task.next).gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(task.isDue() && !p.paused() ? Color.orange : Color.secondary)
                                Button(L("Record care", "Bakımı kaydet")) { store.completeCustom(id, taskID: task.id) }.buttonStyle(.bordered)
                            }
                        }
                        Button { customEditor = true } label: { Label(L("Manage custom tasks", "Özel görevleri yönet"), systemImage: "plus.circle") }
                    }
                    }
                    if section == "growth" {
                    Section(L("Growth", "Gelişim")) {
                        GrowthSummary(plant: p)
                        NavigationLink { GardenStatsView(plantID: id) } label: { Label(L("Plant statistics", "Bitki istatistikleri"), systemImage: "chart.bar.xaxis") }
                        Button { composePhoto = true } label: { Label(L("Add journal photo", "Günlüğe fotoğraf ekle"), systemImage: "photo.badge.plus") }
                        Button { height = ""; measuring = true } label: { Label(L("Record height", "Boy ölçümü ekle"), systemImage: "ruler") }
                        NavigationLink { GrowthGallery(plantID: id) } label: { Label(L("Photo timeline", "Fotoğraflı gelişim"), systemImage: "photo.on.rectangle") }
                    }
                    }
                    if section == "care" {
                    Section(L("Other care", "Diğer bakım")) {
                        Button { store.care(id, kind: .fertilizing) } label: { Label(L("Log fertilizing", "Gübreleme kaydet"), systemImage: "leaf.fill") }
                        Button { store.care(id, kind: .pruning) } label: { Label(L("Log pruning", "Budama kaydet"), systemImage: "scissors") }
                        Menu {
                            Button { store.care(id, kind: .repotting) } label: { Label(L("Repotted", "Saksı değişti"), systemImage: "arrow.triangle.2.circlepath") }
                            Button { store.care(id, kind: .cleaning) } label: { Label(L("Leaves cleaned", "Yapraklar temizlendi"), systemImage: "sparkles") }
                            Button { store.care(id, kind: .rotating) } label: { Label(L("Plant rotated", "Bitki döndürüldü"), systemImage: "arrow.clockwise") }
                        } label: { Label(L("More care activities", "Diğer bakım işlemleri"), systemImage: "ellipsis.circle") }
                        Button { composePhoto = true } label: { Label(L("Add journal photo", "Günlüğe fotoğraf ekle"), systemImage: "photo.badge.plus") }
                    }
                    }
                    if section == "info" {
                    Section(L("Plant tools", "Bitki araçları")) {
                        NavigationLink { PlantHealthView() } label: { Label(L("Health checklist", "Sağlık kontrolü"), systemImage: "cross.case") }
                        NavigationLink { PlantLabelView(plant: p) } label: { Label(L("QR plant label", "QR bitki etiketi"), systemImage: "qrcode") }
                    }
                    }
                    if section == "info" {
                    Section(L("Light assessment", "Işık değerlendirmesi")) {
                        NavigationLink { LightAssessmentView(plantID: id) } label: {
                            Label(L("Observe your plant's location", "Bitkinin konumunu değerlendir"), systemImage: "sun.max")
                        }
                        if let observation = p.lightObservation.flatMap(LightObservation.init(rawValue:)) {
                            Text(observation.title).font(.subheadline.weight(.medium))
                            Text(observation.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    }
                    }
                    if section == "care" {
                    Section(L("Care journal", "Bakım günlüğü")) {
                        ForEach(Array(p.events.sorted { $0.date > $1.date }.prefix(3))) { event in
                            CareEventRow(event: event, plantID: id)
                        }
                        if p.events.isEmpty { Text(L("No care recorded yet.", "Henüz bakım kaydı yok.")).foregroundStyle(.secondary) }
                        Button { historyEditor = true } label: { Label(L("Manage care history", "Bakım geçmişini yönet"), systemImage: "pencil.and.list.clipboard") }
                    }
                    }
                    if section == "overview" && p.isActive {
                        Section(L("Upcoming care", "Yaklaşan bakım")) {
                            ForEach(Array((p.carePlans ?? []).sorted { $0.next < $1.next }.prefix(3))) { plan in
                                LabeledContent(plan.title, value: p.scheduled(plan.next).gardenFormatted(date: .abbreviated, time: .omitted))
                            }
                            Button(L("All care", "Tüm bakımlar")) { withAnimation(reduceMotion ? nil : GardenMotion.soft) { section = "care" } }
                        }
                    }
                    if section == "info" {
                    Section {
                        if p.isActive {
                            Button { reason = ""; archiveSheet = true } label: { Label(L("Archive plant", "Bitkiyi arşivle"), systemImage: "archivebox") }
                        }
                        Button(L("Delete plant", "Bitkiyi sil"), role: .destructive) { delete = true }
                    }
                    }
                }.scrollContentBackground(.hidden).background(gardenBackground).navigationTitle(p.name).navigationBarTitleDisplayMode(.inline)
                    .animation(reduceMotion ? nil : GardenMotion.soft, value: section)
                    .modifier(GardenPageSwipe(enabled: swipeEnabled && !coverPreview && !composePhoto && !edit && !editingPlan && !historyEditor && !profile && !customEditor && !postponeEditor && !waterAmount && !measuring && !wet && !confirmWater && !archiveSheet && !delete) { delta in
                        let sections = ["overview", "care", "growth", "info"]
                        if let index = sections.firstIndex(of: section), sections.indices.contains(index + delta) {
                            withAnimation(reduceMotion ? nil : GardenMotion.settle) { section = sections[index + delta] }
                        }
                    })
                    .sensoryFeedback(.selection, trigger: section)
                    .sensoryFeedback(.success, trigger: p.lastWatered)
                    .fullScreenCover(isPresented: $coverPreview) { GardenPhotoBrowser(plantID: id, eventID: nil) }
                    .sheet(isPresented: $composePhoto) { NavigationStack { JournalPhotoComposer(plantID: id) } }
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("Edit", "Düzenle")) { edit = true } } }
                    .sheet(isPresented: $edit) { PlantEditor(plant: p) }
                    .sheet(isPresented: $editingPlan) { CarePlanEditor(plant: p) }
                    .sheet(isPresented: $historyEditor) { NavigationStack { CareHistoryEditor(plantID: id) } }
                    .sheet(isPresented: $profile) { NavigationStack { PlantProfileEditor(plant: p) } }
                    .sheet(isPresented: $customEditor) { NavigationStack { CustomTaskEditor(plantID: id) } }
                    .sheet(isPresented: $postponeEditor) {
                        NavigationStack {
                            Form {
                                Stepper(L("\(postponeDays) days", "\(postponeDays) gün"), value: $postponeDays, in: 1...90)
                                Button(L("Save", "Kaydet")) { store.postpone(id, days: postponeDays, moist: false); postponeEditor = false }
                            }.navigationTitle(L("Choose delay", "Erteleme süresi seç"))
                        }.presentationDetents([.medium])
                    }
                    .sheet(isPresented: $waterAmount) {
                        NavigationStack {
                            Form {
                                Section {
                                    Text(L("Enter the amount actually used after checking the soil, not an estimated dose.", "Toprağı kontrol ettikten sonra gerçekten kullandığın su miktarını gir; tahmini doz değil.")).font(.subheadline).foregroundStyle(.secondary)
                                    TextField(CareUnits.american ? "fl oz" : "mL", text: $amount).keyboardType(.decimalPad)
                                }
                            }.navigationTitle(L("Water amount", "Su miktarı")).navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { waterAmount = false } }
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button(L("Save", "Kaydet")) {
                                            if let ml = Double(amount.replacingOccurrences(of: ",", with: ".")).map { CareUnits.toML($0, american: CareUnits.american) }, ml.isFinite, (0.1...100000).contains(ml) { store.water(id, milliliters: ml); waterAmount = false }
                                        }.disabled(!(Double(amount.replacingOccurrences(of: ",", with: ".")).map { CareUnits.toML($0, american: CareUnits.american) }.map { $0.isFinite && (0.1...100000).contains($0) } ?? false))
                                    }
                                }
                        }.presentationDetents([.medium])
                    }
                    .alert(L("Archive plant?", "Bitki arşivlensin mi?"), isPresented: $archiveSheet) {
                        TextField(L("Reason (optional)", "Sebep (isteğe bağlı)"), text: $reason)
                        Button(L("Archive", "Arşivle")) { store.archive(id, reason: reason); dismiss() }
                        Button(L("Cancel", "İptal"), role: .cancel) {}
                    } message: { Text(L("History and photos are kept, but reminders stop.", "Geçmiş ve fotoğraflar korunur, bildirimler durur.")) }
                    .alert(CareUnits.american ? L("Height in inches", "İnç cinsinden boy") : L("Height in centimeters", "Santimetre cinsinden boy"), isPresented: $measuring) {
                        TextField(CareUnits.american ? "in" : "cm", text: $height).keyboardType(.decimalPad)
                        Button(L("Save", "Kaydet")) {
                            if let cm = Double(height.replacingOccurrences(of: ",", with: ".")).map { CareUnits.toCM($0, american: CareUnits.american) }, cm.isFinite, (0.1...10000).contains(cm) { store.measure(id, centimeters: cm) }
                            else { store.errorMessage = L("Enter a valid height.", "Geçerli bir boy gir.") }
                        }
                        Button(L("Cancel", "İptal"), role: .cancel) {}
                    }
                    .confirmationDialog(L("When should we check again?", "Ne zaman tekrar kontrol edelim?"), isPresented: $wet, titleVisibility: .visible) {
                        ForEach([2,4,7], id: \.self) { days in Button(L("In \(days) days", "\(days) gün sonra")) { store.postpone(id, days: days, moist: true) } }
                    }
                    .confirmationDialog(L("Have you already watered this plant?", "Bu bitkiyi suladın mı?"), isPresented: $confirmWater, titleVisibility: .visible) { Button(L("Yes, record watering", "Evet, sulamayı kaydet")) { store.water(id) } } message: { Text(L("Only water when the plant needs it.", "Yalnızca bitki ihtiyaç duyduğunda sula.")) }
                    .alert(L("Delete this plant and its history?", "Bitki ve bakım geçmişi silinsin mi?"), isPresented: $delete) { Button(L("Delete", "Sil"), role: .destructive) { store.remove(id); dismiss() }; Button(L("Cancel", "İptal"), role: .cancel) {} }
            } else { GardenEmpty(symbol: "leaf", title: L("Plant unavailable", "Bitki bulunamadı"), message: L("This plant is no longer in your garden.", "Bu bitki artık bahçende değil.")) }
        }
    }
}
struct ScheduleView: View {
    @EnvironmentObject var store: PlantStore
    @State private var date = Date()
    private var planned: [Plant] { store.activePlants.filter { Calendar.current.isDate($0.scheduled($0.nextCheck), inSameDayAs: date) || (Calendar.current.isDateInToday(date) && $0.isDue()) } }
    private struct Entry: Identifiable { let plant: Plant; let event: CareEvent; var id: UUID { event.id } }
    private var history: [Entry] { store.plants.flatMap { p in p.events.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }.map { Entry(plant: p, event: $0) } }.sorted { $0.event.date > $1.event.date } }
    var body: some View {
        NavigationStack {
            List {
                Section { VStack(alignment: .leading, spacing: 10) { Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: AppLanguage.code)))).font(.title2.bold()).foregroundStyle(leaf); DatePicker(L("Date", "Tarih"), selection: $date, displayedComponents: .date).datePickerStyle(.graphical); Label(L("Scheduled soil checks", "Planlanan toprak kontrolleri") + " · \(planned.count)", systemImage: "drop").font(.subheadline) } }
                Section(L("Scheduled soil checks", "Planlanan toprak kontrolleri")) {
                    if planned.isEmpty { Text(L("No scheduled checks", "Planlanan kontrol yok")).foregroundStyle(.secondary) }
                    ForEach(planned) { p in NavigationLink { PlantDetail(id: p.id) } label: { PlantRow(plant: p) } }
                }
                Section(L("Other care plans", "Diğer bakım planları")) {
                    ForEach(store.activePlants.flatMap { plant in
                        (plant.carePlans ?? []).filter { plan in
                            Calendar.current.isDate(plant.scheduled(plan.next), inSameDayAs: date) || (Calendar.current.isDateInToday(date) && plan.isDue() && !plant.paused())
                        }.map { PlannedCare(plant: plant, plan: $0) }
                    }) { item in
                        NavigationLink { PlantDetail(id: item.plant.id) } label: { Label("\(item.plant.name) · \(item.plan.title)", systemImage: item.plan.kind.symbol) }
                    }
                }
                Section(L("Custom care", "Özel bakım")) {
                    ForEach(store.activePlants) { plant in
                        ForEach((plant.customTasks ?? []).filter { Calendar.current.isDate(plant.scheduled($0.next), inSameDayAs: date) || (Calendar.current.isDateInToday(date) && $0.isDue() && !plant.paused()) }) { task in
                            NavigationLink { PlantDetail(id: plant.id) } label: { Label(plant.name + " · " + task.title, systemImage: "checklist") }
                        }
                    }
                }
                Section(L("Care history", "Bakım geçmişi")) {
                    RecentCareRows(items: history, empty: L("No recorded care", "Bakım kaydı yok")) { entry in
                        CareEventRow(event: entry.event, plantName: entry.plant.name)
                    }
                    .id(Calendar.current.startOfDay(for: date))
                }
            }.scrollContentBackground(.hidden).background(gardenBackground).modifier(GardenRootSwipe()).navigationTitle(L("Calendar", "Takvim"))
        }
    }
}
struct LibraryView: View {
    var onSelect: ((Species) -> Void)? = nil
    @State private var query = ""
    @State private var category: PlantCategory?
    @State private var favoritesOnly = false
    @AppStorage("favoriteSpecies") private var favorites = ""
    private var favoriteIDs: Set<String> { Set(favorites.split(separator: ",").map(String.init)) }
    private var filtered: [Species] {
        Species.all.filter { s in
            (category == nil || s.category == category) && (!favoritesOnly || favoriteIDs.contains(s.id)) &&
            (query.isEmpty || [s.name, s.en, s.tr, s.scientific].contains { $0.localizedCaseInsensitiveContains(query) })
        }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }
    private func toggle(_ id: String) {
        var ids = favoriteIDs
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        favorites = ids.sorted().joined(separator: ",")
    }
    var body: some View {
        List {
            Section {
                Label(L("Find your plant", "Bitkini bul"), systemImage: "leaf.circle").font(.title2.bold()).foregroundStyle(leaf)
                Text(L("Starting intervals are reminders to inspect the soil, not fixed watering prescriptions.", "Başlangıç aralıkları sabit sulama talimatı değil, toprağı kontrol etme hatırlatmalarıdır.")).font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                Picker(selection: $category) {
                    Text(L("All", "Tümü")).tag(PlantCategory?.none)
                    ForEach(PlantCategory.allCases) { c in Text(c.title).tag(Optional(c)) }
                } label: { Label(L("Category", "Kategori"), systemImage: "line.3.horizontal.decrease.circle") }
                Toggle(isOn: $favoritesOnly) { Label(L("Favorites", "Favoriler"), systemImage: "heart") }
            }
            if filtered.isEmpty { GardenEmpty(symbol: "magnifyingglass", title: L("No results", "Sonuç yok"), message: L("Try another search.", "Başka bir arama dene.")) }
            Section("\(filtered.count.formatted()) " + L("plants", "bitki")) {
                ForEach(filtered) { species in
                    HStack(spacing: 10) {
                        NavigationLink {
                            SpeciesLibraryDetail(species: species, onSelect: onSelect)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(species.name).font(.headline)
                                if species.name != species.scientific { Text(species.scientific).italic().font(.caption).foregroundStyle(.secondary) }
                                Text(species.category.title + " · " + species.difficulty).font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 3)
                        }
                        Button { toggle(species.id) } label: { Image(systemName: favoriteIDs.contains(species.id) ? "heart.fill" : "heart").foregroundStyle(leaf) }.buttonStyle(.borderless).accessibilityLabel(L("Toggle favorite", "Favori durumunu değiştir"))
                    }
                }
            }
            Section(L("Learn more", "Daha fazla bilgi")) {
                Link(L("Houseplant lighting • UMN Extension", "Ev bitkilerinde ışık • UMN Extension"), destination: URL(string: "https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/lighting-for-indoor-plants")!)
                Link(L("Watering houseplants • UMN Extension", "Ev bitkilerinde sulama • UMN Extension"), destination: URL(string: "https://extension.umn.edu/garden-and-home/yard-and-garden/gardening-in-minnesota/watering-houseplants")!)
                Link(L("Pet toxicity database • ASPCA", "Evcil hayvan toksisite veri tabanı • ASPCA"), destination: URL(string: "https://www.aspca.org/pet-care/animal-poison-control/toxic-and-non-toxic-plants")!)
            }
        }.scrollContentBackground(.hidden).background(gardenBackground).navigationTitle(L("Plant library", "Bitki kütüphanesi")).searchable(text: $query, prompt: L("Name or scientific name", "Bitki adı veya bilimsel adı"))
    }
}
struct SpeciesLibraryDetail: View {
    let species: Species
    let onSelect: ((Species) -> Void)?
    var body: some View {
        List {
            Section {
                Text(species.name).font(.title2.bold())
                if species.name != species.scientific { Text(species.scientific).italic().foregroundStyle(.secondary) }
                Text(species.category.title + " · " + species.difficulty).font(.subheadline)
                Label(L("Initial soil check", "İlk kontrol aralığı") + ": \(species.checkDays.formatted()) " + L("days", "gün"), systemImage: "calendar")
                if let onSelect {
                    Button { onSelect(species) } label: { Label(L("Select", "Seç"), systemImage: "checkmark.circle") }.buttonStyle(.borderedProminent)
                }
            }
            Section(L("Plant guide", "Bitki rehberi")) { SpeciesGuide(species: species) }
        }.scrollContentBackground(.hidden).background(gardenBackground).navigationTitle(species.name).navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: PlantStore
    @AppStorage("remindersEnabled") private var reminders = false
    @AppStorage("reminderHour") private var hour = 9
    @AppStorage("appearance") private var appearance = "system"
    @State private var denied = false
    @State private var testMessage = false
    @State private var testOK = false
    @State private var eraseConfirm = false
    @State private var qrGuide = false
    @AppStorage("backupReminder") private var backupReminder = false
    @AppStorage("hasOnboardedV2") private var hasOnboarded = false
    var body: some View {
        NavigationStack {
            Form {
                Section(L("Notifications", "Bildirimler")) {
                    Toggle(isOn: Binding(get: { reminders }, set: { enabled in
                        if enabled { Task { let granted = await Reminders.enable(); reminders = granted; denied = !granted; store.refreshNotifications() } }
                        else { reminders = false; store.refreshNotifications() }
                    })) { Label(L("Daily care summaries", "Günlük bakım özetleri"), systemImage: "bell") }
                    Picker(selection: $hour) { ForEach(0..<24) { h in Text(String(format: "%02d:00", h)).tag(h) } } label: { Label(L("Reminder time", "Hatırlatma saati"), systemImage: "clock") }.onChange(of: hour) { _, _ in store.refreshNotifications() }
                    Text(L("One reminder per scheduled day, grouped by plants due.", "Planlanan her gün için, kontrol bekleyen bitkileri birleştiren tek bildirim.")).font(.caption).foregroundStyle(.secondary)
                    Button { Task { testOK = await Reminders.test(); testMessage = true } } label: { Label(L("Test notification", "Test bildirimi"), systemImage: "bell.badge") }
                    Toggle(isOn: $backupReminder) { Label(L("Monthly backup reminder", "Aylık yedekleme hatırlatıcısı"), systemImage: "externaldrive.badge.timemachine") }
                        .onChange(of: backupReminder) { _, enabled in
                            Task { if enabled { let granted = await Reminders.enable(); if !granted { backupReminder = false; denied = true; return } }; await Reminders.backupReminder(enabled: enabled) }
                        }
                }
                Section(L("Appearance", "Görünüm")) {
                    Picker(selection: $appearance) {
                        Text(L("System", "Sistem")).tag("system"); Text(L("Light", "Açık")).tag("light"); Text(L("Dark", "Koyu")).tag("dark")
                    } label: { Label(L("Theme", "Tema"), systemImage: "circle.lefthalf.filled") }
                }
                Section(L("Personalization", "Kişiselleştirme")) { NavigationLink { PersonalizationView() } label: { Label(L("Language, units and dashboard", "Dil, birimler ve ana ekran"), systemImage: "slider.horizontal.3") } }
                Section(L("Explore", "Keşfet")) {
                    NavigationLink { LibraryView() } label: { Label(L("Plant library", "Bitki kütüphanesi"), systemImage: "books.vertical") }
                    NavigationLink { GardenStatsView() } label: { Label(L("Garden statistics", "Bahçe istatistikleri"), systemImage: "chart.bar.xaxis") }
                    NavigationLink { PlantHealthView() } label: { Label(L("Health checklist", "Sağlık kontrolü"), systemImage: "cross.case") }
                    NavigationLink { PlantLabelScanner() } label: { Label(L("Scan plant label", "Bitki etiketi tara"), systemImage: "qrcode.viewfinder") }
                }
                Section(L("Garden tools", "Bahçe araçları")) {
                    NavigationLink { BackupView() } label: { Label(L("Backup & restore", "Yedekleme ve geri yükleme"), systemImage: "externaldrive") }
                    NavigationLink { VacationView() } label: {
                        Label(L("Vacation mode", "Tatil modu"), systemImage: "suitcase.rolling")
                        if store.vacationActive { Spacer(); Text(L("On", "Açık")).font(.caption).foregroundStyle(leaf) }
                    }
                    NavigationLink {
                        Form {
                            Section {
                                Label(L("Widgets", "Araç takımları"), systemImage: "rectangle.grid.2x2").font(.headline)
                                Text(L("Touch and hold the Home Screen, choose Add Widget, then search for Nurturia.", "Ana ekrana basılı tut, araç takımı ekle seçeneğine dokun ve Nurturia'yı ara."))
                                Text(L("Lock Screen widgets can be added while editing the Lock Screen.", "Kilit ekranını düzenlerken Nurturia araç takımlarını ekleyebilirsin."))
                                Text(L("On iOS 18 and later, add QR scanning and daily care controls in Control Center.", "iOS 18 ve sonrasında Denetim Merkezi'ne QR tarama ve günlük bakım kontrollerini ekleyebilirsin."))
                                Text(L("A widget can queue completed watering; open Nurturia to sync the recorded action.", "Araç takımı tamamlanmış sulamayı sıraya alabilir; kaydı eşitlemek için Nurturia'yı aç.")).foregroundStyle(.secondary)
                            }
                            Section(L("Status", "Durum")) {
                                Label(GardenWidgetStorage.root != nil ? L("Shared garden available", "Paylaşılan bahçe hazır") : L("Widget data unavailable with this signature", "Bu imzayla widget verisi kullanılamıyor"), systemImage: GardenWidgetStorage.root != nil ? "checkmark.circle" : "exclamationmark.triangle")
                                Button { store.applyWidgetActions(); store.publishWidgetSnapshot() } label: { Label(L("Refresh widgets", "Widget'ları yenile"), systemImage: "arrow.clockwise") }
                            }
                        }.scrollContentBackground(.hidden).background(gardenBackground).navigationTitle(L("Widgets", "Widget'lar"))
                    } label: { Label(L("Widgets", "Widget'lar"), systemImage: "rectangle.grid.2x2") }
                    NavigationLink { SavedGardenView(wishlist: true) } label: { Label(L("Wishlist", "İstek listesi"), systemImage: "heart") }
                    NavigationLink { SavedGardenView(wishlist: false) } label: { Label(L("Plant archive", "Bitki arşivi"), systemImage: "archivebox") }
                    NavigationLink {
                        Form {
                            Section {
                                Label(L("Apple Shortcuts", "Apple Kestirmeleri"), systemImage: "square.on.square").font(.headline)
                                Text(L("Record care, open plants, add growth photos, scan labels and view your garden with Siri and Shortcuts.", "Siri ve Kestirmeler ile bakım kaydet, bitkilerini aç, gelişim fotoğrafı ekle, etiket tara ve bahçeni görüntüle.")).font(.subheadline).foregroundStyle(.secondary)
                                ShortcutsLink()
                            }
                        }.navigationTitle(L("Shortcuts", "Kestirmeler")).navigationBarTitleDisplayMode(.inline)
                    } label: { Label(L("Shortcuts", "Kestirmeler"), systemImage: "square.on.square") }
                }
                Section(L("Privacy", "Gizlilik")) {
                    Text(L("Your garden is stored locally unless you export a backup. No account or internet connection required.", "Yedek dışa aktarmadığın sürece bahçen cihazında saklanır. Hesap veya internet bağlantısı gerekmez."))
                    NavigationLink { NurturiaHelp(privacy: true) } label: { Label(L("Privacy policy", "Gizlilik politikası"), systemImage: "hand.raised") }
                    Button(role: .destructive) { eraseConfirm = true } label: { Label(L("Erase local garden data", "Yerel bahçe verilerini sil"), systemImage: "trash") }
                }
                Section(L("Help", "Yardım")) {
                    NavigationLink { NurturiaHelp() } label: { Label(L("Help and FAQ", "Yardım ve SSS"), systemImage: "questionmark.circle") }
                    Link(destination: URL(string: "https://github.com/2xytalha/Nurturia/issues/new")!) { Label(L("Feedback and bugs", "Geri bildirim ve hatalar"), systemImage: "bubble.left.and.bubble.right") }
                }
                Section(L("About", "Hakkında")) {
                    Button { hasOnboarded = false } label: { Label(L("View welcome guide", "Karşılama rehberini göster"), systemImage: "book") }
                    Button { qrGuide = true } label: { Label(L("QR label guide", "QR etiketi rehberi"), systemImage: "qrcode") }
                    LabeledContent { Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") } label: { Label(L("Version", "Sürüm"), systemImage: "info.circle") }
                    NavigationLink {
                        DeveloperView()
                    } label: {
                        HStack {
                            Label(L("Developer", "Geliştirici"), systemImage: "person.crop.circle")
                            Spacer()
                            Text("Talha Ateş").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }.scrollContentBackground(.hidden).background(gardenBackground).modifier(GardenRootSwipe()).navigationTitle(L("Settings", "Ayarlar"))
                .fullScreenCover(isPresented: $qrGuide) { PlantQRGuide() }
                .confirmationDialog(L("Erase your entire local garden?", "Tüm yerel bahçen silinsin mi?"), isPresented: $eraseConfirm, titleVisibility: .visible) {
                    Button(L("Erase garden", "Bahçeyi sil"), role: .destructive) { if store.eraseGarden() { backupReminder = false } }
                    Button(L("Cancel", "İptal"), role: .cancel) {}
                } message: { Text(L("Plants, photos, history and local snapshots will be removed. External copies remain. This cannot be undone.", "Bitkiler, fotoğraflar, geçmiş ve yerel yedekler silinir. Harici kopyalar kalır. Geri alınamaz.")) }
                .alert(L("Test notification", "Test bildirimi"), isPresented: $testMessage) {
                    Button(L("OK", "Tamam")) {}
                } message: { Text(testOK ? L("A test notification was scheduled for five seconds from now.", "Beş saniye sonrası için test bildirimi planlandı.") : L("Notification permission is unavailable.", "Bildirim izni kullanılamıyor.")) }
                .alert(L("Notifications are disabled", "Bildirimler kapalı"), isPresented: $denied) { Button(L("OK", "Tamam")) {} } message: { Text(L("Allow notifications in iOS Settings.", "iOS Ayarları'ndan bildirimlere izin ver.")) }
        }
    }
}

struct BulkCareView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var selected: Set<UUID> = []
    var body: some View {
        NavigationStack {
            List {
                Section { Text(L("Select only plants you have actually watered after checking their soil.", "Yalnızca toprağını kontrol edip gerçekten suladığın bitkileri seç.")).foregroundStyle(.secondary) }
                ForEach(store.due) { plant in
                    Button { if selected.contains(plant.id) { selected.remove(plant.id) } else { selected.insert(plant.id) } } label: {
                        HStack { PlantRow(plant: plant); Image(systemName: selected.contains(plant.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(leaf) }
                    }.buttonStyle(.plain).accessibilityAddTraits(selected.contains(plant.id) ? .isSelected : [])
                }
            }.navigationTitle(L("Log watering", "Sulamaları kaydet"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(L("Save (\(selected.count))", "Kaydet (\(selected.count))")) { if store.waterSelected(selected) { dismiss() } }.disabled(selected.isEmpty) }
                }
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @AppStorage("hasOnboardedV2") private var completed = false
    @AppStorage("remindersEnabled") private var reminders = false
    @State private var page = 0
    @State private var requesting = false
    @State private var migrate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let symbols = ["leaf.fill", "drop.fill", "camera.fill", "externaldrive.fill", "bell.badge"]
    private let fallbackSymbols = ["🌱", "💧", "📷", "🗂️", "🔔"]
    private var titles: [String] { [
        L("A little more green.", "Biraz daha yeşil."),
        L("Listen to your plants.", "Bitkilerini dinle."),
        L("Watch your garden grow.", "Bahçenin büyümesini izle."),
        L("Keep your memories safe.", "Anılarını güvende tut."),
        L("Never forget a check.", "Kontrolleri unutma.")
    ] }
    private var messages: [String] { [
        L("Create a personal garden. Keep every plant, photo and care memory in one peaceful space.", "Kendi bahçeni oluştur. Bitkilerin, fotoğrafların ve bakım anıların huzurlu bir alanda toplansın."),
        L("Check the soil before watering. If it is still moist, postpone the check. Your routine learns from your observations.", "Sulamadan önce toprağı kontrol et. Hâlâ nemliyse ertele. Bakım düzenin gözlemlerinden öğrensin."),
        L("Record photos, height and care in your growth journal. Look back at every little change.", "Büyüme günlüğüne fotoğraf, boy ve bakım kaydı ekle. Her küçük değişime dönüp bak."),
        L("Your garden stays on your device. Export a JSON backup with photos to Files before changing devices.", "Bahçen cihazında kalır. Cihaz değiştirmeden önce fotoğraflarınla birlikte JSON yedeğini Dosyalar'a kaydet."),
        L("Choose gentle, grouped reminders for upcoming soil checks. No account, no ads.", "Yaklaşan toprak kontrolleri için sade, toplu bildirimler seç. Hesap yok, reklam yok.")
    ] }
    private var lastPage: Int { symbols.count - 1 }
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                HStack(spacing: 7) { BrandMark(size: 30); Text("nurturia").font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(leaf) }
                Spacer()
                Button(L("Skip", "Atla")) { finish() }.font(.subheadline).disabled(requesting)
            }.padding(.horizontal, 24).padding(.top, 16)
            TabView(selection: $page) {
                ForEach(symbols.indices, id: \.self) { i in
                    ScrollView {
                        VStack(spacing: 24) {
                            ZStack {
                                Circle().fill(leaf.opacity(0.10)).frame(width: 230, height: 230)
                                Circle().strokeBorder(leaf.opacity(0.2), lineWidth: 1).frame(width: 208, height: 208)
                                Circle().fill(LinearGradient(colors: [forest, Color(red: 0.25, green: 0.46, blue: 0.31)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 180, height: 180)
                                if i == 0 { Image("NurtureHeart").resizable().renderingMode(.template).foregroundStyle(cream).scaledToFit().frame(width: 104, height: 104) }
                                else if UIImage(systemName: symbols[i]) != nil {
                                    Image(systemName: symbols[i]).font(.system(size: 76, weight: .light)).foregroundStyle(cream)
                                } else {
                                    Text(fallbackSymbols[i]).font(.system(size: 68))
                                }
                            }.scaleEffect(reduceMotion || page == i ? 1 : 0.92)
                                .animation(reduceMotion ? nil : GardenMotion.soft, value: page)
                                .accessibilityHidden(true)
                            Text(titles[i]).font(.system(.largeTitle, design: .serif, weight: .semibold)).multilineTextAlignment(.center)
                            Text(messages[i]).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
                        }.frame(maxWidth: 470).padding(24).frame(maxWidth: .infinity)
                    }.tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            GuideProgress(page: page, count: symbols.count)
            VStack(spacing: 12) {
                Button {
                    if page < lastPage { withAnimation(reduceMotion ? nil : GardenMotion.soft) { page += 1 } }
                    else { requesting = true; Task { reminders = await Reminders.enable(); store.refreshNotifications(); requesting = false; finish() } }
                } label: {
                    HStack {
                        if requesting { ProgressView() }
                        Text(page < lastPage ? L("Continue", "Devam et") : L("Enable reminders", "Hatırlatmaları aç"))
                        if page < lastPage { Image(systemName: "arrow.right") }
                    }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                }.buttonStyle(.borderedProminent).tint(leaf).disabled(requesting)
                if page == 0 { Button { migrate = true } label: { Label(L("Restore an older backup", "Eski yedeği geri yükle"), systemImage: "externaldrive") }.font(.subheadline) }
                if page == lastPage { Button(L("Not now", "Şimdi değil")) { finish() }.disabled(requesting).font(.subheadline) }
            }.padding(.horizontal, 24).padding(.bottom, 18)
        }.background(gardenBackground).tint(leaf).interactiveDismissDisabled()
            .sheet(isPresented: $migrate) { NavigationStack { BackupView().toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done", "Bitti")) { migrate = false } } } } }
            .sensoryFeedback(.selection, trigger: page)
    }
    private func finish() { completed = true; dismiss() }
}

struct PlannedCare: Identifiable {
    let plant: Plant
    let plan: CarePlan
    var id: String { plant.id.uuidString + "." + plan.kind.rawValue }
}
struct SpeciesGuide: View {
    let species: Species
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(species.refinedLight, systemImage: "sun.max").font(.caption)
            Label(species.refinedHumidity, systemImage: "humidity").font(.caption)
            Label(species.refinedSoil, systemImage: "leaf").font(.caption)
            Label(species.refinedTemperature, systemImage: "thermometer.medium").font(.caption)
            Link(L("Care reference (RHS)", "Bakım kaynağı (RHS)"), destination: URL(string: species.sourceURL)!).font(.caption)
            Text(L("Guidance by growth habit; confirm exact needs for your species and conditions.", "Büyüme biçimine göre rehber; türün ve ortamın için kesin ihtiyaçları doğrula.")).font(.caption2).foregroundStyle(.secondary)
            if species.petWarning {
                Label(L("Toxicity concern for pets", "Evcil hayvanlar için toksisite riski"), systemImage: "exclamationmark.triangle.fill").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                Text(L("Keep away from pets. Contact a veterinarian if ingested.", "Evcil hayvanlardan uzak tut. Yutulursa veterinere danış.")).font(.caption).foregroundStyle(.secondary)
            } else {
                Label(L("Pet toxicity not verified", "Evcil hayvan toksisitesi doğrulanmadı"), systemImage: "pawprint").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
struct CarePlanEditor: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    let plant: Plant
    @State private var plans: [CarePlan]
    @State private var season: String
    init(plant: Plant) {
        self.plant = plant
        _plans = State(initialValue: plant.carePlans ?? [])
        _season = State(initialValue: plant.seasonalMode ?? "off")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(L("Choose reminders to inspect the plant, not automatic care instructions.", "Otomatik bakım talimatları değil, bitkiyi inceleme hatırlatıcıları seç.")).font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(CarePlan.kinds, id: \.self) { kind in
                    Section {
                        Toggle(isOn: Binding(get: { plans.contains { $0.kind == kind } }, set: { enabled in
                            if enabled {
                                let days = CarePlan.defaultInterval(kind)
                                let next = Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date()
                                plans.append(CarePlan(kind: kind, interval: days, next: next))
                            } else { plans.removeAll { $0.kind == kind } }
                        })) {
                            Label(CarePlan(kind: kind, interval: 1, next: Date()).title, systemImage: kind.symbol)
                        }
                        if let index = plans.firstIndex(where: { $0.kind == kind }) {
                            Stepper(L("Every \(plans[index].interval) days", "Her \(plans[index].interval) günde"), value: $plans[index].interval, in: 1...730)
                            DatePicker(L("Next check", "Sonraki kontrol"), selection: $plans[index].next, displayedComponents: .date)
                        }
                    }
                }
                Section(L("Care journal", "Bakım günlüğü")) {
                    RecentCareRows(items: (store.plant(plant.id)?.events ?? plant.events).filter { (CarePlan.kinds.contains($0.kind) || $0.kind == .custom) }.sorted { $0.date > $1.date }, empty: L("No other care recorded.", "Henüz diğer bakım kaydı yok.")) { event in
                        CareEventRow(event: event)
                    }
                }
                Section(L("Seasonal soil checks", "Mevsimsel toprak kontrolleri")) {
                    Picker(L("Winter adjustment", "Kış ayarı"), selection: $season) {
                        Text(L("Off", "Kapalı")).tag("off")
                        Text(L("Northern hemisphere", "Kuzey yarımküre")).tag("north")
                        Text(L("Southern hemisphere", "Güney yarımküre")).tag("south")
                    }
                    Text(L("Optional: add two days to soil-check intervals after watering in winter. Keep off if indoor conditions are stable. Existing dates stay unchanged.", "İsteğe bağlı: kışın sulama sonrası kontrol aralığına iki gün ekler. İç ortam sabitse kapalı tut. Mevcut tarihler değişmez.")).font(.caption).foregroundStyle(.secondary)
                }
            }.navigationTitle(L("Care plans", "Bakım planları")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button(L("Save", "Kaydet")) { if store.saveCarePlans(plant.id, plans: plans, season: season) { dismiss() } } }
                }
        }
    }
}
struct GrowthSummary: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chartReveal: CGFloat = 0
    let plant: Plant
    private var measurements: [CareEvent] { plant.events.filter { $0.kind == .measurement && Double($0.note)?.isFinite == true }.sorted { $0.date < $1.date } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text("\(plant.events.filter { $0.kind == .watering }.count)").font(.title2.bold())
                    Text(L("Waterings", "Sulama")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text("\(plant.events.filter { $0.photo != nil }.count)").font(.title2.bold())
                    Text(L("Journal photos", "Günlük fotoğrafı")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .leading) {
                    Text("\(measurements.count)").font(.title2.bold())
                    Text(L("Measurements", "Ölçüm")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let last = measurements.last, let cm = Double(last.note) {
                Text(L("Latest height", "Son boy ölçümü") + ": " + CareUnits.height(cm)).font(.subheadline.weight(.semibold))
            }
            if measurements.count >= 2 {
                Chart(measurements) { event in
                    if let cm = Double(event.note) {
                        LineMark(x: .value("Date", event.date), y: .value(CareUnits.american ? "in" : "cm", CareUnits.american ? cm / 2.54 : cm)).foregroundStyle(leaf)
                        PointMark(x: .value("Date", event.date), y: .value(CareUnits.american ? "in" : "cm", CareUnits.american ? cm / 2.54 : cm)).foregroundStyle(leaf)
                    }
                }.frame(height: 150).chartYAxisLabel(CareUnits.american ? "in" : "cm")
                    .chartXAxis { AxisMarks { value in
                        AxisGridLine(); AxisTick()
                        AxisValueLabel { if let date = value.as(Date.self) { Text(date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: AppLanguage.code)))) } }
                    } }
                    .mask(alignment: .leading) { GeometryReader { geo in Rectangle().frame(width: geo.size.width * (reduceMotion ? 1 : chartReveal)) } }
                    .task(id: measurements.map(\.id)) {
                        if reduceMotion { chartReveal = 1; return }
                        chartReveal = 0
                        try? await Task.sleep(for: .milliseconds(30))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeOut(duration: 0.55)) { chartReveal = 1 }
                    }
            }
        }.padding(.vertical, 6)
    }
}
struct GrowthGallery: View {
    @EnvironmentObject var store: PlantStore
    let plantID: UUID
    @State private var monthOnly = false
    @State private var compose = false
    @State private var selected: CareEvent?
    var body: some View {
        ScrollView {
            if let p = store.plant(plantID) {
                let entries = p.events.filter { $0.photo != nil && (!monthOnly || Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month)) }.sorted { $0.date > $1.date }
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(L("Monthly photos", "Aylık fotoğraflar"), isOn: $monthOnly)
                    if p.isActive {
                        Button { compose = true } label: { Label(L("Add journal photo", "Günlüğe fotoğraf ekle"), systemImage: "photo.badge.plus").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                    }
                    if entries.isEmpty {
                        GardenEmpty(symbol: "photo", title: L("No journal photos", "Günlük fotoğrafı yok"), message: L("Add a photo to start your growth timeline.", "Gelişim günlüğünü başlatmak için fotoğraf ekle."))
                    } else {
                        if entries.count >= 2 {
                            NavigationLink { PhotoComparison(plantID: plantID) } label: { Label(L("Compare photos", "Fotoğrafları karşılaştır"), systemImage: "rectangle.split.2x1") }.buttonStyle(.bordered)
                            GrowthVideoButton(entries: entries)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 12) {
                            ForEach(entries) { event in
                                Button { selected = event } label: {
                                    VStack(alignment: .leading, spacing: 7) {
                                        GeometryReader { geo in
                                            if let img = store.image(event.photo, thumbnail: true) {
                                                Image(uiImage: img).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                                            } else { Image(systemName: "photo").frame(maxWidth: .infinity, maxHeight: .infinity) }
                                        }.aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
                                        Text(event.date.gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption.weight(.semibold))
                                        if let note = event.userNote, !note.isEmpty { Text(note).font(.caption2).lineLimit(2).foregroundStyle(.secondary) }
                                    }.padding(9).background(.background, in: RoundedRectangle(cornerRadius: 18))
                                }.buttonStyle(GardenPressStyle()).foregroundStyle(.primary)
                            }
                        }
                    }
                }.padding(16)
            }
        }.background(gardenBackground).navigationTitle(L("Photo timeline", "Fotoğraflı gelişim"))
            .sheet(isPresented: $compose) { NavigationStack { JournalPhotoComposer(plantID: plantID) } }
            .fullScreenCover(item: $selected) { event in GardenPhotoBrowser(plantID: plantID, eventID: event.id) }
    }
}

struct GardenPhotoReference: Identifiable {
    let eventID: UUID?
    let name: String
    let date: Date?
    let note: String?
    var id: String { eventID?.uuidString ?? "cover" }
}
struct GardenPhotoBrowser: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) private var dismiss
    let plantID: UUID
    let eventID: UUID?
    @State private var selection = "cover"
    @State private var confirmDelete = false
    private var entries: [GardenPhotoReference] {
        guard let plant = store.plant(plantID) else { return [] }
        let cover = plant.photo.map { [GardenPhotoReference(eventID: nil, name: $0, date: nil, note: nil)] } ?? []
        return cover + plant.events.sorted { $0.date > $1.date }.compactMap { event in
            event.photo.map { GardenPhotoReference(eventID: event.id, name: $0, date: event.date, note: event.userNote) }
        }
    }
    private var current: GardenPhotoReference? { entries.first { $0.id == selection } }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }.accessibilityLabel(L("Close", "Kapat"))
                Spacer()
                if let index = entries.firstIndex(where: { $0.id == selection }) {
                    Text("\(index + 1) / \(entries.count)").font(.caption.monospacedDigit())
                }
                Spacer()
                if let current {
                    Menu {
                        if let url = store.photoURL(current.name) { ShareLink(item: url) }
                        if let id = current.eventID {
                            Button { _ = store.useCoverPhoto(plantID, eventID: id) } label: { Label(L("Use as cover", "Kapak fotoğrafı yap"), systemImage: "photo") }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label(L("Delete photo", "Fotoğrafı sil"), systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle.fill").font(.title2) }
                }
            }.padding(.horizontal, 18)
            if entries.isEmpty {
                Spacer(); Text(L("No photos", "Fotoğraf yok")); Spacer()
            } else {
                TabView(selection: $selection) {
                    ForEach(entries) { entry in
                        if let image = store.image(entry.name) { ZoomGardenPhoto(image: image).tag(entry.id) }
                        else { Image(systemName: "photo").tag(entry.id) }
                    }
                }.tabViewStyle(.page(indexDisplayMode: .never))
                if let current {
                    Text(current.date?.gardenFormatted(date: .long, time: .omitted) ?? L("Cover photo", "Kapak fotoğrafı")).font(.headline)
                    if let note = current.note, !note.isEmpty { Text(note).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
        }.padding(.vertical, 14).background(Color.black.ignoresSafeArea()).foregroundStyle(.white).preferredColorScheme(.dark)
            .onAppear { selection = eventID?.uuidString ?? "cover"; if current == nil { selection = entries.first?.id ?? "cover" } }
            .confirmationDialog(L("Delete this photo?", "Bu fotoğraf silinsin mi?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(L("Delete", "Sil"), role: .destructive) {
                    guard let current else { return }
                    let index = entries.firstIndex(where: { $0.id == current.id }) ?? 0
                    if store.removePhoto(plantID, eventID: current.eventID) {
                        if entries.isEmpty { dismiss() } else { selection = entries[min(index, entries.count - 1)].id }
                    }
                }
                Button(L("Cancel", "İptal"), role: .cancel) {}
            } message: { Text(L("Other records using this image will be kept.", "Bu görseli kullanan diğer kayıtlar korunur.")) }
    }
}
struct ZoomGardenPhoto: View {
    let image: UIImage
    @State private var scale: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1
    var body: some View {
        Image(uiImage: image).resizable().scaledToFit()
            .scaleEffect(max(1, min(5, scale * magnification)))
            .gesture(MagnifyGesture().updating($magnification) { value, state, _ in state = value.magnification }
                .onEnded { value in scale = max(1, min(5, scale * value.magnification)) })
            .onTapGesture(count: 2) { scale = scale > 1 ? 1 : 2 }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
    }
}
struct JournalPhotoComposer: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) private var dismiss
    let plantID: UUID
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var imageData: Data?
    @State private var date = Date()
    @State private var note = ""
    @State private var loading = false
    @State private var failed = false
    var body: some View {
        Form {
            Section {
                if let imageData, let image = UIImage(data: imageData) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 340).frame(maxWidth: .infinity)
                    Button(role: .destructive) { self.imageData = nil; item = nil } label: { Label(L("Discard photo", "Fotoğraftan vazgeç"), systemImage: "trash") }
                }
                PhotosPicker(selection: $item, matching: .images) { Label(L("Choose a photo", "Fotoğraf seç"), systemImage: "photo") }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label(imageData == nil ? L("Take photo", "Fotoğraf çek") : L("Retake photo", "Yeniden çek"), systemImage: "camera") }
                }
                if loading { ProgressView() }
            }
            Section(L("Growth", "Gelişim")) {
                DatePicker(L("Date", "Tarih"), selection: $date, in: ...Date())
                TextField(L("Notes", "Notlar"), text: $note, axis: .vertical).lineLimit(2...5)
            }
        }.scrollContentBackground(.hidden).background(gardenBackground)
            .navigationTitle(L("Add journal photo", "Günlüğe fotoğraf ekle")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save", "Kaydet")) {
                        if let imageData, store.addJournalPhoto(plantID, data: imageData, date: min(date, Date()), note: note) { dismiss() }
                        else { failed = true }
                    }.disabled(imageData == nil || loading)
                }
            }
            .task(id: item) {
                guard let item else { return }
                loading = true; defer { loading = false }
                if let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled, UIImage(data: data) != nil { imageData = data }
                else if !Task.isCancelled { failed = true }
            }
            .sheet(isPresented: $camera) { GardenCamera { image in imageData = image.jpegData(compressionQuality: 0.9) } }
            .alert(L("Photo could not be saved.", "Fotoğraf kaydedilemedi."), isPresented: $failed) { Button(L("OK", "Tamam")) {} }
    }
}

struct GardenBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json, .commaSeparatedText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents, bytes.count <= GardenBackup.maxBytes else { throw BackupError.tooLarge }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    @EnvironmentObject var store: PlantStore
    @State private var document = GardenBackupDocument()
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: GardenBackup?
    private enum RestoreConfirmation: String { case replace, update, demo }
    @State private var confirmation: RestoreConfirmation?
    @State private var message = ""
    @State private var showingMessage = false
    @State private var exportType: UTType = .json
    @State private var exportName = "Nurturia"
    @State private var reading = false
    @State private var sourceFilename = ""
    @State private var restoreStatus: String?
    @State private var restoreFailed = false
    @State private var originalBackup: GardenBackup?
    @AppStorage("lastExternalBackup") private var lastExternalBackup = 0.0
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "externaldrive.fill.badge.checkmark").font(.system(size: 40)).foregroundStyle(leaf)
                    Text(L("Your garden, yours to keep.", "Bahçen her zaman senin.")).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(L("Save plants, care plans, history and photos together in a portable JSON file. Use Files or iCloud Drive to keep it somewhere safe.", "Bitkilerini, bakım planlarını, geçmişini ve fotoğraflarını tek bir JSON dosyasında sakla. Dosyalar veya iCloud Drive üzerinden güvenli bir yere kaydet.")).font(.subheadline).foregroundStyle(.secondary)
                    LabeledContent(L("Plants on this device", "Bu cihazdaki bitkiler"), value: "\(store.plants.count)")
                }.padding(.vertical, 8)
            }
            Section(L("Restore", "Geri yükle")) {
                Button {
                    pending = nil; originalBackup = nil; restoreStatus = nil
                    sourceFilename = ""; restoreFailed = false; importing = true
                } label: { Label(L("Open backup file", "Yedek dosyası aç"), systemImage: "folder") }.disabled(reading || importing)
                if reading { ProgressView(L("Reading backup…", "Yedek okunuyor…")) }
                if let restoreStatus {
                    Label(restoreStatus, systemImage: restoreFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(restoreFailed ? Color.orange : leaf)
                        .font(.subheadline)
                        .accessibilityLabel(restoreStatus)
                }
                Text(L("An empty garden is restored automatically. For an existing garden, review the backup and choose how to import.", "Boş bahçe otomatik geri yüklenir. Bahçende kayıt varsa yedeği incele ve nasıl aktaracağını seç.")).font(.caption).foregroundStyle(.secondary)
            }
            if let original = originalBackup, original.plants.contains(where: \.isDemo) {
                Section(L("Older test records", "Eski test kayıtları")) {
                    let count = original.plants.filter(\.isDemo).count
                    Text(L("\(count) test plants were excluded by default. You can import them as regular plants if you want.", "\(count) test bitkisi varsayılan olarak hariç tutuldu. İstersen normal bitkiler olarak aktarabilirsin.")).font(.subheadline)
                    Button(L("Include old test plants", "Eski test bitkilerini dahil et")) { confirmation = .demo }
                }
            }
            if let backup = pending {
                Section(L("Backup preview", "Yedek önizlemesi")) {
                    if !sourceFilename.isEmpty { LabeledContent(L("File", "Dosya"), value: sourceFilename) }
                    LabeledContent(L("Created", "Oluşturulma"), value: backup.exportedAt.gardenFormatted(date: .abbreviated, time: .shortened))
                    LabeledContent(L("Plants", "Bitkiler"), value: "\(backup.plants.count)")
                    LabeledContent(L("Photos", "Fotoğraflar"), value: "\(backup.photos.count)")
                    let plan = GardenRestorePlan(backup: backup, existing: store.plants)
                    LabeledContent(L("New plants", "Yeni bitkiler"), value: "\(plan.newCount)")
                    LabeledContent(L("Matching plants", "Eşleşen bitkiler"), value: "\(plan.matchingCount)")
                    Button { restore(backup, replace: false) } label: {
                        Label(L("Add \(plan.newCount) new plants", "\(plan.newCount) yeni bitki ekle"), systemImage: "plus.circle.fill")
                    }.disabled(plan.newCount == 0)
                    if plan.matchingCount > 0 {
                        Button(L("Restore matching plants too", "Eşleşen bitkileri de geri yükle")) { confirmation = .update }
                        Text(L("Matching IDs already exist. The option above restores their saved versions and adds new plants, while keeping other plants.", "Eşleşen kayıtlar zaten var. Yukarıdaki seçenek bunların yedekteki sürümlerini geri yükler, yeni bitkileri ekler ve diğer bitkileri korur.")).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(L("Replace entire garden", "Tüm bahçeyi değiştir"), role: .destructive) { confirmation = .replace }.disabled(backup.plants.isEmpty)
                    Button(L("Cancel", "İptal")) { pending = nil; originalBackup = nil; restoreStatus = nil }
                }
            }
            Section(L("Export", "Dışa aktar")) {
                Button {
                    do { document = GardenBackupDocument(data: try store.makeBackup()); exportType = .json; exportName = "Nurturia-" + Date().formatted(.iso8601.year().month().day()) + ".json"; exporting = true }
                    catch { showError(error) }
                } label: { Label(L("Create backup", "Yedek oluştur"), systemImage: "square.and.arrow.up") }
                Text(L("The file is not encrypted. It contains your plant photos and notes. Keep it private. Maximum file size: 100 MB.", "Dosya şifrelenmez. Bitki fotoğrafların ve notların içerir. Özel tut. En fazla 100 MB.")).font(.caption).foregroundStyle(.secondary)
                if lastExternalBackup > 0 { LabeledContent(L("Last exported backup", "Son dışa aktarılan yedek"), value: Date(timeIntervalSince1970: lastExternalBackup).gardenFormatted(date: .abbreviated, time: .omitted)) }
                Button { document = GardenBackupDocument(data: Data(GardenExport.csv(store.plants).utf8)); exportType = .commaSeparatedText; exportName = "Nurturia-garden.csv"; exporting = true } label: { Label(L("Export CSV", "CSV dışa aktar"), systemImage: "tablecells") }
                Text(L("CSV is for spreadsheets, not restoration. Water and height use mL and cm.", "CSV tablo içindir, geri yükleme için değildir. Su ve boy mL ve cm birimlerindedir.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Automatic local backup", "Otomatik yerel yedek")) {
                LocalBackupControls { backup in receiveBackup(backup, filename: L("Local backup", "Yerel yedek")) }
            }
        }
        .navigationTitle(L("Backup", "Yedekleme"))
        .fileExporter(isPresented: $exporting, document: document, contentType: exportType, defaultFilename: exportName) { result in
            document = GardenBackupDocument()
            switch result {
            case .success:
                if exportType == .json { lastExternalBackup = Date().timeIntervalSince1970 }
                message = exportType == .json ? L("Backup saved.", "Yedek kaydedildi.") : L("CSV saved.", "CSV kaydedildi.")
                showingMessage = true
            case .failure(let error): showError(error)
            }
        }
        .background {
            BackupPickerHost(requested: $importing) { result, filename in
                importing = false
                if let result {
                    switch result {
                    case .success(let data): readBackup(data, filename: filename)
                    case .failure(let error): showRestoreError(error)
                    }
                } else {
                    restoreFailed = false
                    restoreStatus = L("No file selected.", "Dosya seçilmedi.")
                }
            }.frame(width: 1, height: 1)
        }
        .confirmationDialog(
            confirmation == .demo ? L("Include older test plants as normal plants?", "Eski test bitkileri normal bitki olarak dahil edilsin mi?") :
            confirmation == .update ? L("Restore matching plants from this backup?", "Eşleşen bitkiler bu yedekten geri yüklensin mi?") :
            L("Replace all current plants and history?", "Mevcut tüm bitkiler ve geçmiş değiştirilsin mi?"),
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible,
            presenting: confirmation
        ) { action in
            switch action {
            case .demo:
                Button(L("Include test plants", "Test bitkilerini dahil et")) {
                    if let original = originalBackup {
                        originalBackup = nil
                        var converted = original
                        for i in converted.plants.indices { converted.plants[i].demo = nil }
                        prepareRestore(converted)
                    }
                }
            case .update:
                Button(L("Restore matching and new plants", "Eşleşen ve yeni bitkileri geri yükle")) {
                    if let backup = pending { restore(backup, replace: false, updateExisting: true) }
                }
            case .replace:
                Button(L("Replace garden", "Bahçeyi değiştir"), role: .destructive) {
                    if let backup = pending { restore(backup, replace: true) }
                }
            }
            Button(L("Cancel", "İptal"), role: .cancel) {}
        } message: { action in
            switch action {
            case .demo: Text(L("These are synthetic records. They will count as normal plants and may receive reminders.", "Bunlar yapay kayıtlardır. Normal bitki sayılır ve bildirim alabilirler."))
            case .update: Text(L("Matching plants will be replaced with their backup versions. Other plants stay unchanged.", "Eşleşen bitkiler yedekteki sürümleriyle değiştirilir. Diğer bitkiler korunur."))
            case .replace: Text(L("Export your current garden first if you want to keep it. This cannot be undone.", "Mevcut bahçeni saklamak istiyorsan önce yedek al. Bu işlem geri alınamaz."))
            }
        }
        .alert(L("Backup", "Yedekleme"), isPresented: $showingMessage) { Button(L("OK", "Tamam")) {} } message: { Text(message) }
    }
    private func readBackup(_ data: Data, filename: String) {
        reading = true
        pending = nil
        originalBackup = nil
        sourceFilename = filename
        restoreStatus = nil
        restoreFailed = false
        Task {
            defer { reading = false }
            do {
                let backup = try await Task.detached(priority: .userInitiated) {
                    try GardenBackup.decodePortable(data)
                }.value
                receiveBackup(backup, filename: filename)
            } catch { showRestoreError(error) }
        }
    }
    private func receiveBackup(_ backup: GardenBackup, filename: String) {
        sourceFilename = filename
        originalBackup = backup.plants.contains(where: \.isDemo) ? backup : nil
        prepareRestore(backup.removingDemoRecords())
    }
    private func prepareRestore(_ backup: GardenBackup) {
        pending = backup
        restoreFailed = false
        if backup.plants.isEmpty {
            restoreStatus = originalBackup == nil
                ? L("This backup contains no plants.", "Bu yedekte bitki yok.")
                : L("This backup contains only old test plants. Use the option below if you want to restore them.", "Bu yedekte yalnızca eski test bitkileri var. Geri yüklemek için aşağıdaki seçeneği kullan.")
            return
        }
        if store.plants.isEmpty && originalBackup == nil {
            restore(backup, replace: false)
        } else {
            restoreStatus = L("Backup ready: \(backup.plants.count) plants, \(backup.photos.count) photos. Choose a restore option below.", "Yedek hazır: \(backup.plants.count) bitki, \(backup.photos.count) fotoğraf. Aşağıdan geri yükleme seçeneğini seç.")
        }
    }
    private func restore(_ backup: GardenBackup, replace: Bool, updateExisting: Bool = false) {
        do {
            let count = try store.importBackup(backup, replace: replace, updateExisting: updateExisting)
            if count == 0 && !replace {
                restoreStatus = L("No new plants. Use restore matching plants to recover saved records.", "Yeni bitki yok. Kayıtları kurtarmak için eşleşen bitkileri geri yükle.")
                restoreFailed = false
                return
            }
            pending = nil
            originalBackup = nil
            restoreFailed = false
            restoreStatus = L("Restored \(count) plants. Your garden now has \(store.plants.count) plants.", "\(count) bitki geri yüklendi. Bahçende artık \(store.plants.count) bitki var.")
        } catch { showRestoreError(error) }
    }
    private func showRestoreError(_ error: Error) {
        restoreFailed = true
        switch error {
        case BackupError.tooLarge: restoreStatus = L("The backup exceeds 100 MB.", "Yedek 100 MB sınırını aşıyor.")
        case BackupError.unsupported: restoreStatus = L("Unsupported backup version.", "Desteklenmeyen yedek sürümü.")
        case BackupError.invalidData: restoreStatus = L("Invalid backup records or photos. Existing plants were kept.", "Yedek kayıtları veya fotoğrafları geçersiz. Mevcut bitkiler korundu.")
        case BackupError.missingPhoto: restoreStatus = L("A referenced photo is missing.", "Yedekte kayıtlı bir fotoğraf eksik.")
        case is DecodingError: restoreStatus = L("This is not a valid Nurturia or PlantCare JSON backup.", "Bu dosya geçerli bir Nurturia veya PlantCare JSON yedeği değil.")
        default: restoreStatus = L("Could not read or restore the file.", "Dosya okunamadı veya geri yüklenemedi.") + " " + error.localizedDescription
        }
    }
    private func showError(_ error: Error) {
        switch error {
        case BackupError.tooLarge: message = L("Backup exceeds the size limit.", "Yedek boyut sınırını aşıyor.")
        case BackupError.unsupported: message = L("This backup version is not supported.", "Bu yedek sürümü desteklenmiyor.")
        case BackupError.missingPhoto: message = L("A referenced photo is missing. Backup was not created.", "Kayıtlı bir fotoğraf eksik. Yedek oluşturulmadı.")
        case is DecodingError: message = L("This file is not a valid Nurturia or PlantCare JSON backup.", "Bu dosya geçerli bir Nurturia veya PlantCare JSON yedeği değil.")
        default: message = L("Could not read or save the backup. Existing records were kept.", "Yedek okunamadı veya kaydedilemedi. Mevcut kayıtlar korundu.")
        }
        showingMessage = true
    }
}

struct VacationView: View {
    @EnvironmentObject var store: PlantStore
    @State private var returnDate = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date() }
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "suitcase.rolling").font(.system(size: 42)).foregroundStyle(leaf)
                    Text(L("Away, but still caring.", "Uzakta olsan da ilgilen.")).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(L("Pause your notifications until you return. Your real care dates stay unchanged, and due checks remain visible.", "Dönüşüne kadar bildirimleri duraklat. Gerçek bakım tarihlerin değişmez; bekleyen kontroller görünmeye devam eder.")).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section(L("Vacation dates", "Tatil tarihleri")) {
                if store.vacationActive, let until = store.vacationUntil {
                    LabeledContent(L("Notifications resume", "Bildirimler başlar"), value: until.gardenFormatted(date: .abbreviated, time: .omitted))
                    Button(L("End vacation now", "Tatili şimdi bitir")) { store.setVacation(until: nil) }
                }
                DatePicker(L("Return date", "Dönüş tarihi"), selection: $returnDate, in: tomorrow..., displayedComponents: .date)
                Button { store.setVacation(until: Calendar.current.startOfDay(for: returnDate)) } label: {
                    Label(store.vacationActive ? L("Update return date", "Dönüş tarihini güncelle") : L("Pause reminders", "Bildirimleri duraklat"), systemImage: "moon.zzz")
                }
            }
            Section(L("Care handoff", "Bakımı devret")) {
                Text(L("Share a list of current checks due before your return with someone caring for your plants. Recheck soil and conditions rather than following a rigid watering schedule.", "Dönüşüne kadar beklenen kontrolleri bitkilerine bakacak kişiyle paylaş. Sabit sulama programı yerine toprağı ve koşulları tekrar kontrol et.")).font(.caption).foregroundStyle(.secondary)
                ShareLink(item: Vacation.handoff(plants: store.plants, through: returnDate)) {
                    Label(L("Share care checklist", "Bakım listesini paylaş"), systemImage: "square.and.arrow.up")
                }
            }
        }
        .navigationTitle(L("Vacation mode", "Tatil modu"))
        .onAppear { if let until = store.vacationUntil, store.vacationActive { returnDate = until } }
    }
}

struct GardenPlantEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Plant"
    static var defaultQuery = GardenPlantQuery()
    let id: UUID
    let name: String
    let room: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(room)") }
    init(_ plant: Plant) { id = plant.id; name = plant.name; room = plant.room }
}

struct GardenPlantQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [UUID]) async throws -> [GardenPlantEntity] {
        identifiers.compactMap { PlantStore.shared.plant($0) }.filter(\.isActive).map(GardenPlantEntity.init)
    }
    @MainActor func suggestedEntities() async throws -> [GardenPlantEntity] {
        PlantStore.shared.activePlants.map(GardenPlantEntity.init)
    }
    @MainActor func entities(matching string: String) async throws -> [GardenPlantEntity] {
        PlantStore.shared.activePlants.filter { $0.matches(string) }.map(GardenPlantEntity.init)
    }
}

enum GardenIntentError: LocalizedError {
    case unavailable, saveFailed
    var errorDescription: String? {
        switch self {
        case .unavailable: L("Plant unavailable", "Bitki bulunamadı")
        case .saveFailed: L("Changes could not be saved.", "Değişiklikler kaydedilemedi.")
        }
    }
}

struct GardenStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Today's plant care"
    static var description = IntentDescription("Check how many soil checks and care tasks are due today.")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = PlantStore.shared
        let water = store.due.count
        let care = store.activePlants.filter { !$0.paused() }.reduce(0) { $0 + ($1.carePlans ?? []).filter { $0.isDue() }.count + ($1.customTasks ?? []).filter { $0.isDue() }.count }
        let message = L("\(water) soil checks, \(care) other care checks due. Water only if needed.", "\(water) toprak kontrolü, \(care) diğer bakım kontrolü bekliyor. Yalnızca ihtiyaç varsa sula.")
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct GardenWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "I watered my plant"
    static var description = IntentDescription("Record watering that has already taken place.")
    @Parameter(title: "Plant") var plant: GardenPlantEntity
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard var value = PlantStore.shared.plant(plant.id), value.isActive else { throw GardenIntentError.unavailable }
        value.water()
        guard PlantStore.shared.save(value) else { throw GardenIntentError.saveFailed }
        return .result(dialog: IntentDialog(stringLiteral: L("Watering recorded for \(value.name).", "\(value.name) için sulama kaydedildi.")))
    }
}

struct GardenMoistIntent: AppIntent {
    static var title: LocalizedStringResource = "Soil is still moist"
    static var description = IntentDescription("Record a moist-soil observation and check again later.")
    @Parameter(title: "Plant") var plant: GardenPlantEntity
    @Parameter(title: "Days", default: 2) var days: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard var value = PlantStore.shared.plant(plant.id), value.isActive else { throw GardenIntentError.unavailable }
        value.postpone(days: min(90, max(1, days)), moist: true)
        guard PlantStore.shared.save(value) else { throw GardenIntentError.saveFailed }
        return .result(dialog: IntentDialog(stringLiteral: L("Soil observation recorded.", "Toprak gözlemi kaydedildi.")))
    }
}

enum GardenIntentCare: String, AppEnum {
    case fertilizing, pruning, repotting, cleaning, rotating
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Care activity"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .fertilizing: "Fertilizing", .pruning: "Pruning", .repotting: "Repotting", .cleaning: "Leaf cleaning", .rotating: "Rotating"
    ]
    var kind: CareKind { CareKind(rawValue: rawValue) ?? .fertilizing }
}

struct GardenCareIntent: AppIntent {
    static var title: LocalizedStringResource = "Record plant care"
    @Parameter(title: "Plant") var plant: GardenPlantEntity
    @Parameter(title: "Care activity") var care: GardenIntentCare
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard var value = PlantStore.shared.plant(plant.id), value.isActive else { throw GardenIntentError.unavailable }
        value.recordCare(care.kind)
        guard PlantStore.shared.save(value) else { throw GardenIntentError.saveFailed }
        return .result(dialog: IntentDialog(stringLiteral: L("Care recorded for \(value.name).", "\(value.name) için bakım kaydedildi.")))
    }
}

struct GardenOpenPlantIntent: AppIntent {
    static var title: LocalizedStringResource = "Open my plant"
    static var openAppWhenRun = true
    @Parameter(title: "Plant") var plant: GardenPlantEntity
    @MainActor func perform() async throws -> some IntentResult {
        guard PlantStore.shared.plant(plant.id)?.isActive == true else { throw GardenIntentError.unavailable }
        PlantStore.shared.pendingRoute = .plant(plant.id)
        return .result()
    }
}

struct GardenPhotoIntent: AppIntent {
    static var title: LocalizedStringResource = "Add growth photo"
    static var openAppWhenRun = true
    @Parameter(title: "Plant") var plant: GardenPlantEntity
    @MainActor func perform() async throws -> some IntentResult {
        guard PlantStore.shared.plant(plant.id)?.isActive == true else { throw GardenIntentError.unavailable }
        PlantStore.shared.pendingRoute = .photo(plant.id)
        return .result()
    }
}

struct GardenQRIntent: AppIntent {
    static var title: LocalizedStringResource = "Scan plant label"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        PlantStore.shared.pendingRoute = .qr
        return .result()
    }
}

struct GardenNewPlantIntent: AppIntent {
    static var title: LocalizedStringResource = "Add new plant"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        PlantStore.shared.pendingRoute = .newPlant
        return .result()
    }
}

struct GardenSummaryIntent: AppIntent {
    static var title: LocalizedStringResource = "Garden summary"
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = PlantStore.shared
        let data = GardenInsights(plants: store.activePlants, period: 7)
        let message = L("\(store.activePlants.count) plants, \(data.waterings) waterings this week, \(store.due.count) soil checks due.", "\(store.activePlants.count) bitki, bu hafta \(data.waterings) sulama, \(store.due.count) toprak kontrolü bekliyor.")
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }
}

struct NurturiaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GardenStatusIntent(), phrases: ["Check my plants in \(.applicationName)", "Plant care status in \(.applicationName)"], shortTitle: "Care status", systemImageName: "leaf.fill")
        AppShortcut(intent: GardenWaterIntent(), phrases: ["I watered \(\.$plant) in \(.applicationName)", "Record watering in \(.applicationName)"], shortTitle: "Record watering", systemImageName: "drop.fill")
        AppShortcut(intent: GardenMoistIntent(), phrases: ["Soil is moist in \(.applicationName)"], shortTitle: "Soil still moist", systemImageName: "humidity")
        AppShortcut(intent: GardenOpenPlantIntent(), phrases: ["Open \(\.$plant) in \(.applicationName)"], shortTitle: "Open plant", systemImageName: "leaf")
        AppShortcut(intent: GardenPhotoIntent(), phrases: ["Add a growth photo in \(.applicationName)"], shortTitle: "Growth photo", systemImageName: "camera")
        AppShortcut(intent: GardenCareIntent(), phrases: ["Record plant care in \(.applicationName)"], shortTitle: "Record care", systemImageName: "checkmark.circle")
        AppShortcut(intent: GardenQRIntent(), phrases: ["Scan plant label in \(.applicationName)"], shortTitle: "Scan QR", systemImageName: "qrcode.viewfinder")
        AppShortcut(intent: GardenSummaryIntent(), phrases: ["Garden summary in \(.applicationName)"], shortTitle: "Garden summary", systemImageName: "chart.bar.xaxis")
        AppShortcut(intent: GardenNewPlantIntent(), phrases: ["Add a plant in \(.applicationName)"], shortTitle: "New plant", systemImageName: "plus.circle")
    }
}

struct SavedGardenView: View {
    @EnvironmentObject var store: PlantStore
    let wishlist: Bool
    @State private var add = false
    private var items: [Plant] {
        store.plants.filter { wishlist ? $0.wished == true : $0.archivedAt != nil }
    }
    var body: some View {
        List {
            Section {
                Text(wishlist ? L("Keep track of plants you would love to own. Move them into your garden when you get them.", "Sahip olmak istediğin bitkileri kaydet. Aldığında bahçene taşı.") : L("Remember plants you no longer care for. Their photos and history remain available, without reminders.", "Artık bakımını yapmadığın bitkileri hatırla. Fotoğrafları ve geçmişi korunur, bildirim gönderilmez.")).font(.subheadline).foregroundStyle(.secondary)
            }
            if items.isEmpty {
                GardenEmpty(symbol: wishlist ? "heart" : "archivebox", title: wishlist ? L("Wishlist is empty", "İstek listesi boş") : L("Archive is empty", "Arşiv boş"), message: L("Your saved plants will appear here.", "Kaydettiğin bitkiler burada görünecek."))
            }
            ForEach(items) { plant in
                NavigationLink { PlantDetail(id: plant.id) } label: {
                    HStack(spacing: 12) {
                        PlantThumb(photo: plant.photo)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(plant.name).font(.headline)
                            if !plant.species.isEmpty { Text(plant.species).font(.caption).foregroundStyle(.secondary) }
                            if let date = plant.archivedAt { Text(date.gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }.navigationTitle(wishlist ? L("Wishlist", "İstek listesi") : L("Plant archive", "Bitki arşivi"))
            .toolbar { ToolbarItem(placement: .topBarTrailing) { if wishlist { Button { add = true } label: { Image(systemName: "plus.circle.fill").font(.title2) } } } }
            .sheet(isPresented: $add) { PlantEditor(plant: nil, wishlist: true) }
    }
}

struct LightAssessmentView: View {
    @EnvironmentObject var store: PlantStore
    let plantID: UUID
    @State private var choice: LightObservation = .brightIndirect
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "sun.max").font(.system(size: 42)).foregroundStyle(leaf)
                    Text(L("Find the right spot", "Doğru konumu bul")).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(L("Observe daylight at the plant's location. This is a qualitative checklist, not a camera-based lux measurement.", "Bitkinin bulunduğu yerde gün ışığını gözlemle. Bu nitel bir kontrol listesidir, kamerayla lüks ölçümü değildir.")).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section(L("What do you see?", "Ne gözlemliyorsun?")) {
                ForEach(LightObservation.allCases) { item in
                    Button { choice = item } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.headline).foregroundStyle(.primary)
                                Text(item.explanation).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: choice == item ? "checkmark.circle.fill" : "circle").foregroundStyle(leaf)
                        }.padding(.vertical, 5)
                    }.buttonStyle(.plain)
                }
            }
            if let p = store.plant(plantID), let species = Species.match(p.species) {
                Section(L("Species preference", "Türün ışık tercihi")) {
                    Label(species.refinedLight, systemImage: "leaf").foregroundStyle(.secondary)
                }
            }
            Section {
                Button { store.saveLight(plantID, observation: choice) } label: { Label(L("Save observation", "Gözlemi kaydet"), systemImage: "checkmark") }
                Text(L("Light changes during the day and across seasons. Repeat the observation when conditions change.", "Işık gün içinde ve mevsimlere göre değişir. Koşullar değiştiğinde gözlemi tekrarla.")).font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle(L("Light assessment", "Işık değerlendirmesi"))
            .onAppear { if let value = store.plant(plantID)?.lightObservation, let item = LightObservation(rawValue: value) { choice = item } }
    }
}


struct RecentCareRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let empty: String
    let row: (Item) -> Row
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(items: [Item], empty: String, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items; self.empty = empty; self.row = row
    }
    var body: some View {
        if items.isEmpty {
            Text(empty).foregroundStyle(.secondary)
        } else {
            ForEach(Array(items.prefix(3))) { item in row(item) }
            if expanded {
                ForEach(Array(items.dropFirst(3))) { item in row(item) }
            }
            if items.count > 3 {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    HStack {
                        Text(expanded ? L("Show less", "Daha az göster") : L("Show more (\(items.count - 3))", "Dahasını göster (\(items.count - 3))"))
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                    }.font(.subheadline.weight(.medium)).foregroundStyle(leaf)
                }.buttonStyle(.plain)
            }
        }
    }
}

struct CareEventRow: View {
    let event: CareEvent
    var plantName: String? = nil
    var plantID: UUID? = nil
    @State private var preview = false
    var body: some View {
        HStack(spacing: 12) {
            if event.photo != nil { Button { preview = true } label: { PlantThumb(photo: event.photo) }.buttonStyle(.plain).disabled(plantID == nil) }
            else { Image(systemName: event.kind.symbol).foregroundStyle(leaf).frame(width: 30) }
            VStack(alignment: .leading, spacing: 4) {
                Text(event.displayTitle).font(.subheadline.weight(.medium))
                if let plantName { Text(plantName).font(.caption).foregroundStyle(.secondary) }
                Text(event.date.gardenFormatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                if event.kind == .watering, let ml = Double(event.note), ml.isFinite {
                    Text(CareUnits.water(ml)).font(.caption).foregroundStyle(.secondary)
                }
                if event.kind == .measurement, let cm = Double(event.note), cm.isFinite {
                    Text(CareUnits.height(cm)).font(.caption).foregroundStyle(.secondary)
                }
                if let note = event.userNote, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
                if event.kind == .moisture {
                    Text(L("Check postponed by \(event.note) days", "Kontrol \(event.note) gün ertelendi")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }.padding(.vertical, 3).accessibilityElement(children: .combine)
            .fullScreenCover(isPresented: $preview) { if let plantID { GardenPhotoBrowser(plantID: plantID, eventID: event.id) } }
    }
}

struct DeveloperView: View {
    var body: some View {
        Form {
            Section {
                VStack(spacing: 9) {
                    ZStack {
                        if let avatar = UIImage(named: "DeveloperAvatar") { Image(uiImage: avatar).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(Circle()) }
                        else { Circle().fill(leaf.opacity(0.13)).frame(width: 84, height: 84); Text("TA").font(.system(.title, design: .rounded, weight: .semibold)).foregroundStyle(leaf) }
                    }
                    Text("Talha Ateş").font(.title2.bold())
                    Text(L("Independent iOS developer", "Bağımsız iOS geliştiricisi")).font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            Section(L("Links", "Bağlantılar")) {
                Link(destination: URL(string: "https://github.com/2xytalha")!) {
                    HStack {
                        Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        Spacer()
                        Text("@2xytalha").font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Link(destination: URL(string: "https://talhaates.qd.je")!) {
                    HStack {
                        Label(L("Website", "Web sitesi"), systemImage: "globe")
                        Spacer()
                        Text("talhaates.qd.je").font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.navigationTitle(L("Developer", "Geliştirici")).navigationBarTitleDisplayMode(.inline)
    }
}

struct GardenMetric: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let value: String
    let symbol: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint).accessibilityHidden(true)
            Text(value).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().minimumScaleFactor(0.65)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(reduceMotion ? nil : GardenMotion.settle, value: value)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)
    }
}
struct GardenStatsView: View {
    @EnvironmentObject var store: PlantStore
    var plantID: UUID? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: Double = 0
    @State private var section = "summary"
    @State private var period = 30
    @State private var includeDemo = true
    @State private var selection: Date?
    private var plants: [Plant] { store.plants.filter { (plantID == nil || $0.id == plantID) && (includeDemo || !$0.isDemo) } }
    var body: some View {
        let data = GardenInsights(plants: plants, period: period)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                GardenCard(tint: leaf) {
                    VStack(alignment: .leading, spacing: 8) {
                        BrandMark(size: 44)
                        Text(plantID.flatMap { store.plant($0)?.name } ?? L("Your garden at a glance", "Bahçen bir bakışta")).font(.system(.largeTitle, design: .rounded, weight: .bold))
                        Text(L("This month", "Bu ay") + " · " + "\(data.monthly) " + L("Care activities", "Bakım işlemi")).font(.headline).foregroundStyle(leaf)
                    }
                }
                Picker(L("Period", "Dönem"), selection: $period) {
                    Text(L("7 days", "7 gün")).tag(7)
                    Text(L("30 days", "30 gün")).tag(30)
                    Text(L("90 days", "90 gün")).tag(90)
                    Text(L("All time", "Tümü")).tag(0)
                }.pickerStyle(.segmented).onChange(of: period) { _, _ in selection = nil }
                Picker(L("Statistics sections", "İstatistik bölümleri"), selection: $section) {
                    Text(L("Summary", "Özet")).tag("summary")
                    Text(L("Water", "Su")).tag("water")
                    Text(L("Breakdown", "Dağılım")).tag("breakdown")
                }.pickerStyle(.segmented)
                if store.plants.contains(where: \.isDemo) { Toggle(L("Include test data", "Test verilerini dahil et"), isOn: $includeDemo).font(.subheadline) }
                if section == "summary" {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 12) {
                    GardenMetric(title: L("Waterings", "Sulamalar"), value: "\(data.waterings)", symbol: "drop.fill", tint: .blue)
                    GardenMetric(title: L("Other care", "Diğer bakımlar"), value: "\(data.buckets.reduce(0) { $0 + $1.count } - data.waterings)", symbol: "checkmark.circle", tint: .orange)
                    GardenMetric(title: L("Recorded water", "Kayıtlı su"), value: CareUnits.volume(data.waterML), symbol: "drop.circle", tint: .blue)
                    GardenMetric(title: L("Journal photos", "Günlük fotoğrafları"), value: "\(data.photos)", symbol: "camera", tint: leaf)
                }
                GardenCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("Care activity", "Bakım aktivitesi")).font(.title3.bold())
                        if data.buckets.allSatisfy({ $0.count == 0 }) {
                            Label(L("No care in this period", "Bu dönemde bakım yok"), systemImage: "chart.bar.xaxis").foregroundStyle(.secondary).padding(.vertical, 24)
                        } else {
                            Chart(data.buckets) { bucket in
                                BarMark(x: .value("Date", bucket.date, unit: period == 0 ? .month : .day), y: .value("Care", Double(bucket.count) * progress)).foregroundStyle(leaf).cornerRadius(4)
                            }.frame(height: 180).chartYScale(domain: 0...max(1, Double(data.buckets.map(\.count).max() ?? 1))).chartXAxis { AxisMarks { value in
                                AxisGridLine(); AxisTick()
                                AxisValueLabel { if let date = value.as(Date.self) { Text(date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: AppLanguage.code)))) } }
                            } }.chartXSelection(value: $selection)
                            if let selection, let nearest = data.buckets.min(by: { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }) {
                                LabeledContent(nearest.date.gardenFormatted(date: .abbreviated, time: .omitted), value: "\(nearest.count)")
                            }
                            Text(L("Touch the chart to inspect a date.", "Bir tarihi incelemek için grafiğe dokun.")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                }
                if section == "water" {
                GardenCard(tint: .blue) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Water usage", "Su kullanımı")).font(.title3.bold())
                        if data.measured > 0 {
                            Chart(data.buckets) { b in
                                BarMark(x: .value("Date", b.date, unit: period == 0 ? .month : .day), y: .value(CareUnits.american ? "fl oz" : "mL", (CareUnits.american ? b.ml / 29.5735295625 : b.ml) * progress)).foregroundStyle(Color.blue.opacity(0.75)).cornerRadius(4)
                            }.frame(height: 150).chartYScale(domain: 0...max(1, (data.buckets.map(\.ml).max() ?? 1) / (CareUnits.american ? 29.5735295625 : 1)))
                            .chartXAxis { AxisMarks { value in
                                AxisGridLine(); AxisTick()
                                AxisValueLabel { if let date = value.as(Date.self) { Text(date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: AppLanguage.code)))) } }
                            } }
                            LabeledContent(L("Measured waterings", "Ölçülen sulamalar"), value: "\(data.measured)")
                        }
                        Text(L("Totals only include amounts you actually recorded.", "Toplam yalnızca gerçekten kaydettiğin miktarları içerir.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                }
                if section == "breakdown" {
                GardenReportShare(data: data)
                distribution(L("Care types", "Bakım türleri"), data.groups)
                if plantID == nil { distribution(L("Rooms", "Odalar"), data.rooms) }
                if !data.activities.isEmpty {
                    GardenCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L("Recent activity", "Son bakım hareketleri")).font(.title3.bold())
                            ForEach(Array(data.activities.prefix(5))) { item in CareEventRow(event: item.event, plantName: item.plant.name, plantID: item.plant.id) }
                        }
                    }
                }
                }
            }.padding(18)
        }.background(gardenBackground).navigationTitle(L("Garden statistics", "Bahçe istatistikleri"))
            .task(id: "\(period)-\(section)-\(includeDemo)-\(data.waterings)-\(data.measured)-\(data.monthly)-\(data.waterML)") {
                if reduceMotion { progress = 1; return }
                progress = 0
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.45)) { progress = 1 }
            }
    }
    private func distribution(_ title: String, _ items: [GardenInsights.Group]) -> some View {
        GardenCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title3.bold())
                if items.isEmpty { Text(L("No records yet", "Henüz kayıt yok")).foregroundStyle(.secondary) }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(item.title).font(.subheadline); Spacer(); Text("\(item.count)").font(.headline) }
                        ProgressView(value: Double(item.count) * progress, total: Double(max(1, items.reduce(0) { $0 + $1.count }))).tint(leaf)
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}


struct PlantHealthView: View {
    @State private var selected: PlantSymptom?
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "cross.case").font(.system(size: 40)).foregroundStyle(leaf)
                    Text(L("Observe before treating", "Müdahale etmeden önce gözlemle")).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(L("Choose a symptom to explore possible causes. This offline guide cannot identify a disease or confirm the cause.", "Olası nedenleri incelemek için belirti seç. Bu çevrimdışı rehber hastalık teşhisi koymaz veya nedeni doğrulamaz.")).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section(L("Symptoms", "Belirtiler")) {
                ForEach(PlantSymptom.allCases) { symptom in
                    Button { selected = symptom } label: {
                        HStack {
                            Label(symptom.title, systemImage: symptom.symbol).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: selected == symptom ? "checkmark.circle.fill" : "circle").foregroundStyle(leaf)
                        }
                    }.buttonStyle(.plain)
                }
            }
            if let selected {
                Section(L("Possible causes", "Olası nedenler")) { Text(selected.causes) }
                Section(L("What to check", "Kontrol edilecekler")) {
                    ForEach(selected.checks, id: \.self) { check in Label(check, systemImage: "checkmark.circle").font(.subheadline) }
                    Text(L("If symptoms spread or the plant deteriorates rapidly, seek advice from a plant specialist.", "Belirtiler yayılırsa veya bitki hızla kötüleşirse bir bitki uzmanına danış.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("References", "Kaynaklar")) {
                Link("University of Maryland Extension", destination: URL(string: "https://www.extension.umd.edu/resource/diagnose-indoor-plant-problems")!)
                Link("University of Minnesota Extension", destination: URL(string: "https://extension.umn.edu/garden-and-home/yard-and-garden/yard-and-garden-insects/insects-on-indoor-plants")!)
            }
        }.navigationTitle(L("Health checklist", "Sağlık kontrolü"))
    }
}

// Both label entry points share one first-use state. Settings can replay independently.
private struct PlantQRGuideGate: ViewModifier {
    @AppStorage("hasSeenPlantQRGuideV1") private var seen = false
    @State private var presenting = false
    func body(content: Content) -> some View {
        content.onAppear { if !seen { presenting = true } }
            .fullScreenCover(isPresented: $presenting) {
                PlantQRGuide()
            }
    }
}
private struct PlantQRGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hasSeenPlantQRGuideV1") private var seen = false
    @State private var page = 0
    private let icons = ["leaf.fill", "qrcode", "printer.fill", "qrcode.viewfinder"]
    private var titles: [String] { [
        L("A label for your plant", "Bitkine özel bir etiket"),
        L("Create your own QR code", "Kendi QR kodunu oluştur"),
        L("Print and place it", "Yazdır ve yerleştir"),
        L("Scan to open your plant", "Tara ve bitkini aç")
    ] }
    private var messages: [String] { [
        L("Nurturia QR labels are shortcuts to plants already saved in your garden. They do not identify unknown plants or read shop labels.", "Nurturia QR etiketleri bahçene eklediğin bitkilerin kısayoludur. Bilinmeyen bitkileri tanımaz, mağaza etiketlerini okumaz."),
        L("Open one of your plants, then choose QR plant label in its details. A unique code is generated for that record.", "Bitkilerinden birini aç, detaylarındaki QR bitki etiketi seçeneğine dokun. O kayda özel bir kod oluşturulur."),
        L("Use Share / print label to save, share or print the code. Place the printed label on the pot, away from water.", "Etiketi paylaş / yazdır ile kodu kaydet, paylaş veya yazdır. Etiketi saksıya, sudan uzak bir yere yerleştir."),
        L("Use Scan in Nurturia with the camera or a photo. The matching plant must exist in your garden or a restored backup. Store QR codes and websites are not supported.", "Nurturia içindeki Tara seçeneğinde kamerayı veya fotoğrafı kullan. Eşleşen bitki bahçende ya da geri yüklenen yedekte bulunmalı. Mağaza QR kodları ve web bağlantıları desteklenmez.")
    ] }
    private var steps: [String] { [
        L("Saved plant → Personal label", "Kayıtlı bitki → Kişisel etiket"),
        L("My plants → Plant details → QR plant label", "Bitkilerim → Bitki detayları → QR bitki etiketi"),
        L("Share / print label → Print", "Etiketi paylaş / yazdır → Yazdır"),
        L("Quick actions → Scan → Open plant", "Hızlı işlemler → Tara → Bitkiyi aç")
    ] }
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                BrandMark(size: 30)
                Text(L("QR label guide", "QR etiketi rehberi")).font(.headline)
                Spacer()
            }.padding(.horizontal, 24).padding(.top, 16)
            TabView(selection: $page) {
                ForEach(icons.indices, id: \.self) { i in
                    ScrollView {
                        VStack(spacing: 24) {
                            ZStack {
                                Circle().fill(leaf.opacity(0.10)).frame(width: 208, height: 208)
                                Circle().fill(forest).frame(width: 170, height: 170)
                                Image(systemName: icons[i]).font(.system(size: 72, weight: .medium)).foregroundStyle(cream)
                                if i > 0 {
                                    Image(systemName: i == 3 ? "checkmark.circle.fill" : (i == 2 ? "qrcode" : "leaf.fill"))
                                        .font(.system(size: 28, weight: .semibold)).foregroundStyle(forest)
                                        .frame(width: 48, height: 48).background(cream, in: Circle())
                                        .scaleEffect(reduceMotion || page == i ? 1 : 0.75)
                                        .animation(reduceMotion ? nil : GardenMotion.pop, value: page)
                                        .offset(x: 64, y: 65)
                                }
                            }.scaleEffect(reduceMotion || page == i ? 1 : 0.92)
                                .animation(reduceMotion ? nil : GardenMotion.soft, value: page)
                                .accessibilityHidden(true)
                            Text(titles[i]).font(.system(.largeTitle, design: .serif, weight: .semibold)).multilineTextAlignment(.center)
                            Text(messages[i]).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
                            Label(steps[i], systemImage: "arrow.turn.down.right").font(.subheadline.weight(.medium))
                                .foregroundStyle(leaf).multilineTextAlignment(.center)
                                .padding(14).frame(maxWidth: .infinity)
                                .background(leaf.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                        }.frame(maxWidth: 470).padding(24).frame(maxWidth: .infinity)
                    }.tag(i)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            GuideProgress(page: page, count: icons.count)
            Button {
                if page == icons.count - 1 { seen = true; dismiss() }
                else { withAnimation(reduceMotion ? nil : GardenMotion.soft) { page += 1 } }
            } label: {
                Label(page == icons.count - 1 ? L("Got it", "Anladım") : L("Continue", "Devam et"),
                      systemImage: page == icons.count - 1 ? "checkmark" : "arrow.right")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
            }.buttonStyle(.borderedProminent).padding(.horizontal, 24)
            if page > 0 {
                Button(L("Back", "Geri")) { withAnimation(reduceMotion ? nil : GardenMotion.soft) { page -= 1 } }
                    .font(.subheadline)
            }
        }.padding(.bottom, 18).background(gardenBackground).tint(leaf)
            .interactiveDismissDisabled()
            .sensoryFeedback(.selection, trigger: page)
    }
}

struct PlantLabelView: View {
    let plant: Plant
    @State private var file: URL?
    @State private var failed = false
    private func qr() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(PlantLabel.payload(plant.id).utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        let code = UIImage(cgImage: cg)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 640, height: 740), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 640, height: 740))
            context.cgContext.interpolationQuality = .none
            let size = floor(560 / output.extent.width) * output.extent.width
            code.draw(in: CGRect(x: (640 - size)/2, y: (600 - size)/2, width: size, height: size))
            let paragraph = NSMutableParagraphStyle(); paragraph.alignment = .center; paragraph.lineBreakMode = .byTruncatingTail
            (plant.name as NSString).draw(in: CGRect(x: 24, y: 615, width: 592, height: 52), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28), .foregroundColor: UIColor.black, .paragraphStyle: paragraph])
            ("Nurturia" as NSString).draw(in: CGRect(x: 24, y: 680, width: 592, height: 32), withAttributes: [.font: UIFont.systemFont(ofSize: 20), .foregroundColor: UIColor.darkGray, .paragraphStyle: paragraph])
        }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let image = qr() {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 300).clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityLabel(L("QR label for ", "QR etiketi: ") + plant.name)
                }
                Text(L("Print or share this label, then scan it from Nurturia to open the plant.", "Bu etiketi yazdır veya paylaş; ardından Nurturia içinden tarayarak bitkiyi aç.")).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Text(L("The code contains only a local plant identifier, not your notes or photos. It works with the same plant record on this device or a restored backup.", "Kod yalnızca yerel bitki kimliğini içerir; not veya fotoğraf içermez. Aynı bitki kaydı bu cihazda veya geri yüklenen yedekte bulunmalıdır.")).font(.caption).foregroundStyle(.secondary)
                if let file {
                    ShareLink(item: file) { Label(L("Share / print label", "Etiketi paylaş / yazdır"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                }
                if failed { Text(L("Could not create label file.", "Etiket dosyası oluşturulamadı.")).foregroundStyle(.secondary) }
            }.padding(24)
        }.navigationTitle(L("QR label", "QR etiketi"))
            .modifier(PlantQRGuideGate())
            .onAppear {
                guard file == nil, let bytes = qr()?.pngData() else { return }
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Nurturia-\(plant.id.uuidString).png")
                do { try bytes.write(to: url, options: .atomic); file = url } catch { failed = true }
            }
    }
}

struct PlantLabelScanner: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var matched: Plant?
    @State private var message: String?
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "qrcode.viewfinder").font(.system(size: 42)).foregroundStyle(leaf)
                    Text(L("Find a plant by its label", "Bitkini etiketiyle bul")).font(.system(.title2, design: .serif, weight: .semibold))
                    Text(L("Scan a label created in Nurturia for a saved plant. Shop QR codes cannot identify plants here.", "Kayıtlı bir bitki için Nurturia’da oluşturduğun etiketi tara. Mağaza QR kodları burada bitki tanımaz.")).font(.subheadline).foregroundStyle(.secondary)
                }.padding(.vertical, 8)
            }
            Section {
                Button {
                    if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                        camera = true
                    } else {
                        message = L("Camera scanning is unavailable. Allow camera access in Settings or choose a photo.", "Kamera taraması kullanılamıyor. Ayarlardan kamera izni ver veya fotoğraf seç.")
                    }
                } label: { Label(L("Scan with camera", "Kamerayla tara"), systemImage: "camera") }
                PhotosPicker(selection: $photo, matching: .images) { Label(L("Scan from photo", "Fotoğraftan tara"), systemImage: "photo") }
            }
            if let matched {
                Section(L("Found plant", "Bulunan bitki")) {
                    NavigationLink { PlantDetail(id: matched.id) } label: { PlantRow(plant: matched) }
                }
            }
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
        }.navigationTitle(L("Scan label", "Etiket tara"))
            .modifier(PlantQRGuideGate())
            .sheet(isPresented: $camera) {
                NavigationStack {
                    LivePlantScanner { value in camera = false; handle(value) }
                        .navigationTitle(L("Scan QR", "QR tara")).navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { camera = false } } }
                }
            }
            .task(id: photo) {
                guard let photo else { return }
                defer { self.photo = nil }
                guard let data = try? await photo.loadTransferable(type: Data.self), !Task.isCancelled else { return }
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                do {
                    try VNImageRequestHandler(data: data).perform([request])
                    let values = request.results?.compactMap(\.payloadStringValue) ?? []
                    if let value = values.first(where: { PlantLabel.parse($0) != nil }) { handle(value) }
                    else { message = L("No Nurturia label found in this photo.", "Bu fotoğrafta Nurturia etiketi bulunamadı."); matched = nil }
                } catch { message = L("Could not read this photo.", "Fotoğraf okunamadı.") }
            }
    }
    private func handle(_ value: String) {
        matched = nil
        guard let id = PlantLabel.parse(value) else {
            message = L("This is not a Nurturia label. Create a QR label from a saved plant first.", "Bu bir Nurturia etiketi değil. Önce kayıtlı bir bitkiden QR etiketi oluştur.")
            return
        }
        guard let plant = store.plant(id) else {
            message = L("This label does not match a plant in your garden.", "Bu etiket bahçendeki bir bitkiyle eşleşmiyor.")
            return
        }
        matched = plant; message = nil
    }
}

struct LivePlantScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning && !context.coordinator.finished {
            do { try controller.startScanning() } catch { /* Photos are available as an alternative. */ }
        }
    }
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        var finished = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !finished else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let value = code.payloadStringValue {
                    finished = true; scanner.stopScanning(); onCode(value); return
                }
            }
        }
    }
}


struct PersonalizationView: View {
    @EnvironmentObject var store: PlantStore
    @AppStorage("appLanguage") private var language = "system"
    @AppStorage("careUnits") private var units = "metric"
    @AppStorage("dashboardUpcoming") private var upcoming = true
    @AppStorage("gardenSwipeEnabled") private var swipeEnabled = true
    var body: some View {
        Form {
            Section(L("Language", "Dil")) {
                Picker(L("Language", "Dil"), selection: $language) {
                    Text(L("System", "Sistem")).tag("system")
                    ForEach(Array(AppLanguage.choices.dropFirst()), id: \.self) { code in
                        Text(Locale(identifier: code).localizedString(forLanguageCode: code)?.capitalized ?? code).tag(code)
                    }
                }
                Text(L("Other languages use English for untranslated text.", "Diğer dillerde henüz çevrilmemiş metinler İngilizce gösterilir.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Units", "Birimler")) {
                Picker(L("Measurement units", "Ölçü birimleri"), selection: $units) { Text("mL / cm / °C").tag("metric"); Text("fl oz / in / °F").tag("us") }
            }
            Section(L("Dashboard", "Ana ekran")) {
                Toggle(L("Upcoming checks", "Yaklaşan kontroller"), isOn: $upcoming)
                Toggle(isOn: $swipeEnabled) { Label(L("Swipe between pages", "Kaydırarak sayfa değiştir"), systemImage: "hand.draw") }
            }
        }.navigationTitle(L("Personalization", "Kişiselleştirme"))
            .onChange(of: language) { _, _ in store.refreshNotifications() }
    }
}

struct CustomTaskEditor: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    let plantID: UUID
    @State private var title = ""
    @State private var interval = 7
    @State private var next = Date()
    @State private var editing: UUID?
    var body: some View {
        Form {
            Section(L("Tasks", "Görevler")) {
                ForEach(store.plant(plantID)?.customTasks ?? []) { task in
                    Button {
                        editing = task.id; title = task.title; interval = task.interval; next = task.next
                    } label: {
                        VStack(alignment: .leading) {
                            Text(task.title)
                            Text(task.next.gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions {
                        Button(role: .destructive) { store.removeCustom(plantID, taskID: task.id) } label: { Label(L("Delete", "Sil"), systemImage: "trash") }
                    }
                }
            }
            Section(editing == nil ? L("New task", "Yeni görev") : L("Edit task", "Görevi düzenle")) {
                TextField(L("Task name", "Görev adı"), text: $title)
                Stepper(L("Every \(interval) days", "Her \(interval) günde"), value: $interval, in: 1...730)
                DatePicker(L("Next check", "Sonraki kontrol"), selection: $next, displayedComponents: .date)
                Button(L("Save", "Kaydet")) {
                    let task = CustomCareTask(id: editing ?? UUID(), title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)), interval: interval, next: next)
                    store.saveCustom(plantID, task: task); editing = nil; title = ""; interval = 7; next = Date()
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if editing != nil { Button(L("Cancel", "İptal")) { editing = nil; title = ""; interval = 7; next = Date() } }
            }
        }.navigationTitle(L("Custom care", "Özel bakım")).toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done", "Bitti")) { dismiss() } } }
    }
}

struct CareHistoryEditor: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    let plantID: UUID
    @State private var draft: CareEvent?
    @State private var remove: CareEvent?
    @State private var undo: Plant?
    @State private var kind: CareKind?
    @State private var period = 0
    var body: some View {
        List {
            Section {
                Text(L("Journal corrections to the latest watering recalculate the next soil check and reset learning. Other care reminder dates remain unchanged; adjust those plans if necessary.", "Son sulama kaydındaki düzeltme sonraki toprak kontrolünü yeniden hesaplar ve öğrenmeyi sıfırlar. Diğer bakım hatırlatıcı tarihleri değişmez; gerekirse planı düzenle.")).font(.caption).foregroundStyle(.secondary)
                Button { draft = CareEvent(date: Date(), kind: .watering) } label: { Label(L("Add past care", "Geçmiş bakım ekle"), systemImage: "plus.circle") }
                if let undo {
                    Button { if store.save(undo) { self.undo = nil } } label: { Label(L("Undo last correction", "Son düzeltmeyi geri al"), systemImage: "arrow.uturn.backward") }
                }
            }
            Section(L("Filters", "Filtreler")) {
                Picker(L("Care type", "Bakım türü"), selection: $kind) {
                    Text(L("All", "Tümü")).tag(CareKind?.none)
                    ForEach(CareKind.allCases) { k in Text(k.title).tag(Optional(k)) }
                }
                Picker(L("Period", "Dönem"), selection: $period) {
                    Text(L("All time", "Tümü")).tag(0)
                    Text(L("7 days", "7 gün")).tag(7)
                    Text(L("30 days", "30 gün")).tag(30)
                    Text(L("90 days", "90 gün")).tag(90)
                }
            }
            Section(L("Care journal", "Bakım günlüğü")) {
                let entries = GardenHistoryFilter.events(store.plant(plantID)?.events ?? [], kind: kind, period: period)
                if entries.isEmpty { GardenEmpty(symbol: "book.closed", title: L("No records yet", "Henüz kayıt yok"), message: L("Try a different filter or add a care record.", "Başka bir filtre dene veya bakım kaydı ekle.")) }
                ForEach(entries) { event in
                    Button { draft = event } label: { CareEventRow(event: event) }.buttonStyle(.plain)
                        .swipeActions { Button(role: .destructive) { remove = event } label: { Label(L("Delete", "Sil"), systemImage: "trash") } }
                }
            }
        }.navigationTitle(L("Care history", "Bakım geçmişi"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done", "Bitti")) { dismiss() } } }
            .sheet(item: $draft) { event in
                NavigationStack {
                    CareEventEditor(event: event, isNew: store.plant(plantID)?.events.contains(where: { $0.id == event.id }) != true) { changed in
                        if let before = store.plant(plantID), store.correctCare(plantID, event: changed, remove: false) { undo = before }
                        draft = nil
                    }
                }
            }
            .confirmationDialog(L("Delete this record?", "Bu kayıt silinsin mi?"), isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), titleVisibility: .visible) {
                Button(L("Delete", "Sil"), role: .destructive) {
                    if let event = remove, let before = store.plant(plantID), store.correctCare(plantID, event: event, remove: true) { undo = before }
                    remove = nil
                }
                Button(L("Cancel", "İptal"), role: .cancel) { remove = nil }
            }
    }
}
struct CareEventEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var event: CareEvent
    let isNew: Bool
    let save: (CareEvent) -> Void
    @State private var waterInput = ""
    var body: some View {
        Form {
            Section {
                if isNew {
                    Picker(L("Care type", "Bakım türü"), selection: $event.kind) {
                        ForEach([CareKind.watering] + CarePlan.kinds, id: \.self) { kind in Text(kind.title).tag(kind) }
                    }
                } else { Label(event.displayTitle, systemImage: event.kind.symbol) }
                DatePicker(L("Date", "Tarih"), selection: $event.date, in: ...Date())
                if event.kind == .watering {
                    TextField(CareUnits.american ? L("Water amount (fl oz, optional)", "Su miktarı (fl oz, isteğe bağlı)") : L("Water amount (mL, optional)", "Su miktarı (mL, isteğe bağlı)"), text: $waterInput).keyboardType(.decimalPad)
                }
                TextField(L("Notes", "Notlar"), text: Binding(get: { event.userNote ?? "" }, set: { event.userNote = $0 }), axis: .vertical).lineLimit(3...6)
            }
        }.onAppear { if let ml = Double(event.note), event.kind == .watering { waterInput = String(CareUnits.american ? ml / 29.5735295625 : ml) } }.navigationTitle(L("Edit care", "Bakımı düzenle"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save", "Kaydet")) {
                        if event.kind == .watering { event.note = Double(waterInput.replacingOccurrences(of: ",", with: ".")).map { String(CareUnits.toML($0, american: CareUnits.american)) } ?? "" }
                        save(event)
                    }.disabled(event.kind == .watering && !waterInput.isEmpty && !(Double(waterInput.replacingOccurrences(of: ",", with: ".")).map { CareUnits.toML($0, american: CareUnits.american) }.map { $0.isFinite && (0.1...100000).contains($0) } ?? false))
                }
            }
    }
}


struct GardenCamera: UIViewControllerRepresentable {
    @Environment(\.dismiss) var dismiss
    let onPhoto: (UIImage) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: GardenCamera
        init(_ parent: GardenCamera) { self.parent = parent }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let photo = info[.originalImage] as? UIImage { parent.onPhoto(photo) }
            parent.dismiss()
        }
    }
}
struct PhotoComparison: View {
    @EnvironmentObject var store: PlantStore
    let plantID: UUID
    @State private var first: UUID?
    @State private var second: UUID?
    private var photos: [CareEvent] { (store.plant(plantID)?.events ?? []).filter { $0.photo != nil }.sorted { $0.date < $1.date } }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 8) {
                    panel(first, title: L("Before", "Önce"))
                    panel(second, title: L("After", "Sonra"))
                }
                Picker(L("Before", "Önce"), selection: $first) {
                    ForEach(photos) { event in Text(event.date.gardenFormatted(date: .abbreviated, time: .shortened)).tag(Optional(event.id)) }
                }.pickerStyle(.menu)
                Picker(L("After", "Sonra"), selection: $second) {
                    ForEach(photos) { event in Text(event.date.gardenFormatted(date: .abbreviated, time: .shortened)).tag(Optional(event.id)) }
                }.pickerStyle(.menu)
            }.padding(16)
        }.navigationTitle(L("Compare photos", "Fotoğrafları karşılaştır"))
            .onAppear { if first == nil { first = photos.first?.id; second = photos.last?.id } }
    }
    private func panel(_ id: UUID?, title: String) -> some View {
        VStack {
            Text(title).font(.headline)
            if let event = photos.first(where: { $0.id == id }), let image = store.image(event.photo) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                Text(event.date.gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption)
            }
        }.frame(maxWidth: .infinity)
    }
}
struct GrowthVideoButton: View {
    @EnvironmentObject var store: PlantStore
    let entries: [CareEvent]
    @State private var busy = false
    @State private var output: URL?
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading) {
            Button {
                if let old = output { try? FileManager.default.removeItem(at: old) }; output = nil
                busy = true; failed = false
                let names = Array(entries.reversed().compactMap(\.photo).suffix(30))
                let files = names.compactMap { store.photoURL($0) }
                Task {
                    do { output = try await Task.detached(priority: .userInitiated) { try GrowthMovie.render(files) }.value }
                    catch { failed = true }
                    busy = false
                }
            } label: { Label(busy ? L("Creating video…", "Video oluşturuluyor…") : L("Create growth video", "Gelişim videosu oluştur"), systemImage: "film") }.buttonStyle(.bordered).disabled(busy)
            if busy { ProgressView() }
            if let output { ShareLink(item: output) { Label(L("Share video", "Videoyu paylaş"), systemImage: "square.and.arrow.up") } }
            if failed { Text(L("Video could not be created.", "Video oluşturulamadı.")).font(.caption).foregroundStyle(.secondary) }
            Text(L("Up to 30 recent photos, one second per image, no audio.", "En fazla son 30 fotoğraf, fotoğraf başına bir saniye, sessiz.")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
enum GrowthMovie {
    static func render(_ files: [URL]) throws -> URL {
        guard files.count >= 2 else { throw CocoaError(.fileReadUnknown) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Nurturia-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let size = 720
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size, AVVideoHeightKey: size])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: size, kCVPixelBufferHeightKey as String: size])
        guard writer.canAdd(input) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var frames = 0
        do {
            for file in files {
                guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary), let pool = adaptor.pixelBufferPool else { continue }
                var value: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &value) == kCVReturnSuccess, let buffer = value else { throw CocoaError(.fileWriteUnknown) }
                CVPixelBufferLockBaseAddress(buffer, [])
                if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: size, height: size, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                    let cg = image
                    context.setFillColor(UIColor.black.cgColor); context.fill(CGRect(x: 0, y: 0, width: size, height: size))
                    let scale = min(CGFloat(size) / CGFloat(cg.width), CGFloat(size) / CGFloat(cg.height))
                    let w = CGFloat(cg.width) * scale, h = CGFloat(cg.height) * scale
                    context.draw(cg, in: CGRect(x: (CGFloat(size) - w)/2, y: (CGFloat(size) - h)/2, width: w, height: h))
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                for _ in 0..<12 {
                    let deadline = Date().addingTimeInterval(10)
                    while !input.isReadyForMoreMediaData && writer.status == .writing && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
                    guard input.isReadyForMoreMediaData, adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frames), timescale: 12)) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                    frames += 1
                }
            }
            guard frames >= 24 else { throw CocoaError(.fileReadUnknown) }
            writer.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: 12))
            input.markAsFinished()
            let done = DispatchSemaphore(value: 0)
            writer.finishWriting { done.signal() }
            guard done.wait(timeout: .now() + 30) == .success, writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            return url
        } catch { writer.cancelWriting(); try? FileManager.default.removeItem(at: url); throw error }
    }
}
struct LocalBackupControls: View {
    @EnvironmentObject var store: PlantStore
    @AppStorage("automaticLocalBackup") private var enabled = false
    let preview: (GardenBackup) -> Void
    @State private var failed = false
    var body: some View {
        Toggle(L("Daily local snapshot", "Günlük yerel yedek"), isOn: $enabled)
        Text(L("Keeps up to three daily snapshots on this device when the app is active or records change. Does not protect against uninstall or device loss.", "Uygulama açıkken veya kayıtlar değişirken bu cihazda en fazla üç günlük yedek saklar. Silinme veya cihaz kaybına karşı korumaz.")).font(.caption).foregroundStyle(.secondary)
        Button(L("Create snapshot now", "Şimdi yerel yedek al")) { if !store.snapshot(force: true) { failed = true } }
        if let last = store.localSnapshots.first {
            Button(L("Preview latest local backup", "Son yerel yedeği incele")) {
                do { preview(try JSONDecoder().decode(GardenBackup.self, from: Data(contentsOf: last))) } catch { failed = true }
            }
        }
        if failed { Text(L("Local backup unavailable.", "Yerel yedek kullanılamıyor.")).font(.caption).foregroundStyle(.secondary) }
    }
}


struct GardenSearchView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    var body: some View {
        List {
            Section(L("My plants", "Bitkilerim")) {
                ForEach(store.plants.filter { $0.matches(query) }) { p in
                    NavigationLink { PlantDetail(id: p.id) } label: { PlantRow(plant: p) }
                }
            }
            if !query.isEmpty {
                Section(L("Plant library", "Bitki kütüphanesi")) {
                    ForEach(Species.all.filter { [$0.name, $0.scientific, $0.en, $0.tr].contains { $0.localizedCaseInsensitiveContains(query) } }) { species in
                        VStack(alignment: .leading, spacing: 8) { Text(species.name).font(.headline); Text(species.scientific).font(.caption).italic(); SpeciesGuide(species: species) }
                    }
                }
            }
        }.searchable(text: $query, prompt: L("Search plants", "Bitki ara")).navigationTitle(L("Search", "Ara"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Done", "Bitti")) { dismiss() } } }
    }
}
struct QuickPhotoView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var plantID: UUID?
    var body: some View {
        Form {
            Picker(L("My plants", "Bitkilerim"), selection: $plantID) {
                Text(L("Select", "Seç")).tag(UUID?.none)
                ForEach(store.activePlants) { plant in Text(plant.name).tag(Optional(plant.id)) }
            }
            if let plantID {
                NavigationLink { JournalPhotoComposer(plantID: plantID) } label: { Label(L("Add journal photo", "Günlüğe fotoğraf ekle"), systemImage: "photo.badge.plus") }
            }
        }.scrollContentBackground(.hidden).background(gardenBackground).navigationTitle(L("Photo", "Fotoğraf"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } } }
    }
}

struct PlantProfileEditor: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    let plant: Plant
    @State private var favorite: Bool
    @State private var pinned: Bool
    @State private var status: GardenHealth
    @State private var hasPurchase: Bool
    @State private var purchase: Date
    @State private var tags: String
    @State private var paused: Bool
    @State private var notifications: Bool
    @State private var until: Date
    init(plant: Plant) {
        self.plant = plant
        _favorite = State(initialValue: plant.favorite == true); _pinned = State(initialValue: plant.pinned == true)
        _status = State(initialValue: plant.status); _hasPurchase = State(initialValue: plant.purchasedAt != nil)
        _purchase = State(initialValue: plant.purchasedAt ?? Date()); _tags = State(initialValue: (plant.personalTags ?? []).joined(separator: ", "))
        _notifications = State(initialValue: plant.notificationsDisabled != true)
        _paused = State(initialValue: plant.paused()); _until = State(initialValue: plant.pausedUntil.flatMap { $0 > Date() ? $0 : nil } ?? Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date())
    }
    var body: some View {
        Form {
            Section(L("Plant profile", "Bitki profili")) {
                Toggle(L("Favorite", "Favori"), isOn: $favorite)
                Toggle(L("Pin to home", "Ana sayfaya sabitle"), isOn: $pinned)
                Picker(L("Health status", "Sağlık durumu"), selection: $status) {
                    ForEach(GardenHealth.allCases) { value in Text(value.title).tag(value) }
                }
                Text(L("Status is your own observation, not a diagnosis.", "Durum kendi gözlemindir, teşhis değildir.")).font(.caption).foregroundStyle(.secondary)
                Toggle(L("Purchase date", "Satın alma tarihi"), isOn: $hasPurchase)
                if hasPurchase {
                    DatePicker(L("Purchase date", "Satın alma tarihi"), selection: $purchase, in: ...Date(), displayedComponents: .date)
                    Text(L("Time since purchase", "Satın alımdan beri") + " · " + purchase.formatted(.relative(presentation: .named).locale(Locale(identifier: AppLanguage.code)))).font(.caption).foregroundStyle(.secondary)
                }
                TextField(L("Tags", "Etiketler"), text: $tags, axis: .vertical)
                Text(L("Separate tags with commas.", "Etiketleri virgülle ayır.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("Pause reminders", "Bakımı duraklat")) {
                Toggle(L("Plant notifications", "Bitki bildirimleri"), isOn: $notifications)
                Toggle(L("Pause reminders", "Hatırlatmaları duraklat"), isOn: $paused)
                if paused { DatePicker(L("Resume on", "Devam tarihi"), selection: $until, in: (Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date())..., displayedComponents: .date) }
                Text(L("Schedules and history are kept. Overdue checks resume on the selected date.", "Planlar ve geçmiş korunur. Gecikmiş kontroller seçilen tarihte devam eder.")).font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle(L("Plant profile", "Bitki profili"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save", "Kaydet")) {
                        guard var current = store.plant(plant.id) else { return }
                        current.favorite = favorite; current.pinned = pinned; current.healthStatus = status.rawValue
                        current.purchasedAt = hasPurchase ? purchase : nil
                        current.personalTags = Array(Set(tags.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50)) }.filter { !$0.isEmpty })).sorted().prefix(20).map { $0 }
                        current.pausedUntil = paused ? Calendar.current.startOfDay(for: until) : nil
                        current.notificationsDisabled = !notifications
                        if store.save(current) { dismiss() }
                    }
                }
            }
    }
}
struct BulkScheduleView: View {
    @EnvironmentObject var store: PlantStore
    @Environment(\.dismiss) var dismiss
    @State private var selected: Set<UUID> = []
    @State private var interval = 7
    @State private var adaptive = true
    @State private var confirm = false
    var body: some View {
        Form {
            Section(L("Watering schedule", "Sulama planı")) {
                Stepper(L("Check every \(interval) days", "Her \(interval) günde kontrol et"), value: $interval, in: 1...90)
                Toggle(L("Learn from moisture feedback", "Nem geri bildiriminden öğren"), isOn: $adaptive)
                Text(L("Only selected plants' soil-check interval and learning setting change. Other tasks and care history stay.", "Yalnızca seçilen bitkilerin toprak kontrol aralığı ve öğrenme ayarı değişir. Diğer görevler ve bakım geçmişi korunur.")).font(.caption).foregroundStyle(.secondary)
            }
            Section(L("My plants", "Bitkilerim")) {
                Button(L("Select all", "Tümünü seç")) { selected = Set(store.activePlants.map(\.id)) }
                ForEach(store.activePlants) { p in
                    Button { if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) } } label: {
                        HStack { PlantRow(plant: p); Image(systemName: selected.contains(p.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(leaf) }
                    }.buttonStyle(.plain).accessibilityAddTraits(selected.contains(p.id) ? .isSelected : [])
                }
            }
        }.navigationTitle(L("Bulk schedule", "Toplu plan düzenleme"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "İptal")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Save", "Kaydet")) { confirm = true }.disabled(selected.isEmpty) }
            }
            .confirmationDialog(L("Update selected plants?", "Seçili bitkiler güncellensin mi?"), isPresented: $confirm) {
                Button(L("Save", "Kaydet")) { if store.bulkSchedule(selected, interval: interval, adaptive: adaptive) { dismiss() } }
                Button(L("Cancel", "İptal"), role: .cancel) {}
            }
    }
}
struct PlantShareView: View {
    @EnvironmentObject var store: PlantStore
    let plant: Plant
    @State private var url: URL?
    @State private var failed = false
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                shareCard
                if let url { ShareLink(item: url) { Label(L("Share plant card", "Bitki kartını paylaş"), systemImage: "square.and.arrow.up") }.buttonStyle(.borderedProminent) }
                else { Button(L("Create image", "Görsel oluştur")) {
                    let renderer = ImageRenderer(content: shareCard.frame(width: 340))
                    renderer.scale = 2
                    guard let data = renderer.uiImage?.pngData() else { failed = true; return }
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Nurturia-card-\(UUID().uuidString).png")
                    do { try data.write(to: file, options: .atomic); url = file } catch { failed = true }
                }.buttonStyle(.borderedProminent) }
                if failed { Text(L("Image could not be created.", "Görsel oluşturulamadı.")).foregroundStyle(.secondary) }
            }.padding(18)
        }.background(gardenBackground).navigationTitle(L("Share plant card", "Bitki kartını paylaş"))
    }
    private var shareCard: some View {
        VStack(spacing: 14) {
            HStack { BrandMark(size: 32); Text("nurturia").font(.system(.title2, design: .rounded, weight: .bold)); Spacer() }
            if let image = store.image(plant.photo) { Image(uiImage: image).resizable().scaledToFill().frame(height: 220).frame(maxWidth: .infinity).clipped().clipShape(RoundedRectangle(cornerRadius: 24)) }
            else { BrandMark(size: 110).frame(height: 180) }
            Text(plant.name).font(.system(.title, design: .rounded, weight: .bold)).multilineTextAlignment(.center)
            if !plant.species.isEmpty { Text(plant.species).font(.subheadline).italic() }
            if plant.status != .unknown { Label(plant.status.title, systemImage: plant.status.symbol).font(.caption) }
        }.padding(22).foregroundStyle(forest).background(cream, in: RoundedRectangle(cornerRadius: 28))
    }
}


struct GardenCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
struct GardenEmpty: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(leaf.opacity(0.12)).frame(width: 82, height: 82)
                Image(systemName: symbol).font(.system(size: 33, weight: .light)).foregroundStyle(leaf)
            }.accessibilityHidden(true)
            Text(title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(24).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}
struct NurturiaHelp: View {
    var privacy = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                BrandMark(size: 64).frame(maxWidth: .infinity)
                if privacy {
                    faq(L("Your data stays yours", "Verilerin sana ait"), L("No account, tracking, analytics, ads or backend. Plant records, photos and preferences are local. Camera and photo selection are used only when you choose them. Notifications are local. Exports and shares leave the app only when you choose. External links open your browser. Device backups follow system settings.", "Hesap, takip, analiz, reklam veya sunucu yok. Bitki kayıtları, fotoğraflar ve tercihler yerelde saklanır. Kamera ve fotoğraf seçimi yalnızca sen istediğinde kullanılır. Bildirimler yereldir. Yedekler ve paylaşımlar yalnızca sen seçtiğinde uygulama dışına çıkar. Harici bağlantılar tarayıcıyı açar. Cihaz yedekleri sistem ayarlarına bağlıdır."))
                    faq(L("Erase garden", "Bahçeyi sil"), L("Use Settings → Privacy to erase local garden records. External copies must be removed separately.", "Yerel bahçe kayıtlarını silmek için Ayarlar → Gizlilik bölümünü kullan. Harici kopyaları ayrıca silmelisin."))
                    Link(L("Privacy policy", "Gizlilik politikası"), destination: URL(string: "https://github.com/2xytalha/Nurturia/blob/main/PRIVACY.md")!)
                } else {
                    faq(L("When should I water?", "Ne zaman sulamalıyım?"), L("Reminders mean inspect the soil, not water automatically. If moist, postpone. Record watering only after doing it.", "Hatırlatıcı toprağı kontrol etmen içindir, otomatik sulama talimatı değildir. Nemliyse ertele; gerçekten suladıktan sonra kaydet."))
                    faq(L("Why did my schedule change?", "Planım neden değişti?"), L("Adaptive mode learns from moist-soil feedback and actual watering intervals.", "Uyarlanabilir mod gerçek sulama aralıklarından ve nem geri bildiriminden öğrenir."))
                    faq(L("Can I scan a shop QR code?", "Mağaza QR kodunu tarayabilir miyim?"), L("No. Nurturia labels are created inside the app for your saved plants. Open a plant, choose QR plant label, print it and scan it later to open that record. Replay the QR guide in Settings.", "Hayır. Nurturia etiketleri uygulama içinde kayıtlı bitkilerin için oluşturulur. Bitkiyi aç, QR bitki etiketi seçeneğini kullan, yazdır ve daha sonra tarayarak kaydı aç. Rehberi Ayarlar’dan tekrar izleyebilirsin."))
                    faq(L("Why are reminders missing?", "Bildirimler neden gelmiyor?"), L("Check iOS permission, plant notifications, vacation mode and resume dates. Try a test notification in Settings.", "iOS iznini, bitki bildirimlerini, tatil modunu ve devam tarihini kontrol et. Ayarlardan test bildirimi gönder."))
                    faq(L("Is plant health a diagnosis?", "Bitki sağlık durumu teşhis mi?"), L("No. It records your observations. Check species-specific sources for care and pet safety.", "Hayır. Kendi gözlemlerini kaydeder. Bakım ve evcil hayvan güvenliği için türe özel kaynaklara bak."))
                }
            }.padding(18)
        }.background(gardenBackground).navigationTitle(privacy ? L("Privacy policy", "Gizlilik politikası") : L("Help and FAQ", "Yardım ve SSS"))
    }
    private func faq(_ title: String, _ message: String) -> some View {
        GardenCard(tint: leaf) { VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); Text(message).font(.subheadline).foregroundStyle(.secondary) } }
    }
}
struct GardenReportShare: View {
    let data: GardenInsights
    @State private var url: URL?
    @State private var failed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                let renderer = ImageRenderer(content: report.frame(width: 340))
                renderer.scale = 2
                guard let bytes = renderer.uiImage?.pngData() else { failed = true; return }
                if let url { try? FileManager.default.removeItem(at: url) }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("Nurturia-report-\(UUID().uuidString).png")
                do { try bytes.write(to: file, options: .atomic); url = file; failed = false } catch { failed = true }
            } label: { Label(L("Create garden summary", "Bahçe özeti oluştur"), systemImage: "chart.bar.doc.horizontal") }.buttonStyle(.bordered)
            if let url { ShareLink(item: url) { Label(L("Share garden summary", "Bahçe özetini paylaş"), systemImage: "square.and.arrow.up") } }
            if failed { Text(L("Image could not be created.", "Görsel oluşturulamadı.")).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private var report: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Image("NurtureHeart").resizable().renderingMode(.template).scaledToFit().frame(width: 44, height: 44); Text("nurturia").font(.system(.largeTitle, design: .rounded, weight: .bold)) }
            Text(L("Garden statistics", "Bahçe istatistikleri")).font(.title2.bold())
            LabeledContent(L("Active plants", "Aktif bitkiler"), value: "\(data.active)")
            LabeledContent(L("Waterings", "Sulamalar"), value: "\(data.waterings)")
            LabeledContent(L("Recorded water", "Kayıtlı su"), value: CareUnits.volume(data.waterML))
            LabeledContent(L("Journal photos", "Günlük fotoğrafları"), value: "\(data.photos)")
            Text(Date().gardenFormatted(date: .abbreviated, time: .omitted)).font(.caption)
        }.padding(24).foregroundStyle(forest).background(cream)
    }
}


// The UIKit picker accepts generic data as well as JSON, including provider files
// with a generic MIME type. The selected file is copied rather than edited in place.
struct BackupPickerHost: UIViewControllerRepresentable {
    @Binding var requested: Bool
    let onResult: (Result<Data, Error>?, String) -> Void
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .clear
        vc.view.isUserInteractionEnabled = false
        return vc
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard requested, !context.coordinator.presenting else { return }
        let coordinator = context.coordinator
        coordinator.presenting = true
        DispatchQueue.main.async {
            guard coordinator.parent.requested else { coordinator.presenting = false; return }
            guard var presenter = controller.view.window?.rootViewController else {
                coordinator.finish(.failure(CocoaError(.fileReadUnknown)), filename: "")
                return
            }
            while let presented = presenter.presentedViewController { presenter = presented }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .data, .plainText], asCopy: true)
            picker.allowsMultipleSelection = false
            picker.shouldShowFileExtensions = true
            picker.delegate = coordinator
            presenter.present(picker, animated: true)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var parent: BackupPickerHost
        var presenting = false
        init(parent: BackupPickerHost) { self.parent = parent }
        func finish(_ result: Result<Data, Error>?, filename: String) {
            guard presenting else { return }
            presenting = false
            parent.requested = false
            parent.onResult(result, filename)
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { finish(nil, filename: ""); return }
            // Read the provider copy while the delegate has access; don't retain the URL
            // and don't wait for a separate SwiftUI sheet dismissal callback.
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let result = Result<Data, Error> {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                var data = Data()
                while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                    guard data.count + chunk.count <= GardenBackup.maxBytes else { throw BackupError.tooLarge }
                    data.append(chunk)
                }
                return data
            }
            finish(result, filename: url.lastPathComponent)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil, filename: "") }
    }
}

struct NativeGardenTabs: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.never)
        } else { content }
        #else
        content
        #endif
    }
}


private struct GardenWelcomeCard: View {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    var body: some View {
        GardenCard(tint: leaf) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("NURTURIA").font(.caption.weight(.semibold)).tracking(1.8).foregroundStyle(leaf)
                    Text(GardenGreeting.text(index))
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.primary)
                        .id(index)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 8)))
                    Text(L("A little care, a little joy.", "Biraz bakım, biraz mutluluk.")).font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                BrandMark(size: 64)
                    .rotationEffect(.degrees(appeared || reduceMotion ? 0 : -7))
                    .scaleEffect(appeared || reduceMotion ? 1 : 0.92)
            }.padding(.vertical, 6)
        }
        .opacity(appeared || reduceMotion ? 1 : 0.65)
        .animation(reduceMotion ? nil : GardenMotion.soft, value: index)
        .task(id: index) {
            if reduceMotion { appeared = true; return }
            appeared = false
            try? await Task.sleep(for: .milliseconds(25))
            guard !Task.isCancelled else { return }
            withAnimation(GardenMotion.settle) { appeared = true }
        }
    }
}

private struct GardenTabStepKey: EnvironmentKey {
    static let defaultValue: ((Int) -> Void)? = nil
}
private extension EnvironmentValues {
    var gardenTabStep: ((Int) -> Void)? {
        get { self[GardenTabStepKey.self] }
        set { self[GardenTabStepKey.self] = newValue }
    }
}
private struct GardenRootSwipe: ViewModifier {
    var enabled = true
    @AppStorage("gardenSwipeEnabled") private var swipeEnabled = true
    @Environment(\.gardenTabStep) private var step
    func body(content: Content) -> some View {
        content.modifier(GardenPageSwipe(enabled: enabled && swipeEnabled && step != nil) { delta in step?(delta) })
    }
}
// Recognize deliberate horizontal gestures in the inner edge margins only.
// The outermost 20pt are left to iOS back navigation; central carousels,
// graphs, calendar gestures and scrolling keep their normal interactions.
private struct GardenPageSwipe: ViewModifier {
    let enabled: Bool
    let onStep: (Int) -> Void
    @Environment(\.layoutDirection) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @GestureState private var displacement: CGFloat = 0
    private func qualifies(_ value: DragGesture.Value) -> Bool {
        guard enabled, width > 0 else { return false }
        let x = value.startLocation.x
        let innerEdge = (x >= 20 && x <= 48) || (x <= width - 20 && x >= width - 48)
        let horizontal = abs(value.translation.width) > 1.65 * abs(value.translation.height)
        let inward = x < width / 2 ? value.translation.width > 0 : value.translation.width < 0
        return innerEdge && horizontal && inward
    }
    func body(content: Content) -> some View {
        content
            .background { GeometryReader { geometry in
                Color.clear.onAppear { width = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, value in width = value }
            } }
            .offset(x: reduceMotion ? 0 : displacement)
            .animation(reduceMotion ? nil : GardenMotion.settle, value: displacement == 0)
            .simultaneousGesture(DragGesture(minimumDistance: 24)
                .updating($displacement) { value, state, _ in
                    if qualifies(value) { state = min(64, max(-64, value.translation.width * 0.35)) }
                }
                .onEnded { value in
                    guard qualifies(value), abs(value.translation.width) >= 68 else { return }
                    let direction = value.translation.width < 0 ? 1 : -1
                    onStep(layout == .rightToLeft ? -direction : direction)
                }, including: enabled ? .all : .none)
    }
}

private let gardenDragType = UTType(exportedAs: "com.talhaates.nurturia.plant-order")
private struct GardenReorderTarget: ViewModifier {
    let id: UUID
    let enabled: Bool
    let onDropPlant: (UUID) -> Void
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(targeted ? leaf : .clear, lineWidth: 2) }
                .scaleEffect(targeted && !reduceMotion ? 0.97 : 1)
                .animation(reduceMotion ? nil : GardenMotion.settle, value: targeted)
                .onDrag {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    let provider = NSItemProvider()
                    let data = Data(id.uuidString.utf8)
                    provider.registerDataRepresentation(forTypeIdentifier: gardenDragType.identifier, visibility: .ownProcess) { completion in
                        completion(data, nil)
                        return nil
                    }
                    return provider
                }
                .onDrop(of: [gardenDragType], isTargeted: $targeted) { providers in
                    guard let provider = providers.first else { return false }
                    provider.loadDataRepresentation(forTypeIdentifier: gardenDragType.identifier) { data, _ in
                        guard let data, let raw = String(data: data, encoding: .utf8), let source = UUID(uuidString: raw), source != id else { return }
                        Task { @MainActor in onDropPlant(source); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    }
                    return true
                }
        } else { content }
    }
}
