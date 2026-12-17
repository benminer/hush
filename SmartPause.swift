import Foundation

struct SmartPause {
    var start: Double?
    var attempted = false
    var track: Int?
    var checkAt = 0.0

    mutating func update(recording: Bool, seconds: Int, now: Double, send: (String) throws -> Int = music) throws {
        if !recording {
            start = nil
            attempted = false
            if let id = track {
                guard try send(Self.match(id)) == 1 else { track = nil; return }
                let current = try send("")
                if current > 3 && !duck.overridden && (duck.original == nil || duck.last == current) {
                    let base = duck.original ?? current
                    prefs.set([base,3], forKey:"restore")
                    let low = try send(Self.match(id, action:"if sound volume is \(current) then set sound volume to 3\ndelay 0.3\nreturn sound volume"))
                    if low >= 0 && low <= 4 {
                        duck = Duck(original:base, level:low, last:low)
                    }
                }
                restoreEQ()
                if try send(Self.match(id, action:"play\nreturn 1")) == 1 {
                    duck.fade = 2.4
                    duck.release = ProcessInfo.processInfo.systemUptime
                    duck.level = duck.last
                }
                track = nil
            }
            return
        }
        if start == nil { start = now }
        if let id = track {
            if now >= checkAt {
                checkAt = now + 0.5
                if try send(Self.match(id)) != 1 { track = nil }
            }
        } else if !attempted && now - (start ?? now) >= Double(seconds) {
            attempted = true
            let id = try send("""
            if player state is not playing then return -1
            set songID to id of current track
            if songID ≤ 0 then return -1
            pause
            return songID
            """)
            if id > 0 { track = id; checkAt = now + 0.5 }
        }
    }

    static func match(_ id: Int, action: String = "return 1") -> String {
        """
        if player state is not paused then return -1
        if (id of current track) is not \(id) then return -1
        \(action)
        """
    }
}

func checkPause() throws {
    var pause = SmartPause()
    var calls = 0
    func tick(_ time: Double, _ recording: Bool, _ result: Int) throws {
        try pause.update(recording:recording, seconds:60, now:time) { _ in calls += 1; return result }
    }
    try tick(0,true,42)
    try tick(59,false,-1)
    try tick(60,true,42)
    try tick(119,true,42)
    assert(calls == 0)
    try tick(120,true,42)
    assert(pause.track == 42)
    try tick(121,true,-1)
    try tick(200,true,42)
    try tick(201,false,-1)
    assert(calls == 2 && pause.track == nil)
    try tick(202,true,-1)
    try tick(262,true,-1)
    try tick(263,false,-1)
    assert(calls == 3)
    try tick(264,true,42)
    try tick(324,true,42)
    var replies = [1,3,1]
    try pause.update(recording:false,seconds:60,now:325) { _ in replies.removeFirst() }
    assert(replies.isEmpty && pause.track == nil && duck.fade == 2.4)
    var fade = Duck(original:24,level:3,last:3,release:0,fade:2.4)
    assert(fade.step(active:false,now:1.2,volume:3) == 13)
    assert(fade.step(active:false,now:2.4,volume:13) == 24)
}

#if MENU
struct SpotifyPause {
    var start: Double?
    var attempted = false
    var track: String?
    var checkAt = 0.0

    mutating func update(_ recording: Bool, seconds: Int, now: Double,
                         send: (String) throws -> String? = spotifyCommand) throws {
        if !recording {
            start = nil
            attempted = false
        } else if start == nil { start = now }
        if let track {
            if recording && now < checkAt { return }
            checkAt = now + 0.5
            let id = track.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"")
            let result = try send("""
            if player state is not paused then return ""
            if (id of current track) is not "\(id)" then return ""
            \(recording ? "" : "play")
            return "ok"
            """)
            if !recording || result != "ok" { self.track = nil }
        } else if let start, !attempted, now - start >= Double(seconds) {
            attempted = true
            track = try send("""
            if player state is not playing then return ""
            set songID to id of current track
            if songID is missing value or songID is "" then return ""
            pause
            return songID
            """)
            checkAt = now + 0.5
        }
    }
}

func spotifyCommand(_ body: String) throws -> String? {
    guard let script = NSAppleScript(source:"""
    if application "Spotify" is not running then return ""
    tell application "Spotify"
        \(body)
    end tell
    """) else { throw CocoaError(.executableLoad) }
    var error: NSDictionary?
    let result = script.executeAndReturnError(&error).stringValue
    if error != nil { throw CocoaError(.executableRuntimeMismatch) }
    return result == "" ? nil : result
}

func checkSpotifyPause() throws {
    var p = SpotifyPause()
    try p.update(true,seconds:5,now:0) { _ in fatalError() }
    try p.update(true,seconds:5,now:4) { _ in fatalError() }
    try p.update(true,seconds:5,now:5) { _ in "song" }
    assert(p.track == "song")
    try p.update(false,seconds:5,now:6) { script in
        assert(script.contains("is not \"song\"") && script.contains("\nplay\n"))
        return "ok"
    }
    assert(p.track == nil && p.start == nil)
    try p.update(true,seconds:1,now:7) { _ in fatalError() }
    try p.update(true,seconds:1,now:8) { _ in "song" }
    try p.update(true,seconds:1,now:9) { _ in nil }
    try p.update(false,seconds:1,now:10) { _ in fatalError() }
}
#endif
