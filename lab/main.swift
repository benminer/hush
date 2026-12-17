import Foundation
import CoreAudio
if CommandLine.arguments.contains("--test") {
    testRoute()
    testFIFO()
    testDepth()
    testTape()
    testLiveLevels()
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
            if CommandLine.arguments.contains("--session-test") && ["Google Chrome","Music"].contains(app) {
                try report("Checking playback session for 36 seconds")
                let session = PlaybackSession(app:app)
                session.keepConnected.store(true,ordering:.relaxed)
                DispatchQueue.global().async {
                    while !session.running.load(ordering:.relaxed) { Thread.sleep(forTimeInterval:0.01) }
                    Thread.sleep(forTimeInterval:2)
                    session.active.store(false,ordering:.relaxed)
                    Thread.sleep(forTimeInterval:3)
                    session.active.store(true,ordering:.relaxed)
                    Thread.sleep(forTimeInterval:30)
                    session.keepConnected.store(false,ordering:.relaxed)
                    session.active.store(false,ordering:.relaxed)
                }
                try report(measure(ids,session:session))
            } else {
                try report(CommandLine.arguments.contains("--follow") ? "Following dictation for 30 seconds" : "Measuring for five seconds")
                try report(measure(ids))
            }
            exit(0)
        }
        Thread.sleep(forTimeInterval:0.5)
    }
    try report("Timed out waiting for active output")
} catch {
    try? report(String(describing:error))
    exit(1)
}
