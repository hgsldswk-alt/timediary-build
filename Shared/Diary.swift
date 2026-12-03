import Foundation

final class DiaryResources: NSObject {}

enum L {
    static func t(_ key: String) -> String {
        NSLocalizedString(key, bundle: Bundle(for: DiaryResources.self), comment: "")
    }
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: .current, arguments: args)
    }
}

struct Activity: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var color: String
    var symbol: String
}

struct DayLog: Codable, Equatable {
    static let quarters = 96
    var q: [String] = Array(repeating: "", count: DayLog.quarters)
    var notes: [Int: String] = [:]
    var modified: Date = .distantPast
    var journal: String?
    var mood: Int?
    var photos: [Int: [String]]?
    var photoIDs: [String]?

    var logged: Int { q.reduce(0) { $0 + ($1.isEmpty ? 0 : 1) } }
    var hasContent: Bool { logged > 0 || !notes.isEmpty || journal?.isEmpty == false || mood != nil || photoCount > 0 }
    var photoCount: Int { photos?.values.reduce(0) { $0 + $1.count } ?? 0 }

    func photoNames(in quarters: Range<Int> = 0..<DayLog.quarters) -> [String] {
        guard let photos else { return [] }
        return photos.keys.filter { quarters.contains($0) }.sorted().flatMap { photos[$0] ?? [] }
    }

    func photoCapacity(pro: Bool) -> Int {
        pro ? .max : max(0, Diary.freeDailyPhotos - photoCount)
    }
}

enum Grain: Int, Codable, CaseIterable, Identifiable {
    case quarter = 15, half = 30, hour = 60
    var id: Int { rawValue }
    var span: Int { rawValue / 15 }
    var cells: Int { DayLog.quarters / span }
}

struct ReminderPlan: Codable, Equatable {
    var everyHours = 0
    var quietStart = 23
    var quietEnd = 7
    var evening = true
}

struct Diary: Codable, Equatable {
    static let version = 1
    var activities: [Activity] = []
    var days: [String: DayLog] = [:]
    var goals: [String: Double] = [:]
    var grain: Grain = .half
    var reminders = ReminderPlan()
    var cloud = true
    var recent: [String] = []
    var samples: Set<String> = []
    var milestones: Set<Int> = []
    var reviewed: Set<String> = []
    var settingsModified: Date = .distantPast
    var proCache = false


    static let palette = [
        "#9DB59A", "#F07F68", "#E3B850", "#3E9C9A", "#C4664E", "#7DBDEB", "#9C9A3C", "#C9707E",
        "#B9774A", "#8FA3B8", "#5F8B6E", "#E58F5A", "#D9A441", "#2F7F86", "#A8584A", "#5DA0D0",
        "#7E8B3A", "#B35C74", "#8C6A4F", "#6F7FA0", "#C7A27C", "#4E6E58", "#D67A8C", "#3D3530"
    ]
    static let symbols = [
        "moon.zzz.fill", "briefcase.fill", "book.fill", "tram.fill", "fork.knife", "figure.run",
        "house.fill", "gamecontroller.fill", "person.2.fill", "cup.and.saucer.fill", "laptopcomputer",
        "music.note", "paintbrush.fill", "cart.fill", "heart.fill", "leaf.fill", "car.fill", "phone.fill",
        "tv.fill", "graduationcap.fill", "stroller.fill", "pawprint.fill", "dumbbell.fill", "star.fill"
    ]
    static let unloggedColor = "#9C8E7E"
    static let defaultKeys = ["sleep", "work", "study", "commute", "meal", "exercise", "chores", "leisure", "social", "rest"]

    static func starter() -> Diary {
        var diary = Diary()
        diary.activities = defaultKeys.enumerated().map { index, key in
            Activity(id: key, name: L.t("cat." + key), color: palette[index], symbol: symbols[index])
        }
        diary.recent = ["sleep", "work", "meal", "leisure"]
        return diary
    }

    func activity(_ id: String) -> Activity? { activities.first { $0.id == id } }


    func log(_ day: String) -> DayLog { days[day] ?? DayLog() }

