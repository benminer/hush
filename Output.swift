import CoreAudio
import Foundation

struct Output: Equatable {
    enum Policy: String, CaseIterable {
        case auto = "Automatic", duck = "Always duck", bypass = "Never duck"
    }
    let uid: String
    let name: String
    let headphones: Bool
    var policy: Policy = .auto
    var bypass: Bool { policy == .auto ? headphones : policy == .bypass }
    var key: String { "output." + uid }

    static func current() -> Output? {
        guard let device = try? read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice).first,
              device != 0 else { return nil }
        func string(_ selector: UInt32) -> String? {
            var address = AudioObjectPropertyAddress(mSelector:selector,mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
            var value: Unmanaged<CFString>?
            var size = UInt32(MemoryLayout.size(ofValue:value))
            guard AudioObjectGetPropertyData(device,&address,0,nil,&size,&value) == noErr else { return nil }
            return value?.takeRetainedValue() as String?
        }
        guard let uid = string(kAudioDevicePropertyDeviceUID), !uid.isEmpty else { return nil }
        let name = string(kAudioObjectPropertyName) ?? "Audio output"
        let streams = (try? read(device,kAudioDevicePropertyStreams,scope:kAudioDevicePropertyScopeOutput)) ?? []
        let terminal = streams.first.flatMap { try? read($0,kAudioStreamPropertyTerminalType).first }
        let port = try? read(device,kAudioDevicePropertyDataSource,scope:kAudioDevicePropertyScopeOutput).first
        var result = Output(uid:uid,name:name,headphones:isHeadphone(name,terminal:terminal,port:port))
        result.policy = Policy(rawValue:prefs.string(forKey:result.key) ?? "") ?? .auto
        return result
    }

    static func isHeadphone(_ name: String, terminal: UInt32? = nil, port: UInt32? = nil) -> Bool {
        if terminal == kAudioStreamTerminalTypeHeadphones || port == kAudioStreamTerminalTypeHeadphones { return true }
        // Some Bluetooth devices expose only a generic terminal. Allow per-device overrides.
        return ["airpods","headphones","headset","earbuds","earphones","earpods","beats fit","powerbeats"]
            .contains { name.localizedCaseInsensitiveContains($0) }
    }

    static func test() {
        assert(isHeadphone("Ben’s AirPods Pro"))
        assert(isHeadphone("USB",terminal:kAudioStreamTerminalTypeHeadphones))
        assert(isHeadphone("Built-in",port:kAudioStreamTerminalTypeHeadphones))
        assert(!isHeadphone("Universal Audio Thunderbolt"))
        assert(!isHeadphone("Bluetooth Speaker"))
        var device = Output(uid:"a",name:"Test",headphones:true)
        assert(device.bypass)
        device.policy = .duck
        assert(!device.bypass)
        let other = Output(uid:"b",name:"Test",headphones:false,policy:.bypass)
        assert(other.bypass && other.key != device.key)
    }
}
