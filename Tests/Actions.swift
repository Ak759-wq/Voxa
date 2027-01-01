import Foundation

func actionTests() throws {
    var denied = 0
    func reject(_ work: () throws -> Void) {
        do { try work(); fatalError("Action should be blocked") }
        catch { denied += 1 }
    }
    let id = UUID()
    let mark = Mark(x:250,y:750)
    let p = try mark.position(in:CGRect(x:-1400,y:-300,width:800,height:600))
    precondition(p == CGPoint(x:-1200,y:150))
    precondition(Mark.cocoa(p,primaryHeight:900) == CGPoint(x:-1200,y:750))
    let retina = try mark.position(in:CGRect(x:0,y:0,width:1600,height:1200))
    precondition(retina.x/2 == 200 && retina.y/2 == 450)
    for val in [Double.nan,0,1000,-1,1001,Double.infinity] {
        reject { _ = try Mark(x:val,y:10).position(in:CGRect(x:0,y:0,width:1,height:1)) }
    }
    func scope(_ bundle:String, _ kind:GestureKind, _ text:String = "", _ point:Mark? = nil) -> ControlScope {
        ControlScope(observation:id,pid:81,window:12,bundle:bundle,mark:point ?? mark,kind:kind,text:text)
    }
    let preview = scope("com.apple.Preview",.click)
    let finder = scope("com.apple.finder",.click)
    let text = scope("com.apple.TextEdit",.type,"Agenda")
    try scope("com.apple.calculator",.click).authorize(mode:.execute,role:"AXButton",title:"7",secure:false)
    reject { try scope("com.apple.calculator",.click).authorize(mode:.execute,role:"AXButton",title:"Clear",secure:false) }
    try preview.authorize(mode:.execute,role:"AXButton",title:"Next Page",secure:false)
    try finder.authorize(mode:.execute,role:"AXButton",title:"Back",secure:false)
    try text.authorize(mode:.execute,role:"AXTextArea",title:"Document",secure:false)
    try scope(Policy.fixture,.click).authorize(mode:.execute,role:"AXCheckBox",title:"practice.flag",secure:false)
    for kind in [GestureKind.up,.down] {
        try scope("com.apple.Preview",kind).authorize(mode:.execute,role:"AXScrollBar",title:"",secure:false)
        reject { try scope("com.apple.Preview",kind).authorize(mode:.execute,role:"AXButton",title:"",secure:false) }
    }
    for mode in [Mode.guide,.observe,.preview] {
        reject { try finder.authorize(mode:mode,role:"AXButton",title:"Back",secure:false) }
    }
    for title in ["Trash","Delete","Send","Allow","Submit","Publish","Next Page and send"] {
        reject { try preview.authorize(mode:.execute,role:"AXButton",title:title,secure:false) }
    }
    for name in ["com.apple.Terminal","com.apple.Safari","com.example.Unknown"] {
        reject { try scope(name,.type,"hello").authorize(mode:.execute,role:"AXTextArea",title:"",secure:false) }
    }
    for input in ["","ok\n","\t",String(repeating:"a",count:501),"password: value","sk-12345678"] {
        reject { try scope("com.apple.TextEdit",.type,input).authorize(mode:.execute,role:"AXTextArea",title:"",secure:false) }
    }
    reject { try text.authorize(mode:.execute,role:"AXTextArea",title:"",secure:true) }
    try text.validate(current:text,elapsed:1,cancelled:false,permitted:true)
    for changed in [preview,scope("com.apple.TextEdit",.type,"Other"),scope("com.apple.TextEdit",.type,"Agenda",Mark(x:251,y:750))] {
        reject { try text.validate(current:changed,elapsed:0,cancelled:false,permitted:true) }
    }
    reject { try text.validate(current:text,elapsed:20,cancelled:false,permitted:true) }
    reject { try text.validate(current:text,elapsed:0,cancelled:true,permitted:true) }
    reject { try text.validate(current:text,elapsed:0,cancelled:false,permitted:false) }
    print("Desktop rules: \(denied) expected denials. Coordinate conversions and allowed actions passed.")
}