    @discardableResult
    mutating func fill(_ day: String, _ range: Range<Int>, with id: String, onlyEmpty: Bool = false, at now: Date = .now) -> Int {
        var log = log(day)
        var changed = 0
        for index in range.clamped(to: 0..<DayLog.quarters) where log.q[index] != id {
            if onlyEmpty && !log.q[index].isEmpty { continue }
            log.q[index] = id
            changed += 1
        }
        guard changed > 0 else { return 0 }
        log.modified = now
        days[day] = log
        if !id.isEmpty { touch(id) }
        return changed
    }

    mutating func setNote(_ day: String, cell start: Int, _ text: String, at now: Date = .now) {
        var log = log(day)
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        if trimmed.isEmpty { log.notes.removeValue(forKey: start) } else { log.notes[start] = trimmed }
        log.modified = now
        days[day] = log
    }

    mutating func setJournal(_ day: String, _ text: String, at now: Date = .now) {
        var log = log(day)
        let value = String(text.prefix(Self.journalLimit))
        let journal: String? = value.isEmpty ? nil : value
        guard log.journal != journal else { return }
        log.journal = journal
        log.modified = now
        days[day] = log
    }

    mutating func setMood(_ day: String, _ mood: Int?, at now: Date = .now) {
        var log = log(day)
        guard mood.map({ (1...5).contains($0) }) ?? true, log.mood != mood else { return }
        log.mood = mood
        log.modified = now
        days[day] = log
    }

    mutating func touch(_ id: String) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        recent = Array(recent.prefix(8))
    }

    @discardableResult
    mutating func copyDay(_ from: String, to day: String, at now: Date = .now) -> Int {
        let source = log(from)
        var log = log(day)
        var changed = 0
        for index in 0..<DayLog.quarters where log.q[index].isEmpty && !source.q[index].isEmpty {
            log.q[index] = source.q[index]
            changed += 1
        }
        guard changed > 0 else { return 0 }
        log.modified = now
        days[day] = log
        return changed
    }

    @discardableResult
    mutating func logRecent(_ id: String, hours: Int, now: Date, calendar: Calendar = .current) -> Int {
        let end = Days.quarter(of: now, calendar: calendar)
        let start = max(0, end - hours * 4)
        let day = Days.key(now, calendar: calendar)
        if end == 0, hours > 0 {
            let yesterday = Days.key(calendar.date(byAdding: .day, value: -1, to: now)!, calendar: calendar)
            return fill(yesterday, (DayLog.quarters - hours * 4)..<DayLog.quarters, with: id, onlyEmpty: true, at: now)
        }
        return fill(day, start..<end, with: id, onlyEmpty: true, at: now)
    }

    mutating func removeActivity(_ id: String, at now: Date = .now) {
        activities.removeAll { $0.id == id }
        goals.removeValue(forKey: id)
        recent.removeAll { $0 == id }
        for (key, var log) in days where log.q.contains(id) {
            log.q = log.q.map { $0 == id ? "" : $0 }
            log.modified = now
            days[key] = log
        }
        settingsModified = now
    }


    func totals(_ keys: [String]) -> [String: Int] {
        var result: [String: Int] = [:]
        for key in keys { for id in log(key).q where !id.isEmpty { result[id, default: 0] += 1 } }
        return result
    }

    func loggedQuarters(_ keys: [String]) -> Int { keys.reduce(0) { $0 + log($1).logged } }

    static let streakQuarters = 16

    func streak(through day: String) -> Int {
        var count = 0
        var key = day
        if log(key).logged < Self.streakQuarters, let previous = Days.shift(key, by: -1) { key = previous }
        while log(key).logged >= Self.streakQuarters {
            count += 1
            guard let previous = Days.shift(key, by: -1) else { break }
            key = previous
        }
        return count
    }

    func sleepTimes(_ day: String, sleepID: String = "sleep") -> (bed: Double?, wake: Double?) {
        let q = log(day).q
        var wake: Double?
        if q[0] == sleepID, let end = q.firstIndex(where: { $0 != sleepID }) { wake = Double(end) / 4 }
        var bed: Double?
        if q[DayLog.quarters - 1] == sleepID, let last = q.lastIndex(where: { $0 != sleepID }) { bed = Double(last + 1) / 4 }
        return (bed, wake)
    }


    static let freeActivities = 10
    static let freeStatsDays = 7
    static let freeDailyPhotos = 3
    static let journalLimit = 2000


    var cloudSnapshot: Diary {
        var copy = self
        copy.days = days.compactMapValues { day in
            var log = day
            log.photos = nil
            log.photoIDs = nil
            return log.modified != .distantPast || log.hasContent ? log : nil
        }
        return copy
    }

    func mergingCloud(_ cloud: Diary) -> Diary {
        var result = cloudSnapshot.merged(with: cloud.cloudSnapshot)
        for (key, local) in days where local.photos != nil || local.photoIDs != nil {
            var day = result.log(key)
            day.photos = local.photos
            day.photoIDs = local.photoIDs
            result.days[key] = day
        }
        return result
    }

    func merged(with other: Diary) -> Diary {
        var result = settingsModified >= other.settingsModified ? self : other
        let older = settingsModified >= other.settingsModified ? other : self
        for activity in older.activities where !result.activities.contains(where: { $0.id == activity.id }) {
            let used = (self.days.values.contains { $0.q.contains(activity.id) }) || (other.days.values.contains { $0.q.contains(activity.id) })
            if used { result.activities.append(activity) }
        }
        var days = self.days
        for (key, log) in other.days where log.modified > (days[key]?.modified ?? .distantPast) { days[key] = log }
        result.days = days
        result.samples = samples.union(other.samples)
        result.milestones = milestones.union(other.milestones)
        result.reviewed = reviewed.union(other.reviewed)
        result.proCache = proCache
        return result
    }
}

