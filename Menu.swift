import SwiftUI
import ServiceManagement
import ApplicationServices

@main enum Launcher {
    static func main() {
        if CommandLine.arguments.contains("--test") { HushApp.runChecks(); return }
        HushApp.main()
    }
}
struct HushApp: App {
    @NSApplicationDelegateAdaptor(Controller.self) var controller
    static func runChecks() {
        if CommandLine.arguments.contains("--test") {
            testDuck()
            testDynamics()
            testFIFO()
            testMonitorPair()
            testVoiceEQ()
            try! checkPause()
            assert(label("/Applications/Willow Voice.app/Contents/MacOS/Willow") == "Willow Voice")
            assert(label("/Applications/Wispr Flow.app/Contents/Helper") == "Wispr Flow")
            assert(label("/Applications/Music.app/Contents/Music") == nil)
            print("Checks passed")
            exit(0)
        }
    }
    var body: some Scene { Settings { EmptyView() } }
}

final class Controller: NSObject, NSApplicationDelegate, ObservableObject {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let panel = NSPopover()
    @Published var status = "Listening for dictation"
    @Published var warning = ""
    @Published var preview = false
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var message = ""
    @Published var expanded = false
    @Published var bands = [0,0,0,-2,-5,-9,-12,-9,-3,0]
    @Published var trusted = AXIsProcessTrusted()
    @Published var recovery = prefs.array(forKey: "restore") as? [Int]
    var until = Date.distantPast
    var busy = false
    var chrome: ChromeSession?
    var chromeAttempted = false
    var chromeRetry = Date.distantPast
    var chromeBlocked = false
    @Published var chromeStatus = "Ready"

    func updateChrome(_ on: Bool, selected: Bool) {
        let keep = selected && prefs.bool(forKey:"keepChrome")
        if !on { chromeAttempted = false }
        if !keep { chromeBlocked = false }
        if let chrome {
            chrome.keepConnected.store(keep,ordering:.relaxed)
            if chrome.running.load(ordering:.relaxed) {
                let state = on ? "Processing Chrome" : keep ? "Chrome connected" : "Fading back in…"
                if chromeStatus != state { chromeStatus = state }
            }
            chrome.active.store(on,ordering:.relaxed)
            if !selected { chrome.cancelled.store(true,ordering:.relaxed) }
            return
        }
        guard selected, (on || (keep && !chromeBlocked)), Date() >= chromeRetry, !chromeAttempted else { return }
        chromeAttempted = true
        let session = ChromeSession()
        session.active.store(on,ordering:.relaxed)
        session.keepConnected.store(keep,ordering:.relaxed)
        chrome = session
        if on { chromeStatus = "Connecting…" }
        DispatchQueue.global(qos:.userInitiated).async {
            let result: String
            let waiting: Bool
            do {
                let ids = try outputs("Google Chrome")
                if ids.isEmpty { waiting = true; result = "Waiting for Chrome playback" }
                else {
                    let report = try measure(ids,session:session)
                    waiting = false
                    result = report.contains("rendered") ? "Ready" : report
                }
            } catch { waiting = false; result = "Relay stopped. Check audio access and output." }
            DispatchQueue.main.async {
                self.chromeBlocked = !waiting && result != "Ready"
                self.chromeRetry = Date().addingTimeInterval(waiting ? 0.75 : 0)
                self.chrome = nil
                self.chromeStatus = result
            }
        }
    }
    var pause = SmartPause()
    var lastCheck = Date.distantPast
    var retry = Date.distantPast
    @Published var active = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        prefs.register(defaults: ["smartPause":true,"seconds":60,"enabled":true,"mode":"Hybrid","Willow Voice":true,"Wispr Flow":true,"Hybrid":8,"Volume":5])
        item.button?.image = NSImage(systemSymbolName:"waveform", accessibilityDescription:"Hush")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        panel.behavior = .transient
        panel.contentViewController = NSHostingController(rootView: Panel(c:self))
        let timer = Timer(timeInterval:0.075,repeats:true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode:.common)
        if !trusted || !prefs.bool(forKey:"opened") || recovery != nil { toggle(); prefs.set(true,forKey:"opened") }
    }
    @objc func toggle() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item.button else { return }
        NSApp.activate(ignoringOtherApps:true)
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func applicationWillTerminate(_ note: Notification) {
        chrome?.cancelled.store(true,ordering:.relaxed)
        try? pause.update(recording:false, seconds:60, now:0)
        try? updateMusic(active:false,quitting:true)
    }
    func tick() {
        guard !busy, recovery == nil, Date() >= retry else { return }
        busy = true
        defer { busy = false }
        if Date().timeIntervalSince(lastCheck) > 1 {
            lastCheck = Date()
            if trusted != AXIsProcessTrusted() { trusted.toggle() }
        }
        do {
            let enabled = prefs.bool(forKey:"enabled")
            let mode = prefs.string(forKey:"mode") ?? "Hybrid"
            let inputs = enabled ? try snapshot().filter { prefs.bool(forKey:$0) && ["Willow Voice","Wispr Flow"].contains($0) } : []
            if preview && (!enabled || Date() >= until) { preview = false }
            let on = preview || !inputs.isEmpty
            if on != active {
                active = on
                item.button?.image = NSImage(systemSymbolName:on ? "waveform.circle.fill" : "waveform",accessibilityDescription:"Hush")
            }
            let browser = prefs.string(forKey:"source") == "Chrome"
            updateChrome(on, selected:enabled && browser)
            let timed = !browser && !inputs.isEmpty && prefs.bool(forKey:"smartPause")
            try pause.update(recording:timed, seconds:max(1,prefs.integer(forKey:"seconds")), now:ProcessInfo.processInfo.systemUptime)
            try updateMusic(active:on && !browser,quitting:!enabled || browser,mode:mode,level:max(1,min(100,prefs.integer(forKey:mode))))
            var text = enabled ? "Listening for dictation" : "Paused"
            if on {
                text = preview ? "Preview" : inputs.sorted().joined(separator:" + ")
                text += browser ? " · Chrome" : pause.track != nil ? " · Music paused" : ownedEQ != nil ? " · EQ on" : duck.original != nil ? " · Volume only" : " · No effect"
            }
            if text != status { status = text }
            if !warning.isEmpty && !on { warning = "" }
        } catch {
            updateChrome(false,selected:false)
            warning = "Check Music access in Privacy & Security → Automation, and check the Music slider."
            retry = Date().addingTimeInterval(2)
            try? pause.update(recording:false, seconds:60, now:0)
            try? updateMusic(active:false,quitting:true)
        }
    }
}

