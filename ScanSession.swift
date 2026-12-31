import SwiftUI

// Store only scans that have left the foreground. Selection and destructive
// actions are never carried over when a result is revisited.
struct ScanSession {
    let id: UUID
    var task: Task<Void,Never>?
    var stage: Area?
    var rows: [Entry]
    var current: String
    var inspected: Int
    var skipped: Int
    var denied: [String]
    var antivirus: String
    var target: String
    var project: Bool
    var cloudPath: [URL]
}

@MainActor extension Model {
    var scanning: Bool {stage != nil || background.values.contains{$0.stage != nil}}

    func receive(_ id:UUID, stage part:Area, rows previous:[Entry]){
        if token==id { stage=part;rows=previous;current="";return }
        guard let key=background.first(where:{$0.value.id==id && $0.value.stage != nil})?.key else{return}
        background[key]?.stage=part
        background[key]?.rows=previous
        background[key]?.current=""
    }

    func receive(_ id:UUID, inspected count:Int, current name:String){
        if token==id {inspected=count;current=name;return}
        guard let key=background.first(where:{$0.value.id==id && $0.value.stage != nil})?.key else{return}
        background[key]?.inspected=count
        background[key]?.current=name
    }

    func stopBackground(_ area:Area){
        guard let session=background.removeValue(forKey:area) else{return}
        session.task?.cancel()
    }

    func switchArea(_ next:Area){
        guard next != area, !moving, !reviewing else{return}
        if stage != nil || (done && area == .smart) {
            background[area]=ScanSession(id:token,task:job,stage:stage,rows:rows,current:current,inspected:inspected,skipped:skipped,denied:denied,antivirus:antivirus,target:retryTarget,project:projectScan,cloudPath:cloudStack)
            job=nil
        }
        clearView(next)
        if let saved=background.removeValue(forKey:next){
            token=saved.stage == nil ? UUID():saved.id;job=saved.task;stage=saved.stage;rows=saved.rows
            current=saved.current;inspected=saved.inspected;skipped=saved.skipped
            denied=saved.denied;antivirus=saved.antivirus;retryTarget=saved.target
            projectScan=saved.project;cloudStack=saved.cloudPath
            done=saved.stage==nil
            if done {filter=saved.target}
        }
    }
}

struct BackgroundScanLink:View {
    @ObservedObject var m:Model
    var open:()->Void = {}
    var body:some View {
        if let area=Area.allCases.first(where:{m.background[$0] != nil}),let session=m.background[area] {
            HStack(spacing:6){
                Button {
                    m.switchArea(area);open()
                } label:{
                    HStack(spacing:6) {
                        if session.stage != nil {ProgressView().controlSize(.mini)}
                        else {Image(systemName:"checkmark.circle.fill").foregroundStyle(.mint)}
                        Text(area.title + (session.stage == nil ? " ferdig":" pågår")).lineLimit(1)
                    }
                }.help("Vis "+area.title)
                if session.stage != nil {
                    Button {m.stopBackground(area)} label:{Image(systemName:"stop.circle")}
                        .help("Stopp "+area.title).accessibilityLabel("Stopp "+area.title)
                }
            }.font(.system(size:12,weight:.medium)).padding(.horizontal,10).padding(.vertical,6)
                .background(.white.opacity(0.12),in:Capsule()).buttonStyle(.plain)
                .disabled(m.reviewing || m.moving)
        }
    }
}

struct ModuleHint: View {
    let area: Area
    let running: Bool
    let finished: Bool
    var body: some View {
        HStack(spacing:8) {
            Circle().fill(finished ? Color.mint : area.tint).frame(width:7,height:7)
            Text(area.title).font(.system(size:13,weight:.semibold))
            if running || finished {
                Text(running ? "Pågår":"Ferdig").font(.caption).foregroundStyle(.white.opacity(0.76))
            }
        }
        .fixedSize().padding(.horizontal,12).padding(.vertical,8)
        .foregroundStyle(.white)
        .background(Color(red:0.10,green:0.07,blue:0.20).opacity(0.97),in:RoundedRectangle(cornerRadius:10))
        .overlay(RoundedRectangle(cornerRadius:10).stroke(.white.opacity(0.2),lineWidth:0.8))
        .shadow(color:.black.opacity(0.3),radius:9,y:3)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
