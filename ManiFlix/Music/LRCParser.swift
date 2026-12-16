import Foundation

struct LRCWord: Equatable {
    let start: TimeInterval
    let end: TimeInterval?
    let text: String
}

struct LRCLine: Identifiable, Equatable {
    let id: Int
    let start: TimeInterval
    let text: String
    let words: [LRCWord]

    func activeWord(at time: TimeInterval) -> Int? {
        guard time.isFinite, let i = words.lastIndex(where: { $0.start <= time }) else { return nil }
        if let end = words[i].end, time >= end { return nil }
        return i
    }
}

enum LRCParser {
    enum Failure: Error { case invalidEncoding, tooLarge, noTimedLyrics }
    static let byteLimit = 1_048_576

    static func parse(data: Data) throws -> [LRCLine] {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        let utf16 = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        guard let text = String(data: data, encoding: utf16 ? .utf16 : .utf8) else {
            throw Failure.invalidEncoding
        }
        let lines = parse(text)
        guard lines.contains(where: { !$0.text.isEmpty }) else { throw Failure.noTimedLyrics }
        return lines
    }

    // A positive LRC offset advances the display. Work in milliseconds until the final conversion.
    static func parse(_ source: String) -> [LRCLine] {
        let rows = source.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            .split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
        var offset = 0
        for row in rows where row.lowercased().hasPrefix("[offset:") && row.hasSuffix("]") {
            let value = row.dropFirst(8).dropLast().trimmingCharacters(in: .whitespaces)
            if let ms = Int(value), (-86_400_000...86_400_000).contains(ms) { offset = ms }
        }
        var result: [LRCLine] = []
        for row in rows {
            var rest = row[...]
            var stamps: [Int] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]"),
                  let ms = milliseconds(rest[rest.index(after: rest.startIndex)..<close]) {
                stamps.append(ms)
                rest = rest[rest.index(after: close)...].drop(while: { $0.isWhitespace })
            }
            guard !stamps.isEmpty, rest.first != "[" else { continue }
            let parts = segments(String(rest), offset: offset)
            for ms in stamps {
                let start = seconds(ms, offset)
                // Repeated lines contain no independent absolute word timestamps.
                let words = stamps.count == 1 && (parts.words.first?.start ?? -1) >= start
                    ? parts.words : []
                result.append(LRCLine(id: result.count, start: start, text: parts.text, words: words))
            }
        }
        result.sort { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
        // A segment crossing the following line is unreliable. Keep line-level sync.
        var nextStart = Double.infinity
        for i in result.indices.reversed() {
            let line = result[i]
            if i + 1 < result.count, result[i + 1].start > line.start { nextStart = result[i + 1].start }
            if let last = line.words.last, last.start >= nextStart || (last.end ?? 0) > nextStart {
                result[i] = LRCLine(id: line.id, start: line.start, text: line.text, words: [])
            }
        }
        return result
    }

    static func activeIndex(in lines: [LRCLine], at time: TimeInterval) -> Int? {
        guard time.isFinite, time >= 0 else { return nil }
        var low = 0, high = lines.count
        while low < high {
            let mid = low + (high - low) / 2
            if lines[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? low - 1 : nil
    }

    private static func seconds(_ ms: Int, _ offset: Int) -> TimeInterval {
        Double(max(0, ms - offset)) / 1000
    }

    private static func milliseconds(_ stamp: Substring) -> Int? {
        let parts = stamp.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "." })
        guard (2...3).contains(parts.count), stamp.dropFirst(parts[0].count).first == ":",
              (1...5).contains(parts[0].count), parts[1].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0 >= "0" && $0 <= "9" } }),
              let min = Int(parts[0]), let sec = Int(parts[1]), sec < 60 else { return nil }
        let whole = (min * 60 + sec) * 1000
        guard parts.count == 3 else { return whole }
        guard (1...3).contains(parts[2].count), let fraction = Int(parts[2]) else { return nil }
        return whole + fraction * [100, 10, 1][parts[2].count - 1]
    }

    private static func segments(_ raw: String, offset: Int) -> (text: String, words: [LRCWord]) {
        var rest = raw[...]
        var text = ""
        var marks: [(start: Double, chunk: String)] = []
        var valid = true
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            let prefix = rest[..<open]
            if !prefix.isEmpty { text += prefix; valid = false }
            let marker = rest[rest.index(after: open)..<close]
            rest = rest[rest.index(after: close)...]
            guard let ms = milliseconds(marker) else {
                valid = false
                if !marker.contains(":") { text += "<\(marker)>" }
                continue
            }
            let stop = rest.firstIndex(of: "<") ?? rest.endIndex
            let chunk = String(rest[..<stop])
            rest = rest[stop...]
            text += chunk
            let start = seconds(ms, offset)
            if let previous = marks.last, previous.start >= start { valid = false }
            marks.append((start, chunk))
        }
        text += rest
        guard valid, rest.isEmpty, marks.count > 1 else { return (text, []) }
        var words: [LRCWord] = []
        for i in marks.indices {
            let mark = marks[i]
            if mark.chunk.isEmpty { continue }
            let end = i + 1 < marks.count ? marks[i + 1].start : nil
            words.append(LRCWord(start: mark.start, end: end, text: mark.chunk))
        }
        return (text, words)
    }
}
