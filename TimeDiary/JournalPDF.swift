import SwiftUI
import UIKit

enum PDFBookRange: String, CaseIterable, Identifiable {
    case month, year, all
    var id: String { rawValue }

    func dates(in diary: Diary, today: String) -> [String] {
        diary.days.keys.filter { day in
            guard diary.log(day).hasContent else { return false }
            switch self {
            case .month: return day.prefix(7) == today.prefix(7)
            case .year: return day.prefix(4) == today.prefix(4)
            case .all: return true
            }
        }.sorted()
    }
}

enum JournalPDF {
    static func export(_ diary: Diary, days: [String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TimeDiary-\(UUID().uuidString).pdf")
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let bounds = page.insetBy(dx: 40, dy: 36)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: L.t("journal.pdf.title")]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)
        let colors = Dictionary(uniqueKeysWithValues: diary.activities.map { ($0.id, UIColor(Color(hex: $0.color))) })
        do {
            try renderer.writePDF(to: url) { context in
                for day in days {
                    autoreleasepool {
                        context.beginPage()
                        drawPage(day, diary: diary, bounds: bounds, colors: colors, context: context.cgContext)
                    }
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return url
    }

    private static func drawPage(_ day: String, diary: Diary, bounds: CGRect,
                                 colors: [String: UIColor], context: CGContext) {
        let log = diary.log(day)
        let date = Days.date(day)?.formatted(date: .long, time: .omitted) ?? day
        let ink = UIColor(red: 0.24, green: 0.21, blue: 0.19, alpha: 1)
        let neutral = UIColor(white: 0.89, alpha: 1)
        let title = NSAttributedString(string: date, attributes: [.font: UIFont.boldSystemFont(ofSize: 24), .foregroundColor: ink])
        title.draw(at: bounds.origin)
        let tickStyle: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium), .foregroundColor: ink]
        for quarter in stride(from: 0, to: DayLog.quarters, by: 24) {
            let x = bounds.minX + bounds.width * CGFloat(quarter) / CGFloat(DayLog.quarters)
            NSAttributedString(string: Days.clock(quarter), attributes: tickStyle).draw(at: CGPoint(x: x, y: bounds.minY + 43))
        }
        let slotWidth = bounds.width / 48
        for slot in 0..<48 {
            let x = bounds.minX + CGFloat(slot) * slotWidth
            let first = log.q[slot * 2]
            let second = log.q[slot * 2 + 1]
            let width = slotWidth - 0.65
            let same = first == second
            context.setFillColor((colors[first] ?? neutral).cgColor)
            context.fill(CGRect(x: x, y: bounds.minY + 57, width: same ? width : width / 2, height: 16))
            if !same {
                context.setFillColor((colors[second] ?? neutral).cgColor)
                context.fill(CGRect(x: x + width / 2, y: bounds.minY + 57, width: width / 2, height: 16))
            }
        }
        let photos = Array(log.photoNames().lazy.compactMap { PhotoFiles.image($0, maxSize: 1200) }.prefix(4))
        let tileHeight: CGFloat = 128
        let gap: CGFloat = 8
        let tileWidth = (bounds.width - gap) / 2
        let rows = (photos.count + 1) / 2
        let photoHeight = CGFloat(rows) * tileHeight + CGFloat(max(0, rows - 1)) * gap
        let photoY = bounds.maxY - photoHeight
        for (index, image) in photos.enumerated() {
            let x = bounds.minX + CGFloat(index % 2) * (tileWidth + gap)
            let y = photoY + CGFloat(index / 2) * (tileHeight + gap)
            let rect = CGRect(x: x, y: y, width: tileWidth, height: tileHeight)
            let scale = min(rect.width / image.size.width, rect.height / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            context.setFillColor(neutral.cgColor)
            context.fill(rect)
            image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
        if let journal = log.journal, !journal.isEmpty {
            let y = bounds.minY + 95
            let rect = CGRect(x: bounds.minX, y: y, width: bounds.width, height: photoY - y - 12)
            drawJournal(journal, in: rect, ink: ink)
        }
    }

    private static func drawJournal(_ journal: String, in rect: CGRect, ink: UIColor) {
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let compact = journal.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
        for text in [journal, compact] {
            for size in stride(from: 13.0, through: 7.0, by: -0.5) {
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineBreakMode = .byCharWrapping
                let body = NSAttributedString(string: text, attributes: [
                    .font: UIFont.systemFont(ofSize: CGFloat(size)), .foregroundColor: ink, .paragraphStyle: paragraph
                ])
                let fit = body.boundingRect(with: CGSize(width: rect.width, height: .greatestFiniteMagnitude), options: options, context: nil)
                if ceil(fit.height) <= rect.height {
                    body.draw(with: rect, options: options, context: nil)
                    return
                }
            }
        }
        NSAttributedString(string: compact, attributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: ink])
            .draw(with: rect, options: options, context: nil)
    }
}

struct JournalPDFSheet: View {
    @EnvironmentObject private var store: DiaryStore
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var generating = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ForEach(PDFBookRange.allCases) { range in
                    Button { export(range) } label: {
                        Label(L.t("journal.pdf.range." + range.rawValue), systemImage: "calendar")
                    }
                    .buttonStyle(JournalAction())
                    .disabled(generating)
                }
                if generating { ProgressView() }
                if let message { Text(message).font(.footnote).foregroundStyle(Theme.chocolate) }
                if let file {
                    ShareLink(item: file) { Label(L.t("journal.pdf.share"), systemImage: "square.and.arrow.up") }
                        .buttonStyle(JournalAction(fill: Color(hex: "#DBE6D6")))
                        .accessibilityIdentifier("journal.pdf.share")
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(Theme.cream.ignoresSafeArea())
            .navigationTitle(L.t("journal.pdf.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("close")) { dismiss() }.disabled(generating) }
            }
        }
        .interactiveDismissDisabled(generating)
        .onDisappear { if let file { try? FileManager.default.removeItem(at: file) } }
    }

    private func export(_ range: PDFBookRange) {
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        message = nil
        let diary = store.diary
        let dates = range.dates(in: diary, today: store.today)
        guard !dates.isEmpty else { message = L.t("journal.pdf.empty"); return }
        generating = true
        Task {
            defer { generating = false }
            do {
                file = try await Task.detached(priority: .userInitiated) {
                    try JournalPDF.export(diary, days: dates)
                }.value
            } catch {
                message = L.t("error.file")
            }
        }
    }
}
