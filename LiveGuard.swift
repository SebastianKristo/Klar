import AppKit

@MainActor extension Model {
    func watchVolume() async {
        guard Shield.available else {watchStatus="Filkontroll av • ClamAV mangler";return}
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
                        let flags=path.utf8CString.withUnsafeBytes{klar_guard_flags($0.bindMemory(to:UInt8.self).baseAddress,$0.count-1)}
                        guard flags != 0 || roots.contains(where:{path.hasPrefix($0)}) || fm.isExecutableFile(atPath:path) else{continue}
                        let url=URL(fileURLWithPath:path)
                        guard !path.contains("/.Klar-Karantene/"),!path.contains("/.Trash/"),
                              let info=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isUbiquitousItemKey]),
                              info.isRegularFile==true,info.isSymbolicLink != true,info.isUbiquitousItem != true,
                              url.resolvingSymlinksInPath().path==url.standardizedFileURL.path else{continue}
                        urls.append(url)
                        if flags & 8 != 0 {suspicious.append(url.lastPathComponent)}
                    }
                    return (urls.isEmpty ? nil:ResidentAV.shared.scan(urls),urls.count,suspicious)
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
                    record(report.summary)
                } else if result.1>0 {missed+=result.1;warning="ClamAV utilgjengelig"}
            }
            watchStatus=warning.isEmpty ? "Overvåker • \(total) kontrollert • \(missed) ufullstendige" : warning
            do {try await Task.sleep(for:.milliseconds(350))}catch{return}
        }
    }
}
