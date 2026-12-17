import SwiftUI

let paper = Color(red:0.91,green:0.89,blue:0.84)
let ink = Color(red:0.095,green:0.095,blue:0.09)
let orange = Color(red:1,green:0.39,blue:0.15)
let engraving = Font.system(size:11,weight:.bold,design:.monospaced)

struct Keycap: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.bold))
            .padding(.horizontal,12).frame(maxWidth:primary ? .infinity : nil,minHeight:36)
            .foregroundStyle(ink).background(primary ? orange : paper)
            .overlay(Rectangle().strokeBorder(ink,lineWidth:2))
            .background(ink.offset(x:configuration.isPressed ? 0 : 2,y:configuration.isPressed ? 0 : 2))
            .offset(x:configuration.isPressed ? 2 : 0,y:configuration.isPressed ? 2 : 0)
    }
}

struct Display: View {
    let value: Int
    let native: Bool
    let eq: Bool
    let tape: TapeFeed?
    let frozen: [SIMD2<Float>]?
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text(native ? "ATTENUATION" : "MUSIC SLIDER")
                Spacer()
                Text(eq ? "VOICE EQ  ON" : "VOICE EQ  OFF")
            }.font(engraving).foregroundStyle(paper)
            HStack(alignment:.firstTextBaseline) {
                Text(native && value > 0 ? "−\(value)" : "\(value)")
                    .font(.system(size:76,weight:.black)).tracking(-5)
                    .contentTransition(.numericText(value:Double(value)))
                    .animation(reduced ? nil : .easeOut(duration:0.14),value:value)
                Spacer()
                Text(native ? "dB" : "/ 100").font(.system(size:30,weight:.black))
            }.foregroundStyle(orange)
            if let frozen {
                waveform(frozen)
            } else if native, visible, let tape {
                TimelineView(.periodic(from:.now,by:reduced ? 1 : 1.0/24)) { _ in
                    waveform(tape.snapshot())
                }
            } else {
                waveform([])
            }
            if native {
                HStack {
                    Text("IN").foregroundStyle(paper)
                    Spacer()
                    if frozen != nil { Text("PAUSED").foregroundStyle(paper) }
                    Spacer()
                    Text("OUT").foregroundStyle(orange)
                }.font(engraving)
            }
        }.padding(13).background(ink).clipShape(RoundedRectangle(cornerRadius:3))
    }
    private func waveform(_ levels: [SIMD2<Float>]) -> some View {
        Canvas { context,size in
            let n = TapeFeed.width
            let step = size.width / Double(n*2)
            for i in 0..<(2*n) {
                let pair = levels.isEmpty ? SIMD2<Float>.zero : levels[i % n]
                let rms = Double(i < n ? pair.x : pair.y)
                let h = 2 + (size.height-2)*min(1,sqrt(rms*2))
                let bar = CGRect(x:(Double(i)+0.2)*step,y:(size.height-h)/2,width:step*0.63,height:h)
                context.fill(Path(bar),with:.color(i < n ? paper.opacity(0.65) : orange))
            }
            var marker = Path()
            marker.move(to:CGPoint(x:size.width/2,y:0))
            marker.addLine(to:CGPoint(x:size.width/2,y:size.height))
            context.stroke(marker,with:.color(.white),style:StrokeStyle(lineWidth:1,dash:[3,3]))
        }.frame(height:74).accessibilityHidden(true)
            .overlay {
                if levels.isEmpty {
                    Text(native ? "WAITING FOR AUDIO" : "LEGACY MODE").font(engraving)
                        .foregroundStyle(paper).padding(6).background(ink)
                }
            }
    }
}

struct PauseStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let seconds: Int
    let start: Double?
    let paused: Bool
    var body: some View {
        TimelineView(.periodic(from:.now,by:0.5)) { _ in
            let elapsed = start.map { max(0,Int(ProcessInfo.processInfo.systemUptime - $0)) } ?? 0
            let left = max(0,seconds-elapsed)
            HStack {
                Text(paused ? "MUSIC PAUSED" : "SMART PAUSE").font(engraving)
                Spacer()
                Text(String(format:"%02d:%02d",left/60,left%60))
                    .font(.system(size:30,weight:.black)).monospacedDigit().tracking(-1)
                    .contentTransition(.numericText(countsDown:true))
                    .animation(reduced ? nil : .easeOut(duration:0.2),value:left)
            }
            Canvas { context,size in
                context.clip(to:Path(CGRect(x:0,y:0,width:size.width*min(1,Double(elapsed)/Double(max(1,seconds))),height:9)))
                for x in stride(from:0,to:size.width+6,by:8) {
                    var line = Path()
                    line.move(to:CGPoint(x:x,y:0))
                    line.addLine(to:CGPoint(x:x-4,y:9))
                    context.stroke(line,with:.color(ink),lineWidth:5)
                }
            }.frame(height:9).background(ink.opacity(0.17))
        }
    }
}
