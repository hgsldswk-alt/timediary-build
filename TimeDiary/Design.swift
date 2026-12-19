import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt64(clean, radix: 16) ?? 0x9C8E7E
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

enum Theme {
    static let chocolate = Color(hex: "#3D3530")
    static let mist = Color(hex: "#C5D5DD")
    static let cream = Color(hex: "#F3EEDF")
    static let taupe = Color(hex: Diary.unloggedColor)
    static let card = Color(hex: "#FBF8F1")
    static let line = Color(hex: "#E4DCCB")
    static let muted = Color(hex: "#5E544C")
}

extension Color {
    static func ink(on hex: String) -> Color {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(clean, radix: 16) ?? 0
        func lin(_ c: UInt64) -> Double { let x = Double(c) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin((v >> 16) & 0xFF) + 0.7152 * lin((v >> 8) & 0xFF) + 0.0722 * lin(v & 0xFF)
        return 1.05 / (l + 0.05) >= (l + 0.05) / 0.05 ? .white : .black
    }
}

enum Appearance {
    static func apply() {
        let ink = UIColor(red: 0x3D / 255, green: 0x35 / 255, blue: 0x30 / 255, alpha: 1)
        let muted = UIColor(red: 0x5E / 255, green: 0x54 / 255, blue: 0x4C / 255, alpha: 1)
        let card = UIColor(red: 0xFB / 255, green: 0xF8 / 255, blue: 0xF1 / 255, alpha: 1)
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = card
        tab.shadowColor = UIColor(red: 0xE4 / 255, green: 0xDC / 255, blue: 0xCB / 255, alpha: 1)
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = muted
            item.normal.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: muted]
            item.selected.iconColor = ink
            item.selected.titleTextAttributes = [.font: UIFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: ink]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        let body = UIFont.preferredFont(forTextStyle: .subheadline)
        let seg = UISegmentedControl.appearance()
        seg.selectedSegmentTintColor = .white
        seg.backgroundColor = UIColor(red: 0xE4 / 255, green: 0xDC / 255, blue: 0xCB / 255, alpha: 1)
        seg.setTitleTextAttributes([.font: body, .foregroundColor: muted], for: .normal)
        seg.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: body.pointSize, weight: .semibold), .foregroundColor: ink], for: .selected)
    }
}

struct TrailingFade: ViewModifier {
    func body(content: Content) -> some View {
        content.mask(HStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 36)
        })
    }
}

struct CardStyle: ViewModifier {
    var fill: Color = Theme.card
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: Theme.chocolate.opacity(0.08), radius: 10, y: 4)
    }
}

extension View {
    func card(_ fill: Color = Theme.card) -> some View { modifier(CardStyle(fill: fill)) }
}

struct ActivityChip: View {
    let activity: Activity
    var selected = false
    var hours: String?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: activity.symbol).font(.subheadline.weight(.bold))
            Text(activity.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if let hours { Text(hours).font(.subheadline.weight(.medium)) }
        }
        .foregroundStyle(Color.ink(on: activity.color))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(hex: activity.color), in: Capsule())
        .overlay(Capsule().stroke(Theme.chocolate, lineWidth: selected ? 3 : 0))
        .scaleEffect(selected ? 1.06 : 1)
        .animation(.spring(duration: 0.2), value: selected)
    }
}

struct Hourglass: View {
    var size: CGFloat = 72
    var body: some View {
        Image("Hourglass").resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

enum Hours {
    static func text(_ quarters: Int) -> String {
        let hours = Double(quarters) / 4
        return hours == hours.rounded() ? L.f("hours.whole", Int(hours)) : L.f("hours.decimal", hours)
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += row + spacing; row = 0 }
            x += size.width + spacing
            row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += row + spacing; row = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}
