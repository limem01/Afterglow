import AppKit

/// Knows when someone last used the trackpad or keyboard, not counting the media keys (play, next, previous, volume).
/// Counts events rather than reading times, which macOS updates only about twice a second.
/// Anything it cannot recognise counts as a touch, so the lock screen is never kept from its user.
struct Touch {
    private(set) var last = CACurrentMediaTime()
    private(set) var mediaKeys = 0
    private var seen = Touch.count(), lastMedia = -9.0, unknown: Double?
    private static let hands: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged, CGEventType(rawValue: 29)!]      // 29: fingers on the trackpad
    private static func count(_ t: CGEventType) -> UInt32 { CGEventSource.counterForEventType(.hidSystemState, eventType: t) }
    private static func count() -> (any: UInt32, media: UInt32, hands: [UInt32]) {
        (count(CGEventType(rawValue: ~0)!), count(CGEventType(rawValue: 14)!), hands.map(count))      // 14 is "system defined": the special keys
    }

    mutating func reset() { last = CACurrentMediaTime(); seen = Self.count(); unknown = nil }
    /// Call often. Returns the seconds since the last touch.
    mutating func idle() -> Double {
        let now = CACurrentMediaTime(), c = Self.count()
        if c.media != seen.media { mediaKeys += 1; lastMedia = now }
        if c.hands != seen.hands { last = now; unknown = nil } else if c.any != seen.any, c.media == seen.media, unknown == nil { unknown = now }
        // Media keys can bring a nameless event along. Without a media key nearby, a nameless event is a touch.
        if let u = unknown, now - u > 0.25 { if abs(u - lastMedia) > 0.5 { last = u }; unknown = nil }
        seen = c
        return now - last
    }
}
