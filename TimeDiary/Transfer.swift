import Foundation

enum CSV {
    static let header = "date,start,end,activity,note"

    static func export(_ diary: Diary) -> String {
        var lines = [header]
        for key in diary.days.keys.sorted() {
            let log = diary.log(key)
            var index = 0
            while index < DayLog.quarters {
                let id = log.q[index]
                var end = index + 1
                while end < DayLog.quarters && log.q[end] == id { end += 1 }
                if !id.isEmpty {
                    let name = diary.activity(id)?.name ?? id
                    let note = (index..<end).compactMap { log.notes[$0] }.joined(separator: " / ")
                    lines.append([key, Days.clock(index), Days.clock(end), name, note].map(escape).joined(separator: ","))
                }
                index = end
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    struct Result: Equatable { var rows = 0; var created = 0; var skipped = 0 }

    static func importText(_ text: String, into diary: inout Diary, at now: Date = .now) -> Result {
        var result = Result()
        for (number, line) in text.split(whereSeparator: \.isNewline).enumerated() {
            let fields = parse(String(line))
            if number == 0, fields.first?.lowercased() == "date" { continue }
            guard fields.count >= 4, Days.date(fields[0]) != nil,
                  let start = quarter(fields[1]), let end = quarter(fields[2]), end > start else {
                result.skipped += 1
                continue
            }
            let name = fields[3].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { result.skipped += 1; continue }
            let id: String
            if let found = diary.activities.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                id = found.id
            } else {
                id = "csv-" + UUID().uuidString.prefix(8).lowercased()
                let index = diary.activities.count % Diary.palette.count
                diary.activities.append(Activity(id: id, name: String(name.prefix(24)), color: Diary.palette[index],
                                                 symbol: Diary.symbols[index % Diary.symbols.count]))
                diary.settingsModified = now
                result.created += 1
            }
            diary.fill(fields[0], start..<end, with: id, onlyEmpty: true, at: now)
            if fields.count > 4, !fields[4].isEmpty { diary.setNote(fields[0], cell: start, fields[4], at: now) }
            result.rows += 1
        }
        return result
    }

    static func quarter(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...24).contains(hour), (0..<60).contains(minute), hour < 24 || minute == 0 else { return nil }
        return min(DayLog.quarters, hour * 4 + minute / 15)
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func parse(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        var iterator = Array(line).makeIterator()
        var pending: Character?
        while let char = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { current.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else { current.append(char) }
            } else if char == "\"" {
                quoted = true
            } else if char == "," {
                fields.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        fields.append(current)
        return fields
    }
}

enum ShareCode {
    static let prefix = "TD1:"
    static let maxActivities = 200
    private static let maxCodeBytes = 100_000

    private struct Item: Codable {
        var n: String
        var c: String
        var s: String

        var valid: Bool {
            !n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && n.count <= 24
                && !n.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
                && c.utf8.count == 7 && c.hasPrefix("#")
                && c.utf8.dropFirst().allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }
                && Diary.symbols.contains(s)
        }
    }

    static func make(_ activities: [Activity]) -> String? {
        guard (1...maxActivities).contains(activities.count) else { return nil }
        let items = activities.map { Item(n: $0.name, c: $0.color, s: $0.symbol) }
        guard items.allSatisfy(\.valid), let data = try? JSONEncoder().encode(items) else { return nil }
        let body = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        guard prefix.utf8.count + body.utf8.count <= maxCodeBytes else { return nil }
        return prefix + body
    }

    static func read(_ text: String) -> [Activity]? {
        guard text.utf8.count <= maxCodeBytes + 1024, let range = text.range(of: prefix) else { return nil }
        let body = text[range.upperBound...].prefix { !$0.isWhitespace }
        guard !body.isEmpty, prefix.utf8.count + body.utf8.count <= maxCodeBytes,
              body.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        let base64 = body.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padded = base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4)
        let keys: Set<String> = ["n", "c", "s"]
        guard let data = Data(base64Encoded: padded),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              (1...maxActivities).contains(object.count), object.allSatisfy({ Set($0.keys) == keys }),
              let items = try? JSONDecoder().decode([Item].self, from: data),
              items.allSatisfy(\.valid) else { return nil }
        return items.map { Activity(id: "code-" + UUID().uuidString.lowercased(), name: $0.n, color: $0.c, symbol: $0.s) }
    }

    static func merge(_ incoming: [Activity], into diary: inout Diary, limit: Int, at now: Date = .now) -> Int {
        var added = 0
        for activity in incoming where !diary.activities.contains(where: { $0.name.caseInsensitiveCompare(activity.name) == .orderedSame }) {
            guard diary.activities.count < limit else { break }
            diary.activities.append(activity)
            added += 1
        }
        if added > 0 { diary.settingsModified = now }
        return added
    }
}
