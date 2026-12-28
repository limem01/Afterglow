import Foundation
// Live check of the lyrics lookup. Run with ./test.sh
var bad = 0
for (t, a, d, exact) in [("Blinding Lights", "The Weeknd", 200.0, true), ("Self Love (Spider-Man: Across the Spider-Verse)", "Metro Boomin, Coi Leray", 189.0, false)] {
    let l = try await LyricsSource.fetch(title: t, artist: a, duration: d)
    let p = l?.phrases ?? []
    let words = p.flatMap(\.words)
    let ordered = zip(words, words.dropFirst()).allSatisfy { $0.start <= $1.start + 0.001 }
    let ok = p.count > 20 && ordered && (!exact || l!.exact)
    if !ok { bad += 1 }
    print(ok ? "ok  " : "FAIL", t, "phrases:", p.count, "word timing:", l?.exact ?? false, "ordered:", ordered)
    for x in p.prefix(5) { print("    ", String(format: "%.2f-%.2f", x.start, x.end), x.words.map(\.text).joined(separator: " ")) }
}
exit(bad == 0 ? 0 : 1)
