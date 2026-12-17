import CoreAudio
import Foundation
import Accelerate

struct Peak {
    var value: Float = 0
    var count = 0
    var copied = 0
    var missed = 0
    mutating func include(_ samples: UnsafePointer<Float>, _ n: Int) {
        guard n > 0 else { return }
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(n))
        value = max(value, peak)
        count += n
    }
    var result: String {
        if count == 0 { return "No samples received. Check system audio permission." }
        if value == 0 { return "Digital silence (\(count) samples)." }
        return String(format:"Signal detected • %.1f dBFS peak • %d samples", 20*log10(value),count)
    }
}

if CommandLine.arguments.contains("--test") {
    testRoute()
    testFIFO()
    testMonitorPair()
    testDynamics()
    testVoiceEQ()
    let isolated = aggregate(tapID:"test",outputUID:nil)
    assert(isolated[kAudioAggregateDeviceSubDeviceListKey] == nil)
    assert(isolated[kAudioAggregateDeviceMainSubDeviceKey] == nil)
    assert(isolated[kAudioAggregateDeviceTapListKey] != nil)
    var p = Peak()
    assert(p.result.hasPrefix("No samples"))
    p.include([0,0],2)
    assert(p.result.hasPrefix("Digital silence"))
    p.include([-0.5,0.1],2)
    assert(p.count == 4 && p.value == 0.5)
    print(p.result)
    exit(0)
}

func outputs(_ app: String) throws -> [AudioObjectID] {
    try read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).filter { id in
        guard try read(id,kAudioProcessPropertyIsRunningOutput).first == 1,
              let pid = try read(id,kAudioProcessPropertyPID).first else { return false }
        var path = [CChar](repeating:0,count:4096)
        return proc_pidpath(Int32(bitPattern:pid),&path,4096) > 0 && String(cString:path).contains("/\(app).app/")
    }
}
func check(_ status: OSStatus, _ stage: String) throws {
    if status != 0 { throw NSError(domain:stage,code:Int(status)) }
}
func aggregate(tapID: String, outputUID: String?) -> [String:Any] {
    var spec: [String:Any] = [
        kAudioAggregateDeviceNameKey:"Hush Meter",
        kAudioAggregateDeviceUIDKey:UUID().uuidString,
        kAudioAggregateDeviceIsPrivateKey:true,
        kAudioAggregateDeviceTapAutoStartKey:true,
        kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:tapID]]
    ]
    if let outputUID {
        spec[kAudioAggregateDeviceMainSubDeviceKey] = outputUID
        spec[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey:outputUID]]
    }
    return spec
}

