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

    init(_ capacity: Int = 8192) {
        self.capacity = capacity
        data = .allocate(capacity: capacity * 2)
    }
    deinit { data.deallocate() }

    func push(_ buffer: AudioBuffer) -> Bool {
        guard buffer.mNumberChannels == 2, buffer.mDataByteSize % 8 == 0,
              let bytes = buffer.mData else { return false }
        let count = Int(buffer.mDataByteSize)/8
        let start = written.load(ordering:.relaxed)
        guard count > 0, start + count - consumed.load(ordering:.acquiring) <= capacity else { return false }
        let source = bytes.assumingMemoryBound(to:Float.self)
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
        for i in 0..<count {
            let offset = 2*((start+i)%capacity)
            left[i] = data[offset]
            right[i] = data[offset+1]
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
    if #available(macOS 27, *) {
        try engine.connectNode(node,to:engine.mainMixerNode,fromBus:0,toBus:0,format:stereo)
    } else {
        engine.connect(node,to:engine.mainMixerNode,format:stereo)
    }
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
