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
                Spacer()
                Text(native ? "dB" : "/ 100").font(.system(size:30,weight:.black))
            }.foregroundStyle(orange)
            Canvas { context,size in
                let step = size.width / 100
                let gain = native ? pow(10,Double(-value)/20) : Double(value)/100
                for i in 0..<100 {
                    let t = Double(i)
                    let shape = abs(sin(t*0.152)*cos(t*1.72))
                    let scale = i < 47 ? 1.0 : sqrt(gain)
                    let h = 2 + (size.height-2)*pow(shape,0.65)*scale
                    let bar = CGRect(x:t*step,y:(size.height-h)/2,width:step*0.63,height:h)
                    context.fill(Path(bar),with:.color(i < 47 ? paper.opacity(0.65) : orange))
                }
                var marker = Path()
                marker.move(to:CGPoint(x:47*step,y:0))
                marker.addLine(to:CGPoint(x:47*step,y:size.height))
                context.stroke(marker,with:.color(.white),style:StrokeStyle(lineWidth:1,dash:[3,3]))
            }.frame(height:74).accessibilityHidden(true)
        }.padding(13).background(ink).clipShape(RoundedRectangle(cornerRadius:3))
    }
}

struct PauseStrip: View {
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
