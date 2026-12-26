#pragma once
// Hack feature skeletons — fill in offsets once codm binary is reverse-engineered.
// This header is a contract: every hack function is declared here. Toggles in the
// menu call into these. When codm offsets are found, wire the real implementations.

#include <cstdint>

namespace Hacks {
    // Per-feature state controlled by the menu
    struct State {
        bool esp = false;
        bool espLine = false;
        bool espBox = false;
        bool espHealth = false;
        bool espName = false;
        bool espSkeleton = false;
        bool espDistance = false;
        bool espCount = false;

        bool aimbot = false;
        bool bulletTrack = false;
        bool hideFov = false;
        int  aimStrength = 0;
        int  aimTrigger = 0;
        int  aimTarget = 0;
        int  aimPosition = 0;
        float aimFov = 150.f;

        bool wallhack = false;
        bool unlockBlueprint = false;
        bool fastFirerate = false;
        bool noOverheat = false;
        bool unliSlide = false;
        bool speedhack = false;
        bool fastSwitch = false;
        bool plunge = false;
        bool noFlash = false;
        bool kinetic = false;
        bool noParachute = false;
        bool recoil = false;
        bool spread = false;
        bool reload = false;
        bool shake = false;
        bool scope = false;
        bool switchFast = false;
        bool hitbox = false;

        float aim = 0.f, jump = 0.f, board = 0.f;
    };

    extern State state;

    // One-shot init — called from tweak ctor
    void Init();

    // Called each frame during menu render — applies state to game
    void Tick();
}
