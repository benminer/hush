import AppKit
import ApplicationServices

func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value as? T
}

struct Equalizer {
    let toggle: AXUIElement
    let popup: AXUIElement
    static let preset = "Hush Voice"
    var selection: String? { attribute(popup, "AXValue") ?? attribute(popup, "AXTitle") }
    var enabled: Int? { attribute(toggle, "AXValue") }
    static func find() -> Equalizer? {
        guard AXIsProcessTrusted(), let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first?.processIdentifier,
              let windows: [AXUIElement] = attribute(AXUIElementCreateApplication(pid), "AXWindows"),
              let window = windows.first(where: { attribute($0,"AXTitle") as String? == "Equalizer" }),
              let children: [AXUIElement] = attribute(window,"AXChildren"),
              let toggle = children.first(where: { attribute($0,"AXRole") as String? == "AXCheckBox" }),
              let popup = children.first(where: { attribute($0,"AXRole") as String? == "AXPopUpButton" }) else { return nil }
        return Equalizer(toggle: toggle, popup: popup)
    }
    func set(_ on: Bool) -> Bool {
        guard selection == Self.preset, let state = enabled else { return false }
        if state == (on ? 1 : 0) { return true }
        guard AXUIElementPerformAction(toggle, "AXPress" as CFString) == .success else { return false }
        Thread.sleep(forTimeInterval: 0.04)
        return enabled == (on ? 1 : 0)
    }
}

var ownedEQ: Equalizer?
func restoreEQ() {
    guard let eq = ownedEQ else { return }
    if eq.set(false) { print("EQ off") }
    else { print("Check Music Equalizer. Its window or preset changed.") }
    ownedEQ = nil
}

func startEQ() -> Bool {
    guard let eq = Equalizer.find(), eq.selection == Equalizer.preset, eq.enabled == 0 else {
        print("Volume only. Check Terminal Accessibility access and leave Music Equalizer open on Hush Voice with On unchecked.")
        return false
    }
    ownedEQ = eq
    guard eq.set(true) else { restoreEQ(); return false }
    print("EQ on • Hush Voice")
    return true
}
