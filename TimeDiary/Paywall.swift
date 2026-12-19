import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    let feature: Premium?

    private let perks: [(String, String)] = [
        ("calendar", "perk.year"), ("chart.pie.fill", "perk.history"), ("square.and.arrow.up", "perk.share"),
        ("tablecells", "perk.csv"), ("square.grid.2x2.fill", "perk.widget"), ("target", "perk.goals"),
        ("clock.badge", "perk.quarter"), ("paintpalette.fill", "perk.activities"),
        ("photo.stack", "perk.photos"), ("clock.arrow.circlepath", "perk.anniversary"),
        ("doc.richtext", "perk.pdfBook"), ("lock.shield", "perk.lock")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Hourglass(size: 110)
                    Text(L.t("paywall.title")).font(.system(.title2, design: .rounded).weight(.bold))
                        .multilineTextAlignment(.center).accessibilityIdentifier("paywall.title")
                    if let feature {
                        Text(L.t("paywall.reason." + feature.rawValue)).font(.subheadline).multilineTextAlignment(.center)
                            .foregroundStyle(Theme.muted)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(perks, id: \.1) { icon, key in
                            HStack(spacing: 12) {
                                Image(systemName: icon).foregroundStyle(Color.ink(on: Diary.palette[perks.firstIndex { $0.1 == key }! % 10])).frame(width: 34, height: 34)
                                    .background(Color(hex: Diary.palette[perks.firstIndex { $0.1 == key }! % 10]), in: RoundedRectangle(cornerRadius: 9))
                                Text(L.t(key)).font(.subheadline)
                                Spacer()
                            }
                        }
                    }
                    .card()
                    Text(L.t("paywall.free")).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .padding(20)
                .foregroundStyle(Theme.chocolate)
            }
            .safeAreaInset(edge: .bottom) { purchaseFooter }
            .background(Theme.cream.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Theme.muted) }
                        .accessibilityIdentifier("paywall.close")
                }
            }
        }
    }

    private var purchaseFooter: some View {
        VStack(spacing: 8) {
            Button {
                Task { if await store.purchase() { dismiss() } }
            } label: {
                Group {
                    if store.purchasing { ProgressView().tint(.white) }
                    else { Text(L.f("paywall.buy", store.product?.displayPrice ?? "US$3.99")) }
                }
                .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                .background(Theme.chocolate, in: RoundedRectangle(cornerRadius: 14)).foregroundStyle(.white)
            }
            .accessibilityIdentifier("paywall.buy")
            Text(L.t("paywall.once")).font(.subheadline).foregroundStyle(Theme.muted)
            Button(L.t("paywall.restore")) { Task { await store.restore() } }.font(.footnote)
        }
        .padding(.horizontal, 20).padding(.vertical, 6)
        .background(Theme.cream)
    }
}

struct MilestoneView: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    let days: Int
    @State private var image: ShareImage?

    var body: some View {
        VStack(spacing: 18) {
            card
            Button {
                let renderer = ImageRenderer(content: card.frame(width: 340))
                renderer.scale = 3
                if let ui = renderer.uiImage { image = ShareImage(image: ui) }
            } label: {
                Label(L.t("milestone.share"), systemImage: "square.and.arrow.up").font(.headline)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Theme.chocolate, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
            }
            .accessibilityIdentifier("milestone.share")
            Button(L.t("close")) { dismiss() }.accessibilityIdentifier("milestone.close")
        }
        .padding(24)
        .background(Theme.cream.ignoresSafeArea())
        .presentationDetents([.large])
        .sheet(item: $image) { ShareImageSheet(image: $0) }
    }

    private var card: some View {
        let keys = Days.range(ending: store.today, count: min(days, 60))
        return VStack(spacing: 12) {
            Hourglass(size: 90)
            Text(L.f("milestone.title", days)).font(.system(.title, design: .rounded).weight(.bold))
                .multilineTextAlignment(.center).accessibilityIdentifier("milestone.title")
            Text(L.t("milestone.sub")).font(.subheadline).multilineTextAlignment(.center)
            PixelWall(diary: store.diary, keys: keys).frame(height: 140).clipShape(RoundedRectangle(cornerRadius: 10))
            Text("#TimeDiary").font(.headline)
        }
        .foregroundStyle(Theme.chocolate)
        .padding(20)
        .background(Theme.mist, in: RoundedRectangle(cornerRadius: 26))
    }
}
