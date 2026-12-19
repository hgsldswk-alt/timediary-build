import CloudKit
import Foundation
import LocalAuthentication
import Photos
import StoreKit
import SwiftUI
import UserNotifications
import WidgetKit

enum Launch {
    static let flags = ProcessInfo.processInfo.arguments
    static let testing = flags.contains("-ui-test")
    static let seeded = testing && flags.contains("-seed")
    static let seededJournal = testing && flags.contains("-seed-journal")
    static let unitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    static var offline: Bool { testing || unitTests }
    static let productID = "com.hgsldswk.timediary.pro"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    static let feedback = "2522855586@qq.com"

    static var now: Date {
        guard seeded else { return .now }
        return Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 20, minute: 40)) ?? .now
    }

    static var storeURL: URL? {
        let raw = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String ?? ""
        guard !raw.isEmpty, raw.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + raw)
    }
}

enum Premium: String, CaseIterable {
    case history, yearShare, csv, widget, goals, quarterGrain, activities
    case photos, autoPhotos, onThisDay, pdfBook, lock
    var sample: Bool { self == .yearShare || self == .csv || self == .autoPhotos }
}

enum CloudState: Equatable { case off, checking, unavailable, synced(Date), failed }

@MainActor final class DiaryStore: ObservableObject {
    @Published private(set) var diary: Diary
    @Published private(set) var pro = false
    @Published private(set) var product: Product?
    @Published private(set) var purchasing = false
    @Published private(set) var today: String
    @Published private(set) var cloudState: CloudState = .off
    @Published private(set) var timer: (id: String, start: Date)?
    @Published private(set) var lockEnabled = false
    @Published private(set) var locked = false
    @Published private(set) var lockNeedsPasscode = false
    @Published private(set) var importingTodayPhotos = false
    @Published var notice: String?
    @Published var paywall: Premium?
    @Published var startupPaywall = false
    @Published var milestone: Int?
    @Published var askReview = false

    private let defaults: UserDefaults
    private var purchaseListener: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private var lockContext: LAContext?
    private var lockPhase: ScenePhase = .inactive
    private var autoUnlockPending = true
    private let cloud = PrivateCloud()
    let reminders = Reminders()

    var hasPro: Bool { pro }
    var calendar: Calendar { .current }

    init() {
        defaults = Launch.testing ? UserDefaults(suiteName: "TimeDiary.ui")! : .standard
        today = Days.key(Launch.now)
        if Launch.testing && Launch.flags.contains("-reset") {
            defaults.removePersistentDomain(forName: "TimeDiary.ui")
            try? FileManager.default.removeItem(at: DiaryFile.url(testing: true))
            try? FileManager.default.removeItem(at: PhotoFiles.root(testing: true))
        }
        let savedLock = defaults.bool(forKey: "diary.lock")
        lockEnabled = savedLock
        locked = savedLock
        if let saved = DiaryFile.load(testing: Launch.testing) {
            diary = saved
        } else {
            var initial = Launch.seeded ? Seed.year(through: Days.key(Launch.now)) : Diary.starter()
            if Launch.seededJournal { Seed.journal(into: &initial, today: Days.key(Launch.now)) }
            diary = initial
            try? DiaryFile.save(diary, testing: Launch.testing)
        }
        if Launch.flags.contains("-pro") { pro = true }
        if let id = defaults.string(forKey: "timer.id"), let start = defaults.object(forKey: "timer.start") as? Date {
            timer = (id, start)
        }
        let wantsFirst = Launch.testing ? Launch.flags.contains("-first-paywall") : !defaults.bool(forKey: "first-paywall-seen")
        if wantsFirst {
            startupPaywall = true
            defaults.set(true, forKey: "first-paywall-seen")
        }
        reminders.onLog = { [weak self] id in self?.logFromNotification(id) }
        reminders.onAuthorization = { [weak self] in self?.scheduleReminders() }
    }


    func start() async {
        refreshDay()
        guard !Launch.offline else { return }
        if purchaseListener == nil {
            purchaseListener = Task { [weak self] in
                for await update in StoreKit.Transaction.updates {
                    guard let self, case .verified(let transaction) = update, transaction.productID == Launch.productID else { continue }
                    await self.refreshEntitlement()
                    await transaction.finish()
                }
            }
        }
        await refreshEntitlement()
        product = try? await Product.products(for: [Launch.productID]).first
        scheduleReminders()
        syncSoon(delay: 0)
    }

    func refreshDay() {
        today = Days.key(Launch.now)
        if let saved = DiaryFile.load(testing: Launch.testing), saved != diary { diary = saved }
        scheduleReminders()
    }