enum Days {
    private static var cache: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    static func formatter(_ calendar: Calendar) -> DateFormatter {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[calendar.timeZone.identifier] { return cached }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        cache[calendar.timeZone.identifier] = formatter
        return formatter
    }

    static func key(_ date: Date, calendar: Calendar = .current) -> String { formatter(calendar).string(from: date) }
    static func date(_ key: String, calendar: Calendar = .current) -> Date? { formatter(calendar).date(from: key) }

    static func shift(_ key: String, by days: Int, calendar: Calendar = .current) -> String? {
        guard let date = date(key, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        return Self.key(moved, calendar: calendar)
    }

    static func range(ending key: String, count: Int, calendar: Calendar = .current) -> [String] {
        (0..<count).reversed().compactMap { shift(key, by: -$0, calendar: calendar) }
    }

    static func quarter(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 4 + (parts.minute ?? 0) / 15
    }

    static func photoQuarter(of date: Date, grain: Grain, calendar: Calendar = .current) -> Int {
        quarter(of: date, calendar: calendar) / grain.span * grain.span
    }

    static func lastYear(_ key: String, calendar: Calendar = .current) -> String? {
        guard let day = date(key, calendar: calendar) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: day)
        guard let year = parts.year, let month = parts.month, let dayOfMonth = parts.day,
              let first = gregorian.date(from: DateComponents(year: year - 1, month: month, day: 1)),
              let lastDay = gregorian.range(of: .day, in: .month, for: first)?.last,
              let previous = gregorian.date(byAdding: .day, value: min(dayOfMonth, lastDay) - 1, to: first) else { return nil }
        return Self.key(previous, calendar: calendar)
    }

    static func clock(_ quarter: Int) -> String {
        let minutes = quarter * 15
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}


enum DiaryFile {
    static let group = "group.com.hgsldswk.timediary"
    static let widgetKind = "TimeDiaryToday"

    static func url(testing: Bool) -> URL {
        let name = testing ? "diary-uitest.json" : "diary.json"
        if !testing, let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return shared.appendingPathComponent(name)
        }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent(name)
    }

    static func load(testing: Bool = false) -> Diary? {
        guard let data = try? Data(contentsOf: url(testing: testing)) else { return nil }
        return try? JSONDecoder().decode(Diary.self, from: data)
    }

    static func save(_ diary: Diary, testing: Bool = false) throws {
        let data = try JSONEncoder().encode(diary)
        try data.write(to: url(testing: testing), options: .atomic)
    }
}
