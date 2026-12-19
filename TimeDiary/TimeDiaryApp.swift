import StoreKit
import SwiftUI

@main
struct TimeDiaryApp: App {
    @StateObject private var store = DiaryStore()
    init() { Appearance.apply() }
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .background {
                    JournalLockCover(visible: store.lockEnabled && (store.locked || phase != .active),
                                     canUnlock: store.locked && phase == .active,
                                     needsPasscode: store.lockNeedsPasscode) {
                        Task { await store.unlockDiary() }
                    }
                    .allowsHitTesting(false)
                }
                .task { await store.start() }
                .onChange(of: phase, initial: true) { _, now in
                    store.updateLockPhase(now)
                    if now == .active { store.refreshDay(); store.syncSoon(delay: 0) }
                }
        }
    }
}

enum AppTab: Hashable { case today, year, stats, settings }

struct RootView: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.requestReview) private var requestReview
    @State private var tab: AppTab = {
        let flags = Launch.flags
        if flags.contains("-tab-year") { return .year }
        if flags.contains("-tab-stats") { return .stats }
        if flags.contains("-tab-settings") { return .settings }
        return .today
    }()

    var body: some View {
        TabView(selection: $tab) {
            TodayView().tabItem { Label(L.t("tab.today"), systemImage: "square.grid.3x3.topleft.filled") }
                .tag(AppTab.today).accessibilityIdentifier("tab.today")
            YearView().tabItem { Label(L.t("tab.year"), systemImage: "calendar") }
                .tag(AppTab.year)
            StatsView().tabItem { Label(L.t("tab.stats"), systemImage: "chart.pie.fill") }
                .tag(AppTab.stats)
            SettingsView().tabItem { Label(L.t("tab.settings"), systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .tint(Theme.chocolate)
        .onChange(of: store.askReview) { _, ask in
            if ask { requestReview(); store.askReview = false }
        }
        .sheet(item: $store.paywall) { feature in PaywallView(feature: feature) }
        .sheet(isPresented: $store.startupPaywall) { PaywallView(feature: nil) }
        .sheet(item: Binding(get: { store.milestone.map(MilestoneID.init) }, set: { store.milestone = $0?.days })) {
            MilestoneView(days: $0.days)
        }
        .alert(L.t("notice.title"), isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button(L.t("ok")) { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }
}

extension Premium: Identifiable { var id: String { rawValue } }

struct MilestoneID: Identifiable { let days: Int; var id: Int { days } }
