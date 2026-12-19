import SwiftUI

struct JournalReviewCard: View {
    let diary: Diary
    let keys: [String]
    let title: String

    var body: some View {
        let totals = diary.totals(keys)
        let activities = diary.activities.filter { totals[$0.id, default: 0] > 0 }
            .sorted { totals[$0.id, default: 0] > totals[$1.id, default: 0] }
        let photos = Array(keys.reversed().lazy.flatMap { diary.log($0).photoNames() }
            .compactMap { PhotoFiles.image($0) }.prefix(6))
        let moods = keys.reduce(into: [Int: Int]()) { counts, key in
            if let mood = diary.log(key).mood { counts[mood, default: 0] += 1 }
        }

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(dateRange).font(.subheadline)
                }
                Spacer()
                Hourglass(size: 54)
            }
            if activities.isEmpty {
                Text(L.t("journal.review.noTime")).font(.subheadline)
            } else {
                let peak = max(1, totals.values.max() ?? 0)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(activities) { activity in
                        let amount = totals[activity.id, default: 0]
                        HStack(spacing: 7) {
                            Image(systemName: activity.symbol).frame(width: 15)
                            Text(activity.name).frame(width: 104, alignment: .leading).lineLimit(1)
                            GeometryReader { size in
                                Capsule().fill(Color(hex: activity.color))
                                    .frame(width: size.size.width * CGFloat(amount) / CGFloat(peak))
                            }
                            .frame(height: 7)
                            Text(Hours.text(amount)).monospacedDigit()
                        }
                        .font(.footnote.weight(.medium)).frame(minHeight: 20)
                    }
                }
            }
            if !photos.isEmpty {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(0..<((photos.count + 2) / 3), id: \.self) { row in
                        GridRow {
                            ForEach(0..<3, id: \.self) { column in
                                let index = row * 3 + column
                                if index < photos.count {
                                    Image(uiImage: photos[index]).resizable().scaledToFill()
                                        .frame(width: 100, height: 74)
                                        .clipShape(RoundedRectangle(cornerRadius: 9))
                                } else {
                                    Color.clear.frame(width: 100, height: 74)
                                }
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(L.t("journal.review.moods")).font(.subheadline.weight(.semibold))
                HStack(spacing: 5) {
                    ForEach(1...5, id: \.self) { mood in
                        Text(JournalMood.faces[mood - 1] + " " + String(moods[mood, default: 0]))
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .background(Color(hex: JournalMood.colors[mood - 1]), in: Capsule())
                    }
                }
            }
            HStack {
                Text("#TimeDiary").font(.headline)
                Spacer()
                if let qr = QR.image(Launch.storeURL?.absoluteString ?? "https://apps.apple.com/search?term=time%20diary") {
                    Image(uiImage: qr).interpolation(.none).resizable().frame(width: 58, height: 58)
                        .padding(5).background(.white)
                }
            }
        }
        .foregroundStyle(Theme.chocolate)
        .padding(20)
        .frame(width: 360)
        .background(.white, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(LinearGradient(colors: [Theme.mist, Color(hex: "#DBE6D6"), Theme.taupe],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 4)
        }
        .padding(6)
        .background(Theme.cream)
    }

    private var dateRange: String {
        guard let first = keys.first.flatMap({ Days.date($0) }),
              let last = keys.last.flatMap({ Days.date($0) }) else { return "" }
        return first.formatted(.dateTime.month(.abbreviated).day()) + " – " +
            last.formatted(.dateTime.month(.abbreviated).day())
    }
}
