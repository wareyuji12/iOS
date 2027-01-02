#include "Aimbot.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <limits>
#include <algorithm>
#include <cstdlib>

namespace Aimbot {

static const char* s_skipReason = "idle";

// aimTarget: 0=Head 1=Chest 2=Legs 3=Random
static Unity::Vector3 ResolveBoneTarget(void* pawn, int choice) {
    Unity::Vector3 head = Unity::PlayerHeadPosition(pawn);
    Unity::Vector3 feet = Unity::PlayerPosition(pawn);
    if (choice == 3) {
        choice = rand() % 3;  // random among the 3 zones
    }
    switch (choice) {
        case 1: {  // chest — midway between head and feet, biased 35% down from head
            Unity::Vector3 c = {
                feet.x,
                feet.y + (head.y - feet.y) * 0.65f,
                feet.z
            };
            return c;
        }
        case 2: {  // legs — ~25% up from feet
            Unity::Vector3 l = {
                feet.x,
                feet.y + (head.y - feet.y) * 0.25f,
                feet.z
            };
            return l;
        }
        case 0:
        default:
            return head;
    }
}

// Snap the local pawn's aim toward the target. We use the local pawn's head
// position as the eye reference (CODM's FPS camera rides the head bone) and
// aim at the chosen bone (head/chest/legs/random).
static void ApplyAimTarget(void* localPawn, void* targetPawn) {
    if (!localPawn || !targetPawn) return;

    Unity::Vector3 eye    = Unity::PlayerHeadPosition(localPawn);
    Unity::Vector3 target = ResolveBoneTarget(targetPawn, Hacks::state.aimTarget);
    if (!std::isfinite(eye.x) || !std::isfinite(target.x)) return;

    Unity::Quaternion goal = Unity::LookRotationYawPitch(eye, target);

    int strength = Hacks::state.aimStrength;
    if (strength <= 0) strength = 100;  // treat unset slider as full lock
    if (strength > 100) strength = 100;

    if (strength < 100) {
        Unity::Quaternion cur = Unity::GetPawnAimRotation(localPawn);
        float t = (float)strength / 100.f;
        goal = Unity::SlerpQuat(cur, goal, t);
    }

    Unity::SetPawnAimRotation(localPawn, goal);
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

    const float hitboxMul = (Hacks::state.hitboxEnabled && Hacks::state.hitboxScale > 0.f)
                                ? Hacks::state.hitboxScale : 1.0f;
    const float fov  = FovRadius() * hitboxMul;
    const float cx   = screenWpt * 0.5f;
    const float cy   = screenHpt * 0.5f;
    const float fov2 = fov * fov;

    Unity::Vector3 localHead = Unity::PlayerHeadPosition(local);
    const bool visCheck = Hacks::state.aimVisibleOnly && std::isfinite(localHead.x);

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

        if (visCheck) {
            Unity::Vector3 ph = Unity::PlayerHeadPosition(p);
            if (!Unity::IsVisible(localHead, ph)) continue;
        }

        if (d2 < bestScore2) { bestScore2 = d2; best = p; }
    }

    // Kill punch-angle recoil on the local pawn's current fire component
    // every tick while the aimbot is on. Without this, shooting an enemy
    // kicks our locked view upward: the game adds m_PunchAngle on top of
    // m_AimRotation, so even if our aim is dead-on the viewport drifts up.
    // Done before ApplyAimTarget so a new shot's kick never lingers between
    // the field write and the next frame.
    Unity::KillPawnRecoil(local);

    if (!best) { s_skipReason = "no target"; return; }

    ApplyAimTarget(local, best);
    s_skipReason = "locked";
}

const char* LastSkipReason() { return s_skipReason; }

}
