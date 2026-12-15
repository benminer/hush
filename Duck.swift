import Foundation

struct Duck {
    var original: Int?
    var hybrid = false
    var level: Int?
    var last = 0
    var release: Double?
    var fade = 0.9
    var overridden = false

    mutating func step(active: Bool, now: Double, volume: Int) -> Int {
        if original != nil && last != volume {
            original = nil
            overridden = true
        }
        if !active { overridden = false }
        if overridden { return volume }
        if active {
            release = nil
            if original == nil { original = volume; fade = 0.9 }
        }
        guard let base = original else { return volume }
        let low = min(base, level ?? max(hybrid ? 8 : 5, Int((Double(base) * 0.05).rounded())))
        if active {
            last = min(volume, low)
        } else {
            if release == nil { release = now + 0.4 }
            let fraction = min(1, max(0, (now - release!) / fade))
            last = fraction == 0 ? volume : max(volume, low + Int(Double(base-low)*fraction))
            if last == base { original = nil }
        }
        return last
    }
}

func testDuck() {
    var d = Duck()
    var custom = Duck(level: 12)
    assert(custom.step(active: true, now: 0, volume: 24) == 12)
    assert(custom.step(active: false, now: 1, volume: 12) == 12)
    assert(custom.step(active: false, now: 3, volume: 12) == 24)
    var h = Duck(hybrid: true)
    assert(h.step(active: true, now: 0, volume: 24) == 8)
    assert(h.step(active: false, now: 1, volume: 8) == 8)
    assert(h.step(active: false, now: 3, volume: 8) == 24)
    for base in 0...24 {
        var quiet = Duck()
        assert(quiet.step(active: true, now: 0, volume: base) == min(base, 5))
    }
    var rounded = Duck(original: 24, last: 0)
    assert(rounded.step(active: true, now: 0, volume: 0) == 0)
    assert(rounded.step(active: false, now: 1, volume: 0) == 0)
    assert(rounded.step(active: false, now: 3, volume: 0) == 24)
    func tick(_ active: Bool, _ time: Double, _ volume: Int) -> Int {
        d.step(active: active, now: time, volume: volume)
    }
    assert(tick(true,0,80) == 5)
    assert(tick(true,0.05,5) == 5)
    assert(tick(false,1,5) == 5)
    assert(tick(false,1.3,5) == 5)
    assert(tick(false,1.9,5) > 5)
    assert(tick(true,2,d.last) == 5)
    assert(tick(true,2.05,5) == 5)
    assert(tick(false,3,5) == 5)
    assert(tick(false,5,5) == 80)
    assert(tick(true,6,80) == 5)
    assert(tick(true,7,30) == 30)
    assert(tick(false,8,30) == 30 && d.original == nil)
}

func music(_ body: String) throws -> Int {
    let source = """
    if application "Music" is not running then return -1
    tell application "Music"
        \(body)
        return sound volume
    end tell
    """
    var error: NSDictionary?
    guard let script = NSAppleScript(source: source) else { throw CocoaError(.executableLoad) }
    let value = script.executeAndReturnError(&error)
    if let error { throw NSError(domain: error.description, code: 1) }
    return Int(value.int32Value)
}

var duck = Duck()
let prefs = UserDefaults.standard
var eqAttempted = false
func updateMusic(active: Bool, quitting: Bool = false, mode: String = CommandLine.arguments.contains("--hybrid") ? "Hybrid" : "Volume", level: Int? = nil) throws {
    let now = ProcessInfo.processInfo.systemUptime
    if !active {
        restoreEQ()
        eqAttempted = false
    }
    if !active && duck.original == nil {
        duck.overridden = false
        return
    }
    if active && duck.overridden { return }
    if active && eqAttempted && mode == "EQ" { return }
    if active, let base = duck.original, duck.release == nil, duck.last <= min(base, duck.level ?? (duck.hybrid ? 8 : 5)) { return }
    let current = try music(duck.original == nil ? "if player state is not playing then return -1" : "")
    guard current >= 0 else { restoreEQ(); duck = Duck(); eqAttempted = false; return }
    if active && mode != "Volume" && !eqAttempted {
        eqAttempted = true
        duck.hybrid = startEQ()
    }
    if active && mode == "EQ" { return }
    var next = duck
    if active { next.level = mode == "Hybrid" && !next.hybrid ? 5 : level }
    let target = next.step(active: active, now: now, volume: current)
    let desired = quitting ? next.original ?? target : target
    if desired != current {
        #if MENU
        prefs.set([duck.original ?? current, desired], forKey: "restore")
        #endif
        let actual = try music("if sound volume is \(current) then set sound volume to \(desired)\ndelay 0.3")
        print("Music", current, "→", desired, "read back", actual)
        if abs(actual - desired) <= 1 { next.last = actual }
        else { next = Duck(overridden: true) }
    }
    duck = quitting ? Duck() : next
    #if MENU
    if duck.original == nil { prefs.removeObject(forKey: "restore") }
    #endif
}
