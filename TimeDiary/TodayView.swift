import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: DiaryStore
    @State private var day: String?
    @State private var selected: String = "work"
    @State private var editing: CellRef?
    @State private var showTimerPicker = false

    private var key: String { day ?? store.today }
    private var log: DayLog { store.diary.log(key) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        if key == store.today { AnniversaryCard() }
                        hero
                        TimelineGrid(day: key, selected: selected, editing: $editing)
                            .frame(height: store.diary.grain == .quarter ? 390 : 350)
                            .padding(.horizontal, 4)
                        HStack(spacing: 8) {
                            palette
                            Button {
                                withAnimation { reader.scrollTo(key, anchor: .bottom) }
                            } label: {
                                JournalIcon(symbol: "book.closed.fill")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.t("journal.title"))
                            .accessibilityIdentifier("journal.jump")
                        }
                        JournalCard(day: key, isToday: key == store.today)
                            .id(key)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .clipped()
            }
            .background(Theme.cream.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { DayView(day: $0) }
            .navigationDestination(for: JournalSearchRoute.self) { _ in JournalSearch() }
            .sheet(item: $editing) { CellSheet(ref: $0) }
            .confirmationDialog(L.t("timer.pick"), isPresented: $showTimerPicker) {
                ForEach(store.diary.activities) { activity in
                    Button(activity.name) { store.startTimer(activity.id) }
                }
            }
            .onAppear {
                if !store.diary.activities.contains(where: { $0.id == selected }), let first = store.diary.recent.first ?? store.diary.activities.first?.id {
                    selected = first
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { day = Days.shift(key, by: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityIdentifier("today.prev")
            VStack(alignment: .leading, spacing: 0) {
                Text(key == store.today ? L.t("today.title") : title(key))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .accessibilityIdentifier("today.title")
                if key == store.today { Text(title(key)).font(.subheadline).foregroundStyle(Theme.muted) }
            }
            Button { if key != store.today { day = Days.shift(key, by: 1) } } label: { Image(systemName: "chevron.right") }
                .opacity(key == store.today ? 0.25 : 1)
                .accessibilityIdentifier("today.next")
            Spacer()
            NavigationLink(value: JournalSearchRoute.search) {
                Image(systemName: "magnifyingglass")
                    .frame(width: 34, height: 34)
                    .background(Theme.mist, in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel(L.t("journal.search"))
            .accessibilityIdentifier("journal.search")
            if key == store.today {
                Button { store.copyYesterday() } label: {
                    Label(L.t("today.copy"), systemImage: "doc.on.doc").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered).tint(Theme.chocolate)
                .accessibilityIdentifier("today.copy")
            }
        }
        .foregroundStyle(Theme.chocolate)
    }

    private func title(_ key: String) -> String {
        guard let date = Days.date(key) else { return key }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private var hero: some View {
        let totals = store.diary.totals([key]).sorted { $0.value > $1.value }
        let logged = log.logged
        return HStack(spacing: 14) {
            Hourglass(size: 64)
            VStack(alignment: .leading, spacing: 8) {
                Text(L.f("today.logged", Hours.text(logged)))
                    .font(.headline).foregroundStyle(Theme.chocolate)
                    .accessibilityIdentifier("today.logged")
                FlowLayout(spacing: 6) {
                    ForEach(totals.prefix(3), id: \.key) { id, quarters in
                        if let activity = store.diary.activity(id) {
                            Text("\(activity.name) \(Hours.text(quarters))")
                                .font(.footnote.weight(.semibold)).lineLimit(1)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color(hex: activity.color), in: RoundedRectangle(cornerRadius: 8))
                                .foregroundStyle(Color.ink(on: activity.color))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            timerButton
        }
        .card(Theme.mist)
    }

    @ViewBuilder private var timerButton: some View {
        if let running = store.timer, let activity = store.diary.activity(running.id) {
            Button { store.stopTimer() } label: {
                VStack(spacing: 2) {
                    Image(systemName: "stop.circle.fill").font(.title2)
                    Text(running.start, style: .timer).font(.footnote.monospacedDigit())
                }
                .foregroundStyle(Color(hex: activity.color))
            }
            .accessibilityIdentifier("today.timer.stop")
        } else if key == store.today {
            Button { showTimerPicker = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "timer").font(.title2)
                    Text(L.t("timer.start")).font(.footnote.weight(.semibold))
                }
                .foregroundStyle(Theme.chocolate)
            }
            .accessibilityIdentifier("today.timer")
        }
    }

    private var palette: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.diary.activities) { activity in
                    Button { selected = activity.id } label: { ActivityChip(activity: activity, selected: selected == activity.id) }
                        .accessibilityIdentifier("chip." + activity.id)
                }
                Button { selected = "" } label: {
                    Label(L.t("today.erase"), systemImage: "eraser.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.chocolate)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Theme.card, in: Capsule())
                        .overlay(Capsule().stroke(Theme.chocolate, lineWidth: selected.isEmpty ? 3 : 1))
                }
                .accessibilityIdentifier("chip.erase")
            }
            .padding(.vertical, 6).padding(.leading, 2).padding(.trailing, 40)
        }
        .modifier(TrailingFade())
    }
}

struct CellRef: Identifiable, Equatable {
    let day: String
    let quarters: Range<Int>
    var id: String { "\(day)-\(quarters.lowerBound)" }
}

struct TimelineGrid: View {
    @EnvironmentObject private var store: DiaryStore
    let day: String
    let selected: String
    @Binding var editing: CellRef?
    var allowsPainting = true
    @State private var dragStart: Int?
    @State private var dragNow: Int?

    private let label: CGFloat = 46
    private let gap: CGFloat = 10

    var body: some View {
        let grain = store.diary.grain
        let cells = grain.cells
        let rows = cells / 2
        let log = store.diary.log(day)
        GeometryReader { geo in
            let colWidth = (geo.size.width - label * 2 - gap) / 2
            let rowHeight = geo.size.height / CGFloat(rows)
            Canvas { context, _ in
                for column in 0..<2 {
                    let x0 = CGFloat(column) * (label + colWidth + gap)
                    drawLabels(context, x: x0, rows: rows, rowHeight: rowHeight, column: column, span: grain.span)
                    drawColumn(context, log: log, x: x0 + label, width: colWidth, rows: rows, rowHeight: rowHeight,
                               firstCell: column * rows, span: grain.span)
                }
                if let start = dragStart, let now = dragNow {
                    for cell in min(start, now)...max(start, now) {
                        let rect = frame(cell, rows: rows, colWidth: colWidth, rowHeight: rowHeight)
                        context.fill(Path(roundedRect: rect.insetBy(dx: 0, dy: 0.5), cornerRadius: 4),
                                     with: .color(selected.isEmpty ? Theme.cream.opacity(0.85) : Color(hex: store.diary.activity(selected)?.color ?? "#3D3530").opacity(0.75)))
                    }
                }
                if day == store.today {
                    let q = Days.quarter(of: Launch.now)
                    let cell = q / grain.span
                    let rect = frame(min(cell, cells - 1), rows: rows, colWidth: colWidth, rowHeight: rowHeight)
                    let y = rect.minY + rowHeight * CGFloat(q % grain.span) / CGFloat(grain.span)
                    var line = Path()
                    line.move(to: CGPoint(x: rect.minX - 4, y: y))
                    line.addLine(to: CGPoint(x: rect.maxX, y: y))
                    context.stroke(line, with: .color(Theme.chocolate), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard allowsPainting else { return }
                let cell = hit(value.location, rows: rows, colWidth: colWidth, rowHeight: rowHeight)
                if dragStart == nil { dragStart = cell }
                dragNow = cell
            }.onEnded { value in
                defer { dragStart = nil; dragNow = nil }
                let end = hit(value.location, rows: rows, colWidth: colWidth, rowHeight: rowHeight)
                let moved = abs(value.translation.width) + abs(value.translation.height) > 6
                let span = grain.span
                let start = dragStart ?? end
                let quarters = (start * span)..<((start + 1) * span)
                let bounds = frame(start, rows: rows, colWidth: colWidth, rowHeight: rowHeight)
                let tappedPhoto = value.location.x >= bounds.maxX - 22 && !log.photoNames(in: quarters).isEmpty
                if !moved && (!allowsPainting || tappedPhoto || log.q[quarters].allSatisfy { $0 == selected }) {
                    editing = CellRef(day: day, quarters: quarters)
                } else if allowsPainting {
                    store.paint(day, cells: min(start, end)...max(start, end), with: selected)
                }
            })
            .accessibilityElement()
            .accessibilityIdentifier("today.grid")
            .accessibilityLabel(L.f("today.logged", Hours.text(log.logged)))
        }
        .frame(maxHeight: .infinity)
    }

    private func frame(_ cell: Int, rows: Int, colWidth: CGFloat, rowHeight: CGFloat) -> CGRect {
        let column = cell / rows
        let row = cell % rows
        let x = CGFloat(column) * (label + colWidth + gap) + label
        return CGRect(x: x, y: CGFloat(row) * rowHeight, width: colWidth, height: rowHeight)
    }

    private func hit(_ point: CGPoint, rows: Int, colWidth: CGFloat, rowHeight: CGFloat) -> Int {
        let column = point.x < label + colWidth + gap / 2 ? 0 : 1
        let row = min(rows - 1, max(0, Int(point.y / rowHeight)))
        return column * rows + row
    }

    private func drawLabels(_ context: GraphicsContext, x: CGFloat, rows: Int, rowHeight: CGFloat, column: Int, span: Int) {
        let perHour = 4 / span
        let step = rowHeight * CGFloat(perHour) < 14 ? perHour * 2 : max(1, perHour)
        for row in stride(from: 0, to: rows, by: max(1, step)) {
            let quarter = (column * rows + row) * span
            guard quarter % 4 == 0 else { continue }
            let text = Text(Days.clock(quarter)).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(Theme.muted)
            context.draw(text, at: CGPoint(x: x + label - 6, y: CGFloat(row) * rowHeight + 1), anchor: .topTrailing)
        }
    }

    private func drawColumn(_ context: GraphicsContext, log: DayLog, x: CGFloat, width: CGFloat, rows: Int,
                            rowHeight: CGFloat, firstCell: Int, span: Int) {
        var row = 0
        while row < rows {
            let cell = firstCell + row
            let parts = Array(log.q[(cell * span)..<((cell + 1) * span)])
            let uniform = parts.allSatisfy { $0 == parts[0] }
            if uniform {
                var end = row + 1
                while end < rows {
                    let next = Array(log.q[((firstCell + end) * span)..<((firstCell + end + 1) * span)])
                    guard next.allSatisfy({ $0 == parts[0] }) else { break }
                    end += 1
                }
                let rect = CGRect(x: x, y: CGFloat(row) * rowHeight + 1, width: width, height: CGFloat(end - row) * rowHeight - 2)
                if parts[0].isEmpty {
                    context.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Theme.taupe.opacity(0.16)))
                    for r in row..<end where (r - row) % 2 == 0 {
                        let q = Text("?").font(.system(size: min(13, rowHeight * 0.8), weight: .bold, design: .rounded)).foregroundColor(Theme.muted)
                        context.draw(q, at: CGPoint(x: x + 12, y: (CGFloat(r) + 0.5) * rowHeight))
                    }
                } else if let activity = store.diary.activity(parts[0]) {
                    context.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Color(hex: activity.color)))
                    if rect.height >= 14 {
                        var icon = context.resolve(Image(systemName: activity.symbol))
                        icon.shading = .color(Color.ink(on: activity.color))
                        let size = min(14, rowHeight * 0.8)
                        context.draw(icon, in: CGRect(x: x + 6, y: rect.minY + (min(rect.height, rowHeight) - size) / 2, width: size, height: size))
                        if rect.height >= rowHeight * 1.6 || width > 120 {
                            let name = Text(activity.name).font(.system(size: min(14, max(13, rowHeight * 0.75)), weight: .semibold)).foregroundColor(Color.ink(on: activity.color))
                            context.draw(name, at: CGPoint(x: x + 10 + size, y: rect.minY + min(rect.height, rowHeight) / 2), anchor: .leading)
                        }
                    }
                }
                row = end
            } else {
                let piece = width / CGFloat(span)
                for (index, id) in parts.enumerated() {
                    let rect = CGRect(x: x + CGFloat(index) * piece, y: CGFloat(row) * rowHeight + 1, width: piece - 1, height: rowHeight - 2)
                    let color = id.isEmpty ? Theme.taupe.opacity(0.16) : Color(hex: store.diary.activity(id)?.color ?? Diary.unloggedColor)
                    context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(color))
                }
                row += 1
            }
        }
        let marks = Set((log.photos ?? [:]).keys.filter { log.photos?[$0]?.isEmpty == false }.map { $0 / span })
        for row in 0..<rows {
            let cell = firstCell + row
            let y = CGFloat(row) * rowHeight
            if marks.contains(cell) {
                let size = min(11, rowHeight - 2)
                let rect = CGRect(x: x + width - size - 3, y: y + 1, width: size, height: size)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(Theme.chocolate))
                var camera = context.resolve(Image(systemName: "camera.fill"))
                camera.shading = .color(.white)
                context.draw(camera, in: rect.insetBy(dx: size * 0.15, dy: size * 0.15))
            } else if log.notes[cell * span] != nil {
                context.fill(Path(ellipseIn: CGRect(x: x + width - 9, y: y + rowHeight / 2 - 2.5, width: 5, height: 5)),
                             with: .color(.white))
            }
        }
    }
}

