import Charts
import SwiftUI

enum Period: String, CaseIterable, Identifiable {
    case day, week, month, year
    var id: String { rawValue }
    var days: Int { switch self { case .day: 1; case .week: 7; case .month: 30; case .year: 365 } }
}

struct StatsView: View {
    @EnvironmentObject private var store: DiaryStore
    @State private var period: Period = .week
    @State private var editingGoals = false
    @State private var reviewImage: ShareImage?

    private var keys: [String] { Days.range(ending: store.today, count: period.days) }
    private var previous: [String] {
        guard let end = Days.shift(store.today, by: -period.days) else { return [] }
        return Days.range(ending: end, count: period.days)
    }
    private var locked: Bool { period.days > Diary.freeStatsDays && !store.hasPro }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("", selection: $period) {
                        ForEach(Period.allCases) { Text(L.t("period." + $0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if locked {
                        lockedCard
                    } else {
                        donut
                        compare
                        sleep
                        goals
                        list
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    Button { shareReview(.weekOfYear, title: "journal.review.week") } label: {
                        Label(L.t("journal.review.week"), systemImage: "calendar.badge.clock")
                    }
                    .accessibilityIdentifier("journal.review.week")
                    Button { shareReview(.month, title: "journal.review.month") } label: {
                        Label(L.t("journal.review.month"), systemImage: "calendar")
                    }
                    .accessibilityIdentifier("journal.review.month")
                }
                .buttonStyle(JournalAction())
                .padding(.horizontal, 16).padding(.vertical, 6)
                .background(Theme.cream)
            }
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(L.t("stats.title"))
            .sheet(isPresented: $editingGoals) { GoalsSheet() }
            .sheet(item: $reviewImage) { ShareImageSheet(image: $0) }
        }
    }

    private func shareReview(_ component: Calendar.Component, title key: String) {
        let calendar = store.calendar
        guard let date = Days.date(store.today, calendar: calendar),
              let start = calendar.dateInterval(of: component, for: date)?.start else { return }
        let count = (calendar.dateComponents([.day], from: start, to: date).day ?? 0) + 1
        let keys = Days.range(ending: store.today, count: count, calendar: calendar)
        let title = L.t(key)
        let card = JournalReviewCard(diary: store.diary, keys: keys, title: title)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let image = renderer.uiImage {
            reviewImage = ShareImage(image: image, title: title)
        } else {
            store.notice = L.t("error.file")
        }
    }

    private var lockedCard: some View {
        VStack(spacing: 14) {
            Hourglass(size: 90)
            Text(L.t("stats.locked")).font(.headline).multilineTextAlignment(.center).foregroundStyle(Theme.chocolate)
            Button { store.paywall = .history } label: {
                Text(L.t("unlock")).font(.headline).padding(.horizontal, 24).padding(.vertical, 12)
                    .background(Theme.chocolate, in: Capsule()).foregroundStyle(.white)
            }
            .accessibilityIdentifier("stats.unlock")
        }
        .frame(maxWidth: .infinity).card(Theme.mist)
    }

    private var slices: [(Activity, Int)] {
        let totals = store.diary.totals(keys)
        return store.diary.activities.compactMap { activity in
            totals[activity.id].map { (activity, $0) }
        }.sorted { $0.1 > $1.1 }
    }

    private var donut: some View {
        let total = slices.reduce(0) { $0 + $1.1 }
        return ZStack {
            Chart(slices, id: \.0.id) { activity, quarters in
                SectorMark(angle: .value("h", quarters), innerRadius: .ratio(0.62), angularInset: 1.5)
                    .foregroundStyle(Color(hex: activity.color))
                    .cornerRadius(4)
            }
            .frame(height: 240)
            VStack(spacing: 2) {
                Hourglass(size: 70)
                Text(L.f("stats.total", Hours.text(total))).font(.subheadline.weight(.bold)).foregroundStyle(Theme.chocolate)
            }
        }
        .card(Theme.mist)
        .accessibilityIdentifier("stats.donut")
    }

    private var compare: some View {
        let now = store.diary.totals(keys)
        let before = store.diary.totals(previous)
        let deltas = store.diary.activities.map { ($0, now[$0.id, default: 0] - before[$0.id, default: 0]) }
            .filter { $0.1 != 0 }.sorted { abs($0.1) > abs($1.1) }.prefix(2)
        return VStack(alignment: .leading, spacing: 8) {
            Text(L.t("stats.compare." + period.rawValue)).font(.headline).foregroundStyle(Theme.chocolate)
            if deltas.isEmpty {
                Text(L.t("stats.compare.none")).font(.subheadline).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                ForEach(Array(deltas), id: \.0.id) { activity, delta in
                    HStack(spacing: 8) {
                        Image(systemName: delta > 0 ? "arrow.up" : "arrow.down").font(.title2.weight(.bold))
                        VStack(alignment: .leading) {
                            Text((delta > 0 ? "+" : "−") + Hours.text(abs(delta))).font(.headline)
                            Text(activity.name).font(.subheadline)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: activity.symbol)
                    }
                    .foregroundStyle(Color.ink(on: activity.color))
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(Color(hex: activity.color), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    private struct SleepPoint: Identifiable {
        let id = UUID()
        let day: String
        let kind: String
        let hour: Double
    }

    private var sleepPoints: [SleepPoint] {
        let days = Days.range(ending: store.today, count: min(max(period.days, 7), 30))
        var points: [SleepPoint] = []
        for key in days {
            let times = store.diary.sleepTimes(key)
            if let wake = times.wake { points.append(SleepPoint(day: key, kind: L.t("stats.wake"), hour: wake)) }
            if let bed = times.bed { points.append(SleepPoint(day: key, kind: L.t("stats.bed"), hour: bed < 12 ? bed + 24 : bed)) }
        }
        return points
    }

    @ViewBuilder private var sleep: some View {
        let points = sleepPoints
        if !points.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("stats.sleep")).font(.headline).foregroundStyle(Theme.chocolate)
                Chart(points) { point in
                    LineMark(x: .value("d", String(point.day.suffix(5))), y: .value("h", point.hour))
                        .foregroundStyle(by: .value("k", point.kind))
                        .symbol(by: .value("k", point.kind))
                        .interpolationMethod(.catmullRom)
                }
                .chartForegroundStyleScale([L.t("stats.wake"): Color(hex: "#F07F68"), L.t("stats.bed"): Color(hex: "#6F7FA0")])
                .chartYAxis { AxisMarks(values: .stride(by: 4)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let h = value.as(Double.self) { Text(Days.clock(Int(h.truncatingRemainder(dividingBy: 24) * 4))).font(.footnote).foregroundStyle(Theme.muted) } }
                } }
                .chartYScale(domain: (floor(points.map { $0.hour }.min() ?? 0) - 1)...(ceil(points.map { $0.hour }.max() ?? 24) + 1))
                .chartXAxis(.hidden)
                .chartLegend(position: .bottom) {
                    HStack(spacing: 14) {
                        Label(L.t("stats.wake"), systemImage: "circle.fill").foregroundStyle(Color(hex: "#C4664E"))
                        Label(L.t("stats.bed"), systemImage: "square.fill").foregroundStyle(Color(hex: "#4E5C7A"))
                    }.font(.footnote.weight(.medium)).labelStyle(.titleAndIcon)
                }
                .frame(height: 150)
            }
            .card()
        }
    }

    private var goals: some View {
        let week = store.diary.totals(Days.range(ending: store.today, count: 7))
        let items = store.diary.goals.compactMap { id, hours in store.diary.activity(id).map { ($0, hours) } }.sorted { $0.0.name < $1.0.name }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L.t("stats.goals")).font(.headline)
                Spacer()
                Button(L.t("edit")) { if store.allow(.goals) { editingGoals = true } }
                    .accessibilityIdentifier("stats.goals.edit")
            }
            if items.isEmpty {
                Text(L.t("stats.goals.empty")).font(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(items, id: \.0.id) { activity, target in
                let done = Double(week[activity.id, default: 0]) / 4
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.white.opacity(0.25), lineWidth: 6)
                        Circle().trim(from: 0, to: min(1, done / max(target, 0.5))).stroke(Color(hex: activity.color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: activity.symbol).font(.subheadline)
                    }
                    .frame(width: 42, height: 42)
                    Text(activity.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(L.f("stats.goal.progress", done, target)).font(.subheadline.monospacedDigit())
                }
            }
        }
        .foregroundStyle(Theme.cream)
        .card(Theme.chocolate)
    }