func measure(_ ids: [AudioObjectID]) throws -> String {
    let follow = CommandLine.arguments.contains("--follow")
    let dynamic = follow || CommandLine.arguments.contains("--preview")
    let voice = dynamic || CommandLine.arguments.contains("--voice-eq")
    let route = try CommandLine.arguments.contains("--relay") ? Route() : nil
    let isolated = route != nil && (route?.direct == true || voice || route?.inputStreams != 0 || CommandLine.arguments.contains("--isolated"))
    let description: CATapDescription
    if let route, route.direct {
        description = CATapDescription(processes:ids,deviceUID:route.uid,stream:0)
    } else {
        description = CATapDescription(stereoMixdownOfProcesses:ids)
    }
    description.isPrivate = true
    description.muteBehavior = route == nil ? .unmuted : .mutedWhenTapped
    var tap: AudioObjectID = 0
    try check(AudioHardwareCreateProcessTap(description,&tap),"Create tap")
    defer { AudioHardwareDestroyProcessTap(tap) }
    let spec = aggregate(tapID:description.uuid.uuidString,outputUID:isolated ? nil : route?.uid)
    var device: AudioObjectID = 0
    try check(AudioHardwareCreateAggregateDevice(spec as CFDictionary,&device),"Create private device")
    defer { AudioHardwareDestroyAggregateDevice(device) }
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout.size(ofValue:format))
    var addr = AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreamFormat,mScope:kAudioDevicePropertyScopeInput,mElement:0)
    try check(AudioObjectGetPropertyData(device,&addr,0,nil,&size,&format),"Read format")
    guard format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
          format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { return "Unsupported format" }
    if route != nil && !isolated {
        var output = AudioStreamBasicDescription()
        addr.mScope = kAudioDevicePropertyScopeOutput
        try check(AudioObjectGetPropertyData(device,&addr,0,nil,&size,&output),"Read output format")
        guard format.mChannelsPerFrame == 2, format.mBytesPerFrame == 8,
              output.mChannelsPerFrame == 2, output.mBytesPerFrame == 8,
              output.mFormatID == format.mFormatID, output.mFormatFlags == format.mFormatFlags,
              output.mSampleRate == format.mSampleRate else { return "Relay needs matching stereo Float32 streams" }
    }
    guard !isolated || (format.mChannelsPerFrame >= 2 && format.mBytesPerFrame == 4 * format.mChannelsPerFrame) else { return "Expected stereo Float32 tap" }
    guard !voice || (route != nil && format.mSampleRate > 7600) else { return "Voice EQ requires --relay and a compatible sample rate" }
    let fifo = isolated ? StereoFIFO(eq:voice ? VoiceEQ(rate:format.mSampleRate) : nil, envelope:dynamic ? Envelope(rate:format.mSampleRate) : nil) : nil
    let channels = format.mChannelsPerFrame
    let engine = try fifo.map { try playback($0,rate:format.mSampleRate) }
    defer { engine?.stop() }
    let queue = DispatchQueue(label:"HushMeter.audio")
    var proc: AudioDeviceIOProcID?
    let meter = UnsafeMutablePointer<Peak>.allocate(capacity:1)
    meter.initialize(to:Peak())
    defer { meter.deinitialize(count:1); meter.deallocate() }
    try check(AudioDeviceCreateIOProcIDWithBlock(&proc,device,queue) { _,input,_,output,_ in
        if let fifo {
            guard input.pointee.mNumberBuffers == 1, fifo.push(input.pointee.mBuffers, channels:channels) else {
                meter.pointee.missed += 1
                return
            }
            meter.pointee.copied += 1
        } else if route != nil {
            guard input.pointee.mNumberBuffers == 1, output.pointee.mNumberBuffers == 1,
                  copyStereo(input.pointee.mBuffers,output.pointee.mBuffers) else {
                meter.pointee.missed += 1
                return
            }
            meter.pointee.copied += 1
        }
        for buffer in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating:input)) {
            if let bytes = buffer.mData {
                meter.pointee.include(bytes.assumingMemoryBound(to:Float.self),Int(buffer.mDataByteSize)/4)
            }
        }
    },"Register meter")
    guard let proc else { return "Missing IO callback" }
    defer { AudioDeviceDestroyIOProcID(device,proc) }
    try check(AudioDeviceStart(device,proc),"Start meter")
    var sessions = 0
    if dynamic, let fifo {
        let start = ProcessInfo.processInfo.systemUptime
        var previous = false
        repeat {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            if elapsed >= (follow ? 30 : 5) { break }
            let on: Bool
            if follow {
                do { on = dictating(try snapshot()) }
                catch {
                    fifo.active.store(false,ordering:.relaxed)
                    AudioDeviceStop(device,proc)
                    throw error
                }
            } else {
                on = elapsed >= 1 && elapsed < 3
            }
            if on != previous {
                fifo.active.store(on,ordering:.relaxed)
                if on { sessions += 1 }
                previous = on
            }
            Thread.sleep(forTimeInterval:0.025)
        } while true
        fifo.active.store(false,ordering:.relaxed)
        if follow { Thread.sleep(forTimeInterval:1.4) }
    } else {
        Thread.sleep(forTimeInterval:5)
    }
    try check(AudioDeviceStop(device,proc),"Stop meter")
    engine?.stop()
    let gain = voice ? (fifo?.gainReport ?? "") + " • " : ""
    let stats = fifo.map { "isolated • rendered \($0.rendered) frames • underruns \($0.underruns.load(ordering:.relaxed)) • " } ?? ""
    let summary = "Tap: \(channels) ch • " + (dynamic ? "Sessions: \(sessions) • " : "")
    return queue.sync { summary + gain + stats + "\(Int(format.mSampleRate)) Hz • " + meter.pointee.result + (route == nil ? "" : " • copied \(meter.pointee.copied), skipped \(meter.pointee.missed)") }
}
let app = CommandLine.arguments.dropFirst().first(where:{["Music","Google Chrome","Spotify"].contains($0)}) ?? "Music"
let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/HushMeter.log")
func report(_ text: String) throws {
    print(text)
    try "\(app) • \(text)\n".write(to:file,atomically:true,encoding:.utf8)
}
do {
    try report("Waiting up to 120 seconds for playback")
    for _ in 0..<240 {
        let ids = try outputs(app)
        if !ids.isEmpty {
            try report(CommandLine.arguments.contains("--follow") ? "Following dictation for 30 seconds" : "Measuring for five seconds")
            try report(measure(ids))
            exit(0)
        }
        Thread.sleep(forTimeInterval:0.5)
    }
    try report("Timed out waiting for active output")
} catch {
    try? report(String(describing:error))
    exit(1)
}
