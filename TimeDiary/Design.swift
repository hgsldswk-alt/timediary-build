import SwiftUI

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
            Image(systemName: activity.symbol).font(.caption.weight(.bold))
            Text(activity.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            if let hours { Text(hours).font(.caption.weight(.medium)).opacity(0.85) }
        }
        .foregroundStyle(.white)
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
