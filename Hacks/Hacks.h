#pragma once
// Hack feature state — only ESP + Aimbot. MISC removed per Phase 1 cleanup.
// The menu writes here, ESP::Draw and Aimbot::Tick read here.

#include <cstdint>

namespace Hacks {

struct State {
    // ---- ESP ----
    bool esp = false;          // master toggle
    bool espBox = false;
    bool espHealth = false;
    bool espName = false;
    bool espDistance = false;
    bool espSkeleton = false;
    bool espCount = false;
    bool espLine = false;
    bool espDebugAll = false;  // draw EVERY pawn regardless of team/alive — diagnostic

    // ---- Aimbot ----
    bool aimbot = false;       // master toggle
    bool bulletTrack = false;
    bool hideFov = false;
    int  aimStrength = 0;      // 0..4
    int  aimTrigger = 0;       // 0=none 1=shoot 2=scope
    int  aimTarget = 0;        // 0=head 1=chest 2=body
    float aimFov = 150.f;
    float aim = 50.f;          // smoothing %
};

extern State state;

void Init();
void Tick();

} // namespace Hacks
