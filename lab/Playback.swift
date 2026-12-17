import AVFoundation
import Synchronization

// One producer (the private tap) and one consumer (the output engine).
final class StereoFIFO: @unchecked Sendable {
    let capacity: Int
    private let data: UnsafeMutablePointer<Float>
    private let written = Atomic<Int>(0)
    private let consumed = Atomic<Int>(0)
    var rendered: Int { consumed.load(ordering:.acquiring) }
    let underruns = Atomic<Int>(0)
    private var primed = false
    let depth = Atomic<Int>(12)
    let active = Atomic<Bool>(false)
    private var envelope: Envelope?
    private var eq: VoiceEQ?
    let settings = Atomic<Int>(VoiceEQ.standard)
    private var applied = VoiceEQ.standard
    private var previousEQ: VoiceEQ?
    private let rate: Double
    private var blend = 1.0
    private var fullDry = 0.0, fullWet = 0.0
    private let tape: TapeFeed?
    private let interval: Int
    private var windowStart = 0
    private var previousDry = 0.0, previousWet = 0.0
    private var dry = 0.0, wet = 0.0
    // Read only after the output engine stops.
    var gainReport: String {
        guard dry > 0, wet > 0 else { return "No measurable EQ signal" }
        if fullDry > 0 && fullWet > 0 {
            return String(format:"Full effect %.2f dB • final mix %.2f",10*log10(fullWet/fullDry),envelope?.mix ?? 0)
        }
        return String(format:"RMS change %.2f dB",10*log10(wet/dry))
    }

    init(_ capacity: Int = 8192, eq: VoiceEQ? = nil, envelope: Envelope? = nil, tape: TapeFeed? = nil, rate: Double = 48000) {
        self.rate = rate
        self.tape = tape
        interval = Int(rate/24)
        self.envelope = envelope
        self.eq = eq
        self.capacity = capacity
        data = .allocate(capacity: capacity * 2)
    }
    deinit { data.deallocate() }

    func push(_ buffer: AudioBuffer, channels: UInt32 = 2) -> Bool {
        guard channels >= 2, channels <= 1024, buffer.mNumberChannels == channels, buffer.mDataByteSize % (4*channels) == 0,
              let bytes = buffer.mData else { return false }
        let count = Int(buffer.mDataByteSize)/4/Int(channels)
        let start = written.load(ordering:.relaxed)
        guard count > 0, start + count - consumed.load(ordering:.acquiring) <= capacity else { return false }
        let source = bytes.assumingMemoryBound(to:Float.self)
        if channels > 2 {
            for i in 0..<count {
                let j = 2*((start+i)%capacity)
                data[j] = source[i*Int(channels)]
                data[j+1] = source[i*Int(channels)+1]
            }
            written.store(start+count,ordering:.releasing)
            return true
        }
        let offset = start % capacity
        let first = min(count,capacity-offset)
        data.advanced(by:2*offset).update(from:source,count:2*first)
        data.update(from:source.advanced(by:2*first),count:2*(count-first))
        written.store(start+count,ordering:.releasing)
        return true
    }

    func pull(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let start = consumed.load(ordering:.relaxed)
        let available = written.load(ordering:.acquiring) - start
        guard available >= (primed ? count : max(count,min(1536,capacity/2))) else {
            left.update(repeating:0,count:count)
            right.update(repeating:0,count:count)
            if primed { underruns.wrappingAdd(1,ordering:.relaxed) }
            primed = false
            return
        }
        primed = true
        let on = active.load(ordering:.relaxed)
        let requested = settings.load(ordering:.relaxed)
        if eq != nil && previousEQ == nil && requested != applied {
            previousEQ = eq
            eq = VoiceEQ(rate:rate,settings:requested)
            applied = requested
            blend = 0
        }
        let gain = duckGain(depth.load(ordering:.relaxed))
        for i in 0..<count {
            let offset = 2*((start+i)%capacity)
            if eq != nil {
                let x = SIMD2(Double(data[offset]),Double(data[offset+1]))
                var y = eq!.apply(x)
                if previousEQ != nil {
                    let old = previousEQ!.apply(x)
                    blend = min(1,blend + 1/(rate*0.03))
                    y = old + (y-old)*blend
                    if blend == 1 { previousEQ = nil }
                }
                if let mix = envelope?.next(on) {
                    y = x + (y * gain - x) * mix
                    if mix == 1 {
                        fullDry += x.x*x.x + x.y*x.y
                        fullWet += y.x*y.x + y.y*y.y
                    }
                }
                dry += x.x*x.x + x.y*x.y
                wet += y.x*y.x + y.y*y.y
                left[i] = Float(y.x)
                right[i] = Float(y.y)
                continue
            }
            left[i] = data[offset]
            right[i] = data[offset+1]
        }
        let frames = start + count - windowStart
        if let tape, frames >= interval {
            let samples = Double(2*frames)
            tape.publish(input:Float(sqrt(max(0,dry-previousDry)/samples)),
                         output:Float(sqrt(max(0,wet-previousWet)/samples)))
            previousDry = dry
            previousWet = wet
            windowStart = start + count
        }
        consumed.store(start+count,ordering:.releasing)
    }
}

