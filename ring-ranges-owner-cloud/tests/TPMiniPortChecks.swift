import SwiftUI
import UIKit
import Combine

// Test the real card model and onMiniWithdraw closure on a local UIView.
// No synthetic UITouch, remote Scene submission or process launch.
@MainActor enum TPMiniPortChecks {
    private enum Failure: Error { case reject(String) }
    static func run() throws -> Int {
        var count=0
        func check(_ value: Bool, _ message: String) throws {
            guard value else { throw Failure.reject(message) }
            count += 1
        }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a-b) < 1e-7 }
        let bounds=CGRect(x:0,y:0,width:400,height:800)
        let prefs=try TPWindowPreferences(customRatioEnabled:true,ratioWeight:17,
            customDampingEnabled:false,damping:1.1,fourEdges:true)
        let values=try TPRuntimeLaunchConfiguration.make(preferences:prefs,orientation:1,
            screenBounds:bounds,canvasBounds:bounds)
        let config=try TPWindowConfiguration(values)
        let geometry=try TPSceneGeometry(values["sceneGeometry"] as! NSDictionary,
                                         referenceSize:config.referenceSize)
        let t=Date(timeIntervalSince1970:100)
        for horizontal in [false,true] {
            for early in [false,true] {
                let m=try TPWindowModel(configuration:config,sceneGeometry:geometry)
                let normal=m.scenePresentation
                try check(try m.minimize(in:bounds,inset:34,horizontalEdges:horizontal),"mini enter")
                let start=m.displayFrame, epoch=m.gestureEpoch
                let p=CGPoint(x:start.midX,y:start.midY)
                guard let c=m.receiveGesture(origin:p,time:t,epoch:epoch,active:nil,
                    startFrame:start,mini:true,classify:{TPGestureMini}) else { throw Failure.reject("capture") }
                try check(m.freezeMiniGesture(c),"freeze")
                m.sampleSceneDrag(c,location:p,translation:.zero,time:t)
                let first=CGSize(width:7,height:-5)
                m.sampleSceneDrag(c,location:p,translation:first,time:t.addingTimeInterval(0.01))
                try check(m.previewMiniMove(by:first,from:start)==start,"first sample jumped")
                let tx: CGFloat=horizontal ? 30 : -500
                let ty: CGFloat=horizontal ? 900 : -30
                let delta=CGSize(width:tx+first.width,height:ty+first.height)
                m.sampleSceneDrag(c,location:p,translation:delta,time:t.addingTimeInterval(0.02))
                try check(m.previewMiniMove(by:delta,from:start)==start.offsetBy(dx:tx,dy:ty),"differenced preview")
                var transaction=Transaction(animation:nil)
                if early {
                    try check(m.resetGestureState(c,translation:delta,transaction:&transaction) &&
                        transaction.animation != nil && !transaction.disablesAnimations,"early animation")
                }
                try check(m.endingGesture(origin:p,time:t.addingTimeInterval(0.03),epoch:epoch)==c,"end")
                try check(m.moveMini(by:.zero,capture:c) && !m.moveMini(by:.zero,capture:c),"one end")
                let dock=m.displayFrame
                try check(horizontal ? (near(dock.maxY,766) && near(dock.midX,start.midX+tx)) :
                    (near(dock.minX,0) && near(dock.midY,start.midY+ty)),"redock from Changed")
                try check(dock.size==start.size && m.scenePresentation==normal &&
                    !m.resetGestureState(c,translation:.zero,transaction:&transaction),"late reset")
                try check(m.restoreMiniTap(epoch:epoch,from:dock) && m.scenePresentation==normal &&
                    !m.moveMini(by:delta,capture:c),"tap then stale end")
            }
            func flick(_ axis: CGFloat, _ distance: CGFloat) -> Bool {
                let p=horizontal ? CGPoint(x:100,y:axis) : CGPoint(x:axis,y:100)
                return TPGestureContract.shouldWithdrawMini(in:bounds,horizontalEdges:horizontal,
                    location:p,predictedEnd:CGPoint(x:p.x+distance,y:p.y))
            }
            try check(!flick(10,100) && !flick(9,50) && flick(9,51),"strict flick")
            let length=horizontal ? bounds.height : bounds.width
            try check(!flick(length-10,-100) && flick(length-9,-51),"far edge")
        }
        let app=TPSettingsApplication(image:nil,title:"Mini",bundleID:"test.mini",isSystem:false,
                                      isCustom:false,isEnabled:false,connection:.connected)
        let store=try TPSettingsStore(preferences:prefs,applications:[app],headerApplicationIDs:[])
        let stack=TPWindowStackController()
        stack.view.frame=bounds
        stack.bindFloatingAdmissionPolicy(store)
        let card=try TPCardViewController(checkingApplication:app,configuration:values,asIcon:false)
        try stack.addCard(card)
        card.checkActivity(.running)
        guard let host=card.children.first as? UIHostingController<TPCardRenderer> else {
            throw Failure.reject("card hosting controller")
        }
        let view=host.rootView, model=view.model
        try check(try model.minimize(in:bounds,inset:30,horizontalEdges:false),"mounted dock")
        let epoch=model.gestureEpoch, id=card.floatingID
        stack.observeCurrentApplicationBundleIdentifier("test.other")
        view.onMiniWithdraw(epoch)
        try check(!card.floatingWithdrawn && stack.floatingCards.isEmpty,"disabled policy stranded card")
        try store.apply(.setOption(id:"ownedFloatingAdmission",value:.flag(true)))
        stack.clearCurrentApplicationBundleIdentifier()
        view.onMiniWithdraw(epoch)
        try check(!card.floatingWithdrawn,"unknown current app")
        stack.observeCurrentApplicationBundleIdentifier(app.bundleID)
        view.onMiniWithdraw(epoch)
        try check(!card.floatingWithdrawn,"current app")
        stack.observeCurrentApplicationBundleIdentifier("test.other")
        store.isModifyingRing=true
        view.onMiniWithdraw(epoch)
        store.isModifyingRing=false
        try check(!card.floatingWithdrawn,"editing")
        let invalidate=stack.objectWillChange.sink { _ in card.cancelCurrentGesture() }
        view.onMiniWithdraw(epoch)
        invalidate.cancel()
        try check(model.gestureEpoch != epoch && !card.floatingWithdrawn,"owner invalidated during send")
        view.onMiniWithdraw(epoch)
        try check(!card.floatingWithdrawn,"stale callback")
        for admitted in [false,true] {
            try check((stack.floatingCards.first === card) == admitted,"wrong starting group")
            let current=model.gestureEpoch
            view.onMiniWithdraw(current)
            try check(card.floatingWithdrawn && stack.currentCardID == nil &&
                stack.floatingCards.isEmpty && stack.ringWindowSnapshot().map(\.id)==[id],"lost ring identity")
            try check(card.isWindowMiniaturized && !card.isRetired && card.parent === stack &&
                !model.closed && !model.restoreMiniTap(epoch:current,from:model.displayFrame),"retired or late tap")
            try stack.commitSelectedRingCard(liveSelected:{0})
            try check(!card.floatingWithdrawn && stack.floatingCards.first === card &&
                stack.currentCardID == id && stack.ringWindowSnapshot().map(\.id)==[id],"readmission failed")
            view.onMiniWithdraw(current)
            try check(!card.floatingWithdrawn && card.isWindowMiniaturized,"old callback after readmission")
        }
        try check(card.restoreWindowFromMini() && !model.closed,"cannot restore original window")
        try stack.removeCard(card)
        try check(stack.ringWindowSnapshot().isEmpty && stack.floatingCards.isEmpty,"fixture teardown")
        return count
    }
}
