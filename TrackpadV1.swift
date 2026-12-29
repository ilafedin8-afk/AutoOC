import AppKit
import Combine

final class AutoOCSwipeState: ObservableObject {
    private var monitor:Any?
    private var dx:CGFloat=0,dy:CGFloat=0
    private var lastTime:TimeInterval=0,lastMove:TimeInterval=0
    private var triggered=false
    func install(_ move:@escaping (Int)->Void) {
        guard monitor == nil else{return}
        monitor=NSEvent.addLocalMonitorForEvents(matching:[.swipe,.scrollWheel]){[weak self] event in
            guard let self=self,NSApp.isActive,let window=event.window,window.isKeyWindow else{return event}
            if let responder=window.firstResponder as? NSTextView,responder.isFieldEditor || responder.isEditable{return event}
            let now=event.timestamp
            if event.type == .swipe {
                if abs(event.deltaX)>abs(event.deltaY),abs(event.deltaX)>0.05,now-self.lastMove>0.35 {
                    self.lastMove=now;move(event.deltaX>0 ? -1:1);return nil
                }
                return event
            }
            if event.momentumPhase != [] {return event}
            let sx=event.scrollingDeltaX,sy=event.scrollingDeltaY
            if event.phase.contains(.began) || now-self.lastTime>0.30 {
                self.dx=0;self.dy=0;self.triggered=false
            }
            self.lastTime=now
            if event.phase.contains(.cancelled) || event.phase.contains(.ended) {self.dx=0;self.dy=0;self.triggered=false;return event}
            self.dx+=sx;self.dy+=sy
            if self.triggered,abs(sx)>abs(sy)*1.5{return nil}
            if abs(self.dx)>48,abs(self.dx)>abs(self.dy)*1.8,now-self.lastMove>0.35 {
                self.triggered=true;self.lastMove=now;move(self.dx>0 ? -1:1);return nil
            }
            return event
        }
    }
    deinit{if let monitor=monitor{NSEvent.removeMonitor(monitor)}}
}

