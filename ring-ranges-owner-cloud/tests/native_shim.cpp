#include "TPActiveSceneSelection.h"
#include <cassert>
#include <cstdint>
#include <deque>
#include <functional>
#include <iostream>
#include <unordered_set>
#include <vector>
struct Scene { int id; int activationState = 1; bool isWindow = true; };
struct Application { std::vector<Scene *> connectedScenes; } applicationInstance;
struct Error {};
static Scene *gBoundScene = nullptr;
static uint64_t gBootstrapGeneration = 0;
static bool gReconcileRunning = false, gReconcileQueued = false;
static std::unordered_set<Scene *> unavailableScenes;
static std::unordered_set<Scene *> *gUnavailableScenes = nullptr;
static std::deque<std::function<void()>> pending;
static int lastStatus = -1;
static void TPRuntimeRecordWindowBootstrapStatus(int code) { lastStatus = code; }
static bool isUnavailable(Scene *scene) { return gUnavailableScenes && gUnavailableScenes->count(scene); }
struct Host {
    Scene *active = nullptr;
    int creations = 0, retirements = 0, binds = 0, depth = 0, maxDepth = 0;
    bool bindAvailable = true, retireAvailable = true, failRetire = false, failBind = false;
    bool binding = false;
    std::function<void()> onBind, onRetire;
    bool bindActiveScene(Scene *scene, Error **) {
        assert(!binding); binding = true; ++depth; if (depth > maxDepth) maxDepth = depth;
        ++binds;
        if (!active) { active = scene; ++creations; }
        else assert(active == scene);
        auto callback = std::move(onBind); onBind = {};
        if (callback) callback();
        binding = false; --depth;
        return !failBind;
    }
    bool retireActiveScene(Scene *scene, Error **) {
        assert(!binding); // Native must never retire an initializing Swift owner.
        ++retirements;
        if (failRetire) return false;
        assert(!active || active == scene);
        active = nullptr;
        auto callback = std::move(onRetire); onRetire = {};
        if (callback) callback();
        return true;
    }
} hostInstance;
