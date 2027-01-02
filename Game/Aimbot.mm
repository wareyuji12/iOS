#include "Aimbot.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <limits>
#include <algorithm>
#include <cstdlib>
#include <ctime>
#include <atomic>

namespace Aimbot {

static const char* s_skipReason = "idle";
static std::atomic<bool> s_randSeeded{false};

// aimTarget: 0=Head 1=Chest 2=Legs 3=Random
static Unity::Vector3 ResolveBoneTarget(Unity::Vector3 head, Unity::Vector3 feet, int choice) {
    if (choice == 3) choice = rand() % 3;
    switch (choice) {
        case 1: {  // chest — 65% up from feet
            return { feet.x, feet.y + (head.y - feet.y) * 0.65f, feet.z };
        }
        case 2: {  // legs — 25% up from feet
            return { feet.x, feet.y + (head.y - feet.y) * 0.25f, feet.z };
        }
        case 0:
        default:
            return head;
    }
}

float FovRadius() {
    return std::max(10.f, std::min(500.f, Hacks::state.aimFov));
}

bool FovVisible() {
    return Hacks::state.aimbot && !Hacks::state.hideFov;
}

static void ApplyAimTarget(void* localPawn, Unity::Vector3 eye,
                           Unity::Vector3 targetHead, Unity::Vector3 targetFeet) {
    if (!localPawn) return;
    if (!std::isfinite(eye.x) || !std::isfinite(targetHead.x)) return;

    Unity::Vector3 target = ResolveBoneTarget(targetHead, targetFeet, Hacks::state.aimTarget);
    Unity::Quaternion goal = Unity::LookRotationYawPitch(eye, target);

    // aim slider 0..100 = smoothing %. 100 = direct snap, lower = slerp from current.
    int strength = (int)std::max(0.f, std::min(100.f, Hacks::state.aim));
    if (strength < 100) {
        Unity::Quaternion cur = Unity::GetPawnAimRotation(localPawn);
        float t = (float)strength / 100.f;
        goal = Unity::SlerpQuat(cur, goal, t);
    }

    Unity::SetPawnAimRotation(localPawn, goal);
}

void Tick(float screenWpt, float screenHpt) {
    if (!Hacks::state.aimbot) { s_skipReason = "off"; return; }
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "bad viewport"; return; }

    if (!Unity::Ready() || !Offsets::AimReady()) {
        s_skipReason = "unresolved";
        return;
    }

    // One-time seed so Random bone target actually varies per session
    if (!s_randSeeded.exchange(true)) {
        srand((unsigned)time(NULL));
    }

    // Share ESP's BeginFrame when possible; otherwise set up frame state ourselves
    if (!Hacks::state.esp) {
        Unity::BeginFrame(screenWpt, screenHpt);
    }
    if (!Unity::FrameMatchValid()) { s_skipReason = "not in match"; return; }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "no local"; return; }

    // Only call KillPawnRecoil when user wants no-recoil. Previously unconditional.
    if (Hacks::state.aimNoRecoil) {
        Unity::KillPawnRecoil(local);
    }

    int localTeam = Unity::PlayerTeam(local);
    Unity::Vector3 localHead = Unity::PlayerHeadPosition(local);

    void* list[48] = {};
    int n = Unity::EnumerateOtherPlayers(list, 48);
    if (n <= 0) { s_skipReason = "no players"; return; }

    // Hitbox multiplier applied to effective FOV radius for target acquisition.
    float effectiveFov = FovRadius();
    if (Hacks::state.hitboxEnabled && Hacks::state.hitboxScale > 1.f) {
        effectiveFov *= Hacks::state.hitboxScale;
    }
    const float fov2 = effectiveFov * effectiveFov;
    const float cx = screenWpt * 0.5f;
    const float cy = screenHpt * 0.5f;

    void* best = nullptr;
    float bestScore2 = std::numeric_limits<float>::infinity();
    Unity::Vector3 bestFeet{0,0,0};
    Unity::Vector3 bestHead{0,0,0};

    // Score pass — no raycasts here (huge perf win).
    for (int i = 0; i < n; ++i) {
        void* p = list[i];
        if (!p || p == local) continue;
        if (Unity::PlayerIsDead(p)) continue;
        if (Unity::PlayerTeam(p) == localTeam) continue;

        Unity::Vector3 feet = Unity::PlayerPosition(p);
        Unity::Vector3 target = Unity::WorldToScreen({feet.x, feet.y + 1.5f, feet.z});
        if (target.z <= 0 || !std::isfinite(target.x) || !std::isfinite(target.y)) continue;

        float dx = target.x - cx;
        float dy = target.y - cy;
        float d2 = dx * dx + dy * dy;
        if (d2 > fov2) continue;

        if (d2 < bestScore2) {
            bestScore2 = d2;
            best = p;
            bestFeet = feet;
            bestHead = Unity::PlayerHeadPosition(p);  // only fetch for candidate winner path
        }
    }

    if (!best) { s_skipReason = "no target"; return; }

    // Visibility raycast ONLY on the best candidate — one raycast per frame max,
    // not N. This is the single biggest perf fix.
    if (Hacks::state.aimVisibleOnly && std::isfinite(localHead.x)) {
        if (!Unity::IsVisible(localHead, bestHead)) {
            s_skipReason = "best not visible";
            return;
        }
    }

    ApplyAimTarget(local, localHead, bestHead, bestFeet);
    s_skipReason = "locked";
}

const char* LastSkipReason() { return s_skipReason; }

}
