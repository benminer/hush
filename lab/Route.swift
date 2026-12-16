import CoreAudio
import Foundation

struct Route {
    let uid: String
    let inputStreams: Int

    init() throws {
        guard let device = try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice).first, device != 0 else {
            throw NSError(domain:"Missing default output",code:1)
        }
        var address = AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyDeviceUID,mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue:value))
        try check(AudioObjectGetPropertyData(device,&address,0,nil,&size,&value),"Output UID")
        guard let value else { throw NSError(domain:"Missing output UID",code:1) }
        uid = value.takeRetainedValue() as String
        address.mSelector = kAudioDevicePropertyStreams
        address.mScope = kAudioDevicePropertyScopeInput
        try check(AudioObjectGetPropertyDataSize(device,&address,0,nil,&size),"Input streams")
        inputStreams = Int(size)/4
        guard inputStreams == 0 else { throw NSError(domain:"Use an output-only device for this lab",code:1) }
    }
}

func copyStereo(_ input: AudioBuffer, _ output: AudioBuffer) -> Bool {
    guard input.mNumberChannels == 2, output.mNumberChannels == 2,
          input.mDataByteSize == output.mDataByteSize, input.mDataByteSize > 0,
          let source = input.mData, let destination = output.mData else { return false }
    memcpy(destination,source,Int(input.mDataByteSize))
    return true
}

func testRoute() {
    let samples: [Float] = [-0.25,0.5,0.125,-0.125]
    var result = [Float](repeating:0,count:4)
    samples.withUnsafeBytes { source in
        result.withUnsafeMutableBytes { destination in
            let a = AudioBuffer(mNumberChannels:2,mDataByteSize:16,mData:UnsafeMutableRawPointer(mutating:source.baseAddress))
            var b = AudioBuffer(mNumberChannels:2,mDataByteSize:16,mData:destination.baseAddress)
            assert(copyStereo(a,b))
            b.mDataByteSize = 8
            assert(!copyStereo(a,b))
            b.mDataByteSize = 16
            b.mNumberChannels = 1
            assert(!copyStereo(a,b))
        }
    }
    assert(result == samples)
}
