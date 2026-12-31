import AppKit
import IOKit.ps

private final class NetworkCounters {
    var values=[String:(UInt64,UInt64)]()
    static func read()->[String:(UInt64,UInt64)] {
        let counters=NetworkCounters()
        let ok=klar_interfaces(Unmanaged.passUnretained(counters).toOpaque()){ptr,name,rx,tx in
            guard let ptr,let name else{return}
            Unmanaged<NetworkCounters>.fromOpaque(ptr).takeUnretainedValue().values[String(cString:name)]=(rx,tx)
        }
        return ok ? counters.values:[:]
    }
}
extension Reading {
    func leaders(cpu:Bool)->[(String,Double,Int64,Int32)]{
        let scores=apps.map{cpu ? $0.1:Double($0.2)}
        var indices=[UInt32](repeating:0,count:5)
        let n=klar_leaders(scores,scores.count,&indices,5)
        return indices.prefix(n).map{apps[Int($0)]}
    }
    mutating func readNative(previous:Reading?) {
        let dt=max(0.001,instant-(previous?.instant ?? instant))
        var a:UInt64=0,w:UInt64=0,c:UInt64=0
        if klar_pages(&a,&w,&c){
            let page=Int64(getpagesize())
            active=Int64(a)*page;wired=Int64(w)*page;compressed=Int64(c)*page
            ram=active+wired+compressed
        }
        let running=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular && $0.processIdentifier>0}
        let roots=running.map(\.processIdentifier)
        let cap=4096
        var pids=[Int32](repeating:0,count:cap),parents=pids,owners=pids
        let n=Int(klar_parents(&pids,&parents,Int32(cap)))
        klar_owners(pids,parents,n,roots,roots.count,&owners)
        var totals=[Int32:(Double,Int64)]()
        for i in 0..<n where owners[i]>0 {
            let pid=pids[i],owner=owners[i]
            var ticks:UInt64=0,rss:UInt64=0
            guard klar_process(pid,&ticks,&rss) else{continue}
            processTicks[pid]=ticks
            let old=previous?.processTicks[pid] ?? ticks
            let usage=max(0,klar_process_cpu(old,ticks,dt,1e9,1))
            let value=totals[owner] ?? (0,0)
            totals[owner]=(value.0+usage,value.1+Int64(clamping:klar_footprint(pid,rss)))
        }
        for app in running {
            let pid=app.processIdentifier
            let label=[app.localizedName,app.bundleURL?.deletingPathExtension().lastPathComponent,app.executableURL?.lastPathComponent]
                .compactMap{$0?.trimmingCharacters(in:.whitespacesAndNewlines)}.first{!$0.isEmpty} ?? "PID "+String(pid)
            if let value=totals[pid]{apps.append((label,value.0,value.1,pid))}
        }
        let leaders=Set(self.leaders(cpu:true).map{$0.3}+self.leaders(cpu:false).map{$0.3})
        for app in running where leaders.contains(app.processIdentifier) {
            let pid=app.processIdentifier
            appIcons[pid]=previous?.appIcons[pid] ?? app.icon
        }
        counters=NetworkCounters.read()
        if let previous { received=previous.received; sent=previous.sent }
        var sampled=false
        for name in counters.keys.sorted() {
            guard let (rx,tx)=counters[name] else{continue}
            networkDetails.append(name+"   ↓ "+bytes(Int64(clamping:rx))+"   ↑ "+bytes(Int64(clamping:tx)))
            if let (oldRX,oldTX)=previous?.counters[name]{
                klar_delta(&received,oldRX,rx)
                klar_delta(&sent,oldTX,tx)
                sampled=true
            }
        }
        klar_tick(&received,dt)
        klar_tick(&sent,dt)
        network=(received.rate,sent.rate)
        if counters.isEmpty {networkRate="Utilgjengelig"}
        else if sampled {
            networkRate="↓ "+bytes(network.0)+"/s\n↑ "+bytes(network.1)+"/s"
        }
        guard let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else{return}
        for item in sources {
            guard let p=IOPSGetPowerSourceDescription(info,item)?.takeUnretainedValue() as? [String:Any],
                  p[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level=p[kIOPSCurrentCapacityKey] as? Int,let capacity=p[kIOPSMaxCapacityKey] as? Int,capacity>0 else{continue}
            charge=String(level*100/capacity)+" %"
            externalPower=(p[kIOPSPowerSourceStateKey] as? String)==kIOPSACPowerValue
            power=(p[kIOPSIsChargingKey] as? Bool)==true ? "Lader":externalPower ? "Tilkoblet strøm":"På batteri"
            if power=="Lader",let minutes=p[kIOPSTimeToFullChargeKey] as? Int,minutes>0 {power="Fulladet om ca. \(minutes) min"}
            if power=="På batteri",let minutes=p[kIOPSTimeToEmptyKey] as? Int,minutes>0 {power="Ca. "+String(minutes/60)+" t "+String(minutes%60)+" min igjen"}
            break
        }
    }
}
