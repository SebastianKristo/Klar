import SwiftUI
struct MailRow:Identifiable {
    let id:Int32, subject:String, size:Int64, flagged:Bool
}
enum MailSelection {
    static let read="""
    with timeout of 25 seconds
      tell application id "com.apple.mail"
        if (count of message viewers) is 0 then error "Åpne et vindu i Mail først."
        set picked to selected messages of message viewer 1
        if (count of picked) > 250 then error "Velg inntil 250 meldinger om gangen."
        set outputRows to {}
        repeat with msg in picked
          set end of outputRows to {id of msg, subject of msg, message size of msg, flagged status of msg}
        end repeat
        return outputRows
      end tell
    end timeout
    """
    static func focus(_ ids:Set<Int32>)->String {
        let values=ids.sorted().map{String($0)}.joined(separator:",")
        return """
        with timeout of 25 seconds
          tell application id "com.apple.mail"
            set desired to {\(values)}
            set picked to selected messages of message viewer 1
            set candidates to {}
            repeat with msg in picked
              if desired contains (id of msg) then set end of candidates to contents of msg
            end repeat
            if (count of candidates) is not (count of desired) then error "Utvalget i Mail er endret. Hent meldingene på nytt."
            set selected messages of message viewer 1 to candidates
            activate
          end tell
        end timeout
        """
    }
    @MainActor static func run(_ code:String)throws ->NSAppleEventDescriptor {
        var error:NSDictionary?
        guard let script=NSAppleScript(source:code) else{throw CocoaError(.fileReadUnknown)}
        let result=script.executeAndReturnError(&error)
        if let error {throw NSError(domain:"Klar.Mail",code:1,userInfo:[NSLocalizedDescriptionKey:error[NSAppleScript.errorMessage] as? String ?? "Kontroller tilgangen til Mail under Automatisering."])}
        return result
    }
}
struct MailReview:View {
    @State private var rows=[MailRow]()
    @State private var selection=Set<Int32>()
    @State private var note=""
    @State private var showing=false
    var body:some View {
        Button("Rydd i Apple Mail"){showing=true}.sheet(isPresented:$showing,onDismiss:{rows=[];selection=[];note=""}){
            VStack(alignment:.leading,spacing:14) {
                Label("Store e-poster",systemImage:"envelope.open.fill").font(.title.bold())
                Text("Marker opptil 250 meldinger i Apple Mail. Klar henter emne, størrelse, flagg og meldings-ID lokalt. Velg hvilke du vil se gjennom i Mail før du arkiverer eller sletter dem der.").fixedSize(horizontal:false,vertical:true)
                HStack{
                    Button("Hent markerte"){load()}
                    Button("Velg minst 5 MB"){selection=Set(rows.filter{!$0.flagged && $0.size>=5000000}.map(\.id))}
                    Spacer()
                    Text(bytes(rows.filter{selection.contains($0.id)}.reduce(0){$0+$1.size}))
                }
                if !note.isEmpty {Text(note).foregroundStyle(.orange)}
                List(rows){r in
                    HStack{
                        Toggle("",isOn:Binding(get:{selection.contains(r.id)},set:{if $0 {selection.insert(r.id)} else {selection.remove(r.id)}})).labelsHidden()
                        if r.flagged {Image(systemName:"flag.fill").foregroundStyle(.orange)}
                        Text(r.subject).lineLimit(1);Spacer();Text(bytes(r.size))
                    }
                }
                HStack{
                    Button("Lukk"){showing=false}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Marker i Mail"){do {_=try MailSelection.run(MailSelection.focus(selection));showing=false} catch {note=error.localizedDescription}}.disabled(selection.isEmpty).buttonStyle(.borderedProminent)
                }
            }.padding(24).frame(width:610,height:460)
        }
    }
    func load(){
        rows=[];selection=[];note=""
        do {
            let results=try MailSelection.run(MailSelection.read)
            guard results.numberOfItems>0 else {note="Ingen meldinger er markert.";return}
            var seen=Set<Int32>()
            for n in 1...results.numberOfItems {
                guard let r=results.atIndex(n),let id=r.atIndex(1)?.int32Value,seen.insert(id).inserted else {continue}
                rows.append(MailRow(id:id,subject:r.atIndex(2)?.stringValue ?? "Uten emne",size:Int64(r.atIndex(3)?.int32Value ?? 0),flagged:r.atIndex(4)?.booleanValue ?? false))
            }
            rows.sort{$0.size>$1.size}
        } catch {note=error.localizedDescription}
    }
}
