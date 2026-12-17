import Foundation
import CoreAudio
import Synchronization

final class PlaybackSession: Sendable {
    static func target(browser: Bool, native: Bool) -> String? {
        browser ? "Google Chrome" : native ? "Music" : nil
    }

    let app: String
    init(app: String) { self.app = app }

    let depth = Atomic<Int>(12)
    let keepConnected = Atomic<Bool>(false)
    let running = Atomic<Bool>(false)
    let active = Atomic<Bool>(true)
    let cancelled = Atomic<Bool>(false)

    func run(_ fifo: StereoFIFO, route: Route, ids: [AudioObjectID], healthy: () -> Bool) throws -> Int {
        running.store(true,ordering:.relaxed)
        defer { running.store(false,ordering:.relaxed) }
        var sessions = 0
        var previous = false
        var lastFrames = 0
        var checkAt = ProcessInfo.processInfo.systemUptime + 1.5
        var release: Double?
        while !cancelled.load(ordering:.relaxed) {
            let now = ProcessInfo.processInfo.systemUptime
            let on = active.load(ordering:.relaxed)
            if on && !previous { sessions += 1 }
            previous = on
            fifo.depth.store(depth.load(ordering:.relaxed),ordering:.relaxed)
            fifo.active.store(on,ordering:.relaxed)
            if on || keepConnected.load(ordering:.relaxed) { release = nil }
            else if let end = release {
                if now >= end { break }
            } else { release = now + 1.4 }
            if now >= checkAt {
                let current = try Route()
                let playing = try outputs(app)
                if playing.isEmpty { return sessions }
                guard current.uid == route.uid, current.rate == route.rate,
                      playing.sorted() == ids.sorted(),
                      healthy(), fifo.rendered > lastFrames,
                      fifo.underruns.load(ordering:.relaxed) < 4 else {
                    throw NSError(domain:"Playback relay interrupted",code:1)
                }
                lastFrames = fifo.rendered
                checkAt = now + 0.5
            }
            Thread.sleep(forTimeInterval:0.025)
        }
        return sessions
    }
}
