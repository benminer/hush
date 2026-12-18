import Foundation
import CoreAudio
import Synchronization

final class PlaybackSession: Sendable {
    static func target(source: String, native: Bool) -> String? {
        if source.hasPrefix("/") && source.hasSuffix(".app") { return source }
        if source == "Apple Music" { return native ? "Music" : nil }
        return source == "Chrome" ? "Google Chrome" : players.first { $0 == source }
    }

    let tape = TapeFeed()
    let app: String
    init(app: String) { self.app = app }

    let settings = Atomic<Int>(VoiceEQ.standard)
    let depth = Atomic<Int>(12)
    let keepConnected = Atomic<Bool>(false)
    let running = Atomic<Bool>(false)
    let active = Atomic<Bool>(true)
    let paused = Atomic<Bool>(false)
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
            fifo.settings.store(settings.load(ordering:.relaxed),ordering:.relaxed)
            fifo.depth.store(depth.load(ordering:.relaxed),ordering:.relaxed)
            fifo.active.store(on,ordering:.relaxed)
            if on || keepConnected.load(ordering:.relaxed) { release = nil }
            else if let end = release {
                if now >= end { break }
            } else { release = now + 1.4 }
            if now >= checkAt {
                let current = try Route()
                let playing = try outputs(app)
                if paused.load(ordering:.relaxed) && current.uid == route.uid && current.rate == route.rate {
                    checkAt = now + 0.5
                    continue
                }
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

// The render thread publishes paired levels, never audio samples. Only the UI allocates snapshots.
final class TapeFeed: Sendable {
    private final class Slot: Sendable {
        let pair = Atomic<UInt64>(0)
    }
    static let width = 50
    private let slots = (0...width).map { _ in Slot() }
    private let cursor = Atomic<Int>(0)

    func publish(input: Float, output: Float) {
        let index = cursor.load(ordering:.relaxed)
        let bits = UInt64(input.bitPattern) << 32 | UInt64(output.bitPattern)
        slots[index].pair.store(bits,ordering:.relaxed)
        cursor.store((index+1) % slots.count,ordering:.releasing)
    }

    func snapshot() -> [SIMD2<Float>] {
        let start = cursor.load(ordering:.acquiring)
        return (1...Self.width).map { i in
            let bits = slots[(start+i) % slots.count].pair.load(ordering:.relaxed)
            return SIMD2(Float(bitPattern:UInt32(bits >> 32)),Float(bitPattern:UInt32(truncatingIfNeeded:bits)))
        }
    }
}

func testTape() {
    let tape = TapeFeed()
    assert(tape.snapshot().allSatisfy { $0 == .zero })
    for i in 1...120 { tape.publish(input:Float(i),output:Float(i)/4) }
    let frozen = tape.snapshot()
    tape.publish(input:0,output:0)
    assert(frozen.first == SIMD2(71,17.75) && frozen.last == SIMD2(120,30))
    assert(tape.snapshot().last == .zero)
}