func playback(_ fifo: StereoFIFO, rate: Double) throws -> AVAudioEngine {
    let engine = AVAudioEngine()
    guard let stereo = AVAudioFormat(standardFormatWithSampleRate:rate,channels:2),
          engine.outputNode.outputFormat(forBus:0).channelCount >= 2 else {
        throw NSError(domain:"Stereo output unavailable",code:1)
    }
    let node = AVAudioSourceNode(format:stereo) { _,_,frames,list in
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        guard buffers.count == 2, let l = buffers[0].mData, let r = buffers[1].mData else { return kAudio_ParamError }
        fifo.pull(l.assumingMemoryBound(to:Float.self),r.assumingMemoryBound(to:Float.self),Int(frames))
        return noErr
    }
    engine.attach(node)
    #if compiler(>=6.4)
    if #available(macOS 27, *) {
        try engine.connectNode(node,to:engine.mainMixerNode,fromBus:0,toBus:0,format:stereo)
    } else {
        engine.connect(node,to:engine.mainMixerNode,format:stereo)
    }
    #else
    engine.connect(node,to:engine.mainMixerNode,format:stereo)
    #endif
    try engine.start()
    return engine
}

func testFIFO() {
    let fifo = StereoFIFO(4)
    var l = [Float](repeating:9,count:3), r = l
    fifo.pull(&l,&r,3)
    assert(l == [0,0,0] && r == l)
    var samples: [Float] = [1,-1,2,-2,3,-3]
    samples.withUnsafeMutableBytes { bytes in
        let buffer = AudioBuffer(mNumberChannels:2,mDataByteSize:24,mData:bytes.baseAddress)
        assert(fifo.push(buffer))
        assert(!fifo.push(buffer))
        fifo.pull(&l,&r,3)
        assert(l == [1,2,3] && r == [-1,-2,-3])
        assert(fifo.push(buffer))
        fifo.pull(&l,&r,3)
        assert(l == [1,2,3] && r == [-1,-2,-3])
        fifo.pull(&l,&r,3)
        assert(l == [0,0,0] && fifo.underruns.load(ordering:.relaxed) == 1)
    }
}

func testMonitorPair() {
    let fifo = StereoFIFO(4)
    var frames: [Float] = [1,-1] + Array(repeating:9,count:8) + [2,-2] + Array(repeating:8,count:8)
    frames.withUnsafeMutableBytes { bytes in
        let b = AudioBuffer(mNumberChannels:10,mDataByteSize:80,mData:bytes.baseAddress)
        assert(!fifo.push(b))
        assert(fifo.push(b,channels:10))
    }
    var l: [Float] = [0,0], r = l
    fifo.pull(&l,&r,2)
    assert(l == [1,2] && r == [-1,-2])
}

func duckGain(_ depth: Int) -> Double {
    pow(10.0, -Double(min(24,max(0,depth)))/20)
}

func testDepth() {
    assert(duckGain(-1) == 1)
    assert(abs(duckGain(12) - 0.251189) < 0.000001)
    assert(duckGain(25) == duckGain(24))
}

func testLiveLevels() {
    let tape = TapeFeed()
    let fifo = StereoFIFO(eq:VoiceEQ(rate:48000),envelope:Envelope(rate:48000),tape:tape)
    var signal = (0..<4000).map { Float(0.25*sin(Double($0/2)*Double.pi/12)) }
    var left = [Float](repeating:0,count:2000), right = left
    func render(_ on: Bool, blocks: Int) -> SIMD2<Float> {
        fifo.active.store(on,ordering:.relaxed)
        for _ in 0..<blocks {
            signal.withUnsafeMutableBytes { bytes in
                assert(fifo.push(AudioBuffer(mNumberChannels:2,mDataByteSize:16000,mData:bytes.baseAddress)))
            }
            fifo.pull(&left,&right,2000)
        }
        return tape.snapshot().last!
    }
    let before = render(false,blocks:1)
    assert(before.x > 0.17 && before.x == before.y)
    let during = render(true,blocks:4)
    assert(during.x == before.x && during.y > 0 && during.y < before.x/8)
    fifo.settings.store(0,ordering:.relaxed)
    let flat = render(true,blocks:2)
    assert(abs(flat.y/flat.x - Float(duckGain(12))) < 0.001)
    assert(render(false,blocks:34) == before)
}
