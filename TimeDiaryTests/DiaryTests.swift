import XCTest
@testable import TimeDiary

final class DiaryTests: XCTestCase {
    private let day = "2026-11-20"
    private let stamp = Date(timeIntervalSince1970: 1_800_000_000)

    func testStarterHasTenActivitiesWithDistinctColors() {
        let diary = Diary.starter()
        XCTAssertEqual(diary.activities.count, Diary.freeActivities)
        XCTAssertEqual(Set(diary.activities.map(\.color)).count, 10)
        XCTAssertEqual(Diary.palette.count, 24)
        XCTAssertEqual(Set(Diary.palette).count, 24)
    }

    func testFillOnlyEmptyNeverOverwrites() {
        var diary = Diary.starter()
        XCTAssertEqual(diary.fill(day, 0..<28, with: "sleep", at: stamp), 28)
        XCTAssertEqual(diary.fill(day, 20..<40, with: "work", onlyEmpty: true, at: stamp), 12)
        XCTAssertEqual(diary.log(day).q[27], "sleep")
        XCTAssertEqual(diary.log(day).q[28], "work")
        XCTAssertEqual(diary.log(day).logged, 40)
        XCTAssertEqual(diary.recent.first, "work")
    }

    func testHalfAndHalfCellKeepsTwoActivities() {
        var diary = Diary.starter()
        diary.fill(day, 40..<42, with: "meal", at: stamp)
        diary.fill(day, 41..<42, with: "rest", at: stamp)
        XCTAssertEqual(Array(diary.log(day).q[40..<42]), ["meal", "rest"])
        XCTAssertEqual(diary.totals([day]), ["meal": 1, "rest": 1])
    }

    func testCopyYesterdayFillsOnlyBlanks() {
        var diary = Diary.starter()
        diary.fill("2026-11-19", 0..<96, with: "work", at: stamp)
        diary.fill(day, 0..<10, with: "sleep", at: stamp)
        XCTAssertEqual(diary.copyDay("2026-11-19", to: day, at: stamp), 86)
        XCTAssertEqual(diary.log(day).q[0], "sleep")
        XCTAssertEqual(diary.log(day).q[10], "work")
        XCTAssertEqual(diary.copyDay("2026-11-19", to: day, at: stamp), 0)
    }

    func testLogRecentFillsLastHoursWithoutOverwriting() {
        var diary = Diary.starter()
        let calendar = Calendar(identifier: .gregorian)
        var parts = DateComponents(year: 2026, month: 11, day: 20, hour: 15, minute: 10)
        parts.timeZone = calendar.timeZone
        let now = calendar.date(from: parts)!
        let key = Days.key(now, calendar: calendar)
        diary.fill(key, 56..<58, with: "meal", at: stamp)
        XCTAssertEqual(diary.logRecent("work", hours: 1, now: now, calendar: calendar), 2)
        XCTAssertEqual(Array(diary.log(key).q[56..<60]), ["meal", "meal", "work", "work"])
    }

    func testStreakNeedsFourHoursADay() {
        var diary = Diary.starter()
        for key in ["2026-11-17", "2026-11-18", "2026-11-19"] { diary.fill(key, 0..<Diary.streakQuarters, with: "sleep", at: stamp) }
        diary.fill("2026-11-16", 0..<(Diary.streakQuarters - 1), with: "sleep", at: stamp)
        XCTAssertEqual(diary.streak(through: day), 3, "today not yet logged still counts yesterday's streak")
        diary.fill(day, 0..<Diary.streakQuarters, with: "sleep", at: stamp)
        XCTAssertEqual(diary.streak(through: day), 4)
    }

    func testSleepTimes() {
        var diary = Diary.starter()
        diary.fill(day, 0..<29, with: "sleep", at: stamp)        // until 7:15
        diary.fill(day, 29..<92, with: "work", at: stamp)
        diary.fill(day, 92..<96, with: "sleep", at: stamp)       // from 23:00
        let times = diary.sleepTimes(day)
        XCTAssertEqual(times.wake, 7.25)
        XCTAssertEqual(times.bed, 23)
        XCTAssertNil(diary.sleepTimes("2026-01-01").wake)
    }

