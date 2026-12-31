import SwiftUI
import CryptoKit

struct UpdateButton: View {
    @Environment(\.openWindow) var open
    var body: some View { Button("Se etter oppdateringer …") { open(id:"updates") } }
}

struct KlarRelease: Decodable {
    let version, platform, sha256, signature: String
    static let github = "https://github.com/SebastianKristo/Klar/releases/latest/download"
    static func latest() async throws -> Self {
        try await validate(read(github,"Klar-Mac.json"))
    }
    static func order(_ version:String)->Int64 {
        let bytes=Array(version.utf8)
        return klar_version_key(bytes,bytes.count)
    }
    var newer:Bool { Self.order(Self.current)>=0 && Self.order(version)>Self.order(Self.current) }
    static let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    static let key = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAED/r8TsPZ2SyBjkkJ/DRSVvGClYD6IoYXQA8e2YO7oe/fIvMiyJ3RGpD1Wqk4tOzRwNCzKYNae9rTs0ImUXa3zw=="
    static func validate(_ data: Data) throws -> Self {
        let r = try JSONDecoder().decode(Self.self,from:data)
        let key = try P256.Signing.PublicKey(derRepresentation:Data(base64Encoded:key)!)
        guard r.platform == "Klar-Mac", order(r.version)>=0,
              let bytes = Data(base64Encoded:r.signature),
              let sig = try? P256.Signing.ECDSASignature(derRepresentation:bytes),
              key.isValidSignature(sig,for:Data("\(r.platform)\n\(r.version)\n\(r.sha256)".utf8))
        else { throw failure("Kunne ikke bekrefte oppdateringens signatur.") }
        return r
    }
    static func failure(_ text:String)->NSError { NSError(domain:"KlarUpdate",code:1,userInfo:[NSLocalizedDescriptionKey:text]) }
    static func read(_ source:String, _ file:String) async throws -> Data {
        if source.hasPrefix("/") {
            return try await Task.detached {
                try Data(contentsOf:URL(fileURLWithPath:source).appendingPathComponent(file))
            }.value
        }
        guard let base = URL(string:source), base.scheme == "https", base.host != nil else {
            throw failure("Velg en mappe eller skriv en HTTPS-adresse.")
        }
        let request = URLRequest(url:base.appendingPathComponent(file),cachePolicy:.reloadIgnoringLocalCacheData)
        let (data,response) = try await URLSession.shared.data(for:request)
        guard response.url?.scheme == "https", (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw failure("Fant ikke \(file) på serveren.")
        }
        return data
    }
    func prepare(_ source:String) async throws -> URL {
        let bytes = try await Self.read(source,platform+".zip")
        guard SHA256.hash(data:bytes).map({String(format:"%02x",$0)}).joined() == sha256
        else { throw Self.failure("Pakken stemmer ikke med signaturen.") }
        let fm = FileManager.default
        let dir = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:Bundle.main.bundleURL,create:true)
        do {
            let zip = dir.appendingPathComponent("update.zip")
            try bytes.write(to:zip)
            let app = dir.appendingPathComponent("Klar.app")
            for args in [["/usr/bin/ditto","-x","-k",zip.path,dir.path],["/usr/bin/codesign","--verify","--deep","--strict",app.path]] {
                let p = Process()
                p.executableURL = URL(fileURLWithPath:args[0])
                p.arguments = Array(args.dropFirst())
                try p.run()
                p.waitUntilExit()
                guard p.terminationStatus == 0 else { throw Self.failure("Kunne ikke kontrollere Klar.app.") }
            }
            guard let bundle = Bundle(url:app), bundle.bundleIdentifier == "no.local.klar",
                  bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version
            else { throw Self.failure("Feil app eller versjon i pakken.") }
            try fm.removeItem(at:zip)
            return app
        } catch { try? fm.removeItem(at:dir); throw error }
    }
}

struct KlarUpdateView: View {
    @ObservedObject var m:Model
    @State private var source = KlarRelease.github
    @State private var message = "Klar sjekker GitHub ved oppstart og hver sjette time."
    @State private var release:KlarRelease?
    @State private var busy = false
    @State private var confirm = false
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:60,height:60)
                VStack(alignment:.leading) {
                    Text("Oppdater Klar").font(.title.bold())
                    Text("Installert versjon \(KlarRelease.current)").foregroundStyle(.secondary)
                }
            }
            HStack {
                Label("GitHub Releases",systemImage:"arrow.down.circle")
                Spacer()
                if source != KlarRelease.github {
                    Button("Bruk GitHub"){ source=KlarRelease.github }
                }
            }
            HStack {
                TextField("Oppdateringsmappe eller https://…",text:$source)
                    .onChange(of:source) { release=nil; message="Klar til å sjekke." }
                Button("Velg mappe …") {
                    let p=NSOpenPanel()
                    p.canChooseDirectories=true
                    p.canChooseFiles=false
                    if p.runModal() == .OK, let url=p.url { source=url.path }
                }
            }
            Text(message).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Se etter oppdateringer"){ run(nil) }.disabled(source.isEmpty)
                if release != nil { Button("Installer …"){ confirm=true }.buttonStyle(.borderedProminent) }
            }
        }.padding(24).frame(width:540).disabled(busy)
        .onAppear { if !busy { source=KlarRelease.github; run(nil) } }
        .alert("Installer Klar \(release?.version ?? "") og start appen på nytt?",isPresented:$confirm){
            Button("Avbryt",role:.cancel){}
            Button("Installer og start på nytt"){ if let release { run(release) } }
        }
    }
    private func run(_ install:KlarRelease?) {
        busy=true
        release=nil
        message = install == nil ? "Ser etter oppdateringer …" : "Henter og kontrollerer pakken …"
        Task { @MainActor in
            defer { busy=false }
            do {
                let r = try await KlarRelease.validate(KlarRelease.read(source,"Klar-Mac.json"))
                guard r.newer else {
                    message="Du har nyeste versjon fra denne kilden."; return
                }
                guard let install, install.version == r.version, install.sha256 == r.sha256 else {
                    release=r; message="Klar \(r.version) er tilgjengelig."; return
                }
                let app = try await r.prepare(source)
                let target=Bundle.main.bundleURL
                guard m.stage == nil, !m.moving, !m.reviewing, target.pathExtension == "app" else {
                    try? FileManager.default.removeItem(at:app.deletingLastPathComponent())
                    throw KlarRelease.failure("Fullfør aktive oppgaver før du oppdaterer.")
                }
                func swap() -> Bool { renamex_np(app.path,target.path,UInt32(RENAME_SWAP)) == 0 }
                guard swap() else {
                    try? FileManager.default.removeItem(at:app.deletingLastPathComponent())
                    throw KlarRelease.failure("Kan ikke erstatte appen. Sjekk skrivetilgang til \(target.path).")
                }
                let config=NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance=true
                do {
                    _ = try await NSWorkspace.shared.openApplication(at:target,configuration:config)
                    NSApp.terminate(nil)
                } catch {
                    if !swap() { throw KlarRelease.failure("Oppstart feilet. Forrige versjon ligger i \(app.path).") }
                    throw error
                }
            } catch { message=error.localizedDescription }
        }
    }
}
