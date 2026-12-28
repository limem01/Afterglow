// Test helper. Usage: pretend lock | unlock | mouse | hide
import AppKit
let a = CommandLine.arguments[1]
if a == "mouse" { let p = CGEvent(source: nil)!.location; for i in 0..<6 { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x + CGFloat(i % 2), y: p.y), mouseButton: .left)!.post(tap: .cghidEventTap); usleep(30000) } }
else if a == "hide" { NSRunningApplication.runningApplications(withBundleIdentifier: "local.afterglow.app").first?.hide() }
else { DistributedNotificationCenter.default().postNotificationName(.init("local.afterglow.test.\(a)"), object: nil, userInfo: nil, deliverImmediately: true) }
print(a, "idle", CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!))
