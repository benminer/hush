import Foundation

func dictating(_ inputs: Set<String>) -> Bool {
    !inputs.isDisjoint(with: ["Willow Voice","Wispr Flow"])
}

struct Envelope {
    private let attack, release: Double
    private let hold: Int
    private var remaining = 0
    private(set) var mix = 0.0

    init(rate: Double) {
        attack = 1 / (rate * 0.075)
        release = 1 / (rate * 0.9)
        hold = Int(rate * 0.4)
    }

    mutating func next(_ active: Bool) -> Double {
        if active {
            remaining = hold
            mix = min(1, mix + attack)
        } else if remaining > 0 {
            remaining -= 1
        } else {
            mix = max(0, mix - release)
        }
        return mix * mix * (3 - 2 * mix)
    }
}

func testDynamics() {
    assert(!dictating(["Other input (PID 1)"]))
    assert(dictating(["Willow Voice","Wispr Flow"]))
    assert(dictating(["Wispr Flow"]))
    assert(dictating(["Willow Voice"]))
    for rate in [44100.0,48000,96000] {
        var e = Envelope(rate:rate)
        assert(e.next(false) == 0)
        assert(e.next(true) < 0.000001)
        for _ in 0...Int(rate*0.075) { _ = e.next(true) }
        assert(e.mix == 1)
        for _ in 0..<Int(rate*0.4) { assert(e.next(false) == 1) }
        for _ in 0..<Int(rate*0.45) { _ = e.next(false) }
        assert(abs(e.mix - 0.5) < 0.001)
        assert(e.next(true) > 0.5)
        for _ in 0...Int(rate*1.31) { _ = e.next(false) }
        assert(e.mix == 0)
    }
}
