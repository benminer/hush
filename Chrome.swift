import Foundation
import CoreAudio
import Synchronization

final class ChromeSession: Sendable {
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
            fifo.active.store(on,ordering:.relaxed)
            if on { release = nil }
            else if let end = release {
                if now >= end { break }
            } else { release = now + 1.4 }
            if now >= checkAt {
                let current = try Route()
                guard current.uid == route.uid, current.rate == route.rate,
                      try outputs("Google Chrome").sorted() == ids.sorted(),
                      healthy(), fifo.rendered > lastFrames,
                      fifo.underruns.load(ordering:.relaxed) < 4 else {
                    throw NSError(domain:"Chrome relay interrupted",code:1)
                }
                lastFrames = fifo.rendered
                checkAt = now + 0.5
            }
            Thread.sleep(forTimeInterval:0.025)
        }
        return sessions
    }
}