    private func refreshEntitlement() async {
        var entitled = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Launch.productID,
               transaction.revocationDate == nil { entitled = true }
        }
        pro = entitled
        if diary.proCache != entitled { change { $0.proCache = entitled } }
        scheduleReminders()
    }

    func purchase() async -> Bool {
        guard !purchasing, !Launch.offline else { return false }
        purchasing = true
        defer { purchasing = false }
        if product == nil { product = try? await Product.products(for: [Launch.productID]).first }
        guard let product else { notice = L.t("purchase.unavailable"); return false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await refreshEntitlement()
                await transaction.finish()
                return pro
            case .pending: notice = L.t("purchase.pending")
            case .userCancelled: break
            default: notice = L.t("purchase.failed")
            }
        } catch { notice = L.t("purchase.failed") }
        return false
    }

    func restore() async {
        guard !Launch.offline, !purchasing else { return }
        purchasing = true
        defer { purchasing = false }
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            if !pro { notice = L.t("purchase.none") }
        } catch { notice = L.t("purchase.failed") }
    }


    func allow(_ feature: Premium) -> Bool {
        if pro { return true }
        if feature.sample && !diary.samples.contains(feature.rawValue) {
            change { $0.samples.insert(feature.rawValue) }
            return true
        }
        paywall = feature
        return false
    }

    func canTry(_ feature: Premium) -> Bool { pro || (feature.sample && !diary.samples.contains(feature.rawValue)) }


    func setDiaryLock(_ enabled: Bool) async {
        guard !locked, enabled != lockEnabled else { return }
        if enabled {
            guard allow(.lock), await authenticateDiary() else { return }
        }
        defaults.set(enabled, forKey: "diary.lock")
        lockEnabled = enabled
    }

    func updateLockPhase(_ phase: ScenePhase) {
        lockPhase = phase
        if phase == .background {
            locked = lockEnabled
            autoUnlockPending = true
            lockContext?.invalidate()
            lockContext = nil
        } else if phase == .active, locked, autoUnlockPending {
            autoUnlockPending = false
            Task { await unlockDiary() }
        }
    }

    func unlockDiary() async {
        guard locked, lockPhase == .active, await authenticateDiary() else { return }
        locked = false
        scheduleReminders()
    }

    private func authenticateDiary() async -> Bool {
        guard lockContext == nil else { return false }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            if locked { lockNeedsPasscode = true }
            else { notice = L.t("journal.lock.unavailable") }
            return false
        }
        lockNeedsPasscode = false
        lockContext = context
        let success = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L.t("journal.lock.reason"))) ?? false
        guard lockContext === context else { return false }
        lockContext = nil
        return success
    }


    @discardableResult
    func change(_ update: (inout Diary) -> Void) -> Bool {
        var copy = diary
        update(&copy)
        guard copy != diary else { return true }
        do {
            try DiaryFile.save(copy, testing: Launch.testing)
            diary = copy
            afterChange()
            return true
        } catch {
            notice = L.t("error.file")
            return false
        }
    }

    func paint(_ day: String, cells: ClosedRange<Int>, with id: String) {
        let span = diary.grain.span
        change { $0.fill(day, (cells.lowerBound * span)..<((cells.upperBound + 1) * span), with: id, at: .now) }
    }

    func copyYesterday() {
        guard let yesterday = Days.shift(today, by: -1) else { return }
        var count = 0
        change { count = $0.copyDay(yesterday, to: today) }
        notice = count == 0 ? L.t("copy.none") : nil
    }

    func importTodayPhotos() async {
        guard !importingTodayPhotos else { return }
        guard canTry(.autoPhotos) else { paywall = .autoPhotos; return }
        let date = Launch.now
        let calendar = self.calendar
        let day = Days.key(date, calendar: calendar)
        let log = diary.log(day)
        let grain = diary.grain
        guard log.photoCapacity(pro: hasPro) > 0 else { paywall = .photos; return }
        importingTodayPhotos = true
        defer { importingTodayPhotos = false }
        let status = await TodayPhotoLibrary.authorization()
        guard status == .authorized || status == .limited else {
            notice = L.t("journal.library.denied")
            return
        }
        let photos = await TodayPhotoLibrary.photos(on: date, calendar: calendar, grain: grain,
                                                     excluding: Set(log.photoIDs ?? []))
        guard !photos.isEmpty else { notice = L.t("journal.auto.empty"); return }
        guard canTry(.autoPhotos), !locked else { return }
        if addPhotos(photos, to: day, auto: true) { paywall = .photos }
    }

    func startTimer(_ id: String) {
        let now = Launch.now
        timer = (id, now)
        defaults.set(id, forKey: "timer.id")
        defaults.set(now, forKey: "timer.start")
    }

    func stopTimer() {
        guard let running = timer else { return }
        let now = Launch.now
        change { diary in
            var cursor = running.start
            while cursor < now {
                let key = Days.key(cursor)
                let startQ = Days.quarter(of: cursor)
                let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: cursor))!
                let endQ = now < dayEnd ? max(startQ + 1, Days.quarter(of: now) + (Calendar.current.component(.minute, from: now) % 15 >= 8 ? 1 : 0)) : DayLog.quarters
                diary.fill(key, startQ..<min(endQ, DayLog.quarters), with: running.id, at: .now)
                cursor = dayEnd
            }
        }
        timer = nil
        defaults.removeObject(forKey: "timer.id")
        defaults.removeObject(forKey: "timer.start")
    }

    func logFromNotification(_ id: String) {
        let hours = max(1, diary.reminders.everyHours)
        change { $0.logRecent(id, hours: hours, now: .now) }
    }

    func importActivities(_ incoming: [Activity]) -> (added: Int, needsUpgrade: Bool)? {
        var added = 0
        let limit = pro ? ShareCode.maxActivities : Diary.freeActivities
        guard change({ added = ShareCode.merge(incoming, into: &$0, limit: limit) }) else { return nil }
        let needsUpgrade = !pro && incoming.contains { candidate in
            !diary.activities.contains { $0.name.caseInsensitiveCompare(candidate.name) == .orderedSame }
        }
        return (added, needsUpgrade)
    }

    private func afterChange() {
        WidgetCenter.shared.reloadTimelines(ofKind: DiaryFile.widgetKind)
        guard !Launch.testing || Launch.flags.contains("-milestones") else { return }
        let streak = diary.streak(through: today)
        if let reached = [365, 100, 30, 7].first(where: { streak >= $0 }), !diary.milestones.contains(reached) {
            var copy = diary
            copy.milestones.insert(reached)
            if (try? DiaryFile.save(copy, testing: Launch.testing)) != nil { diary = copy }
            milestone = reached
        }
        if !Launch.offline {
            if streak >= 7, diary.log(today).logged >= 80, !diary.reviewed.contains(Launch.version) {
                var copy = diary
                copy.reviewed.insert(Launch.version)
                if (try? DiaryFile.save(copy)) != nil { diary = copy; askReview = true }
            }
            scheduleReminders()
            syncSoon(delay: 5)
        }
    }

    func scheduleReminders() {
        reminders.schedule(diary, premium: hasPro, mayRequest: !locked)
    }


    func setCloud(_ on: Bool) {
        change { $0.cloud = on; $0.settingsModified = .now }
        if on { syncSoon(delay: 0) } else { cloudState = .off }
    }

    func syncSoon(delay: Double) {
        guard diary.cloud, !Launch.offline else { cloudState = .off; return }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, !Task.isCancelled else { return }
            self.cloudState = .checking
            do {
                let synced = try await self.cloud.sync(self.diary.cloudSnapshot)
                guard !Task.isCancelled else { return }
                let merged = self.diary.mergingCloud(synced)
                if merged != self.diary {
                    try DiaryFile.save(merged)
                    self.diary = merged
                    WidgetCenter.shared.reloadTimelines(ofKind: DiaryFile.widgetKind)
                    self.scheduleReminders()
                }
                self.cloudState = .synced(.now)
            } catch CloudProblem.unavailable {
                self.cloudState = .unavailable
            } catch {
                self.cloudState = .failed
            }
        }
    }
}

