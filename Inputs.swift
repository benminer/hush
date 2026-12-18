import Foundation
import CoreAudio

import AppKit

let willowID = "com.seewillow.WillowMac"

func label(_ path: String, bundleID: String? = nil) -> String? {
    if bundleID == willowID { return "Willow Voice" }
    for app in ["Willow Voice", "Wispr Flow"] where path.contains("/\(app).app/") {
        return app
    }
    return nil
}

func changes(_ old: Set<String>, _ new: Set<String>) -> [String] {
    old.symmetricDifference(new).sorted().map { $0 + (new.contains($0) ? " INPUT ON" : " INPUT OFF") }
}

func read(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> [UInt32] {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
    var size: UInt32 = 0
    func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    try check(AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size))
    if size == 0 { return [] }
    var data = [UInt32](repeating: 0, count: Int(size)/4)
    try check(AudioObjectGetPropertyData(id, &address, 0, nil, &size, &data))
    return Array(data.prefix(Int(size)/4))
}

func appTitle(_ app: String) -> String {
    app.hasPrefix("/") ? URL(fileURLWithPath:app).deletingPathExtension().lastPathComponent : app
}

func belongsToApp(_ path: String, _ app: String) -> Bool {
    if app.hasPrefix("/") { return app.hasSuffix(".app") && path.hasPrefix(app + "/") }
    return path.contains("/\(app).app/")
}

func snapshot(triggers: [String] = []) throws -> Set<String> {
    let ids = try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
    var active = Set<String>()
    for id in ids {
        guard try read(id, kAudioProcessPropertyIsRunningInput).first == 1,
              let pid = try read(id, kAudioProcessPropertyPID).first else { continue }
        var path = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(Int32(bitPattern: pid), &path, UInt32(path.count))
        let executable = n > 0 ? String(cString:path) : ""
        let name = triggers.first(where:{ belongsToApp(executable,$0) }) ?? label(executable) ??
            label("",bundleID:NSRunningApplication(processIdentifier:Int32(bitPattern:pid))?.bundleIdentifier)
        active.insert(name ?? "Other input (PID \(pid))")
    }
    return active
}
