import Foundation

// Peaking biquad, transposed direct form II. Each SIMD lane holds one channel.
struct Bell {
    let b0, b1, b2, a2: Double
    private var z1 = SIMD2<Double>.zero
    private var z2 = SIMD2<Double>.zero

    init(rate: Double, hz: Double, db: Double, q: Double) {
        precondition(hz > 0 && hz < rate/2 && q > 0 && db <= 0)
        let angle = 2 * Double.pi * hz / rate
        let alpha = sin(angle) / (2*q)
        let gain = pow(10, db/40)
        let a0 = 1 + alpha/gain
        b0 = (1 + alpha*gain)/a0
        b1 = -2*cos(angle)/a0
        b2 = (1 - alpha*gain)/a0
        a2 = (1 - alpha/gain)/a0
    }

    func response(_ angle: Double) -> Double {
        func power(_ a: Double, _ c: Double) -> Double {
            let real = (a+c)*cos(angle)+b1
            let imaginary = (a-c)*sin(angle)
            return real*real + imaginary*imaginary
        }
        return 10*log10(power(b0,b2)/power(1,a2))
    }

    mutating func apply(_ x: SIMD2<Double>) -> SIMD2<Double> {
        let y = x*b0 + z1
        z1 = (x-y)*b1 + z2
        z2 = x*b2 - y*a2
        return y
    }
}

struct VoiceEQ {
    private var lower, presence, upper: Bell
    // Three bytes keep each preset change atomic on the render thread.
    static let standard = 0x050A06
    static func cut(_ settings: Int, _ band: Int) -> Int {
        min(18,(settings >> (8*band)) & 255)
    }
    func response(hz: Double, rate: Double) -> Double {
        let angle = 2 * Double.pi * hz / rate
        return lower.response(angle) + presence.response(angle) + upper.response(angle)
    }
    init(rate: Double, settings: Int = VoiceEQ.standard) {
        lower = Bell(rate:rate,hz:950,db:-Double(Self.cut(settings,0)),q:1.2)
        presence = Bell(rate:rate,hz:2200,db:-Double(Self.cut(settings,1)),q:1.4)
        upper = Bell(rate:rate,hz:3800,db:-Double(Self.cut(settings,2)),q:1.2)
    }

    mutating func apply(_ x: SIMD2<Double>) -> SIMD2<Double> {
        upper.apply(presence.apply(lower.apply(x)))
    }
}

func testVoiceEQ() {
    for rate in [44100.0,48000,96000] {
        for hz in [100.0,950,2200,3800,12000] {
            var eq = VoiceEQ(rate:rate)
            let expected = eq.response(hz:hz,rate:rate)
            assert(abs(VoiceEQ(rate:rate,settings:0).response(hz:hz,rate:rate)) < 0.001)
            var dry = 0.0, wet = 0.0
            for i in 0..<Int(rate/5) {
                let x = sin(2 * .pi * hz * Double(i)/rate)
                let y = eq.apply(SIMD2(x,0))
                assert(y.y == 0 && y.x.isFinite)
                if i >= Int(rate/10) { dry += x*x; wet += y.x*y.x }
            }
            let db = 10*log10(wet/dry)
            assert(abs(db-expected) < 0.05)
            if hz == 100 || hz == 12000 { assert(abs(db) < 0.6) }
            else { assert(db < (hz == 2200 ? -10 : -5)) }
            if rate == 48000 { print(String(format:"%.0f Hz: %.2f dB",hz,db)) }
        }
    }
}
