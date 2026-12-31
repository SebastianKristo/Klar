import SwiftUI
import IOKit
import SystemConfiguration
import CoreAudio
import CoreMediaIO

struct DeviceMetrics {
    struct Accessory {let name:String,icon:String,percent:Int}
    var accessories=[Accessory]()
    var cpuTemp = -1.0,gpuTemp = -1.0
    var gpu:Double?,cpu:Double?,ticks:ProcessorSample?
    var disk=[UInt64:UInt64](),readRate:Int64?
    var cpuHeat=[Double](),gpuHeat=[Double]()
    var gpuHistory=[Double](),cpuHistory=[Double](),ramHistory=[Double](),down=[Double](),up=[Double]()
    var cores=[ProcessorSample](),coreUsage=[Double]()
    var link="Nettverk"
    var score:Int32 = -1
    var mic:Bool?,camera:Bool?
    init(){}
    static func services(_ name:String,_ visit:(io_service_t)->Void){
        var iterator:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching(name),&iterator)==0 else{return}
        defer{IOObjectRelease(iterator)}
        while true {
            let item=IOIteratorNext(iterator)
            if item==0 {break}
            visit(item);IOObjectRelease(item)
        }
    }
    static func property(_ item:io_service_t,_ key:String)->Any?{
        IORegistryEntryCreateCFProperty(item,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
    }
    static func devices()->[Accessory]{
        var items=[Accessory]()
        services("AppleDeviceManagementHIDEventService"){item in
            guard let n=property(item,"BatteryPercent") as? Int,(0...100).contains(n),let name=property(item,"Product") as? String,!items.contains(where:{$0.name==name}) else{return}
            let lower=name.lowercased()
            let glyph=lower.contains("mouse") ? "computermouse":lower.contains("keyboard") ? "keyboard":lower.contains("trackpad") ? "rectangle":lower.contains("iphone") ? "iphone":"battery.75percent"
            items.append(Accessory(name:name,icon:glyph,percent:n))
        }
        return items
    }
    init(previous:Reading?,reading:Reading){
        let old=previous?.monitor ?? DeviceMetrics()
        var raw=[UInt64](repeating:0,count:384)
        let n=Int(klar_core_ticks(&raw,128))
        for i in 0..<n {
            let tick=ProcessorSample(user:raw[i*3],system:raw[i*3+1],idle:raw[i*3+2])
            cores.append(tick)
            if old.cores.indices.contains(i),let value=tick.load(since:old.cores[i]) {coreUsage.append(value.busy)}
        }
        ticks=ProcessorSample.read()
        if let before=old.ticks {cpu=ticks?.load(since:before)?.busy}
        klar_temperatures(&cpuTemp,&gpuTemp)
        Self.services("IOAccelerator"){item in
            if let stats=Self.property(item,"PerformanceStatistics") as? [String:Any],let n=stats["Device Utilization %"] as? NSNumber,(0...100).contains(n.doubleValue){gpu=n.doubleValue}
        }
        Self.services("IOBlockStorageDriver"){item in
            var id:UInt64=0
            if IORegistryEntryGetRegistryEntryID(item,&id)==0,let d=Self.property(item,"Statistics") as? [String:Any],let bytes=d["Bytes (Read)"] as? UInt64 {disk[id]=bytes}
        }
        if let previous,reading.instant>previous.instant {
            var rate:Int64=0
            var matched=false
            for (key,value) in disk {
                if let prior=old.disk[key],value>=prior {
                    matched=true
                    let delta=klar_rate(prior,value,reading.instant-previous.instant)
                    rate += min(Int64.max-rate,delta)
                }
            }
            if matched {readRate=rate}
        }
        accessories=Self.devices()
        func series(_ list:[Double],_ n:Double?)->[Double]{guard let n else{return list};return Array(list.suffix(29))+[n]}
        cpuHeat=series(old.cpuHeat,cpuTemp>=0 ? cpuTemp:nil)
        gpuHeat=series(old.gpuHeat,gpuTemp>=0 ? gpuTemp:nil)
        gpuHistory=series(old.gpuHistory,gpu);cpuHistory=series(old.cpuHistory,cpu)
        ramHistory=series(old.ramHistory,reading.memory*100)
        down=series(old.down,Double(reading.network.0));up=series(old.up,Double(reading.network.1))
        if let cpu,reading.total>0 {score=klar_health(cpu,min(100,reading.memory*100),reading.storage.fraction*100,UInt32(ProcessInfo.processInfo.thermalState.rawValue))}
        if let store=SCDynamicStoreCreate(nil,"Klar" as CFString,nil,nil),let state=SCDynamicStoreCopyValue(store,"State:/Network/Global/IPv4" as CFString) as? [String:Any],let device=state["PrimaryInterface"] as? String {link=device}
        if let devices=SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],let interface=devices.first(where:{(SCNetworkInterfaceGetBSDName($0) as String?)==link}) {
            let kind=SCNetworkInterfaceGetInterfaceType(interface) as String?
            if kind=="IEEE80211" {link="Wi-Fi"} else if kind=="Ethernet" {link="Ethernet"}
        }
        mic=Self.inputBusy();camera=Self.cameraBusy()
    }
    static func inputBusy()->Bool?{
        var key=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultInputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
        var id:UInt32=0,len:UInt32=4,active:UInt32=0
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&key,0,nil,&len,&id)==0,id != 0 else{return nil}
        key.mSelector=kAudioDevicePropertyDeviceIsRunningSomewhere
        return AudioObjectGetPropertyData(id,&key,0,nil,&len,&active)==0 ? active != 0:nil
    }
    static func cameraBusy()->Bool?{
        var key=CMIOObjectPropertyAddress(mSelector:CMIOObjectPropertySelector(kCMIOHardwarePropertyDefaultInputDevice),mScope:CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),mElement:0)
        var id:UInt32=0,len:UInt32=0,active:UInt32=0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject),&key,0,nil,4,&len,&id)==0,id != 0 else{return nil}
        key.mSelector=CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere)
        return CMIOObjectGetPropertyData(id,&key,0,nil,4,&len,&active)==0 ? active != 0:nil
    }
}
