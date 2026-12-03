import SwiftUI

enum JournalSearchRoute: Hashable { case search }

enum JournalMood {
    static let faces = ["😞", "🙁", "😐", "🙂", "😄"]
    static let colors = ["#F5DAD4", "#F1DBCB", "#F0E3C3", "#DBE6D6", "#D5E6ED"]
}

struct JournalIcon: View {
    let symbol: String
    var color = Theme.mist

    var body: some View {
        Image(systemName: symbol).font(.body.weight(.semibold))
            .frame(width: 36, height: 36)
            .foregroundStyle(Theme.chocolate)
            .background(color, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

struct JournalAction: ButtonStyle {
    var fill = Theme.mist.opacity(0.6)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.chocolate)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .background(fill, in: RoundedRectangle(cornerRadius: 14))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct JournalCard: View {
    @EnvironmentObject private var store: DiaryStore
    let day: String
    var isToday = false
    @State private var draft = ""
    @FocusState private var writing: Bool

    var body: some View {
        let log = store.diary.log(day)
        let names = log.photoNames()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                JournalIcon(symbol: "book.closed.fill")
                Text(L.t(isToday ? "journal.today" : "journal.title")).font(.headline)
                Spacer()
                if writing {
                    Button { writing = false } label: {
                        Label(L.t("done"), systemImage: "checkmark").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("journal.done")
                }
            }
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { value in
                    Button { store.change { $0.setMood(day, value == log.mood ? nil : value) } } label: {
                        Text(JournalMood.faces[value - 1]).font(.title2)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color(hex: JournalMood.colors[value - 1]), in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                if log.mood == value {
                                    RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.chocolate, lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.t("journal.mood.\(value)"))
                    .accessibilityIdentifier("journal.mood.\(value)")
                    .accessibilityAddTraits(log.mood == value ? .isSelected : [])
                }
            }
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(L.t("journal.hint")).foregroundStyle(Theme.chocolate.opacity(0.68))
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                TextEditor(text: $draft)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 7)
                    .frame(height: 66)
                    .focused($writing)
                    .accessibilityLabel(L.t("journal.title"))
                    .accessibilityIdentifier("journal.text")
            }
            .font(.subheadline)
            .background(Theme.cream.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            if writing || draft.count == Diary.journalLimit {
                Text(L.f("journal.count", draft.count, Diary.journalLimit))
                    .font(.caption).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            if !names.isEmpty { JournalPhotoStrip(names: names) }
            if isToday {
                Button {
                    Task { await store.importTodayPhotos() }
                } label: {
                    if store.importingTodayPhotos { ProgressView() }
                    else { Label(L.t("journal.auto"), systemImage: store.canTry(.autoPhotos) ? "photo.stack" : "lock.fill") }
                }
                .buttonStyle(JournalAction())
                .disabled(store.importingTodayPhotos)
            }
        }
        .foregroundStyle(Theme.chocolate)
        .card(.white)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.card")
        .onChange(of: log.journal, initial: true) { _, value in
            let saved = value ?? ""
            if draft != saved { draft = saved }
        }
        .onChange(of: draft) { _, value in
            let limited = String(value.prefix(Diary.journalLimit))
            if draft != limited { draft = limited }
            store.change { $0.setJournal(day, limited) }
        }
    }
}

struct AnniversaryCard: View {
    @EnvironmentObject private var store: DiaryStore

    var body: some View {
        if let day = Days.lastYear(store.today), let log = store.diary.days[day], log.hasContent {
            if store.hasPro {
                NavigationLink(value: day) {
                    HStack(spacing: 12) {
                        if let image = log.photoNames().first.flatMap({ PhotoFiles.image($0) }) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                                .accessibilityHidden(true)
                        } else {
                            JournalIcon(symbol: "clock.arrow.circlepath")
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L.t("journal.anniversary")).font(.headline)
                            let top = store.diary.totals([day]).sorted { $0.value > $1.value }.prefix(3)
                            if !top.isEmpty {
                                let total = CGFloat(top.reduce(0) { $0 + $1.value })
                                GeometryReader { size in
                                    let width = max(0, size.size.width - CGFloat(top.count - 1) * 4)
                                    HStack(spacing: 4) {
                                        ForEach(top, id: \.key) { id, quarters in
                                            if let activity = store.diary.activity(id) {
                                                Capsule().fill(Color(hex: activity.color))
                                                    .frame(width: width * CGFloat(quarters) / total)
                                                    .accessibilityLabel(activity.name + " " + Hours.text(quarters))
                                            }
                                        }
                                    }
                                }
                                .frame(height: 5)
                            }
                            if let journal = log.journal, !journal.isEmpty {
                                Text(String(journal.prefix(40))).font(.caption).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    }
                    .card(.white)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("journal.anniversary")
            } else {
                Button { store.paywall = .onThisDay } label: {
                    HStack(spacing: 10) {
                        JournalIcon(symbol: "lock.fill", color: Color(hex: "#F0E3C3"))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L.t("journal.anniversary")).font(.headline)
                            Text(L.t("journal.anniversary.locked")).font(.caption)
                        }
                        Spacer(minLength: 0)
                    }
                    .card(.white)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("journal.anniversary.locked")
            }
        }
    }
}

struct DayView: View {
    @EnvironmentObject private var store: DiaryStore
    let day: String
    @State private var editing: CellRef?

    var body: some View {
        let notes = store.diary.log(day).notes.sorted { $0.key < $1.key }
        ScrollView {
            VStack(spacing: 16) {
                TimelineGrid(day: day, selected: "", editing: $editing, allowsPainting: false)
                    .frame(height: store.diary.grain == .quarter ? 390 : 350)
                JournalCard(day: day)
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L.t("cell.note"), systemImage: "note.text").font(.headline)
                        ForEach(notes, id: \.key) { quarter, note in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(Days.clock(quarter)).font(.caption.monospacedDigit())
                                Text(note).font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(.white)
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.chocolate)
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle(Days.date(day)?.formatted(date: .abbreviated, time: .omitted) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $editing) { CellSheet(ref: $0) }
        .accessibilityIdentifier("journal.day")
    }
}

struct JournalSearch: View {
    @EnvironmentObject private var store: DiaryStore
    @State private var query = ""

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = matches(term)
        ScrollView {
            LazyVStack(spacing: 10) {
                if results.isEmpty {
                    ContentUnavailableView(L.t(term.isEmpty ? "journal.search.prompt" : "journal.search.empty"), systemImage: "text.magnifyingglass")
                }
                ForEach(results, id: \.day) { result in
                    NavigationLink(value: result.day) {
                        HStack(spacing: 12) {
                            JournalIcon(symbol: "note.text")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(Days.date(result.day)?.formatted(date: .abbreviated, time: .omitted) ?? result.day)
                                    .font(.subheadline.weight(.semibold))
                                Text(result.snippet).font(.subheadline).lineLimit(3)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }
                        .card(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("journal.search.result")
                }
            }
            .padding(16)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L.t("journal.search.prompt"))
        .foregroundStyle(Theme.chocolate)
        .background(Theme.cream.ignoresSafeArea())
        .navigationTitle(L.t("journal.search"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func matches(_ term: String) -> [(day: String, snippet: String)] {
        guard !term.isEmpty else { return [] }
        return store.diary.days.keys.sorted(by: >).compactMap { day in
            let log = store.diary.log(day)
            let texts = [log.journal ?? ""] + log.notes.sorted { $0.key < $1.key }.map(\.value)
            for text in texts {
                guard let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
                let before = text[..<range.lowerBound].suffix(22)
                let match = text[range].prefix(60)
                let after = text[range.upperBound...].prefix(38)
                let prefix = before.startIndex != text.startIndex ? "…" : ""
                let suffix = after.endIndex != text.endIndex || match.endIndex != range.upperBound ? "…" : ""
                return (day, prefix + String(before) + String(match) + String(after) + suffix)
            }
            return nil
        }
    }
}
