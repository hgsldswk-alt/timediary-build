import CoreImage.CIFilterBuiltins
import SwiftUI

enum Span: String, CaseIterable, Identifiable {
    case week, month, year, photos
    var id: String { rawValue }
    var days: Int { switch self { case .week: 7; case .month: 30; case .year: 365; case .photos: 0 } }
}

struct YearView: View {
    @EnvironmentObject private var store: DiaryStore
    @State private var span: Span = Launch.flags.contains("-tab-year") ? .year : .week
    @State private var shareImage: ShareImage?

    private var keys: [String] {
        if span == .year, let date = Days.date(store.today) {
            let year = Calendar.current.component(.year, from: date)
            let first = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? date
            let count = (Calendar.current.dateComponents([.day], from: first, to: date).day ?? 0) + 1
            return Days.range(ending: store.today, count: count)
        }
        return Days.range(ending: store.today, count: span.days)
    }

    private var locked: Bool { span != .week && !store.hasPro }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("", selection: $span) {
                        ForEach(Span.allCases) { Text(L.t("span." + $0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("year.span")
                    if span == .photos {
                        photoWall
                    } else {
                        timeWall
                    }
                }
                .padding(16)
            }
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(L.t("year.title"))
            .navigationDestination(for: String.self) { DayView(day: $0) }
            .sheet(item: $shareImage) { ShareImageSheet(image: $0) }
        }
    }

    @ViewBuilder private var timeWall: some View {
        summary
        ZStack {
            PixelWall(diary: store.diary, keys: keys)
                .frame(height: 300)
                .blur(radius: locked ? 6 : 0)
                .accessibilityIdentifier("year.wall")
            if locked {
                Button { store.paywall = .history } label: {
                    Label(L.t("year.unlock"), systemImage: "lock.fill")
                        .font(.headline).padding(.horizontal, 18).padding(.vertical, 12)
                        .background(Theme.chocolate, in: Capsule()).foregroundStyle(.white)
                }
                .accessibilityIdentifier("year.unlock")
            }
        }
        .card()
        legend
        Button(action: share) {
            Label(L.t(span == .year ? "year.share" : "year.share.span"), systemImage: "square.and.arrow.up")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(Theme.chocolate, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(.white)
        }
        .accessibilityIdentifier("year.shareButton")
        if !store.hasPro && store.canTry(.yearShare) {
            Text(L.t("year.share.try")).font(.footnote).foregroundStyle(Theme.muted)
        }
    }

    private var photoWall: some View {
        let dates = store.diary.days.keys.filter { store.diary.log($0).photoCount > 0 }.sorted(by: >)
        return Group {
            if dates.isEmpty {
                ContentUnavailableView(L.t("journal.photoWall.empty"), systemImage: "photo.on.rectangle.angled")
                    .frame(maxWidth: .infinity).card(.white)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(dates, id: \.self) { day in
                        if let name = store.diary.log(day).photoNames().first, let image = PhotoFiles.image(name) {
                            NavigationLink(value: day) {
                                VStack(spacing: 6) {
                                    Color.clear.aspectRatio(1.15, contentMode: .fit)
                                        .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(Days.date(day)?.formatted(date: .abbreviated, time: .omitted) ?? day)
                                        .font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                                }
                                .foregroundStyle(Theme.chocolate)
                                .padding(7)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("journal.photoWall.day")
                        }
                    }
                }
            }
        }
    }

    private var summary: some View {
        let logged = store.diary.loggedQuarters(keys)
        return HStack(spacing: 14) {
            Hourglass(size: 58)
            VStack(alignment: .leading, spacing: 4) {
                Text(rangeText).font(.subheadline).foregroundStyle(Theme.muted)
                Text(L.f("year.logged", Hours.text(logged))).font(.title3.weight(.bold)).foregroundStyle(Theme.chocolate)
                Text(L.f("year.streak", store.diary.streak(through: store.today))).font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
        }
        .card(Theme.mist)
    }

    private var rangeText: String {
        guard let first = keys.first.flatMap({ Days.date($0) }), let last = keys.last.flatMap({ Days.date($0) }) else { return "" }
        return first.formatted(.dateTime.month(.abbreviated).day()) + " – " + last.formatted(.dateTime.month(.abbreviated).day())
    }

    private var legend: some View {
        let totals = store.diary.totals(keys)
        return FlowLayout {
            ForEach(store.diary.activities.filter { totals[$0.id, default: 0] > 0 }.sorted { totals[$0.id, default: 0] > totals[$1.id, default: 0] }) {
                ActivityChip(activity: $0, hours: Hours.text(totals[$0.id, default: 0]))
            }
        }
    }

    @MainActor private func share() {
        if locked && !store.canTry(.yearShare) { store.paywall = .yearShare; return }
        guard store.allow(.yearShare) else { return }
        let card = ShareCard(diary: store.diary, keys: keys, title: L.t(span == .year ? "share.title.year" : "share.title.span"),
                             subtitle: rangeText, streak: store.diary.streak(through: store.today))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let image = renderer.uiImage { shareImage = ShareImage(image: image) }
    }
}

struct PixelWall: View {
    let diary: Diary
    let keys: [String]

    var body: some View {
        Canvas { context, size in
            guard !keys.isEmpty else { return }
            let columns = CGFloat(keys.count)
            let w = size.width / columns
            let h = size.height / 48
            let gap: CGFloat = keys.count <= 31 ? 1 : 0
            var colors: [String: Color] = [:]
            for activity in diary.activities { colors[activity.id] = Color(hex: activity.color) }
            let empty = Theme.taupe.opacity(0.14)
            for (column, key) in keys.enumerated() {
                let q = diary.log(key).q
                for row in 0..<48 {
                    let id = q[row * 2].isEmpty ? q[row * 2 + 1] : q[row * 2]
                    let rect = CGRect(x: CGFloat(column) * w, y: CGFloat(row) * h, width: max(0.5, w - gap), height: max(0.5, h - gap))
                    context.fill(Path(rect), with: .color(id.isEmpty ? empty : colors[id] ?? empty))
                }
            }
        }
    }
}

struct ShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
    var title = L.t("share.title.year")
}

struct ShareImageSheet: View {
    @Environment(\.dismiss) private var dismiss
    let image: ShareImage

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(uiImage: image.image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18)).shadow(radius: 8)
                    .accessibilityIdentifier("share.preview")
                ShareLink(item: Image(uiImage: image.image), preview: SwiftUI.SharePreview(image.title, image: Image(uiImage: image.image))) {
                    Label(L.t("share.send"), systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Theme.chocolate, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
                }
                .accessibilityIdentifier("share.send")
            }
            .padding(20)
            .background(Theme.cream.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("close")) { dismiss() }.accessibilityIdentifier("share.close")
                }
            }
        }
    }
}

