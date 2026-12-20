#include "TPActiveSceneSelection.h"
#include <cassert>
#include <cstdint>
#include <iostream>

struct Scene {
    std::uint64_t id;
    tp_active_scene::State state;
};

int main() {
    using tp_active_scene::Outcome;
    using tp_active_scene::State;
    auto stateOf = [](Scene *scene) { return scene->state; };

    // No scene and only inactive/background scenes both fail closed.
    auto none = tp_active_scene::selectExactlyOneForegroundActive<Scene *>(nullptr, 0, stateOf);
    assert(none.outcome == Outcome::none && none.scene == nullptr);
    Scene bg{1, State::not_foreground_active};
    Scene inactive{2, State::not_foreground_active};
    Scene *noActive[] = {&bg, &inactive};
    none = tp_active_scene::selectExactlyOneForegroundActive(noActive, 2, stateOf);
    assert(none.outcome == Outcome::none && none.scene == nullptr);

    // Exactly one active scene is selected by identity, never by window order.
    Scene first{3, State::foreground_active};
    Scene *one[] = {&bg, &first, &inactive};
    auto unique = tp_active_scene::selectExactlyOneForegroundActive(one, 3, stateOf);
    assert(unique.outcome == Outcome::unique && unique.scene == &first);

    // Two foreground-active scenes reject the whole snapshot, even with an
    // inactive scene before them; duplicate identity is also conservatively ambiguous.
    Scene second{4, State::foreground_active};
    Scene *two[] = {&bg, &first, &second};
    auto ambiguous = tp_active_scene::selectExactlyOneForegroundActive(two, 3, stateOf);
    assert(ambiguous.outcome == Outcome::ambiguous && ambiguous.scene == nullptr);
    Scene *duplicate[] = {&first, &first};
    ambiguous = tp_active_scene::selectExactlyOneForegroundActive(duplicate, 2, stateOf);
    assert(ambiguous.outcome == Outcome::ambiguous && ambiguous.scene == nullptr);

    std::cout << "active-scene selection policy: PASS (5 deterministic cases)\n";
    return 0;
}