struct CellSheet: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    let ref: CellRef
    @State private var note = ""
    @State private var photoPaywall = false

    private var span: Int { ref.quarters.count }
    private var start: Int { ref.quarters.lowerBound }

    var body: some View {
        NavigationStack {
            Form {
                Section(L.t("cell.time")) {
                    Text("\(Days.clock(start)) – \(Days.clock(start + span))").font(.headline)
                }
                Section(L.t("cell.note")) {
                    TextField(L.t("cell.note.hint"), text: $note, axis: .vertical)
                        .accessibilityIdentifier("cell.note")
                }
                CellPhotos(day: ref.day, quarters: ref.quarters, photoPaywall: $photoPaywall)
                if span >= 2 {
                    Section(L.t("cell.split")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(store.diary.activities) { activity in
                                    Button {
                                        let half = start + span / 2
                                        store.change { $0.fill(ref.day, half..<(start + span), with: activity.id) }
                                    } label: { ActivityChip(activity: activity) }
                                }
                            }
                        }
                        Text(L.t("cell.split.hint")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(L.t("cell.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("done")) {
                        store.change { $0.setNote(ref.day, cell: start, note) }
                        dismiss()
                    }
                    .accessibilityIdentifier("cell.done")
                }
            }
            .onAppear { note = store.diary.log(ref.day).notes[start] ?? "" }
            .sheet(isPresented: $photoPaywall) { PaywallView(feature: .photos) }
        }
        .presentationDetents([.medium, .large])
    }
}
