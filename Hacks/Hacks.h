#pragma once

#include <cstdint>

namespace Hacks {

struct State {
    // ── ESP ──────────────────────────────────────────────
    bool  esp = false;
    bool  espBox = true;
    bool  espHealth = true;
    bool  espName = false;
    bool  espDistance = true;
    bool  espSkeleton = false;
    bool  espCount = false;
    bool  espLine = false;
    bool  espHeadDot = false;
    bool  espVisibility = false;   // color-code visible vs blocked
    bool  espDebugAll = false;

    float espThickness = 2.0f;     // line width for boxes/lines
    float espMaxDistance = 300.f;  // meters
    float espColorR = 0.95f;       // enemy color (overridden by visibility if on)
    float espColorG = 0.18f;
    float espColorB = 0.22f;

    // ── Aimbot ───────────────────────────────────────────
    bool  aimbot = false;
    bool  aimVisibleOnly = false;
    bool  aimNoRecoil = false;
    bool  bulletTrack = false;
    bool  hideFov = false;
    int   aimTarget = 0;           // 0=Head 1=Chest 2=Legs 3=Random
    float aimFov = 150.f;
    float aim = 50.f;              // smoothing % (0-100)

    bool  hitboxEnabled = false;
    float hitboxScale = 1.5f;      // FOV multiplier when hitbox is on

    // ── Misc ─────────────────────────────────────────────
    bool  timeSpeedEnabled = false;
    float timeSpeed = 1.0f;         // 1.0x = 100%, up to 5.0x = 500%
    bool  watermark = true;
};

extern State state;

void Init();
void Tick();

}
