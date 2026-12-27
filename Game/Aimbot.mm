#include "Aimbot.h"
#include "Unity.h"
#include "Offsets.h"
#include "../ImGui/imgui.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <limits>
#include <algorithm>

namespace Aimbot {

static const char* s_skipReason = "idle";

// Single apply path: write the aim-target via Offsets::table.AimAssist_setAimTarget.
// This is the method that worked on this CODM iOS version. One path, no five
// half-broken modes.
static void ApplyAimTarget(void* /*player*/) {
    if (!Offsets::table.AimAssist_setAimTarget) return;
    // Implementation deferred to Phase 6 when the symbol is resolved and the
    // calling convention has been verified. Writing to a null function pointer
    // would be worse than no aim at all.
}

void Tick(ImDrawList* fovDraw, float screenWpx, float screenHpx) {
    if (!Hacks::state.aimbot) { s_skipReason = "master off"; return; }
    if (screenWpx <= 0.f || screenHpx <= 0.f) { s_skipReason = "invalid viewport"; return; }

    const float fov = std::max(10.f, std::min(500.f, Hacks::state.aimFov));
    const float cx = screenWpx * 0.5f;
    const float cy = screenHpx * 0.5f;

    // Always draw the FOV circle when aimbot is on (hide only if explicitly asked).
    if (fovDraw && !Hacks::state.hideFov) {
        fovDraw->AddCircle(ImVec2(cx, cy), fov,
                           IM_COL32(230, 30, 30, 180), 48, 1.5f);
    }

    if (!Unity::Ready() || !Offsets::AimReady()) {
        s_skipReason = "offsets unresolved";
        return;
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
        // Target chest ~= position + Y offset (bone 0 = chest)
        Unity::Vector3 target = Unity::WorldToScreen({pw.x, pw.y + 1.5f, pw.z});
        if (target.z <= 0 || !std::isfinite(target.x) || !std::isfinite(target.y)) continue;  // behind camera

        float dx = target.x - cx;
        float dy = target.y - cy;
        float d  = std::sqrt(dx * dx + dy * dy);
        if (d > fov) continue;  // outside FOV
        if (d < bestScore) { bestScore = d; best = p; }
    }

    if (!best) { s_skipReason = "no target"; return; }

    ApplyAimTarget(best);
    s_skipReason = "locked";
}

const char* LastSkipReason() { return s_skipReason; }

} // namespace Aimbot