struct ShareCard: View {
    let diary: Diary
    let keys: [String]
    let title: String
    let subtitle: String
    let streak: Int

    var body: some View {
        let totals = diary.totals(keys)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 26, weight: .bold, design: .rounded))
                    Text(subtitle + " · " + L.f("year.logged", Hours.text(diary.loggedQuarters(keys)))).font(.system(size: 15))
                }
                Spacer()
                Hourglass(size: 54)
            }
            .foregroundStyle(Theme.chocolate)
            PixelWall(diary: diary, keys: keys).frame(height: 250)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            FlowLayout(spacing: 6) {
                ForEach(diary.activities.filter { totals[$0.id, default: 0] > 0 }.sorted { totals[$0.id, default: 0] > totals[$1.id, default: 0] }.prefix(8)) {
                    ActivityChip(activity: $0, hours: Hours.text(totals[$0.id, default: 0])).scaleEffect(0.9)
                }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    if streak >= 7 { Text(L.f("year.streak", streak)).font(.system(size: 15, weight: .semibold)) }
                    Text("#TimeDiary").font(.system(size: 15, weight: .bold))
                    Text(L.t("share.footer")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if let qr = QR.image(Launch.storeURL?.absoluteString ?? "https://apps.apple.com/search?term=time%20diary") {
                    Image(uiImage: qr).interpolation(.none).resizable().frame(width: 70, height: 70)
                }
            }
            .foregroundStyle(Theme.chocolate)
        }
        .padding(22)
        .frame(width: 360)
        .background(Theme.cream)
    }
}

enum QR {
    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
