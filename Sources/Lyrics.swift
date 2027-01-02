import Foundation
import CryptoKit

struct Word { var text: String; var start: Double }
/// A few words shown together, the way the lyrics are staged on screen.
struct Phrase { var words: [Word]; var end: Double; var start: Double { words[0].start } }
struct Lyrics {
    var phrases: [Phrase] = []; var exact = false
    /// The word being sung now.
    func word(at t: Double) -> Word? { phrases.last { $0.start <= t }?.words.last { $0.start <= t } }
}

enum LyricsSource {
    private struct Entry: Decodable {
        var duration: Double?; var hasWordSync: Bool?; var syncedLyrics: String?; var lyricsfile: String?
    }

    /// Looks the song up on lrclib.net. Only the title and artist are sent.
    static func fetch(title: String, artist: String, duration: Double) async throws -> Lyrics? {
        let key = SHA256.hash(data: Data("\(title)|\(artist)|\(Int(duration))".utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "local.afterglow.app/lyrics")
        let file = folder.appending(path: key + ".json")
        if let d = try? Data(contentsOf: file), let l = pick(d, duration) { return l }
        var tries = [(title, artist)]
        let short = clean(title), lead = artist.components(separatedBy: CharacterSet(charactersIn: ",&")).first!.trimmingCharacters(in: .whitespaces)
        if short != title || lead != artist { tries.append((short, lead)) }
        for (t, a) in tries {
            var c = URLComponents(string: "https://lrclib.net/api/search")!
            c.queryItems = [.init(name: "track_name", value: t), .init(name: "artist_name", value: a)]
            var r = URLRequest(url: c.url!, timeoutInterval: 15)
            r.setValue("Afterglow/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: r)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            if let l = pick(data, duration) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: file)
                return l
            }
        }
        return nil
    }

    static func clean(_ t: String) -> String {
        var s = t.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
        if let r = s.range(of: " - ") { s = String(s[..<r.lowerBound]) }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? t : s
    }

    /// Best match of the same length, preferring real per-word timing.
    private static func pick(_ data: Data, _ duration: Double) -> Lyrics? {
        guard let all = try? JSONDecoder().decode([Entry].self, from: data) else { return nil }
        // A recognised song comes without its length, so then trust the service's own order.
        let near = duration <= 0 ? all : all.filter { abs(($0.duration ?? 0) - duration) <= 3 }
            .sorted { abs($0.duration! - duration) < abs($1.duration! - duration) }
        for e in near where e.hasWordSync == true {
            if let f = e.lyricsfile { let l = parseFile(f); if !l.isEmpty { return Lyrics(phrases: stage(l), exact: true) } }
        }
        for e in near { if let s = e.syncedLyrics { let l = parseLRC(s, duration > 0 ? duration : e.duration ?? 600); if !l.isEmpty { return Lyrics(phrases: stage(l)) } } }
        return nil
    }

    typealias Line = (words: [Word], end: Double)

    /// Reads the small, regular YAML layout that lrclib uses for per-word timing.
    static func parseFile(_ s: String) -> [Line] {
        func value(_ l: Substring) -> String {
            guard let c = l.firstIndex(of: ":") else { return "" }
            var v = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            if v.count >= 2, v.hasPrefix("'"), v.hasSuffix("'") { v = String(v.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'") }
            else if v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") { v = (try? JSONDecoder().decode(String.self, from: Data(v.utf8))) ?? String(v.dropFirst().dropLast()) }
            return v
        }
        var lines: [Line] = [], inLines = false, pending = "", end = 0.0, words: [Word] = []
        func flush() { let w = join(words); if !w.isEmpty { lines.append((w, max(end, w.last!.start + 0.3))) }; words = []; end = 0 }
        for l in s.split(separator: "\n") {
            if l.hasPrefix("lines:") { inLines = true; continue }
            guard inLines else { continue }
            if l.hasPrefix("- ") { flush() }
            else if l.hasPrefix("  end_ms:") { end = (Double(value(l)) ?? 0) / 1000 }
            else if l.hasPrefix("  - text:") { pending = value(l) }
            else if l.hasPrefix("    start_ms:"), let t = Double(value(l)) { words.append(Word(text: pending, start: t / 1000)) }
            else if !l.hasPrefix(" ") { break }
        }
        flush()
        return lines
    }

    /// Syllables arrive separately; a trailing space marks the end of a word.
    private static func join(_ parts: [Word]) -> [Word] {
        var out: [Word] = [], open = false
        for p in parts {
            let t = p.text.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { open = false; continue }
            if open, !p.text.hasPrefix(" ") { out[out.count - 1].text += t } else { out.append(Word(text: t, start: p.start)) }
            open = !p.text.hasSuffix(" ")
        }
        return out
    }

    /// Only line starts are known here, so words are spread by length at a natural singing pace.
    static func parseLRC(_ s: String, _ duration: Double) -> [Line] {
        var raw: [(Double, String)] = []
        for l in s.split(separator: "\n") {
            guard let m = l.firstMatch(of: #/^\[(\d+):(\d+(?:\.\d+)?)\](.*)$/#) else { continue }
            raw.append((Double(m.1)! * 60 + Double(m.2)!, m.3.trimmingCharacters(in: .whitespaces)))
        }
        raw.sort { $0.0 < $1.0 }
        return raw.enumerated().compactMap { i, r in
            let w = r.1.split(separator: " ").map(String.init)
            guard !w.isEmpty else { return nil }
            let next = i + 1 < raw.count ? raw[i + 1].0 : max(duration, r.0 + 3)
            let sizes = w.map { Double($0.count) + 1.5 }, total = sizes.reduce(0, +)
            let span = min((next - r.0) * 0.88, total * 0.115)
            var t = r.0
            return (zip(w, sizes).map { word, n in defer { t += span * n / total }; return Word(text: word, start: t) }, min(next, t + 1.2))
        }
    }

    static func stage(_ lines: [Line]) -> [Phrase] {
        var out: [Phrase] = []
        for l in lines {
            var part: [Word] = []
            for (i, w) in l.words.enumerated() {
                part.append(w)
                let size = part.map(\.text.count).reduce(0, +), rest = l.words.count - i - 1
                let pause = rest > 0 && l.words[i + 1].start - w.start > 1.1
                if rest == 0 || pause || ((size >= 22 || (size >= 12 && w.text.hasSuffix(","))) && rest > 1) {
                    out.append(Phrase(words: part, end: rest > 0 ? l.words[i + 1].start : l.end)); part = []
                }
            }
        }
        return out.sorted { $0.start < $1.start }
    }
}