    private var list: some View {
        let total = max(1, slices.reduce(0) { $0 + $1.1 })
        return VStack(spacing: 8) {
            ForEach(slices, id: \.0.id) { activity, quarters in
                HStack(spacing: 10) {
                    Image(systemName: activity.symbol).foregroundStyle(Color.ink(on: activity.color)).frame(width: 32, height: 32)
                        .background(Color(hex: activity.color), in: RoundedRectangle(cornerRadius: 9))
                    Text(activity.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Hours.text(quarters)).font(.subheadline.monospacedDigit())
                    Text("\(quarters * 100 / total)%").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted).frame(width: 48, alignment: .trailing)
                }
            }
        }
        .foregroundStyle(Theme.chocolate)
        .card()
    }
}

struct GoalsSheet: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: Double] = [:]

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text(L.t("goals.hint"))) {
                    ForEach(store.diary.activities) { activity in
                        Stepper(value: Binding(get: { values[activity.id, default: 0] }, set: { values[activity.id] = $0 }), in: 0...80, step: 1) {
                            HStack {
                                Image(systemName: activity.symbol).foregroundStyle(Color(hex: activity.color))
                                Text(activity.name)
                                Spacer()
                                Text(values[activity.id, default: 0] == 0 ? L.t("goals.none") : L.f("goals.hours", Int(values[activity.id, default: 0])))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L.t("stats.goals"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("done")) {
                        store.change { $0.goals = values.filter { $0.value > 0 }; $0.settingsModified = .now }
                        dismiss()
                    }
                }
            }
            .onAppear { values = store.diary.goals }
        }
    }
}