    func testRemoveActivityClearsItsBlocksAndGoal() {
        var diary = Diary.starter()
        diary.fill(day, 0..<8, with: "study", at: stamp)
        diary.goals["study"] = 5
        diary.removeActivity("study", at: stamp)
        XCTAssertNil(diary.activity("study"))
        XCTAssertNil(diary.goals["study"])
        XCTAssertEqual(diary.log(day).logged, 0)
    }

    func testCSVRoundTripMergesRunsAndKeepsNotes() {
        var diary = Diary.starter()
        diary.fill(day, 0..<28, with: "sleep", at: stamp)
        diary.fill(day, 34..<48, with: "work", at: stamp)
        diary.setNote(day, cell: 34, "Planning, \"Q4\"", at: stamp)
        let csv = CSV.export(diary)
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines.first, Substring(CSV.header))
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[2].hasSuffix("\"Planning, \"\"Q4\"\"\""))

        var fresh = Diary.starter()
        let result = CSV.importText(csv, into: &fresh, at: stamp)
        XCTAssertEqual(result, CSV.Result(rows: 2, created: 0, skipped: 0))
        XCTAssertEqual(fresh.log(day).q, diary.log(day).q)
        XCTAssertEqual(fresh.log(day).notes[34], "Planning, \"Q4\"")
    }

    func testCSVImportCreatesUnknownActivitiesAndSkipsBadRows() {
        var diary = Diary.starter()
        let text = "date,start,end,activity,note\n2026-11-20,9:00,10:30,Piano,\nnot-a-date,1:00,2:00,Work,\n2026-11-20,11:00,10:00,Work,\n2026-11-20,22:00,24:00,Sleep,"
        let result = CSV.importText(text, into: &diary, at: stamp)
        XCTAssertEqual(result.rows, 2)
        XCTAssertEqual(result.created, 1)
        XCTAssertEqual(result.skipped, 2)
        let piano = diary.activities.first { $0.name == "Piano" }
        XCTAssertNotNil(piano)
        XCTAssertEqual(diary.log(day).q[36], piano?.id)
        XCTAssertEqual(diary.log(day).q[95], "sleep")
    }

    func testShareCodeRoundTripAndMergeRespectsFreeLimit() throws {
        let mine = Diary.starter().activities
        let original = Array(mine.prefix(3)) + [Activity(id: "private-id", name: "Piano", color: "#5DA0D0", symbol: "music.note")]
        let code = try XCTUnwrap(ShareCode.make(original))
        XCTAssertTrue(code.hasPrefix("TD1:"))
        let read = try XCTUnwrap(ShareCode.read("Try this: " + code + " thanks"))
        XCTAssertEqual(read.map(\.name), original.map(\.name))
        XCTAssertEqual(read.map(\.color), original.map(\.color))
        XCTAssertEqual(read.map(\.symbol), original.map(\.symbol))
        XCTAssertTrue(Set(read.map(\.id)).isDisjoint(with: original.map(\.id)))
        var diary = Diary.starter()
        XCTAssertEqual(ShareCode.merge(read, into: &diary, limit: Diary.freeActivities, at: stamp), 0)
        XCTAssertEqual(ShareCode.merge(read, into: &diary, limit: ShareCode.maxActivities, at: stamp), 1)
    }

    func testShareCodeRejectsBadOrPrivateFields() {
        XCTAssertNil(ShareCode.read("TD1:@@@"))
        XCTAssertNil(ShareCode.read("hello"))
        XCTAssertNil(ShareCode.read("TD1:" + String(repeating: "A", count: 110_000)))
        func code(_ json: String) -> String {
            ShareCode.prefix + Data(json.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        XCTAssertNil(ShareCode.read(code(##"[{"n":"Piano","c":"#5DA0D0","s":"music.note","notes":"Private"}]"##)))
        XCTAssertNil(ShareCode.read(code(##"[{"n":"Piano","c":"#ZZZZZZ","s":"music.note"}]"##)))
        XCTAssertNil(ShareCode.read(code(##"[{"n":"Piano","c":"#5DA0D0","s":"unknown"}]"##)))
        XCTAssertNil(ShareCode.read(code("[]")))
    }

    func testShareCodeSupportsTheFullImportLimit() throws {
        let activities = (1...ShareCode.maxActivities).map {
            Activity(id: "id-\($0)", name: "Category \($0)", color: "#5DA0D0", symbol: "music.note")
        }
        let code = try XCTUnwrap(ShareCode.make(activities))
        XCTAssertEqual(ShareCode.read(code)?.count, activities.count)
        XCTAssertNil(ShareCode.make(activities + activities.prefix(1)))
    }

    func testCloudMergeKeepsNewestDayAndUnionsSamples() {
        var phone = Diary.starter()
        var cloud = Diary.starter()
        phone.fill(day, 0..<4, with: "sleep", at: stamp)
        cloud.fill(day, 0..<4, with: "work", at: stamp.addingTimeInterval(60))
        cloud.fill("2026-11-19", 0..<4, with: "rest", at: stamp)
        phone.samples = ["csv"]
        cloud.samples = ["yearShare"]
        let merged = phone.merged(with: cloud)
        XCTAssertEqual(merged.log(day).q[0], "work")
        XCTAssertEqual(merged.log("2026-11-19").q[0], "rest")
        XCTAssertEqual(merged.samples, ["csv", "yearShare"])
    }

    func testQuietHoursWrapMidnight() {
        let plan = ReminderPlan(everyHours: 1, quietStart: 23, quietEnd: 7, evening: true)
        XCTAssertTrue(Reminders.quiet(23, plan))
        XCTAssertTrue(Reminders.quiet(3, plan))
        XCTAssertFalse(Reminders.quiet(7, plan))
        XCTAssertFalse(Reminders.quiet(12, plan))
    }

    func testGrainCellsAndClock() {
        XCTAssertEqual(Grain.half.cells, 48)
        XCTAssertEqual(Grain.quarter.cells, 96)
        XCTAssertEqual(Grain.hour.cells, 24)
        XCTAssertEqual(Days.clock(34), "8:30")
        XCTAssertEqual(CSV.quarter("24:00"), 96)
        XCTAssertNil(CSV.quarter("24:30"))
    }

    func testSeedYearHasDataForEveryDayAndBlankEvening() {
        let diary = Seed.year(through: day)
        XCTAssertGreaterThan(diary.days.count, 300)
        XCTAssertEqual(diary.log(day).q[90], "")
        XCTAssertGreaterThan(diary.streak(through: day), 30)
    }

    func testEncodingRoundTrip() throws {
        let diary = Seed.year(through: day)
        let data = try JSONEncoder().encode(diary)
        XCTAssertEqual(try JSONDecoder().decode(Diary.self, from: data), diary)
        XCTAssertLessThan(data.count, 2_000_000)
    }

    func testOldDayJSONWithoutJournalFieldsDecodes() throws {
        let encoded = try JSONEncoder().encode(Diary.starter())
        var oldDiary = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let oldDay: [String: Any] = [
            "q": Array(repeating: "", count: 96), "notes": ["34": "Old note"], "modified": 0
        ]
        oldDiary["days"] = [day: oldDay]
        let data = try JSONSerialization.data(withJSONObject: oldDiary)
        let log = try XCTUnwrap(JSONDecoder().decode(Diary.self, from: data).days[day])
        XCTAssertEqual(log.notes[34], "Old note")
        XCTAssertNil(log.journal)
        XCTAssertNil(log.mood)
        XCTAssertNil(log.photos)
        XCTAssertNil(log.photoIDs)
    }

    func testJournalMoodAndPhotosRoundTrip() throws {
        var diary = Diary.starter()
        diary.setJournal(day, String(repeating: "🙂", count: 2001), at: stamp)
        diary.setMood(day, 4, at: stamp)
        diary.setMood(day, 6, at: stamp)
        diary.days[day]?.photos = [30: ["a.jpg"], 90: ["b.jpg", "c.jpg"]]
        diary.days[day]?.photoIDs = ["asset1", "asset2"]
        let log = diary.log(day)
        XCTAssertEqual(log.journal?.count, 2000)
        XCTAssertEqual(log.mood, 4)
        XCTAssertEqual(log.photoNames(in: 88..<92), ["b.jpg", "c.jpg"])
        let data = try JSONEncoder().encode(diary)
        XCTAssertEqual(try JSONDecoder().decode(Diary.self, from: data), diary)
    }

    func testPhotoQuarterRespectsLocalTimeAndGrain() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let late = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 23, minute: 59)))
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 9, minute: 47)))
        for (grain, last, early) in [(Grain.quarter, 95, 39), (.half, 94, 38), (.hour, 92, 36)] {
            XCTAssertEqual(Days.photoQuarter(of: late, grain: grain, calendar: calendar), last)
            XCTAssertEqual(Days.photoQuarter(of: morning, grain: grain, calendar: calendar), early)
        }
    }

    func testLastYearMatchesMonthAndClampsLeapDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        XCTAssertEqual(Days.lastYear(day, calendar: calendar), "2025-11-20")
        XCTAssertEqual(Days.lastYear("2024-02-29", calendar: calendar), "2023-02-28")
        XCTAssertEqual(Days.lastYear("2025-02-28", calendar: calendar), "2024-02-28")
    }

    func testFreePhotoLimitCountsAllCellsOnTheSameDay() {
        var diary = Diary.starter()
        var log = diary.log(day)
        XCTAssertEqual(log.photoCapacity(pro: false), 3)
        log.photos = [0: ["a.jpg"], 18: ["b.jpg", "c.jpg"]]
        diary.days[day] = log
        XCTAssertEqual(log.photoCount, 3)
        XCTAssertEqual(log.photoCapacity(pro: false), 0)
        XCTAssertGreaterThan(log.photoCapacity(pro: true), 0)
        XCTAssertEqual(diary.log("2026-11-19").photoCapacity(pro: false), 3)
        log.photos?[18]?.removeLast()
        XCTAssertEqual(log.photoCapacity(pro: false), 1)
    }

    func testCloudSnapshotKeepsPhotosAndIdentifiersLocalAcrossMerge() {
        var phone = Diary.starter()
        phone.setJournal(day, "Before sync", at: stamp)
        phone.days[day]?.photos = [34: ["local.jpg"]]
        phone.days[day]?.photoIDs = ["local-id"]
        var otherDay = DayLog()
        otherDay.photos = [12: ["other.jpg"]]
        let photoOnlyDay = "2026-11-19"
        phone.days[photoOnlyDay] = otherDay
        XCTAssertNil(phone.cloudSnapshot.days[day]?.photos)
        XCTAssertNil(phone.cloudSnapshot.days[day]?.photoIDs)
        XCTAssertNil(phone.cloudSnapshot.days[photoOnlyDay])
        var remote = Diary.starter()
        remote.setJournal(day, "From iCloud", at: stamp.addingTimeInterval(60))
        let merged = phone.mergingCloud(remote)
        XCTAssertEqual(merged.log(day).journal, "From iCloud")
        XCTAssertEqual(merged.log(day).photos, phone.log(day).photos)
        XCTAssertEqual(merged.log(day).photoIDs, ["local-id"])
        XCTAssertEqual(merged.log(photoOnlyDay), otherDay)
    }

    func testAnniversaryNotificationsOnlyIncludeDaysWithContentAtNine() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(Days.date("2024-02-29", calendar: calendar))
        var diary = Diary.starter()
        diary.setJournal("2023-02-28", "Our trip")
        diary.days["2023-03-01"] = DayLog()
        let dates = Reminders.anniversaries(in: diary, after: now, calendar: calendar)
        XCTAssertEqual(dates, [DateComponents(year: 2024, month: 2, day: 29, hour: 9, minute: 0)])
    }
}
