static void reset(Scene &a, Scene &b) {
    a.activationState = b.activationState = 1; a.isWindow = b.isWindow = true;
    applicationInstance.connectedScenes = {&a,&b};
    gBoundScene = nullptr; gBootstrapGeneration = 0;
    gReconcileRunning = gReconcileQueued = false;
    unavailableScenes.clear(); gUnavailableScenes = nullptr; pending.clear();
    hostInstance = Host{}; lastStatus = -1;
}
static void drain() {
    int budget = 8;
    while (!pending.empty()) { assert(--budget > 0); auto f = pending.front(); pending.pop_front(); f(); }
}
int main() {
    Scene a{1}, b{2};
    reset(a,b);
    TPReconcileActiveScene("two active");
    assert(gBoundScene == &a && hostInstance.active == &a && lastStatus == 0);
    applicationInstance.connectedScenes = {&b,&a};
    TPReconcileActiveScene("reordered"); TPSceneLifecycleChanged(&b,true);
    assert(gBoundScene == &a && hostInstance.creations == 1 && hostInstance.retirements == 0);
    std::cout << "PASS two-active/pin/reorder/other-activation\n";

    TPSceneLifecycleChanged(&a,false); // Will-deactivate still reports active.
    assert(a.activationState == 1 && gBoundScene == &b && hostInstance.active == &b);
    assert(hostInstance.creations == 2 && hostInstance.retirements == 1);
    std::cout << "PASS exiting-owner-excluded/already-active-successor\n";

    reset(a,b); TPReconcileActiveScene("initial"); TPSceneLifecycleChanged(&b,false);
    assert(gBoundScene == &a && hostInstance.retirements == 0);
    TPSceneLifecycleChanged(&a,false);
    assert(!gBoundScene && !hostInstance.active && lastStatus == 11);
    TPSceneLifecycleChanged(&b,true);
    assert(gBoundScene == &b && hostInstance.creations == 2);
    std::cout << "PASS non-owner-exit/exclusion/activation-restores\n";

    reset(a,b); TPReconcileActiveScene("initial"); hostInstance.failRetire = true;
    TPSceneLifecycleChanged(&a,false); TPReconcileActiveScene("retry");
    assert(gBoundScene == &a && hostInstance.active == &a && hostInstance.creations == 1 && lastStatus == 14);
    std::cout << "PASS retirement-failure-blocks-replacement\n";

    reset(a,b);
    hostInstance.onBind = [&] { TPReconcileActiveScene("nested1"); TPReconcileActiveScene("nested2"); TPSceneLifecycleChanged(&b,true); };
    TPReconcileActiveScene("outer");
    assert(hostInstance.creations == 1 && pending.size() == 1 && gBoundScene == &a);
    drain(); assert(hostInstance.creations == 1 && hostInstance.maxDepth == 1 && hostInstance.retirements == 0);
    std::cout << "PASS nested-events-coalesced/no-second-owner\n";

    reset(a,b);
    hostInstance.onBind = [&] { TPSceneLifecycleChanged(&a,false); TPSceneLifecycleChanged(&b,true); };
    TPReconcileActiveScene("interrupted bind");
    assert(hostInstance.creations == 1 && hostInstance.retirements == 0 && pending.size() == 1);
    drain(); assert(gBoundScene == &b && hostInstance.creations == 2 && hostInstance.retirements == 1);
    std::cout << "PASS no-half-initialized-retirement/deferred-successor\n";

    reset(a,b); TPReconcileActiveScene("initial");
    hostInstance.onRetire = [&] { TPSceneLifecycleChanged(&b,true); };
    TPSceneLifecycleChanged(&a,false);
    assert(!hostInstance.active && gBoundScene == &a && pending.size() == 1);
    drain(); assert(gBoundScene == &b && hostInstance.creations == 2);
    std::cout << "PASS retirement-generation-change-no-stale-clear\n";

    reset(a,b); hostInstance.onBind = [&] { a.activationState = 0; };
    TPReconcileActiveScene("post-bind state change");
    assert(!hostInstance.active && !gBoundScene && pending.size() == 1);
    drain(); assert(gBoundScene == &b);
    std::cout << "PASS post-bind-exact-state-check\n";

    reset(a,b); hostInstance.onBind = [&] { applicationInstance.connectedScenes = {&b}; };
    TPReconcileActiveScene("post-bind disconnect"); drain(); assert(gBoundScene == &b);
    reset(a,b); hostInstance.failBind = true; TPReconcileActiveScene("failure");
    assert(!hostInstance.active && !gBoundScene && hostInstance.creations == 1 && lastStatus == 14 && pending.empty());
    std::cout << "PASS membership-recheck/bind-failure-no-fallback\n";

    reset(a,b); hostInstance.onBind = [&] { applicationInstance.connectedScenes = {&b,&a}; };
    TPReconcileActiveScene("reorder during bind");
    assert(gBoundScene == &a && hostInstance.retirements == 0 && lastStatus == 0);
    reset(a,b); a.activationState = b.activationState = 0;
    TPReconcileActiveScene("no active"); assert(!gBoundScene && hostInstance.creations == 0 && lastStatus == 11);
    reset(a,b); a.isWindow = false; TPReconcileActiveScene("non-window excluded"); assert(gBoundScene == &b);
    std::cout << "PASS post-bind-reorder/no-active/non-window\n";

    reset(a,b); a.id = b.id; unavailableScenes.insert(&a); gUnavailableScenes = &unavailableScenes;
    assert(TPSelectActiveScene(&applicationInstance) == &b);
    applicationInstance.connectedScenes.clear(); assert(!TPSelectActiveScene(&applicationInstance));
    std::cout << "PASS exact-object-not-equal-id/empty-snapshot\n";
}