enum CloudProblem: Error { case unavailable }

actor PrivateCloud {
    private lazy var container = CKContainer(identifier: "iCloud.com.hgsldswk.timediary")
    private let recordID = CKRecord.ID(recordName: "time-diary-v1")

    func sync(_ local: Diary) async throws -> Diary {
        guard try await container.accountStatus() == .available else { throw CloudProblem.unavailable }
        let database = container.privateCloudDatabase
        for _ in 0..<3 {
            let record: CKRecord
            var merged = local
            do {
                record = try await database.record(for: recordID)
                if let asset = record["diary"] as? CKAsset, let url = asset.fileURL,
                   let remote = try? JSONDecoder().decode(Diary.self, from: Data(contentsOf: url)) {
                    merged = local.merged(with: remote.cloudSnapshot)
                    if merged == remote { return merged }
                }
            } catch let error as CKError where error.code == .unknownItem {
                record = CKRecord(recordType: "TimeDiary", recordID: recordID)
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try JSONEncoder().encode(merged).write(to: file, options: .atomic)
            defer { try? FileManager.default.removeItem(at: file) }
            record["diary"] = CKAsset(fileURL: file)
            do {
                _ = try await database.save(record)
                return merged
            } catch let error as CKError where error.code == .serverRecordChanged {
                continue
            }
        }
        throw CKError(.serverRecordChanged)
    }
}

@MainActor final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    var onLog: ((String) -> Void)?
    var onAuthorization: (() -> Void)?
    private let center = UNUserNotificationCenter.current()
    static let category = "TD_LOG"
    private var previousPlan: ReminderPlan?
    private var previousActivities: [Activity] = []
    private var previousAnniversaries: [DateComponents] = []
    private var requestingAnniversaryPermission = false
    private var checkedAnniversaryPermission = false

    override init() {
        super.init()
        if !Launch.offline { center.delegate = self }
    }

    func request() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(_ diary: Diary, premium: Bool, mayRequest: Bool, now: Date = .now, calendar: Calendar = .current) {
        guard !Launch.offline else { return }
        let activities = diary.recent.prefix(4).compactMap { diary.activity($0) }
        let plan = diary.reminders
        let hours = plan.everyHours > 0
            ? stride(from: 0, to: 24, by: plan.everyHours).filter { !Self.quiet($0, plan) }
            : []
        let anniversaryLimit = 64 - hours.count - (plan.evening ? 1 : 0)
        let anniversaries = premium ? Self.anniversaries(in: diary, after: now, calendar: calendar, limit: anniversaryLimit) : []
        if !anniversaries.isEmpty, mayRequest, !requestingAnniversaryPermission, !checkedAnniversaryPermission {
            requestingAnniversaryPermission = true
            Task {
                defer { requestingAnniversaryPermission = false }
                let status = await center.notificationSettings().authorizationStatus
                checkedAnniversaryPermission = true
                if status == .notDetermined, await request() {
                    previousPlan = nil
                    onAuthorization?()
                }
            }
        }
        guard previousPlan != diary.reminders || previousActivities != activities ||
              previousAnniversaries != anniversaries else { return }
        previousPlan = diary.reminders
        previousActivities = activities
        previousAnniversaries = anniversaries
        let actions = activities.map {
            UNNotificationAction(identifier: "log." + $0.id, title: $0.name, options: [])
        }
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: actions, intentIdentifiers: [])])
        center.removeAllPendingNotificationRequests()
        for hour in hours {
            let content = UNMutableNotificationContent()
            content.title = L.t("notify.title")
            content.body = plan.everyHours == 1 ? L.t("notify.body.1") : L.f("notify.body.n", plan.everyHours)
            content.categoryIdentifier = Self.category
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: 0), repeats: true)
            center.add(UNNotificationRequest(identifier: "td.hour.\(hour)", content: content, trigger: trigger))
        }
        if plan.evening {
            let content = UNMutableNotificationContent()
            content.title = L.t("notify.evening.title")
            content.body = L.t("notify.evening.body")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 21, minute: 0), repeats: true)
            center.add(UNNotificationRequest(identifier: "td.evening", content: content, trigger: trigger))
        }
        for day in anniversaries {
            let content = UNMutableNotificationContent()
            content.title = L.t("journal.anniversary.notice")
            content.body = L.t("journal.anniversary.notice.body")
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: day, repeats: false)
            let id = "td.anniversary.\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    nonisolated static func anniversaries(in diary: Diary, after now: Date, calendar: Calendar, limit: Int = 64) -> [DateComponents] {
        guard limit > 0, !diary.days.isEmpty else { return [] }
        let start = calendar.startOfDay(for: now)
        var dates: [DateComponents] = []
        for offset in 0...366 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day),
                  fire > now, let lastYear = Days.lastYear(Days.key(day, calendar: calendar), calendar: calendar),
                  diary.days[lastYear]?.hasContent == true else { continue }
            dates.append(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire))
            if dates.count == limit { break }
        }
        return dates
    }

    nonisolated static func quiet(_ hour: Int, _ plan: ReminderPlan) -> Bool {
        if plan.quietStart == plan.quietEnd { return false }
        if plan.quietStart < plan.quietEnd { return hour >= plan.quietStart && hour < plan.quietEnd }
        return hour >= plan.quietStart || hour < plan.quietEnd
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        guard action.hasPrefix("log.") else { return }
        let id = String(action.dropFirst(4))
        await MainActor.run { self.onLog?(id) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
