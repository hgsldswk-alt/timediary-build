import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: DiaryStore
    @State private var editing: Activity?
    @State private var csvFile: URL?
    @State private var importing = false
    @State private var showCode = false
    @State private var shareCode: String?
    @State private var codeResult: (added: Int, needsUpgrade: Bool)?
    @State private var showPDF = false

    var body: some View {
        NavigationStack {
            Form {
                if !store.hasPro {
                    Section {
                        Button { store.paywall = .activities } label: {
                            HStack(spacing: 12) {
                                Hourglass(size: 44)
                                VStack(alignment: .leading) {
                                    Text(L.t("settings.pro")).font(.headline)
                                    Text(L.t("settings.pro.sub")).font(.subheadline).foregroundStyle(Theme.muted)
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.pro")
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { store.lockEnabled }, set: { on in
                        Task { await store.setDiaryLock(on) }
                    })) {
                        Label(L.t("journal.lock.setting"), systemImage: "lock.shield")
                    }
                    .accessibilityIdentifier("journal.lock.setting")
                    Button { if store.allow(.pdfBook) { showPDF = true } } label: {
                        Label(L.t("journal.pdf.title"), systemImage: "doc.richtext")
                    }
                    .accessibilityIdentifier("journal.pdf.export")
                } header: {
                    Text(L.t("journal.title"))
                } footer: {
                    Text(L.t("journal.photos.local")).font(.footnote).foregroundStyle(Theme.muted)
                }
                activities
                Section(L.t("settings.grain")) {
                    Picker(L.t("settings.grain"), selection: Binding(get: { store.diary.grain }, set: { grain in
                        if grain == .quarter && !store.allow(.quarterGrain) { return }
                        store.change { $0.grain = grain; $0.settingsModified = .now }
                    })) {
                        ForEach(Grain.allCases) { Text(L.f("grain.minutes", $0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                reminders
                Section(L.t("settings.data")) {
                    Toggle(L.t("settings.icloud"), isOn: Binding(get: { store.diary.cloud }, set: { store.setCloud($0) }))
                    Text(cloudText).font(.footnote).foregroundStyle(.secondary)
                    Button { exportCSV() } label: { Label(L.t("settings.export"), systemImage: "tablecells") }
                        .accessibilityIdentifier("settings.export")
                    Button { if store.allow(.csv) || store.hasPro { importing = true } } label: {
                        Label(L.t("settings.import"), systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("settings.import")
                    if !store.hasPro && store.canTry(.csv) {
                        Text(L.t("settings.csv.try")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button {
                        if let code = makeCode() {
                            UIPasteboard.general.string = code
                            store.notice = L.t("code.copied")
                        }
                    } label: {
                        Label(L.t("code.copy"), systemImage: "doc.on.doc")
                    }
                    .accessibilityIdentifier("settings.code.copy")
                    Button { shareCode = makeCode() } label: {
                        Label(L.t("settings.code.share"), systemImage: "person.2.wave.2")
                    }
                    .accessibilityIdentifier("settings.code.share")
                    Button { showCode = true } label: { Label(L.t("settings.code.import"), systemImage: "text.badge.plus") }
                        .accessibilityIdentifier("settings.code.import")
                } header: {
                    Text(L.t("settings.code"))
                } footer: {
                    Text(L.t("code.privacy"))
                }
                Section {
                    if store.hasPro {
                        Label(L.t("settings.pro.owned"), systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button(L.t("paywall.restore")) { Task { await store.restore() } }
                    }
                    if let url = URL(string: "mailto:2522855586@qq.com?subject=Time%20Diary%20\(Launch.version)%20Feedback") {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label(L.t("settings.feedback"), systemImage: "envelope")
                                Text(Launch.feedback).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings.feedback")
                    }
                    if let url = Launch.storeURL.map({ URL(string: $0.absoluteString + "?action=write-review")! }) {
                        Link(destination: url) { Label(L.t("settings.rate"), systemImage: "star") }
                    }
                } footer: {
                    Text(L.t("settings.privacy")).font(.footnote)
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, 48, for: .scrollContent)
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(L.t("settings.title"))
            .sheet(item: $editing) { ActivityEditor(activity: $0) }
            .sheet(isPresented: $showPDF) { JournalPDFSheet() }
            .sheet(item: Binding(get: { csvFile.map(FileItem.init) }, set: { csvFile = $0?.url })) { item in
                ShareSheet(items: [item.url])
            }
            .sheet(item: Binding(get: { shareCode.map(CodeItem.init) }, set: { shareCode = $0?.code })) { item in
                ShareSheet(items: [L.f("code.message", item.code)])
            }
            .sheet(isPresented: $showCode, onDismiss: showImportResult) {
                ActivityCodeImportView { codeResult = $0 }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { store.notice = L.t("import.bad"); return }
                var outcome = CSV.Result()
                store.change { outcome = CSV.importText(text, into: &$0) }
                store.notice = L.f("import.done", outcome.rows, outcome.created, outcome.skipped)
            }
        }
    }

    private func makeCode() -> String? {
        let code = ShareCode.make(store.diary.activities)
        if code == nil { store.notice = L.t("code.unavailable") }
        return code
    }

    private func showImportResult() {
        guard let result = codeResult else { return }
        codeResult = nil
        if result.needsUpgrade {
            store.paywall = .activities
        } else {
            store.notice = L.f("code.added", result.added)
        }
    }

    private var cloudText: String {
        switch store.cloudState {
        case .off: return L.t("cloud.off")
        case .checking: return L.t("cloud.checking")
        case .unavailable: return L.t("cloud.unavailable")
        case .failed: return L.t("cloud.failed")
        case .synced(let date): return L.f("cloud.synced", date.formatted(date: .omitted, time: .shortened))
        }
    }

    private var activities: some View {
        Section {
            ForEach(store.diary.activities) { activity in
                Button { editing = activity } label: {
                    HStack(spacing: 12) {
                        Image(systemName: activity.symbol).foregroundStyle(Color.ink(on: activity.color)).frame(width: 30, height: 30)
                            .background(Color(hex: activity.color), in: RoundedRectangle(cornerRadius: 8))
                        Text(activity.name).foregroundStyle(Theme.chocolate)
                        Spacer()
                        if let goal = store.diary.goals[activity.id] {
                            Text(L.f("goals.hours", Int(goal))).font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                }
                .accessibilityIdentifier("settings.activity." + activity.id)
            }
            .onMove { from, to in store.change { $0.activities.move(fromOffsets: from, toOffset: to); $0.settingsModified = .now } }
            .onDelete { offsets in
                let ids = offsets.map { store.diary.activities[$0].id }
                store.change { diary in ids.forEach { diary.removeActivity($0) } }
            }
            Button {
                if store.diary.activities.count >= Diary.freeActivities && !store.hasPro { store.paywall = .activities; return }
                let index = store.diary.activities.count
                editing = Activity(id: "a-" + UUID().uuidString.prefix(8).lowercased(), name: "",
                                   color: Diary.palette[index % Diary.palette.count], symbol: Diary.symbols[index % Diary.symbols.count])
            } label: { Label(L.t("settings.activity.add"), systemImage: "plus.circle.fill") }
            .accessibilityIdentifier("settings.activity.add")
        } header: {
            HStack { Text(L.t("settings.activities")); Spacer(); EditButton().font(.subheadline) }
        } footer: {
            Text(store.hasPro ? L.t("settings.activities.pro") : L.f("settings.activities.free", Diary.freeActivities))
        }
    }

    private var reminders: some View {
        Section(L.t("settings.reminders")) {
            Picker(L.t("settings.every"), selection: Binding(get: { store.diary.reminders.everyHours }, set: { value in
                store.change { $0.reminders.everyHours = value; $0.settingsModified = .now }
                if value > 0 { Task { _ = await store.reminders.request() } }
            })) {
                Text(L.t("settings.every.off")).tag(0)
                ForEach([1, 2, 3], id: \.self) { Text(L.f("settings.every.n", $0)).tag($0) }
            }
            if store.diary.reminders.everyHours > 0 {
                Stepper(L.f("settings.quiet", store.diary.reminders.quietStart, store.diary.reminders.quietEnd),
                        value: Binding(get: { store.diary.reminders.quietStart }, set: { v in store.change { $0.reminders.quietStart = (v + 24) % 24 } }), in: -1...24)
                Stepper(L.f("settings.quiet.end", store.diary.reminders.quietEnd),
                        value: Binding(get: { store.diary.reminders.quietEnd }, set: { v in store.change { $0.reminders.quietEnd = (v + 24) % 24 } }), in: -1...24)
                Text(L.t("settings.notify.hint")).font(.footnote).foregroundStyle(.secondary)
            }
            Toggle(L.t("settings.evening"), isOn: Binding(get: { store.diary.reminders.evening }, set: { on in
                store.change { $0.reminders.evening = on }
                if on { Task { _ = await store.reminders.request() } }
            }))
        }
    }

    private func exportCSV() {
        guard store.hasPro || store.allow(.csv) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TimeDiary-\(store.today).csv")
        do {
            try CSV.export(store.diary).write(to: url, atomically: true, encoding: .utf8)
            csvFile = url
        } catch { store.notice = L.t("error.file") }
    }
}

private struct ActivityCodeImportView: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var preview: [Activity]?
    @State private var error: String?
    let onImport: ((added: Int, needsUpgrade: Bool)) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("TD1:…", text: $input, axis: .vertical)
                        .lineLimit(2...4)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("code.field")
                        .onChange(of: input) { _, _ in
                            preview = nil
                            error = nil
                        }
                    HStack {
                        PasteButton(payloadType: String.self) { values in
                            if let text = values.first { input = text }
                        }
                        .accessibilityIdentifier("code.paste")
                        Spacer()
                        Button(L.t("code.preview")) {
                            preview = ShareCode.read(input)
                            error = preview == nil ? L.t("code.bad") : nil
                        }
                        .buttonStyle(.borderless)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("code.preview")
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
                if let preview {
                    Section {
                        ForEach(preview) { activity in
                            Label {
                                Text(activity.name)
                            } icon: {
                                Image(systemName: activity.symbol)
                                    .foregroundStyle(Color(hex: activity.color))
                            }
                        }
                    } header: {
                        Text(L.f("code.preview.count", preview.count))
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(L.t("settings.code.import"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("cancel")) { dismiss() }
                }
                if let preview {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L.t("import.go")) {
                            guard let result = store.importActivities(preview) else {
                                error = L.t("error.file")
                                return
                            }
                            onImport(result)
                            dismiss()
                        }
                        .accessibilityIdentifier("code.apply")
                    }
                }
            }
        }
    }
}

struct FileItem: Identifiable { let url: URL; var id: String { url.path } }
struct CodeItem: Identifiable { let code: String; var id: String { code } }

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ActivityEditor: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    @State var activity: Activity

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L.t("activity.name"), text: $activity.name).accessibilityIdentifier("activity.name")
                    ActivityChip(activity: Activity(id: activity.id, name: activity.name.isEmpty ? L.t("activity.name") : activity.name,
                                                    color: activity.color, symbol: activity.symbol))
                }
                Section(L.t("activity.color")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                        ForEach(Diary.palette, id: \.self) { hex in
                            Circle().fill(Color(hex: hex)).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Theme.chocolate, lineWidth: activity.color == hex ? 3 : 0).padding(-3))
                                .onTapGesture { activity.color = hex }
                        }
                    }
                }
                Section(L.t("activity.icon")) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Diary.symbols, id: \.self) { symbol in
                            Image(systemName: symbol).frame(width: 36, height: 36)
                                .background(activity.symbol == symbol ? Color(hex: activity.color) : Theme.cream, in: RoundedRectangle(cornerRadius: 9))
                                .foregroundStyle(activity.symbol == symbol ? Color.ink(on: activity.color) : Theme.chocolate)
                                .onTapGesture { activity.symbol = symbol }
                        }
                    }
                }
            }
            .navigationTitle(L.t("activity.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("done")) {
                        let trimmed = String(activity.name.trimmingCharacters(in: .whitespaces).prefix(24))
                        guard !trimmed.isEmpty else { return }
                        activity.name = trimmed
                        store.change { diary in
                            if let index = diary.activities.firstIndex(where: { $0.id == activity.id }) {
                                diary.activities[index] = activity
                            } else {
                                diary.activities.append(activity)
                            }
                            diary.settingsModified = .now
                        }
                        dismiss()
                    }
                    .accessibilityIdentifier("activity.done")
                }
            }
        }
    }
}
