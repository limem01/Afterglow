// Test helper. Usage: pretend lock | unlock | touch | pause | keys | light | mouse | hide | check
import AppKit
func visible() -> Int32 { unsafeBitCast(dlsym(dlopen(nil, RTLD_NOW), "CGCursorIsVisible"), to: (@convention(c) () -> Int32).self)() }
let a = CommandLine.arguments[1]
if a == "mouse" { let p = CGEvent(source: nil)!.location; for i in 0..<6 { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x + CGFloat(i % 2), y: p.y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(30000) } }
else if a == "keys" {   // which real events count as a touch
    var t = Touch(); func wait() { for _ in 0..<100 { _ = t.idle(); usleep(10000) }   // macOS reports events up to half a second late
     }
    wait(); usleep(300000); _ = t.idle(); let before = t.last
    for down in [true, false] {   // a media key with a number no real key has, so nothing reacts to it
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, subtype: 8, data1: (120 << 16) | ((down ? 0xA : 0xB) << 8), data2: -1)!.cgEvent!.post(tap: .cghidEventTap); usleep(40000); _ = t.idle()
    }
    wait(); print(t.last == before ? "ok   media key ignored" : "FAIL media key counted as a touch (or the Mac was in use)", "last media event", CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: 14)!))
    let p = CGEvent(source: nil)!.location
    for x in [2.0, 0] { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x + x, y: p.y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(20000) }
    wait(); print(t.last > before ? "ok   trackpad noticed" : "FAIL trackpad not noticed")
    let mid = t.last   // F13, which does nothing
    CGEvent(keyboardEventSource: nil, virtualKey: 0x69, keyDown: true)!.post(tap: .cghidEventTap); CGEvent(keyboardEventSource: nil, virtualKey: 0x69, keyDown: false)!.post(tap: .cghidEventTap)
    wait(); print(t.last > mid ? "ok   other key noticed" : "FAIL other key not noticed")
}
else if a == "light" { print("keyboard light", KeyLight.level ?? -1) }
else if a == "hide" { NSRunningApplication.runningApplications(withBundleIdentifier: "local.afterglow.app").first?.hide() }
else { DistributedNotificationCenter.default().postNotificationName(.init("local.afterglow.test.\(a)"), object: nil, userInfo: nil, deliverImmediately: true) }
print(a, "pointer visible", visible() != 0, "idle", CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!))