struct Panel: View {
    @ObservedObject var c: Controller
    @AppStorage("keepChrome") var keepChrome = false
    @AppStorage("source") var source = "Apple Music"
    @AppStorage("enabled") var enabled = true
    @AppStorage("smartPause") var smartPause = true
    @AppStorage("seconds") var seconds = 60
    @AppStorage("mode") var mode = "Hybrid"
    @AppStorage("Hybrid") var hybrid = 8
    @AppStorage("Volume") var volume = 5
    @AppStorage("Willow Voice") var willow = true
    @AppStorage("Wispr Flow") var wispr = true
    let labels = ["32","64","125","250","500","1k","2k","4k","8k","16k"]
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Image(systemName:"waveform").font(.title).foregroundStyle(.teal)
                VStack(alignment:.leading) {
                    Text("Hush").font(.title2.bold())
                    Text(c.status).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Enabled",isOn:$enabled).labelsHidden().toggleStyle(.switch)
            }
            if let saved = c.recovery, saved.count == 2 {
                Text("Hush closed unexpectedly. Check Music’s EQ and volume.")
                HStack {
                    Button("Restore volume to \(saved[0])") {
                        do {
                            let result = try music("if sound volume is \(saved[1]) then set sound volume to \(saved[0])\ndelay 0.3")
                            if result == saved[0] { dismissRecovery() } else { c.message = "Volume changed. Check Music." }
                        } catch { c.message = "Couldn’t access Music." }
                    }
                    Button("Keep current",action:dismissRecovery)
                }
            }
            Divider()
            Picker("Source",selection:$source) {
                Text("Apple Music").tag("Apple Music")
                Text("Chrome").tag("Chrome")
            }.pickerStyle(.segmented).disabled(c.active)
            if source == "Chrome" {
                Label("Voice EQ and −12 dB ducking",systemImage:"waveform")
                Text("Applies to all playing Chrome tabs. Start playback before dictating.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Toggle("Keep Chrome connected",isOn:$keepChrome)
                Text("Keeps Chrome audio flowing through Hush between dictations to reduce clicks. No audio is saved.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Text(c.chromeStatus).font(.callout)
            } else {
                Picker("Mode",selection:$mode) {
                    ForEach(["Volume","EQ","Hybrid"],id:\.self) { Text($0) }
                }.labelsHidden().pickerStyle(.segmented).disabled(c.active)
                if mode != "EQ" {
                    let value = mode == "Hybrid" ? $hybrid : $volume
                    HStack { Text("Music during dictation"); Spacer(); Text("\(value.wrappedValue) / 100").monospacedDigit().foregroundStyle(.secondary) }
                    Slider(value:Binding(get:{Double(value.wrappedValue)},set:{value.wrappedValue = Int($0)}),in:2...100,step:1) { Text("Music volume") }
                        .disabled(c.active)
                }
                if mode != "Volume" {
                    if !c.trusted {
                        Button("Allow Hush to control EQ…") {
                            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                    Text("Keep Music → Window → Equalizer open on Hush Voice with On unchecked.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    DisclosureGroup("Hush Voice EQ",isExpanded:$c.expanded) {
                        VStack(spacing:3) {
                            ForEach(0..<10,id:\.self) { i in
                                HStack {
                                    Text(labels[i]).frame(width:32,alignment:.trailing)
                                    Slider(value:Binding(get:{Double(c.bands[i])},set:{c.bands[i] = Int($0)}),in:-12...0,step:1) { Text(labels[i]+" Hz") }
                                    Text("\(c.bands[i]) dB").frame(width:48,alignment:.trailing)
                                }
                            }
                            Button("Apply to Hush Voice") {
                                do {
                                    let script = c.bands.enumerated().map { "set band \($0.offset+1) of EQ preset \"Hush Voice\" to \($0.element)" }.joined(separator:"\n")
                                    guard try music(script) >= 0 else { c.message = "Open Music first."; return }
                                    prefs.set(c.bands,forKey:"bands")
                                    c.message = "Saved to Hush Voice."
                                } catch { c.message = "Check the Hush Voice preset in Music." }
                            }
                        }.font(.caption.monospacedDigit()).disabled(c.active)
                    }
                }
            }
            Divider()
            HStack { Toggle("Willow Voice",isOn:$willow); Spacer(); Toggle("Wispr Flow",isOn:$wispr) }
            if source == "Apple Music" {
                HStack {
                    Toggle("Smart Pause",isOn:$smartPause)
                    Spacer()
                    if smartPause {
                        TextField("Seconds",value:$seconds,format:.number.grouping(.never)).frame(width:48).multilineTextAlignment(.trailing).onChange(of:seconds) { _, n in seconds = min(3600,max(1,n)) }
                        Text("sec").foregroundStyle(.secondary)
                        Stepper("Seconds",value:$seconds,in:1...3600).labelsHidden()
                    }
                }.disabled(c.active).help("Pause after continuous dictation and fade back in when it ends.")
            }
            Toggle("Launch at login",isOn:$c.login).onChange(of:c.login) { _, value in
                do {
                    if value { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                } catch { c.message = "Check Login Items in System Settings." }
                c.login = SMAppService.mainApp.status == .enabled
            }
            if !c.message.isEmpty || !c.warning.isEmpty {
                Text(c.warning.isEmpty ? c.message : c.warning).font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            Divider()
            HStack {
                Button { c.until = Date().addingTimeInterval(5); c.preview.toggle() } label: {
                    Label(c.preview ? "Stop preview" : "Preview 5s",systemImage:c.preview ? "stop.fill":"play.fill")
                }.buttonStyle(.borderedProminent).disabled(!enabled || c.recovery != nil)
                Spacer()
                Button("Quit Hush") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }.padding(18).frame(width:336).tint(.teal).onAppear {
            if let saved = prefs.array(forKey:"bands") as? [Int], saved.count == 10 { c.bands = saved }
        }
    }
    func dismissRecovery() { prefs.removeObject(forKey:"restore"); c.recovery = nil }
}
