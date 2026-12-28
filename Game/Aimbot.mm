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

    if (!Unity::Ready() || !Offsets::AimReady()) {
        s_skipReason = "offsets unresolved";
        return;
    }

    // Reuse BeginFrame's cached state when ESP ran this tick; otherwise set it up ourselves.
    if (!Hacks::state.esp) {
        Unity::BeginFrame(screenWpt, screenHpt);
    }
    if (!Unity::FrameMatchValid()) {
        s_skipReason = "not in match";
        return;
    }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "no local"; return; }
    int localTeam = Unity::PlayerTeam(local);

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) { s_skipReason = "no players"; return; }

    const float fov = FovRadius();
    const float cx = screenWpt * 0.5f;
    const float cy = screenHpt * 0.5f;
    const float fov2 = fov * fov;

    void* best = nullptr;
    float bestScore2 = std::numeric_limits<float>::infinity();

    for (int i = 0; i < n; ++i) {
        void* p = list[i];
        if (!p || p == local) continue;  // direct pointer compare, no IL2CPP call
        if (Unity::PlayerIsDead(p)) continue;
        if (Unity::PlayerTeam(p) == localTeam) continue;

        Unity::Vector3 pw = Unity::PlayerPosition(p);
        Unity::Vector3 target = Unity::WorldToScreen({pw.x, pw.y + 1.5f, pw.z});
        if (target.z <= 0 || !std::isfinite(target.x) || !std::isfinite(target.y)) continue;

        float dx = target.x - cx;
        float dy = target.y - cy;
        float d2 = dx * dx + dy * dy;
        if (d2 > fov2) continue;
        if (d2 < bestScore2) { bestScore2 = d2; best = p; }
    }

    if (!best) { s_skipReason = "no target"; return; }

    ApplyAimTarget(best);
    s_skipReason = "locked";
}

const char* LastSkipReason() { return s_skipReason; }

}
