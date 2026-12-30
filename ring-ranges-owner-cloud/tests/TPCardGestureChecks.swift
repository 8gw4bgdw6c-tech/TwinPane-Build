import Foundation
import SwiftUI

// Compile alongside the same product sources/bridging header as the state job.
// No device launch or user defaults. -D TP_GESTURE_CHECK_MAIN for a separate runner.
@MainActor enum TPCardGestureChecks {
    enum Failure: Error { case check(String) }
    static func run() throws -> Int {
        var n=0
        func expect(_ ok: Bool, _ label: String) throws {
            if !ok { throw Failure.check(label) }; n += 1
        }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a-b) < 1e-7 }
        let now=Date(timeIntervalSince1970:120)
        let screen=CGRect(x:0,y:0,width:393,height:852)
        let delta=CGSize(width:12,height:19)
        // Inject model routes at points in the launch card's outer gesture band.
        func point(_ route: TPGestureRegion, in frame: CGRect) -> CGPoint {
            switch route {
            case TPGestureHome: return CGPoint(x:frame.midX,y:frame.maxY+2)
            case TPGestureEdge: return CGPoint(x:frame.midX+frame.width/4,y:frame.maxY+2)
            case TPGestureRightCorner: return CGPoint(x:frame.maxX,y:frame.maxY)
            default: preconditionFailure("unexpected fixture route")
            }
        }
        func fixture(_ i:Int,_ trimmed:Bool, bounds:CGRect? = nil) throws -> TPWindowModel {
            let canvas=bounds ?? screen
            let prefs=try TPWindowPreferences(customRatioEnabled:true,ratioWeight:17,
                customDampingEnabled:false,damping:1.1,fourEdges:true,singleTapMinimize:trimmed,
                leftCornerEnabled:trimmed)
            let input=try TPRuntimeLaunchConfiguration.make(preferences:prefs,orientation:i,
                screenBounds:canvas,canvasBounds:canvas)
            let cfg=try TPWindowConfiguration(input)
            let geom=try TPSceneGeometry(input["sceneGeometry"] as! NSDictionary,referenceSize:cfg.referenceSize)
            let m=try TPWindowModel(configuration:cfg,sceneGeometry:geom)
            if trimmed {
                let t=now.addingTimeInterval(-1), p=m.frame.origin
                let c=m.receiveGesture(origin:p,time:t,epoch:0,
                    active:nil,startFrame:m.frame,classify:{ TPGestureLeftCorner })!
                try expect(try m.sceneTrimForDrag(c,canvasSize:canvas.size,location:p,translation:.zero,time:t)==nil,"trim begin")
                let baseline=CGSize(width:1,height:1)
                try expect(try m.sceneTrimForDrag(c,canvasSize:canvas.size,location:CGPoint(x:p.x+1,y:p.y+1),
                    translation:baseline,time:t.addingTimeInterval(0.01))==nil,"trim baseline")
                // 393pt short side: 20/40pt quantize to 0.1/0.2; I1 swaps the axes.
                let drag=i == 1 ? CGSize(width:41,height:21) : CGSize(width:21,height:41)
                guard let trim=try m.sceneTrimForDrag(c,canvasSize:canvas.size,
                    location:CGPoint(x:p.x+drag.width,y:p.y+drag.height),translation:drag,
                    time:t.addingTimeInterval(0.02)) else { throw Failure.check("missing trim") }
                try expect(trim==CGPoint(x:0.1,y:0.2),"trim value")
                let display=try m.displayProjection(medusaed:true,orientation:i,trim:trim)
                try expect(m.publishSceneTrim(capture:c,expected:m.scenePresentation,trim:trim,display:display),"publish trim")
                try expect(m.finishDrag(c,by:drag) && m.sceneProjection==display && m.frame==display.displayFrame,"did not synthesize resize")
                m.gestureCapture=nil
            }
            return m
        }
        for i in [1,3] { for alternate in [false,true] { for early in [false,true] {
            for route in [TPGestureRightCorner,TPGestureEdge,TPGestureHome] {
                let m=try fixture(i,alternate), base=m.frame
                let display=m.sceneProjection!, before=m.scenePresentation
                let p=point(route,in:base)
                let c=m.receiveGesture(origin:p,time:now,epoch:0,active:nil,startFrame:base,classify:{route})!
                try expect(m.freezeGesture(c),"freeze")
                let visible:CGRect
                if route == TPGestureEdge {
                    try expect(m.recognizeEdgeLongPress(c,translation:.zero),"edge hold")
                    visible=m.previewEdgeScale(by:delta,capture:c)
                } else if route == TPGestureHome {
                    visible=m.previewHomeScale(by:delta,from:base)
                    try expect(m.previewHomeScale(by:CGSize(width:90,height:0),from:base)==base,"transverse Home")
                } else { visible=m.previewResize(by:delta,origin:p,from:base,useOriginalCornerFormula:true) }
                let scale=m.projectedScale(for:visible)!
                if route != TPGestureRightCorner {
                    let sf=display.sceneFrame
                    let den=i == 1 ? sf.height : sf.width*sf.width/sf.height
                    let candidate=display.finalScale+2*delta.height/den
                    try expect(near(scale,candidate),"aligned / trimmed divisor")
                }
                try expect(near(visible.midX,base.midX) && near(visible.midY,base.midY) && scale>display.finalScale,"live scale")
                try expect(near(visible.width,display.unitDisplaySize.width*scale) && near(visible.height,display.unitDisplaySize.height*scale),"visible footprint")
                try expect(near(m.visibleCornerRadius(for:visible),12*display.containerScale*scale),"hit radius")
                var t=Transaction(animation:nil)
                if early {
                    try expect(m.resetGestureState(c,translation:CGSize(width:1,height:2),transaction:&t),"early reset")
                    try expect(m.endingGesture(origin:p,time:now,epoch:0)==c,"preserve receipt")
                }
                try expect(m.finishDrag(c,by:delta),"release")
                m.gestureCapture=nil
                let settled=m.scenePresentation
                if route == TPGestureHome {
                    try expect(settled==before,"Home cannot commit scale or movement")
                } else {
                    let live=try m.displayProjection(medusaed:true,orientation:i,trim:m.sceneCardTrim!)
                    try expect(live==m.sceneProjection && near(live.finalScale,scale) && m.frame==visible,"display owner diverged")
                    try expect(live.contentSize==display.contentSize && live.sceneFrame==display.sceneFrame,"native resized")
                }
                try expect(!m.resetGestureState(c,translation:delta,transaction:&t) && m.scenePresentation==settled,"late reset")
                try expect(m.canSwitchFloatingCard && !m.finishDrag(c,by:delta),"receipt retained")
                try expect(try m.minimize(in:screen,inset:44,horizontalEdges:false),"dock")
                try expect(near(m.displayFrame.width,display.unitDisplaySize.width*0.18) && near(m.displayFrame.maxX,393),"dock size/edge")
                try expect(m.restoreMiniTap(epoch:m.gestureEpoch,from:m.displayFrame) && m.scenePresentation==settled,"restore saved owner")
            }
        } } }
        for single in [false,true] {
            for early in [false,true] {
                let m=try fixture(1,single), p=point(TPGestureHome,in:m.frame)
                let before=m.scenePresentation
                let c=m.receiveGesture(origin:p,time:now,epoch:0,active:nil,startFrame:m.frame,classify:{ TPGestureHome })!
                var seq=TPHomeTapSequence()
                seq.record(origin:p,time:now,translation:.zero,startFrame:m.frame,epoch:0,region:TPGestureHome,longPress:false)
                try expect(m.observeHomeTap(seq) && m.freezeGesture(c),"tap record")
                var tx=Transaction(animation:nil)
                if early { try expect(m.resetGestureState(c,translation:.zero,transaction:&tx),"tap reset") }
                try expect(m.finishDrag(c,by:.zero),"tap ends")
                m.gestureCapture=nil
                try expect(m.consumeHomeTap(seq,origin:p,time:now,translation:.zero,count:single ? 1 : 2,epoch:0),"tap accepted")
                try expect(try m.minimize(in:screen,inset:44,horizontalEdges:false),"tap docks")
                try expect(!m.resetGestureState(c,translation:delta,transaction:&tx) && m.isMini && m.scenePresentation==before,"tap late reset")
            }
        }
        for route in [TPGestureHome,TPGestureEdge,TPGestureRightCorner] {
            let m=try fixture(3,true), before=m.scenePresentation
            let shown=m.frame.offsetBy(dx:4,dy:5)
            let c=m.receiveGesture(origin:point(route,in:shown),time:now,epoch:0,active:nil,
                startFrame:shown,classify:{route})!
            try expect(m.freezeGesture(c),"freeze before cancel")
            m.cancelGesture()
            var tx=Transaction(animation:nil)
            try expect(!m.finishDrag(c,by:delta) && !m.resetGestureState(c,translation:delta,transaction:&tx) && m.scenePresentation==before,"cancel")
            let next=m.receiveGesture(origin:point(TPGestureEdge,in:m.frame),time:now.addingTimeInterval(1),epoch:m.gestureEpoch,
                active:nil,startFrame:m.frame,classify:{TPGestureEdge})!
            try expect(m.freezeGesture(next) && !m.finishDrag(c,by:delta) && m.gestureCapture==next,"late end")
            try expect(m.finishDrag(next,by:delta) && m.frame==before.frame.offsetBy(dx:12,dy:19),"shoulder movement")
        }
        for early in [false,true] {
            let m=try fixture(1,false)
            let c=m.receiveGesture(origin:point(TPGestureHome,in:m.frame),time:now,epoch:0,active:nil,startFrame:m.frame,classify:{TPGestureHome})!
            try expect(m.freezeGesture(c),"release capture")
            var tx=Transaction(animation:nil)
            if early { try expect(m.resetGestureState(c,translation:delta,transaction:&tx),"early flick reset") }
            try expect(m.finishDrag(c,by:delta) && m.consumeHomeFullscreen(c) && !m.consumeHomeFullscreen(c),"fullscreen once")
        }
        let held=try fixture(1,true)
        let hc=held.receiveGesture(origin:point(TPGestureHome,in:held.frame),time:now,epoch:0,active:nil,startFrame:held.frame,classify:{TPGestureHome})!
        try expect(held.freezeGesture(hc) && held.recognizeHomeLongPress(hc) && !held.finishDrag(hc,by:delta) && !held.consumeHomeFullscreen(hc),"direction consumed")
        try checkReleases(screen:screen, now:now)
        return n
    }

    // Use the production release gate rather than the legacy TPHomeTapSequence fixture.
    private static func checkReleases(screen:CGRect, now:Date) throws {
        let defaults=try TPWindowPreferences(customRatioEnabled:false, ratioWeight:17,
            customDampingEnabled:false, damping:1.1, fourEdges:true)
        let store=try TPSettingsStore(preferences:defaults, applications:[], headerApplicationIDs:[])
        let input=try TPRuntimeLaunchConfiguration.make(preferences:defaults, orientation:1,
            screenBounds:screen, canvasBounds:screen)
        let cfg=try TPWindowConfiguration(input)
        let geom=try TPSceneGeometry(input["sceneGeometry"] as! NSDictionary, referenceSize:cfg.referenceSize)
        let model=try TPWindowModel(configuration:cfg, sceneGeometry:geom)
        model.observeSettings(store)
        var time=now
        func contact(_ region:TPGestureRegion) throws -> TPGestureCapture {
            time=time.addingTimeInterval(1)
            let p=CGPoint(x:region == TPGestureHome ? model.frame.midX : model.frame.maxX,
                          y:model.frame.maxY+1)
            guard let c=model.receiveGesture(origin:p,time:time,epoch:model.gestureEpoch,
                active:nil,startFrame:model.frame,classify:{region}) else { throw Failure.check("release setup") }
            return c
        }
        func tap(_ c:TPGestureCapture, duration:Double = 0.1) -> Bool {
            model.consumeSingleRelease(c,time:time.addingTimeInterval(duration),translation:CGSize(width:2,height:1))
        }
        var tx=Transaction(animation:nil)
        for single in [false,true] { for right in [false,true] { for early in [false,true] {
            try store.apply(.setOption(id:"singleTapMinimize",value:.flag(single)))
            try store.apply(.setOption(id:"rightCorner",value:.flag(right)))
            for region in [TPGestureHome,TPGestureRightCorner] {
                let c=try contact(region)
                if early, !model.resetGestureState(c,translation:.zero,transaction:&tx) { throw Failure.check("reset") }
                let accepted=tap(c)
                guard accepted == (region == TPGestureHome ? single : right), !tap(c) else {
                    throw Failure.check("release routing or duplicate")
                }
                if accepted, region == TPGestureHome {
                    guard try model.minimize(in:screen,inset:44,horizontalEdges:false), model.isMini,
                          model.restoreFromMini() else { throw Failure.check("single dock") }
                } else if accepted {
                    let old=model.sceneMedusaed!, before=model.sceneFrame!
                    let target=try model.displayProjection(medusaed:!old,orientation:1,trim:.zero)
                    guard model.publishSceneRatio(capture:c,expectedMedusaed:old,expectedSceneFrame:before,
                        targetMedusaed:!old,targetSceneFrame:target.sceneFrame,
                        targetHostFrame:target.displayFrame,targetDisplay:target),
                        model.sceneMedusaed == !old, model.sceneFrame != before else {
                        throw Failure.check("R failed to change live logical frame")
                    }
                }
                model.gestureCapture=nil
            }
        } } }
        let held=try contact(TPGestureRightCorner)
        guard model.recognizeCornerLongPress(held), !tap(held) else { throw Failure.check("hold became tap") }
        let late=try contact(TPGestureRightCorner)
        guard !tap(late,duration:0.5) else { throw Failure.check("duration equality") }
        let moved=try contact(TPGestureHome)
        model.sampleReleaseTravel(moved,translation:CGSize(width:11,height:0))
        guard !tap(moved) else { throw Failure.check("return-to-origin became tap") }
        let stale=try contact(TPGestureRightCorner)
        try store.apply(.setOption(id:"rightCorner",value:.flag(false)))
        try store.apply(.setOption(id:"rightCorner",value:.flag(true)))
        guard !tap(stale) else { throw Failure.check("policy flip revived old touch") }
        let cancelled=try contact(TPGestureHome)
        model.cancelGesture()
        guard !tap(cancelled) else { throw Failure.check("cancel became tap") }
        print("TWINPANE_CARD_RELEASE_PASS combinations=16 realScene=false systemTouch=false")
    }
}

#if TP_GESTURE_CHECK_MAIN
@main @MainActor struct TPCardGestureCheckMain {
    static func main() throws {
        let checks=try TPCardGestureChecks.run()
        print("TP_CARD_MODEL_PASS checks=\(checks)")
    }
}
#endif
