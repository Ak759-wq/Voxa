import SwiftUI
import AppKit

enum Ink {
    static let accent = Color(red:0.02,green:0.44,blue:0.38)
    static let violet = Color(red:0.20,green:0.76,blue:0.72)
    static let paper = Color(red:0.103,green:0.135,blue:0.146)
    static let canvas = Color(red:0.048,green:0.073,blue:0.083)
    static let line = Color.white.opacity(0.23)
    static let text = Color(red:0.47,green:0.96,blue:0.79)
}

extension View {
    func surface(_ inset:CGFloat = 18, radius:CGFloat = 16) -> some View {
        padding(inset).frame(maxWidth:.infinity,alignment:.leading)
            .background(Ink.paper,in:RoundedRectangle(cornerRadius:radius,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).stroke(Ink.line.opacity(0.55),lineWidth:0.75))
    }
}

struct VoiceMark: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Circle().fill(Ink.text.opacity(active ? 0.20 : 0.10)).blur(radius:24)
            ForEach(0..<24,id:\.self) { i in
                Ellipse()
                    .stroke(LinearGradient(colors:[Ink.text,.cyan.opacity(0.24),Ink.text.opacity(0.2)],startPoint:.top,endPoint:.bottom),lineWidth:1)
                    .frame(width:112,height:174)
                    .rotationEffect(.degrees(Double(i)*7.5))
            }
            Circle().fill(Ink.text).frame(width:78,height:78)
            Image(systemName:active ? "stop.fill" : "mic.fill")
                .font(.system(size:30,weight:.medium)).foregroundStyle(Ink.canvas)
        }.frame(width:176,height:176).scaleEffect(active && !reduceMotion ? 1.06 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration:0.24),value:active)
            .contentShape(Circle())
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
