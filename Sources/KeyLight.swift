import Foundation

/// Turns the keyboard's light off during the lock screen show and back to where it was afterwards.
/// Uses a private part of macOS; where that is missing, nothing happens.
enum KeyLight {
    private typealias Get = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Set = @convention(c) (NSObject, Selector, Float, Int32, Bool, UInt64) -> Bool
    private static let get = NSSelectorFromString("brightnessForKeyboard:"), set = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
    private static let queue = DispatchQueue(label: "afterglow.keylight")      // talking to the system can take a moment
    private static let key = "keyLightBefore"                                  // kept on disk, in case the app stops while the light is off
    private static let client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let c = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init(), c.responds(to: get), c.responds(to: set) else { return nil }
        return c
    }()
    private static let keyboard: UInt64? = {
        let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard let c = client, c.responds(to: ids) else { return nil }
        return (c.perform(ids)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
    }()
    static var available: Bool { keyboard != nil }
    static var level: Float? {
        guard let c = client, let k = keyboard else { return nil }
        return unsafeBitCast(c.method(for: get), to: Get.self)(c, get, k)
    }
    private static func fade(to v: Float) {
        guard let c = client, let k = keyboard else { return }
        _ = unsafeBitCast(c.method(for: set), to: Set.self)(c, set, v, 500, false, k)
    }
    private(set) static var dark = false
    static func turnOff(_ on: Bool) {
        guard on != dark else { return }
        dark = on
        queue.async { on ? hide() : restore() }
    }
    /// The automatic setting may raise the light again when the room changes.
    static func keepOff() { if dark { queue.async { if let l = level, l > 0 { fade(to: 0) } } } }
    private static func hide() {
        guard let l = level, l > 0 else { return }
        UserDefaults.standard.set(l, forKey: key); fade(to: 0)
    }
    private static func restore() {
        guard let l = UserDefaults.standard.object(forKey: key) as? Float else { return }
        fade(to: l); UserDefaults.standard.removeObject(forKey: key)
    }
    /// At launch, and before quitting. Waits until it is done.
    static func recover() { dark = false; queue.sync { restore() } }
}
