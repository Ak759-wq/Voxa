import SwiftUI
import AppKit

// The button color has white foreground contrast in both appearances.
enum Ink {
    static let accent = Color(red:0.305,green:0.25,blue:0.843)
    static let violet = Color(red:0.51,green:0.39,blue:0.96)
    static let paper = Color(nsColor:.controlBackgroundColor)
    static let canvas = Color(nsColor:.windowBackgroundColor)
    static let line = Color(nsColor:.separatorColor)
    static let text = Color(nsColor:NSColor(name:nil) { appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            ? NSColor(srgbRed:0.76,green:0.75,blue:1,alpha:1)
            : NSColor(srgbRed:0.27,green:0.22,blue:0.77,alpha:1)
    })
}

extension View {
    func surface(_ inset:CGFloat = 18, radius:CGFloat = 16) -> some View {
        padding(inset).frame(maxWidth:.infinity,alignment:.leading)
            .background(Ink.paper,in:RoundedRectangle(cornerRadius:radius,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).stroke(Ink.line.opacity(0.55),lineWidth:0.75))
    }
}

// Static drawing. No display link runs behind the voice or screen capture work.
struct VoiceRibbon: View {
    var body: some View {
        Canvas { context,size in
            for index in 0...27 {
                let t = CGFloat(index)/27
                let w = size.width, h = size.height
                var path = Path()
                path.move(to:CGPoint(x:0,y:h*0.61))
                path.addCurve(to:CGPoint(x:w*0.53,y:h*(0.47+0.21*t)),
                              control1:CGPoint(x:w*0.28,y:h*(0.58-0.36*t)),
                              control2:CGPoint(x:w*0.34,y:h*(1.04-0.81*t)))
                path.addCurve(to:CGPoint(x:w*1.04,y:h*(0.50-0.23*t)),
                              control1:CGPoint(x:w*0.72,y:h*(-0.2+1.15*t)),
                              control2:CGPoint(x:w*0.81,y:h*(0.09+0.85*t)))
                let colors = [Ink.accent.opacity(0),Ink.accent.opacity(0.52),Ink.violet.opacity(0.7),Color.cyan.opacity(0.55)]
                context.stroke(path,with:.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:w,y:0)),lineWidth:1)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct SectionTitle: View {
    let title:String
    let icon:String
    init(_ title:String,_ icon:String) { self.title = title; self.icon = icon }
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).font(.system(size:14,weight:.semibold)).foregroundStyle(Ink.text)
                .frame(width:30,height:30).background(Ink.violet.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
            Text(title).font(.system(size:16,weight:.semibold))
        }.accessibilityElement(children:.combine).accessibilityAddTraits(.isHeader)
    }
}

struct WindowGuide: View {
    let mode:Mode
    var body: some View {
        VStack(spacing:12) {
            ZStack(alignment:.bottomTrailing) {
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:4) { ForEach(0..<3,id:\.self) { _ in Circle().frame(width:5,height:5) } }
                    Divider()
                    RoundedRectangle(cornerRadius:3).frame(width:52,height:5)
                    RoundedRectangle(cornerRadius:3).frame(width:32,height:5).opacity(0.55)
                }.padding(11).frame(width:100,height:74,alignment:.topLeading)
                    .background(Ink.violet.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).stroke(Ink.text.opacity(0.4)))
                Beacon().offset(x:4,y:6)
            }.foregroundStyle(Ink.text).accessibilityHidden(true)
            Text("Choose a window to begin").font(.title3.bold())
            Text(mode == .observe ? "Capture a window to read its text or ask a question." :
                    mode == .preview ? "Capture a window to plan steps without running them." :
                    mode == .guide ? "Capture a window, select a spot, then show the pointer." :
                    "Capture a window and select a control. Review each action before it runs.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth:380)
            Text("Nothing is shared when you capture.").font(.callout).foregroundStyle(.secondary)
        }.padding(.vertical,32).frame(maxWidth:.infinity)
            .background(Ink.violet.opacity(0.045),in:RoundedRectangle(cornerRadius:12))
    }
}
