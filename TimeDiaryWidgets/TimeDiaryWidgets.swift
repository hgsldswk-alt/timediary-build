import AppIntents
import SwiftUI
import WidgetKit

struct LogJustNow: AppIntent {
    static var title: LocalizedStringResource = "Log the last half hour"
    @Parameter(title: "Activity") var activity: String

    init() {}
    init(activity: String) { self.activity = activity }

    func perform() async throws -> some IntentResult {
        guard var diary = DiaryFile.load(), diary.proCache else { return .result() }
        let now = Date.now
        let quarter = Days.quarter(of: now)
        let end = quarter - quarter % 2
        let start = max(0, end - 2)
        if end == 0, let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) {
            diary.fill(Days.key(yesterday), 94..<96, with: activity, at: now)
        } else {
            diary.fill(Days.key(now), start..<end, with: activity, at: now)
        }
        try DiaryFile.save(diary)
        return .result()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let diary: Diary?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, diary: .starter()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, diary: DiaryFile.load() ?? .starter()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        let next = Calendar.current.date(byAdding: .minute, value: 30 - Calendar.current.component(.minute, from: now) % 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: [Entry(date: now, diary: DiaryFile.load())], policy: .after(next)))
    }
}

struct TodayStrip: View {
    let diary: Diary
    let key: String
    var body: some View {
        Canvas { context, size in
            let q = diary.log(key).q
            let w = size.width / 48
            for cell in 0..<48 {
                let id = q[cell * 2].isEmpty ? q[cell * 2 + 1] : q[cell * 2]
                let color = id.isEmpty ? Color(hex: Diary.unloggedColor).opacity(0.18) : Color(hex: diary.activity(id)?.color ?? Diary.unloggedColor)
                context.fill(Path(roundedRect: CGRect(x: CGFloat(cell) * w, y: 0, width: w - 1, height: size.height), cornerRadius: 2), with: .color(color))
            }
        }
    }
}

struct WidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let diary = entry.diary ?? .starter()
        let key = Days.key(entry.date)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.t("widget.title")).font(.headline)
                Spacer()
                Text(L.f("today.logged", hours(diary.log(key).logged))).font(.footnote.weight(.semibold))
            }
            TodayStrip(diary: diary, key: key).frame(height: family == .systemSmall ? 26 : 22)
            if diary.proCache {
                Text(L.t("widget.ask")).font(.footnote).foregroundStyle(Color(hex: "#5E544C"))
                HStack(spacing: 6) {
                    ForEach(diary.recent.prefix(family == .systemSmall ? 2 : 4).compactMap { diary.activity($0) }) { activity in
                        Button(intent: LogJustNow(activity: activity.id)) {
                            HStack(spacing: 4) {
                                Image(systemName: activity.symbol)
                                if family != .systemSmall { Text(activity.name).lineLimit(1) }
                            }
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(Color(hex: activity.color), in: RoundedRectangle(cornerRadius: 9))
                            .foregroundStyle(Color.ink(on: activity.color))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text(L.t("widget.locked")).font(.footnote).foregroundStyle(Color(hex: "#5E544C"))
            }
        }
        .foregroundStyle(Color(hex: "#3D3530"))
        .containerBackground(Color(hex: "#F3EEDF"), for: .widget)
    }

    private func hours(_ quarters: Int) -> String {
        let value = Double(quarters) / 4
        return value == value.rounded() ? L.f("hours.whole", Int(value)) : L.f("hours.decimal", value)
    }
}

@main
struct TimeDiaryWidgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DiaryFile.widgetKind, provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName(L.t("widget.title"))
            .description(L.t("widget.description"))
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x9C8E7E
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

extension Color {
    static func ink(on hex: String) -> Color {
        let v = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        func lin(_ c: UInt64) -> Double { let x = Double(c) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin((v >> 16) & 0xFF) + 0.7152 * lin((v >> 8) & 0xFF) + 0.0722 * lin(v & 0xFF)
        return 1.05 / (l + 0.05) >= (l + 0.05) / 0.05 ? .white : .black
    }
}
