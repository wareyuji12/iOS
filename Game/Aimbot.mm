#include "Aimbot.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <limits>
#include <algorithm>

namespace Aimbot {

static const char* s_skipReason = "idle";

static void ApplyAimTarget(void* ) {
}

float FovRadius() {
    return std::max(10.f, std::min(500.f, Hacks::state.aimFov));
}

bool FovVisible() {
    return Hacks::state.aimbot && !Hacks::state.hideFov;
}

void Tick(float screenWpt, float screenHpt) {
    if (!Hacks::state.aimbot) { s_skipReason = "master off"; return; }
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }

    const float fov = FovRadius();
    const float cx = screenWpt * 0.5f;
    const float cy = screenHpt * 0.5f;

    if (!Unity::Ready() || !Offsets::AimReady()) {
        s_skipReason = "offsets unresolved";
        return;
    }
    if (!Unity::InMatch()) {
        s_skipReason = "not in match";
        return;
    }
    if (!Hacks::state.esp) {
        Unity::BeginFrame(screenWpt, screenHpt);
    }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "no local"; return; }
    int localTeam = Unity::PlayerTeam(local);

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) { s_skipReason = "no players"; return; }

    void* best = nullptr;
    float bestScore = std::numeric_limits<float>::infinity();

    for (int i = 0; i < n; ++i) {
        void* p = list[i];
        if (!p || Unity::PlayerIsLocal(p) || Unity::PlayerIsDead(p)) continue;
        if (Unity::PlayerTeam(p) == localTeam) continue;

        Unity::Vector3 pw = Unity::PlayerPosition(p);
        Unity::Vector3 target = Unity::WorldToScreen({pw.x, pw.y + 1.5f, pw.z});
        if (target.z <= 0 || !std::isfinite(target.x) || !std::isfinite(target.y)) continue;

        float dx = target.x - cx;
        float dy = target.y - cy;
        float d  = std::sqrt(dx * dx + dy * dy);
        if (d > fov) continue;
        if (d < bestScore) { bestScore = d; best = p; }
    }

    if (!best) { s_skipReason = "no target"; return; }

    ApplyAimTarget(best);
    s_skipReason = "locked";
}

const char* LastSkipReason() { return s_skipReason; }

}
