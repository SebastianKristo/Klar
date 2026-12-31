import AppKit

@MainActor extension Model {
    func watchVolume() async {
        guard Shield.available else {watchStatus="Filkontroll av • ClamAV mangler";return}
        let allWrites=UserDefaults.standard.bool(forKey:"watchAllWrites")
        guard let guardStream=LiveGuard(["/"],delay:{ path in
            let flags=path.utf8CString.withUnsafeBytes{klar_guard_flags($0.bindMemory(to:UInt8.self).baseAddress,$0.count-1)}
            return Double(klar_guard_delay(flags))/1000
        }) else{watchStatus="Kunne ikke starte filkontroll";return}
        defer{withExtendedLifetime(guardStream){}}
        var total=0,missed=0
        var warning=""
        var reportedLoss=false
        let roots=([home.appendingPathComponent("Downloads").path]+(UserDefaults.standard.stringArray(forKey:"watchFolders") ?? [])).map{$0+"/"}
        while !Task.isCancelled {
            let (batch,lost)=guardStream.inbox.take()
            if lost && !reportedLoss {
                reportedLoss=true
                warning="Hendelser tapt. Kjør manuelt søk."
                log(warning)
                if message.isEmpty {message=warning}
            }
            if !batch.isEmpty {
                let result=await Task.detached(priority:.utility){()->(ResidentAV.Result?,Int,[String]) in
                    var urls=[URL](), suspicious=[String]()
                    for path in batch {
                        let include=allWrites || roots.contains(where:{path.hasPrefix($0)}) || fm.isExecutableFile(atPath:path)
                        let flags=path.utf8CString.withUnsafeBytes{klar_watch_policy($0.bindMemory(to:UInt8.self).baseAddress,$0.count-1,include ? 1:0)}
                        guard flags != 0 else{continue}
                        let url=URL(fileURLWithPath:path)
                        guard !path.contains("/.Klar-Karantene/"),!path.contains("/.Trash/"),
                              let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isUbiquitousItemKey]),
                              info.isRegularFile==true,info.isSymbolicLink != true,info.isUbiquitousItem != true,
                              url.resolvingSymlinksInPath().path==url.standardizedFileURL.path else{continue}
                        urls.append(url)
                        if flags & 8 != 0 {suspicious.append(url.lastPathComponent)}
                    }
                    return (urls.isEmpty ? nil:ResidentAV.live.scan(urls),urls.count,suspicious)
                }.value
                if Task.isCancelled{return}
                if let report=result.0 {
                    total+=report.files+report.cached; missed+=report.skipped
                    if !report.findings.isEmpty || !result.2.isEmpty {
                        warning = !report.findings.isEmpty ? "Mulig skadevare" : "Sjekk filnavn"
                        message=warning+"\n"+String((report.local.output+"\n"+result.2.joined(separator:"\n")).prefix(800))
                        NSApp.requestUserAttention(.informationalRequest)
                        log(warning+" • "+report.summary)
                    }
                    // Recording every clean event in UserDefaults would trigger more writes.
                    if !allWrites || !report.findings.isEmpty {record(report.summary)}
                } else if result.1>0 {missed+=result.1;warning="ClamAV utilgjengelig"}
            }
            let label=allWrites ? "Overvåker alle filtyper":"Overvåker risikofiler"
            let next=warning.isEmpty ? "\(label) • \(total) kontrollert • \(missed) ufullstendige" : warning
            if watchStatus != next {watchStatus=next}
            do {try await Task.sleep(for:.milliseconds(350))}catch{return}
        }
    }
}
