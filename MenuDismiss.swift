import SwiftUI

// Monitor only while a popover is on screen. Never swallow an outside click.
struct MenuDismiss:NSViewRepresentable {
    let dismiss:()->Void
    final class Anchor:NSView {
        var close:(()->Void)?
        private var monitors=[Any]()
        override func hitTest(_ point:NSPoint)->NSView?{nil}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else{return}
            let clicks:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
            if let global=NSEvent.addGlobalMonitorForEvents(matching:clicks,handler:{[weak self] _ in
                guard let self,self.window?.isVisible==true else{return}
                self.close?()
            }){monitors.append(global)}
            if let local=NSEvent.addLocalMonitorForEvents(matching:clicks.union(.keyDown),handler:{[weak self] e in
                guard let self,let root=self.window,root.isVisible else{return e}
                if e.type == .keyDown {
                    if e.keyCode==53 && (e.window==root || e.window==nil) {self.close?();return nil}
                    return e
                }
                if let button=StatusIcon.current?.item?.button, e.window==button.window {return e}
                var target=e.window
                while let w=target {
                    if w==root{return e}
                    target=w.parent
                }
                if !root.frame.contains(NSEvent.mouseLocation),NSApp.modalWindow==nil {self.close?()}
                return e
            }){monitors.append(local)}
        }
        func stop(){for m in monitors{NSEvent.removeMonitor(m)};monitors.removeAll()}
    }
    func makeNSView(context:Context)->Anchor {Anchor()}
    func updateNSView(_ view:Anchor,context:Context){view.close=dismiss}
    static func dismantleNSView(_ view:Anchor,coordinator:()){view.stop();view.close=nil}
}
