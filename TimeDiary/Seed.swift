import Foundation
import UIKit

enum Seed {
    static func journal(into diary: inout Diary, today: String) {
        let yesterday = Days.shift(today, by: -1)
        let anniversary = Days.lastYear(today)
        let entries: [(String?, String, Int, [(Int, UIColor, String)])] = [
            (today, "seed.journal.today", 4, [(34, .systemTeal, "seedTea"), (40, .systemOrange, "seedLunch")]),
            (yesterday, "seed.journal.yesterday", 3, [(28, .systemBlue, "seedRiver"), (58, .systemMint, "seedPark")]),
            (anniversary, "seed.journal.anniversary", 5, [(52, .systemPink, "seedSunset")])
        ]
        for (day, key, mood, photos) in entries {
            guard let day else { continue }
            diary.setJournal(day, L.t(key))
            diary.setMood(day, mood)
            var log = diary.log(day)
            for (quarter, color, asset) in photos {
                if let jpeg = photo(named: asset) ?? photo(color: color), let name = try? PhotoFiles.save(jpeg) {
                    if log.photos == nil { log.photos = [:] }
                    log.photos?[quarter] = [name]
                }
            }
            diary.days[day] = log
        }
        if let anniversary {
            diary.fill(anniversary, 0..<32, with: "sleep")
            diary.fill(anniversary, 34..<48, with: "work")
            diary.fill(anniversary, 50..<54, with: "meal")
        }
    }

    static func photo(named name: String) -> Data? {
        guard let image = UIImage(named: name) else { return nil }
        return PhotoFiles.jpeg(image)
    }

    static func photo(color: UIColor) -> Data? {
        let size = CGSize(width: 240, height: 160)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        return PhotoFiles.jpeg(image)
    }

    static func year(through today: String) -> Diary {
        var diary = Diary.starter()
        guard let end = Days.date(today) else { return diary }
        let calendar = Calendar.current
        let start = calendar.date(from: DateComponents(year: calendar.component(.year, from: end), month: 1, day: 1)) ?? end
        var cursor = start
        var dayIndex = 0
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        while cursor <= end {
            let key = Days.key(cursor)
            let weekday = calendar.component(.weekday, from: cursor)
            let weekend = weekday == 1 || weekday == 7
            var plan: [(String, Double, Double)]
            let jitter = Double((dayIndex * 7) % 3) * 0.5
            if weekend {
                plan = [("sleep", 0, 8.5 + jitter), ("meal", 8.5 + jitter, 9.5 + jitter), ("chores", 9.5 + jitter, 11.5),
                        ("exercise", 11.5, 13), ("meal", 13, 14), ("social", 14, 18), ("meal", 18, 19),
                        ("leisure", 19, 22.5), ("rest", 22.5, 23.5), ("sleep", 23.5, 24)]
            } else {
                plan = [("sleep", 0, 7), ("meal", 7, 7.5), ("commute", 7.5, 8.5), ("work", 8.5, 12), ("meal", 12, 13),
                        ("work", 13, 17.5), ("commute", 17.5, 18.5), ("meal", 18.5, 19.5),
                        (dayIndex % 3 == 0 ? "exercise" : "study", 19.5, 20.5 + jitter), ("leisure", 20.5 + jitter, 23), ("sleep", 23, 24)]
            }
            for (id, from, to) in plan {
                diary.fill(key, Int(from * 4)..<Int(to * 4), with: id, at: stamp)
            }
            dayIndex += 1
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? end.addingTimeInterval(86_400)
        }
        diary.fill(today, 82..<DayLog.quarters, with: "", at: stamp)
        diary.fill(today, 40..<42, with: "", at: stamp)
        diary.setNote(today, cell: 34, L.t("seed.note"), at: stamp)
        diary.goals = ["exercise": 5, "study": 6]
        diary.recent = ["work", "meal", "exercise", "leisure"]
        return diary
    }
}
