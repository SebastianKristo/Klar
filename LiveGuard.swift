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
        let inbox=guardStream.inbox
        let external=UserDefaults.standard.bool(forKey:"watchExternal")
        var volumes=[String:LiveGuard]()
        var wakes=inbox.wakeups.makeAsyncIterator()
        var refresh:Task<Void,Never>?
        defer {refresh?.cancel()}
        var nextCheck=0.0, failed=0
        var total=0,missed=0
        var failures:UInt32=0
        var warning=""
        var reportedLoss=false
        let roots=([home.appendingPathComponent("Downloads").path]+(UserDefaults.standard.stringArray(forKey:"watchFolders") ?? [])).map{$0+"/"}
        while !Task.isCancelled {
            let now=ProcessInfo.processInfo.systemUptime
            if external && now>=nextCheck {
                nextCheck=now+3
                refresh?.cancel()
                refresh=Task {
                    do {try await Task.sleep(for:.seconds(3))} catch {return}
                    inbox.wake()
                }
                let disks=await Task.detached(priority:.utility){ () -> Set<String>? in
                    guard let urls=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:[.volumeIsLocalKey],options:.skipHiddenVolumes) else{return nil}
                    return Set(urls.filter { $0.path.hasPrefix("/Volumes/") && (try? $0.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal)==true }.map(\.path))
                }.value
                if Task.isCancelled{return}
                if let disks {
                    volumes=volumes.filter{disks.contains($0.key)}
                    for path in disks where volumes[path]==nil {
                        volumes[path]=LiveGuard([path],shared:guardStream.inbox)
                    }
                    failed=disks.count-volumes.count
                } else {failed=1}
            }
            let (batch,lost)=guardStream.inbox.take()
            if lost && !reportedLoss {
                reportedLoss=true
                warning="Hendelser tapt. Kjør manuelt søk."
                log(warning)
                if message.isEmpty {message=warning}
            }
            if !batch.isEmpty {
                let result=await Task.detached(priority:.utility){()->(ResidentAV.Result?,[URL],[String],Int) in
                    var urls=[URL](), suspicious=[String](), unavailable=0
                    for path in batch {
                        let include=allWrites || roots.contains(where:{path.hasPrefix($0)}) || fm.isExecutableFile(atPath:path)
                        let flags=path.utf8CString.withUnsafeBytes{klar_watch_policy($0.bindMemory(to:UInt8.self).baseAddress,$0.count-1,include ? 1:0)}
                        let url=URL(fileURLWithPath:path)
                        let info:URLResourceValues
                        do {info=try url.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.isUbiquitousItemKey])}
                        catch {
                            let e=error as NSError
                            if !(e.domain==NSCocoaErrorDomain && e.code==NSFileReadNoSuchFileError) {unavailable+=1}
                            continue
                        }
                        if info.isDirectory==true {
                            do {try inbox.expand(url)} catch {unavailable+=1}
                            continue
                        }
                        guard flags != 0,info.isRegularFile==true,info.isSymbolicLink != true,info.isUbiquitousItem != true,
                              url.resolvingSymlinksInPath().path==url.standardizedFileURL.path else{continue}
                        urls.append(url)
                        if flags & 8 != 0 {suspicious.append(url.lastPathComponent)}
                    }
                    return (urls.isEmpty ? nil:ResidentAV.live.scan(urls),urls,suspicious,unavailable)
                }.value
                if Task.isCancelled{return}
                missed+=result.3
                if let report=result.0 {
                    failures=0
                    total+=report.files+report.cached; missed+=report.skipped
                    if !report.findings.isEmpty || !result.2.isEmpty {
                        warning = !report.findings.isEmpty ? "Mulig skadevare" : "Sjekk filnavn"
                        message=warning+"\n"+String((report.local.output+"\n"+result.2.joined(separator:"\n")).prefix(800))
                        NSApp.requestUserAttention(.informationalRequest)
                        log(warning+" • "+report.summary)
                    }
                    // Recording every clean event in UserDefaults would trigger more writes.
                    if !allWrites || !report.findings.isEmpty {record(report.summary)}
                } else if !result.1.isEmpty {
                    if failures==0 {log("ClamAV utilgjengelig. Filene legges tilbake i køen.")}
                    failures=min(failures+1,6)
                    for url in result.1 {inbox.push(url.path)}
                }
            }
            let label=allWrites ? "Overvåker alle filtyper":"Overvåker risikofiler"
            let coverage=(volumes.isEmpty ? "1 disk":"\(1+volumes.count) disker")+(failed>0 ? " • mangler disktilgang":"")
            let detail=warning.isEmpty ? "\(label) • \(total) kontrollert • \(missed) ufullstendige" : warning
            let next=coverage+" • "+(failures>0 ? "ClamAV utilgjengelig. Prøver på nytt.":detail)
            if watchStatus != next {watchStatus=next}
            let wait=inbox.waitMillis(batch.count,failures)
            if wait==0 {
                guard await wakes.next() != nil else {return}
            } else {
                do {try await Task.sleep(for:.milliseconds(Int(wait)))}catch{return}
            }
        }
    }
}
