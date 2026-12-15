import Foundation
@main struct CoreTests {
    static func main() throws {
        let greetingLanguages = Set(AppLanguage.choices.filter { $0 != "system" })
        precondition(Set(GardenGreeting.phrases.keys) == greetingLanguages)
        for (language, phrases) in GardenGreeting.phrases {
            precondition(phrases.count == 36 && Set(phrases).count == 36)
            precondition(phrases.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            precondition(GardenGreeting.text(0, language: language) == phrases[0])
        }
        let suiteName = "NurturiaGreetingTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cycle = (0..<36).map { _ in GardenGreeting.next(defaults: defaults) }
        precondition(Set(cycle).count == 36)
        precondition(GardenGreeting.next(defaults: defaults) != cycle.last)
        let date = Date(timeIntervalSince1970: 1_797_331_200)
        precondition(date.gardenFormatted(date: .long, time: .omitted, language: "tr") != date.gardenFormatted(date: .long, time: .omitted, language: "en"))
        precondition(date.gardenFormatted(date: .long, time: .omitted, language: "ja") != date.gardenFormatted(date: .long, time: .omitted, language: "ar"))
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        func day(_ d: Int) -> Date { calendar.date(byAdding: .day, value: d, to: first)! }
        var p = Plant(name: "Test")
        p.water(on: day(0), calendar: calendar)
        precondition(p.isDue(on: day(7), calendar: calendar) && !p.isDue(on: day(6), calendar: calendar))
        p.postpone(days: 4, moist: true, on: day(7), calendar: calendar)
        precondition(!p.isDue(on: day(10), calendar: calendar) && p.isDue(on: day(11), calendar: calendar))
        p.water(on: day(11), calendar: calendar)
        precondition(p.interval == 9 && p.observedIntervals == [11] && !p.pendingMoisture)
        p.postpone(days: 1, moist: false, on: day(20), calendar: calendar)
        p.water(on: day(21), calendar: calendar)
        precondition(p.interval == 9 && p.observedIntervals == [11])
        p.changeSchedule(interval: 5, adaptive: false, calendar: calendar)
        p.postpone(days: 4, moist: true, on: day(26), calendar: calendar)
        p.water(on: day(30), calendar: calendar)
        precondition(p.interval == 5 && p.observedIntervals.isEmpty)
        precondition(p.isDue(on: day(35), calendar: calendar))
        p.events.append(CareEvent(date: day(31), kind: .repotting))
        p.events.append(CareEvent(date: day(32), kind: .cleaning))
        p.events.append(CareEvent(date: day(33), kind: .rotating))
        precondition(Set(Species.all.map(\.id)).count == Species.all.count && Species.all.count == 172)
        let old = try JSONDecoder().decode(Plant.self, from: JSONEncoder().encode(p))
        precondition(old.carePlans == nil && old.seasonalMode == nil)
        p.carePlans = [CarePlan(kind: .fertilizing, interval: 30, next: day(35))]
        precondition(p.carePlans![0].isDue(on: day(35), calendar: calendar))
        p.deferCare(.fertilizing, days: 7, on: day(35), calendar: calendar)
        precondition(p.carePlans![0].isDue(on: day(42), calendar: calendar) && !p.carePlans![0].isDue(on: day(41), calendar: calendar))
        p.recordCare(.fertilizing, on: day(42), calendar: calendar)
        precondition(p.carePlans![0].isDue(on: day(72), calendar: calendar) && !p.carePlans![0].isDue(on: day(71), calendar: calendar))
        let winter = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        p.seasonalMode = "north"
        precondition(p.effectiveInterval(on: winter, calendar: calendar) == 7)
        p.seasonalMode = "south"
        precondition(p.effectiveInterval(on: winter, calendar: calendar) == 5)
        p.recordCare(.measurement, on: day(43), note: "24.5", calendar: calendar)
        let decoded = try JSONDecoder().decode(Plant.self, from: JSONEncoder().encode(p))
        precondition(decoded == p)
        let original = p
        let photo = UUID().uuidString + ".jpg"
        p.photo = photo
        let backup = GardenBackup(plants: [p], photos: [photo: Data([1,2,3])])
        try backup.validate()
        let decodedBackup = try JSONDecoder().decode(GardenBackup.self, from: JSONEncoder().encode(backup))
        try decodedBackup.validate()
        precondition(decodedBackup.plants == [p] && decodedBackup.photos == backup.photos)
        precondition(backup.newPlants(excluding: [original]).isEmpty && backup.newPlants(excluding: []).count == 1)
        let newName = UUID().uuidString + ".jpg"
        precondition(GardenBackup.remap(p, names: [photo: newName]).photo == newName)
        var bad = backup
        bad.photos = ["../plants.json": Data([1])]
        do { try bad.validate(); fatalError("invalid backup accepted") } catch BackupError.invalidData {}
        var duplicate = backup; duplicate.plants.append(p)
        do { try duplicate.validate(); fatalError("duplicate plant accepted") } catch BackupError.invalidData {}
        precondition(Vacation.active(until: day(50), now: day(45), calendar: calendar))
        precondition(!Vacation.active(until: day(50), now: day(50), calendar: calendar))
        precondition(Vacation.notificationDay(day(46), earliest: day(45), until: day(50), calendar: calendar) == calendar.startOfDay(for: day(50)))
        precondition(Vacation.notificationDay(day(55), earliest: day(45), until: day(50), calendar: calendar) == calendar.startOfDay(for: day(55)))
        precondition(Vacation.handoff(plants: [p], through: day(100), now: day(45), calendar: calendar).contains(p.name))
        var archived = p
        archived.archivedAt = day(45)
        precondition(!archived.isActive && !archived.isDue(on: day(100), calendar: calendar))
        archived.activate(on: day(50))
        precondition(archived.isActive && archived.isDue(on: day(50), calendar: calendar))
        var wish = Plant(name: "Wish")
        wish.wished = true
        precondition(!wish.isActive)
        wish.activate(on: day(50))
        precondition(wish.isActive)
        var metered = Plant(name: "Metered")
        metered.water(on: day(0), calendar: calendar, milliliters: 120)
        metered.water(on: day(7), calendar: calendar)
        metered.water(on: day(14), calendar: calendar, milliliters: 80)
        precondition(metered.measuredWaterTotal == 200)
        let stats = GardenStatistics(plants: [metered], days: 30, now: day(14), calendar: calendar)
        precondition(stats.waterings == 3 && stats.measuredCount == 2)
        precondition(abs(stats.liters - 0.2) < 0.00001)
        precondition(stats.days.count == 30 && stats.days.reduce(0) { $0 + $1.total } == 3)
        let week = GardenStatistics(plants: [metered], days: 7, now: day(14), calendar: calendar)
        precondition(week.waterings == 1 && week.measuredCount == 1)
        precondition(PlantLabel.parse(PlantLabel.payload(metered.id)) == metered.id)
        precondition(PlantLabel.parse("https://example.com") == nil)
        precondition(PlantLabel.parse("https://shop.example/qr/" + metered.id.uuidString) == nil)
        precondition(PlantLabel.parse("plantcare://plant/not-a-uuid") == nil)
        precondition(PlantLabel.parse("plantcare://plant/" + metered.id.uuidString + "?x=1") == nil)
        precondition(PlantLabel.parse(PlantLabel.payload(metered.id) + "/extra") == nil)
        precondition(QuickCare.eligible(metered, expected: metered.nextCheck, now: day(30), calendar: calendar))
        precondition(!QuickCare.eligible(metered, expected: day(1), now: day(30), calendar: calendar))
        precondition(!QuickCare.eligible(metered, expected: metered.nextCheck, now: day(0), calendar: calendar))
        var testQuick = metered; testQuick.demo = true
        precondition(!QuickCare.eligible(testQuick, expected: testQuick.nextCheck, now: day(30), calendar: calendar))
        precondition(PlantSymptom.allCases.count == 7)
        precondition(Species.all.count >= 150)
        precondition(Set(Species.all.map(\.id)).count == Species.all.count)
        precondition(Set(Species.all.map(\.scientific)).count == Species.all.count)
        precondition(AppLanguage.choices.count == 13)
        precondition(AppLanguage.text("Today", "Bugün", language: "ar") == "اليوم")
        precondition(abs(CareUnits.toML(1, american: true) - 29.5735295625) < 0.00001)
        var correction = metered
        let latest = correction.events.last!
        correction.correctEvent(latest, remove: true, calendar: calendar)
        precondition(correction.lastWatered == day(7))
        let task = CustomCareTask(title: "Inspect", interval: 5, next: day(14))
        correction.customTasks = [task]
        correction.completeCustom(task.id, on: day(14), note: "Checked", calendar: calendar)
        precondition(correction.events.last?.customTitle == "Inspect")
        precondition(correction.customTasks?.first?.next == calendar.startOfDay(for: day(19)))
        var profile = metered
        profile.favorite = true; profile.pinned = true; profile.personalTags = ["Kitchen"]
        profile.healthStatus = "watching"; profile.pausedUntil = day(40)
        precondition(profile.matches("kitchen") && profile.status == .watching)
        precondition(!profile.isDue(on: day(30), calendar: calendar))
        precondition(!QuickCare.eligible(profile, expected: profile.nextCheck, now: day(30), calendar: calendar))
        precondition(profile.isDue(on: day(40), calendar: calendar))
        precondition(profile.scheduled(profile.nextCheck, calendar: calendar) == calendar.startOfDay(for: day(40)))
        let profileRoundTrip = try JSONDecoder().decode(Plant.self, from: JSONEncoder().encode(profile))
        precondition(profileRoundTrip == profile && old.favorite == nil)
        let insights = GardenInsights(plants: [metered], period: 0, now: day(14), calendar: calendar)
        precondition(insights.waterings == 3 && insights.measured == 2 && insights.waterML == 200)
        precondition(insights.buckets.reduce(0) { $0 + $1.count } == 3)
        precondition(GardenInsights(plants: [metered], period: 7, now: day(14), calendar: calendar).waterings == 1)
        profile.notificationsDisabled = true
        precondition(!profile.sendsReminders && !QuickCare.eligible(profile, expected: profile.nextCheck, now: day(50), calendar: calendar))
        precondition(GardenHistoryFilter.events(metered.events, kind: .watering, period: 7, now: day(14), calendar: calendar).count == 1)
        precondition(GardenHistoryFilter.events(metered.events, kind: .photo, period: 0, now: day(14), calendar: calendar).isEmpty)
        var synthetic = p; synthetic.id = UUID(); synthetic.demo = true
        let mixed = GardenBackup(plants: [p,synthetic], photos: [photo: Data([1,2,3])])
        let filtered = mixed.removingDemoRecords()
        try filtered.validate()
        precondition(filtered.plants == [p] && filtered.photos == mixed.photos)
        precondition(GardenExport.field("=1+1") == "\"'=1+1\"")
        precondition(GardenExport.field("a,\"b") == "\"a,\"\"b\"")
        precondition(GardenExport.csv([metered]).contains("water_ml"))
        precondition(Species.all.allSatisfy { !$0.refinedSoil.isEmpty && !$0.refinedTemperature.isEmpty && !$0.sourceURL.isEmpty })
        for language in AppLanguage.choices.dropFirst().filter({ $0 != "en" && $0 != "tr" }) {
            precondition(AppLanguage.text("Test notification", "Test bildirimi", language: language) != "Test notification")
        }
        for language in AppLanguage.choices.dropFirst().filter({ $0 != "en" && $0 != "tr" }) {
            precondition(Species.all.allSatisfy { !$0.localizedName(language: language).isEmpty })
            precondition(AppLanguage.experienceTranslations.values.allSatisfy { !($0[language] ?? "").isEmpty })
        }
        let many = (0..<1000).map { i -> Plant in var plant = metered; plant.id = UUID(); plant.name = "Plant \(i)"; return plant }
        precondition(GardenInsights(plants: many, period: 0, now: day(14), calendar: calendar).waterings == 3000)
        precondition(GardenExport.csv(many).components(separatedBy: "\r\n").count == 3001)
        let portable = try JSONEncoder().encode(mixed)
        let imported = try GardenBackup.decodePortable(portable)
        precondition(imported.plants == mixed.plants && imported.photos == mixed.photos)
        let withBOM = Data([0xEF,0xBB,0xBF]) + portable
        let bom = try GardenBackup.decodePortable(withBOM)
        precondition(bom.plants == mixed.plants)
        do { _ = try GardenBackup.decodePortable(Data("not a backup".utf8)); fatalError("invalid data accepted") } catch is DecodingError {}
        let oldPlant = Plant(name: "Unrelated")
        var savedPlant = metered
        savedPlant.name = "Saved name"
        let recovery = GardenBackup(plants: [savedPlant], photos: [:])
        let emptyPlan = GardenRestorePlan(backup: recovery, existing: [])
        precondition(emptyPlan.newCount == 1 && emptyPlan.incoming == [savedPlant] && emptyPlan.retained.isEmpty)
        let mergePlan = GardenRestorePlan(backup: recovery, existing: [metered, oldPlant])
        precondition(mergePlan.matchingCount == 1 && mergePlan.incoming.isEmpty && mergePlan.retained.count == 2)
        let updatePlan = GardenRestorePlan(backup: recovery, existing: [metered, oldPlant], updateExisting: true)
        precondition(updatePlan.incoming == [savedPlant] && updatePlan.retained == [oldPlant])
        let replacePlan = GardenRestorePlan(backup: recovery, existing: [metered, oldPlant], replace: true)
        precondition(replacePlan.incoming == [savedPlant] && replacePlan.retained.isEmpty)
        precondition(GardenRestorePlan(backup: mixed, existing: []).incoming == [p])
        print("PASS: restore plans, empty garden, same-ID recovery, non-destructive merge, replace, portable backup and existing core tests")
    }
}
