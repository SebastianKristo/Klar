import SwiftUI

struct MenuPlacement {
    let bounds:CGRect
    let anchor:CGPoint
    var narrow:Bool {bounds.width<840}
    var mainX:CGFloat {max(bounds.minX,min(bounds.maxX-420,anchor.x-210))}
    var detailRight:Bool {mainX-bounds.minX < bounds.maxX-mainX-420}
    func frame(_ wide:Bool)->CGRect {
        let width=min(bounds.width,wide && !narrow ? 840:420)
        let height=min(676,bounds.height)
        let x=mainX-(wide && !detailRight ? 420:0)
        return CGRect(x:max(bounds.minX,min(bounds.maxX-width,x)),y:max(bounds.minY,min(bounds.maxY,anchor.y)-height),width:width,height:height)
    }
}
private final class StatusPanel:NSPanel {
    override var canBecomeKey:Bool {true}
}
@MainActor final class StatusIcon:NSObject,NSApplicationDelegate {
    static let model=Model()
    private(set) var item:NSStatusItem?
    private var popup:StatusPanel?
    static var showMain:(()->Void)?
    private var updateLoop:Task<Void,Never>?
    private weak var mainWindow:NSWindow?
    private var quitting=false
    static var updates:(()->Void)?
    private var cpuTask:Task<Void,Never>?
    static var settings:(()->Void)?
    static weak var current:StatusIcon?

    func applicationWillFinishLaunching(_ notification:Notification){
        let prefs=UserDefaults.standard
        if prefs.bool(forKey:"watch") || prefs.bool(forKey:"checkFiles") {
            Task.detached(priority:.medium){ ResidentAV.shared.prepare() }
        }
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        Self.current=self
        NotificationCenter.default.addObserver(self,selector:#selector(closing(_:)),name:NSWindow.willCloseNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(activated(_:)),name:NSWindow.didBecomeKeyNotification,object:nil)
        updateLoop=Task {
            while !Task.isCancelled {
                if let release=try? await KlarRelease.latest() {
                    Self.model.availableVersion=release.newer ? release.version:nil
                }
                do {try await Task.sleep(for:.seconds(21600))} catch {return}
            }
        }
        apply()
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    func register(_ window:NSWindow){
        mainWindow=window
        foreground()
    }
    func foreground(){
        if NSApp.activationPolicy() == .accessory {NSApp.setActivationPolicy(.regular)}
    }
    @objc private func activated(_ note:Notification){
        if let window=note.object as? NSWindow,window === mainWindow {foreground()}
    }
    @objc private func closing(_ note:Notification){
        guard let window=note.object as? NSWindow,(window === mainWindow || window.identifier?.rawValue == "main") else{return}
        DispatchQueue.main.async { [weak self] in
            guard let self,!self.quitting,self.mainWindow?.isVisible != true else{return}
            if self.item?.isVisible != true {self.apply()}
            if self.item?.isVisible == true {NSApp.setActivationPolicy(.accessory)}
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        if mainWindow?.isVisible != true {foreground();Self.showMain?();return false}
        return true
    }
    func applicationWillTerminate(_ notification:Notification){
        quitting=true;updateLoop?.cancel();cpuTask?.cancel()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    @objc private func refresh(){
        dismiss()
        if item == nil || item?.isVisible == false {apply()}
    }
    func apply(recreate:Bool=false,enabled:Bool=UserDefaults.standard.object(forKey:"showMenu") as? Bool ?? true){
        cpuTask?.cancel();cpuTask=nil
        if !enabled || recreate {
            dismiss()
            if let item {NSStatusBar.system.removeStatusItem(item);self.item=nil}
        }
        guard enabled else{foreground();return}
        if item==nil {item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)}
        guard let item,let button=item.button else{return}
        item.isVisible=true
        let image=NSImage(size:NSSize(width:18,height:18),flipped:false){_ in
            NSColor.black.set()
            let frame=NSBezierPath(roundedRect:NSRect(x:1.2,y:4.5,width:15.6,height:11.5),xRadius:2.5,yRadius:2.5)
            frame.lineWidth=1.6;frame.stroke()
            NSBezierPath(roundedRect:NSRect(x:5,y:1,width:8,height:1.7),xRadius:0.85,yRadius:0.85).fill()
            NSRect(x:8,y:2,width:2,height:2.6).fill()
            let star=NSBezierPath()
            star.move(to:NSPoint(x:9,y:14))
            for (x,y) in [(10.1,11.4),(13,10.3),(10.1,9.2),(9,6.5),(7.9,9.2),(5,10.3),(7.9,11.4)] {star.line(to:NSPoint(x:x,y:y))}
            star.close();star.fill()
            return true
        }
        image.isTemplate=true
        let show=UserDefaults.standard.bool(forKey:"statusCPU")
        item.length=show ? NSStatusItem.variableLength:NSStatusItem.squareLength
        button.image=image
        button.imagePosition=show ? .imageLeading:.imageOnly
        button.title=show ? " – %":""
        if show {
            button.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
            cpuTask=Task { @MainActor [weak button] in
                var previous=ProcessorSample.read()
                while !Task.isCancelled,button != nil {
                    do {try await Task.sleep(for:.seconds(ProcessInfo.processInfo.isLowPowerModeEnabled ? 8:3))} catch {return}
                    let current=ProcessorSample.read()
                    if let previous,let load=current?.load(since:previous) {
                        button?.title=" \(Int(load.busy.rounded())) %"
                    }
                    previous=current
                }
            }
        }
        button.toolTip="Klar";button.setAccessibilityLabel("Klar")
        button.target=self;button.action=#selector(toggle)
    }
    @objc func toggle(){
        if popup != nil {dismiss();return}
        guard let b=item?.button,let window=b.window,let screen=window.screen else{return}
        let rect=window.convertToScreen(b.convert(b.bounds,to:nil))
        let layout=MenuPlacement(bounds:screen.visibleFrame.insetBy(dx:8,dy:6),anchor:CGPoint(x:rect.midX,y:rect.minY-5))
        let first=layout.frame(false)
        let panel=StatusPanel(contentRect:first,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.level = .popUpMenu
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=true
        panel.hidesOnDeactivate=false
        panel.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        var content=MenuContent(m:Self.model)
        content.narrow=layout.narrow
        content.detailRight=layout.detailRight
        content.resize={ [weak panel] wide in panel?.setFrame(layout.frame(wide),display:true,animate:false)}
        let host=NSHostingView(rootView:ScrollView([.vertical,.horizontal],showsIndicators:false){content.fixedSize()}.clipShape(RoundedRectangle(cornerRadius:17)))
        host.sizingOptions=[]
        panel.contentView=host
        panel.setFrame(first,display:true)
        popup=panel;panel.makeKeyAndOrderFront(nil)
    }
    func dismiss(){popup?.orderOut(nil);popup?.contentView=nil;popup=nil}
}
