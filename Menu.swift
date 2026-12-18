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
            assert(PlaybackSession.target(source:"Apple Music",native:false) == nil)
            assert(PlaybackSession.target(source:"Apple Music",native:true) == "Music")
            assert(PlaybackSession.target(source:"Spotify",native:false) == "Spotify")
            assert(PlaybackSession.target(source:"Chrome",native:true) == "Google Chrome")
            Output.test()
            let custom = "/Applications/Example.app"
            assert(PlaybackSession.target(source:custom,native:false) == custom)
            assert(appTitle(custom) == "Example")
            assert(belongsToApp(custom + "/Contents/Helpers/Child.app/Contents/MacOS/Child",custom))
            assert(!belongsToApp("/Other/Example.app/Contents/MacOS/Example",custom))
            assert(!belongsToApp(custom + ".bak/Contents/MacOS/Example",custom))
            assert(belongsToApp("/Applications/Google Chrome.app/Contents/Helper","Google Chrome"))
            try! testBeta()
            testDuck()
            testDynamics()
            testFIFO()
            testDepth()
            testTape()
            testLiveLevels()
            testMonitorPair()
            testVoiceEQ()
            try! checkPause()
            try! checkSpotifyPause()
            assert(label("/Apps/Renamed.app/Contents/MacOS/Willow",bundleID:willowID) == "Willow Voice")
            assert(label("",bundleID:willowID + ".other") == nil)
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
    @Published var triggers = prefs.stringArray(forKey:"customTriggers") ?? [] {
        didSet { prefs.set(triggers,forKey:"customTriggers") }
    }
    @Published var runningApps: [String] = []
    func refreshApps() {
        let paths = NSWorkspace.shared.runningApplications.compactMap { app -> String? in
            guard app.activationPolicy != .prohibited, app.processIdentifier != getpid(),
                  let url = app.bundleURL, url.pathExtension == "app",
                  app.activationPolicy == .regular || (!url.path.hasPrefix("/System/") && !url.path.contains("/Contents/")) else { return nil }
            return url.resolvingSymlinksInPath().path
        }
        runningApps = Set(paths).sorted { appTitle($0).localizedStandardCompare(appTitle($1)) == .orderedAscending }
    }
    @Published var willowState = "Checking…"
    @Published var status = "Listening for dictation"
    @Published var warning = ""
    @Published var preview = false
    @Published var login = SMAppService.mainApp.status == .enabled
    @Published var message = ""
    @Published var visible = false
    @Published var settings = false
    @Published var expanded = false
    @Published var bands = [0,0,0,-2,-5,-9,-12,-9,-3,0]
    @Published var trusted = AXIsProcessTrusted()
    @Published var recovery = prefs.array(forKey: "restore") as? [Int]
    @Published var setup = !prefs.bool(forKey:"opened")
    @Published var detected: String?
    @Published var checking = false
    @Published var updateText = ""
    @Published var newer = false
    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0"
    var nextScan = Date.distantPast

    func checkUpdates() {
        guard !checking else { return }
        checking = true
        newer = false
        updateText = "Checking GitHub…"
        Task { @MainActor in
            defer { checking = false }
            do {
                let url = URL(string:"https://api.github.com/repos/benminer/hush/releases/latest")!
                var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
                request.setValue("Hush/\(version)",forHTTPHeaderField:"User-Agent")
                let (data, response) = try await URLSession.shared.data(for:request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let release = try JSONDecoder().decode(Release.self,from:data)
                newer = try release.newer(than:version)
                updateText = newer ? "Hush \(release.tag_name) is available." : "You’re up to date."
            } catch { updateText = "Couldn’t reach GitHub. Try again later." }
        }
    }
    var until = Date.distantPast
    var busy = false
    @Published var frozen: [SIMD2<Float>]?
    @Published var relay: PlaybackSession?
    var relayAttempted = false
    var relayRetry = Date.distantPast
    var relayBlocked = false
    var relayTarget: String?
    @Published var relayStatus = "Ready"

    func updateRelay(_ on: Bool, app: String?) {
        if relayTarget != app {
            relayTarget = app
            relayBlocked = false
            relayAttempted = false
            relayRetry = .distantPast
            relayStatus = "Ready"
        }
        let keep = app != nil && prefs.bool(forKey:app == "Google Chrome" ? "keepChrome" : "keep" + (app ?? ""))
        if !on { relayAttempted = false }
        if !keep { relayBlocked = false }
        if let relay {
            guard relay.app == app else {
                relay.cancelled.store(true,ordering:.relaxed)
                relayAttempted = false
                return
            }
            relay.settings.store(prefs.integer(forKey:"voiceCuts"),ordering:.relaxed)
            relay.depth.store(prefs.integer(forKey:"depth"),ordering:.relaxed)
            relay.keepConnected.store(keep,ordering:.relaxed)
            if relay.running.load(ordering:.relaxed) {
                let state = on ? "Processing \(appTitle(relay.app))" : keep ? "\(appTitle(relay.app)) connected" : "Fading back in…"
                if relayStatus != state { relayStatus = state }
            }
            relay.active.store(on,ordering:.relaxed)
            return
        }
        guard let app, (on || (keep && !relayBlocked)), Date() >= relayRetry, !relayAttempted else { return }
        relayAttempted = true
        let session = PlaybackSession(app:app)
        session.settings.store(prefs.integer(forKey:"voiceCuts"),ordering:.relaxed)
        session.depth.store(prefs.integer(forKey:"depth"),ordering:.relaxed)
        session.active.store(on,ordering:.relaxed)
        session.keepConnected.store(keep,ordering:.relaxed)
        relay = session
        if on { relayStatus = "Connecting…" }
        DispatchQueue.global(qos:.userInitiated).async {
            let result: String
            let waiting: Bool
            do {
                let ids = try outputs(app)
                if ids.isEmpty { waiting = true; result = "Waiting for \(appTitle(app)) playback" }
                else {
                    let report = try measure(ids,session:session)
                    waiting = false
                    result = report.contains("rendered") ? "Ready" : report
                }
            } catch { waiting = false; result = "Relay stopped. Check audio access and output." }
            DispatchQueue.main.async {
                self.relay = nil
                guard self.relayTarget == app else { return }
                self.relayBlocked = !waiting && result != "Ready"
                self.relayRetry = Date().addingTimeInterval(waiting ? 0.75 : 0)
                self.relayStatus = result
            }
        }
    }
    @Published var output: Output?
    var nextOutputScan = Date.distantPast
    var bypass: Bool { output?.bypass ?? true }
    var pause = SmartPause()
    var spotify = SpotifyPause()
    var lastCheck = Date.distantPast
    var retry = Date.distantPast
    @Published var active = false
    func applicationDidFinishLaunching(_ notification: Notification) {
        if setup {
            if prefs.string(forKey:"source") == nil { prefs.set("Auto",forKey:"source") }
            if prefs.object(forKey:"nativeMusic") == nil { prefs.set(true,forKey:"nativeMusic") }
        }
        prefs.register(defaults: ["voiceCuts":VoiceEQ.standard,"keepSpotify":true,"depth":12,"smartPause":true,"seconds":60,"enabled":true,"mode":"Hybrid","Willow Voice":true,"Wispr Flow":true,"Hybrid":8,"Volume":5])
        item.button?.image = NSImage(systemSymbolName:"waveform", accessibilityDescription:"Hush")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        panel.behavior = .transient
        panel.contentViewController = NSHostingController(rootView: Panel(c:self))
        let timer = Timer(timeInterval:0.075,repeats:true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode:.common)
        if setup || recovery != nil { toggle() }
    }
    @objc func toggle() {
        if panel.isShown { panel.performClose(nil); return }
        guard let button = item.button else { return }
        refreshApps()
        NSApp.activate(ignoringOtherApps:true)
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func applicationWillTerminate(_ note: Notification) {
        try? spotify.update(false,seconds:0,now:0)
        relay?.cancelled.store(true,ordering:.relaxed)
        try? pause.update(recording:false, seconds:60, now:0)
        try? updateMusic(active:false,quitting:true)
    }
    func tick() {
        if visible != panel.isShown { visible = panel.isShown }
        guard !busy, !setup, recovery == nil, Date() >= retry else { return }
        busy = true
        defer { busy = false }
        if Date().timeIntervalSince(lastCheck) > 1 {
            lastCheck = Date()
            if trusted != AXIsProcessTrusted() { trusted.toggle() }
        }
        do {
            let refreshIcon = nextOutputScan == .distantPast
            let wasBypassed = bypass
            if Date() >= nextOutputScan {
                nextOutputScan = Date().addingTimeInterval(0.35)
                let current = Output.current()
                if current != output {
                    if current?.uid != output?.uid {
                        updateRelay(false,app:nil)
                        nextScan = .distantPast
                    }
                    output = current
                }
            }
            let enabled = prefs.bool(forKey:"enabled") && !bypass
            let mode = prefs.string(forKey:"mode") ?? "Hybrid"
            let observed = enabled || (visible && (settings || setup)) ? try snapshot(triggers:triggers) : []
            let inputs = enabled ? observed.filter { triggers.contains($0) || (["Willow Voice","Wispr Flow"].contains($0) && prefs.bool(forKey:$0)) } : []
            if visible && (settings || setup) {
                let state: String
                if observed.contains("Willow Voice") { state = "Mic active" }
                else if !NSRunningApplication.runningApplications(withBundleIdentifier:willowID).isEmpty { state = "Running" }
                else if NSWorkspace.shared.urlForApplication(withBundleIdentifier:willowID) != nil { state = "Installed" }
                else { state = "Not detected" }
                if willowState != state { willowState = state }
            }
            if preview && (!enabled || Date() >= until) { preview = false }
            let on = preview || !inputs.isEmpty
            if refreshIcon || on != active || wasBypassed != bypass {
                active = on
                item.button?.image = NSImage(systemSymbolName:bypass ? "headphones" : on ? "waveform.circle.fill" : "waveform",accessibilityDescription:bypass ? "Hush bypassed" : "Hush")
            }
            let source = prefs.string(forKey:"source") ?? "Apple Music"
            let auto = source == "Auto"
            if auto && enabled && Date() >= nextScan {
                nextScan = Date().addingTimeInterval(0.5)
                let playing = try players.filter { try !outputs($0).isEmpty }
                let choice = spotify.track != nil ? "Spotify" : chooseSource(current:detected, active:playing, paused:pause.track != nil)
                if detected != choice { detected = choice }
            } else if !auto && detected != nil { detected = nil }
            let native = source != "Apple Music" || prefs.bool(forKey:"nativeMusic")
            let target = auto ? detected : PlaybackSession.target(source:source,native:native)
            let timed = (source == "Apple Music" || target == "Music") && !inputs.isEmpty && prefs.bool(forKey:"smartPause")
            try pause.update(recording:timed, seconds:max(1,prefs.integer(forKey:"seconds")), now:ProcessInfo.processInfo.systemUptime)
            do {
                try spotify.update(target == "Spotify" && !inputs.isEmpty && prefs.bool(forKey:"smartPause"),
                                   seconds:max(1,prefs.integer(forKey:"seconds")), now:ProcessInfo.processInfo.systemUptime)
            } catch {
                warning = "Check Spotify access in Privacy & Security → Automation."
                spotify.track = nil
            }
            relay?.paused.store(spotify.track != nil,ordering:.relaxed)
            if pause.track != nil || spotify.track != nil {
                if frozen == nil { frozen = relay?.tape.snapshot() }
            } else if frozen != nil { frozen = nil }
            updateRelay(on, app:enabled && pause.track == nil ? target : nil)
            try updateMusic(active:on && source == "Apple Music" && target == nil,quitting:!enabled || target != nil,mode:mode,level:max(1,min(100,prefs.integer(forKey:mode))))
            var text = enabled ? "Listening for dictation" : "Paused"
            if on {
                text = preview ? "Preview" : inputs.map(appTitle).sorted().joined(separator:" + ")
                text += source.hasPrefix("/") ? " · " + appTitle(source) : auto && detected == nil ? " · Waiting for playback" : spotify.track != nil ? " · Spotify paused" : target == "Spotify" ? " · Spotify" : target == "Google Chrome" ? " · Chrome" : pause.track != nil ? " · Music paused" : native ? " · Native EQ" : ownedEQ != nil ? " · EQ on" : duck.original != nil ? " · Volume only" : " · No effect"
            }
            if text != status { status = text }
            if !warning.isEmpty && !on { warning = "" }
        } catch {
            updateRelay(false,app:nil)
            warning = "Check Music access in Privacy & Security → Automation, and check the Music slider."
            retry = Date().addingTimeInterval(2)
            try? pause.update(recording:false, seconds:60, now:0)
            try? updateMusic(active:false,quitting:true)
        }
    }
}

struct Panel: View {
    @ObservedObject var c: Controller
    @AppStorage("voiceCuts") var cuts = VoiceEQ.standard
    @AppStorage("depth") var depth = 12
    @AppStorage("nativeMusic") var nativeMusic = false
    @AppStorage("keepMusic") var keepMusic = false
    @AppStorage("keepSpotify") var keepSpotify = true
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
    var native: Bool { source != "Apple Music" || nativeMusic }
    var usingMusic: Bool { source == "Apple Music" || (source == "Auto" && c.detected == "Music") }
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Text("HUSH").font(.system(size:43,weight:.black)).tracking(-3)
                Spacer()
                Text(!enabled ? "OFF" : c.bypass ? "BYPASS" : c.preview ? "PREVIEW" : c.active ? "● DICTATING" : "STANDBY")
                    .font(engraving).foregroundStyle(orange).padding(8).background(ink)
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
            if c.setup {
                onboarding
            } else {
            if c.settings {
                ScrollView { settingsView.padding(.trailing,8) }.frame(height:364)
            } else {
                front
            }
            if !c.message.isEmpty || !c.warning.isEmpty {
                Text(c.warning.isEmpty ? c.message : c.warning).font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            HStack(spacing:10) {
                if c.settings {
                    Button("Done") { c.settings = false }.buttonStyle(Keycap(primary:true))
                    Button("Quit Hush") { NSApp.terminate(nil) }.keyboardShortcut("q").buttonStyle(Keycap())
                } else {
                    Button {
                        c.until = Date().addingTimeInterval(5)
                        c.preview.toggle()
                    } label: { Label(c.preview ? "Stop preview" : "Preview 5s",systemImage:c.preview ? "stop.fill":"play.fill") }
                    .buttonStyle(Keycap(primary:true)).disabled(!enabled || c.bypass || c.recovery != nil)
                    Button("Settings") { c.settings = true }.buttonStyle(Keycap())
                }
            }
            }
        }.padding(17).frame(width:366).foregroundStyle(ink).background(paper).tint(orange)
        .environment(\.colorScheme,.light).onAppear {
            if let saved = prefs.array(forKey:"bands") as? [Int], saved.count == 10 { c.bands = saved }
        }
    }
    var dictationApps: some View {
        HStack(alignment:.top) {
            VStack(alignment:.leading,spacing:3) {
                Toggle("Willow Voice",isOn:$willow)
                Text(c.willowState).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Wispr Flow",isOn:$wispr)
        }
    }
    var onboarding: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack(spacing:12) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:66,height:66)
                Text("Keep the music.\nLose the lyrics.").font(.system(size:22,weight:.black)).fixedSize(horizontal:false,vertical:true)
            }
            Text("01   CHOOSE DICTATION APPS").font(engraving)
            dictationApps
            Text("02   SELECT PLAYBACK").font(engraving)
            sourcePicker
            Text("Auto follows Apple Music, Spotify or Chrome. Chrome includes all playing tabs, even calls.").fixedSize(horizontal:false,vertical:true)
            Text("03   TEST THE EFFECT").font(engraving)
            Text("Start a song, finish setup and click Preview 5s. Allow system audio access if asked. Smart Pause also needs Music automation. Audio stays in memory.").fixedSize(horizontal:false,vertical:true)
            Button("Finish setup") {
                prefs.set(true,forKey:"opened")
                c.setup = false
                c.settings = false
            }.buttonStyle(Keycap(primary:true)).disabled(!willow && !wispr)
            Button("Quit Hush") { NSApp.terminate(nil) }.buttonStyle(.plain)
        }.font(.callout)
    }
    var sourcePicker: some View {
        Picker("Playback",selection:$source) {
            Text("Auto").tag("Auto")
            Text("Apple Music").tag("Apple Music")
            Text("Spotify").tag("Spotify")
            Text("Chrome").tag("Chrome")
            Divider()
            if source.hasPrefix("/") && !c.runningApps.contains(source) {
                Text(appTitle(source)).tag(source)
            }
            ForEach(c.runningApps.filter { !players.contains(appTitle($0)) },id:\.self) { path in
                Text(appTitle(path)).tag(path)
            }
        }.labelsHidden().pickerStyle(.menu).tint(ink).disabled(c.active)
    }
    var front: some View {
        VStack(alignment:.leading,spacing:10) {
            let level = mode == "Hybrid" ? $hybrid : $volume
            Display(value:native ? depth : mode == "EQ" ? 100 : level.wrappedValue,
                    native:native,eq:native || mode != "Volume",tape:c.relay?.tape, frozen:c.frozen, visible:c.visible)
            if native {
                HStack {
                    Text("0")
                    Slider(value:Binding(get:{ Double(depth) },set:{ depth = Int($0) }),in:0...24,step:1) { Text("Ducking depth in decibels") }
                        .labelsHidden().disabled(c.active)
                    Text("−24")
                }.font(engraving)
            }
            Rectangle().frame(height:2)
            if (usingMusic || source == "Spotify" || c.detected == "Spotify") && smartPause {
                PauseStrip(seconds:seconds,start:c.spotify.start ?? c.pause.start,paused:c.pause.track != nil || c.spotify.track != nil)
                Rectangle().frame(height:2)
            }
            HStack {
                Text("PLAYBACK").font(engraving)
                Spacer()
                if source == "Auto" { Text(c.detected ?? "Waiting").font(engraving) }
                sourcePicker
            }
            Text(enabled && c.bypass ? (c.output.map { "Bypassed · " + $0.name } ?? "Waiting for output") : c.active ? c.status : native && enabled ? c.relayStatus : c.status)
                .font(engraving).fixedSize(horizontal:false,vertical:true)
        }
    }
    var voiceEditor: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("VOICE EQ").font(engraving)
                Spacer()
                Button(c.preview ? "Stop" : "Preview 15s") {
                    c.until = Date().addingTimeInterval(15)
                    c.preview.toggle()
                }.disabled(!enabled || c.bypass || (c.active && !c.preview))
            }
            Text("Cut the music around your voice. Your microphone stays unchanged.")
                .font(.caption).fixedSize(horizontal:false,vertical:true)
            Canvas { context, size in
                let eq = VoiceEQ(rate:48000,settings:cuts)
                var curve = Path()
                for i in 0...160 {
                    let f = Double(i)/160
                    let db = eq.response(hz:100*pow(100,f),rate:48000)
                    let point = CGPoint(x:size.width*f,y:4-db*(size.height-8)/30)
                    if i == 0 { curve.move(to:point) } else { curve.addLine(to:point) }
                }
                context.stroke(curve,with:.color(orange),lineWidth:2)
            }.frame(height:68).background(ink).accessibilityHidden(true)
            HStack {
                Button("Flat") { cuts = 0 }
                Button("Light") { cuts = 0x030503 }
                Button("Default") { cuts = VoiceEQ.standard }
                Button("Deep") { cuts = 0x08100A }
            }.controlSize(.small)
            ForEach(0..<3,id:\.self) { i in
                let name = ["950 Hz","2.2 kHz","3.8 kHz"][i]
                HStack {
                    Text(name).frame(width:64,alignment:.leading)
                    Slider(value:Binding(get:{ -Double(VoiceEQ.cut(cuts,i)) },set:{ db in
                        cuts = (cuts & ~(255 << (8*i))) | (Int(-db) << (8*i))
                    }),in:-18...0,step:1) { Text(name) }.labelsHidden()
                    Text("\(-VoiceEQ.cut(cuts,i)) dB").frame(width:56,alignment:.trailing)
                }.font(.system(size:12,design:.monospaced))
            }
            Divider()
        }
    }
    var settingsView: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("MIC TRIGGERS").font(engraving)
            dictationApps
            ForEach(c.triggers,id:\.self) { path in
                HStack {
                    Text(appTitle(path)).lineLimit(1).help(path)
                    Spacer()
                    Button("Remove") { c.triggers.removeAll { $0 == path } }
                        .accessibilityLabel("Remove " + appTitle(path))
                }
            }
            Menu("Add running app…") {
                ForEach(c.runningApps.filter { !c.triggers.contains($0) && !["Willow Voice","Wispr Flow"].contains(appTitle($0)) },id:\.self) { path in
                    Button(appTitle(path)) { c.triggers.append(path) }
                }
            }
            Text("Any microphone use in a selected app triggers ducking, including calls.").font(.caption).fixedSize(horizontal:false,vertical:true)
            HStack { Text("PLAYBACK").font(engraving); Spacer(); sourcePicker }
            if source.hasPrefix("/") {
                Toggle("Keep connected",isOn:Binding(get:{ prefs.bool(forKey:"keep" + source) },set:{ value in
                    prefs.set(value,forKey:"keep" + source)
                    c.objectWillChange.send()
                }))
            }
            Divider()
            if let output = c.output {
                Text("OUTPUT DEVICE").font(engraving)
                Label(output.name,systemImage:output.headphones ? "headphones" : "speaker.wave.2")
                    .lineLimit(2)
                Picker("Device behavior",selection:Binding(get:{ c.output?.policy ?? .auto },set:{ policy in
                    guard c.output?.uid == output.uid else { return }
                    prefs.set(policy.rawValue,forKey:output.key)
                    c.nextOutputScan = .distantPast
                })) {
                    ForEach(Output.Policy.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Text(output.bypass ? "Bypassed on this output" : "Ducking allowed on this output").font(.caption)
                Divider()
            }
            if source == "Apple Music" {
                Toggle("Native EQ",isOn:$nativeMusic).disabled(c.active)
            }
            if native {
                voiceEditor
                Label("Voice EQ and −\(depth) dB ducking",systemImage:"waveform")
                if source == "Auto" || source == "Chrome" {
                    Text("Applies to all playing Chrome tabs.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Keep Chrome connected",isOn:$keepChrome)
                }
                if source == "Auto" || source == "Spotify" {
                    Toggle("Keep Spotify connected",isOn:$keepSpotify)
                }
                if source == "Auto" || source == "Apple Music" {
                    Toggle("Keep Music connected",isOn:$keepMusic)
                }
                Text("Keeps playback flowing through Hush between dictations to reduce clicks. No audio is saved.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Text(c.relayStatus).font(.callout)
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
            if ["Auto","Apple Music","Spotify"].contains(source) {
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
            HStack {
                Text("HUSH / \(c.version)").font(engraving)
                Spacer()
                Button("Check for Updates",action:c.checkUpdates).tint(ink).disabled(c.checking)
            }
            if !c.updateText.isEmpty { Text(c.updateText).font(.callout) }
            if c.newer {
                Link("Open GitHub release",destination:URL(string:"https://github.com/benminer/hush/releases/latest")!)
            }
            Toggle("Launch at login",isOn:$c.login).onChange(of:c.login) { _, value in
                do {
                    if value { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                } catch { c.message = "Check Login Items in System Settings." }
                c.login = SMAppService.mainApp.status == .enabled
            }
        }
    }
    func dismissRecovery() { prefs.removeObject(forKey:"restore"); c.recovery = nil }
}
