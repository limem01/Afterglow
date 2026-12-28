// Test helper. Usage: pretend lock | unlock | touch | mouse | hide | check
import AppKit
func visible() -> Int32 { unsafeBitCast(dlsym(dlopen(nil, RTLD_NOW), "CGCursorIsVisible"), to: (@convention(c) () -> Int32).self)() }
let a = CommandLine.arguments[1]
if a == "mouse" { let p = CGEvent(source: nil)!.location; for i in 0..<6 { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x + CGFloat(i % 2), y: p.y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(30000) } }
else if a == "hide" { NSRunningApplication.runningApplications(withBundleIdentifier: "local.afterglow.app").first?.hide() }
else { DistributedNotificationCenter.default().postNotificationName(.init("local.afterglow.test.\(a)"), object: nil, userInfo: nil, deliverImmediately: true) }
print(a, "pointer visible", visible() != 0, "idle", CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!))
