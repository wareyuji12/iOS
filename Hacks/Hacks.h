#pragma once

#include <cstdint>

namespace Hacks {

struct State {
    bool esp = false;
    bool espBox = false;
    bool espHealth = false;
    bool espName = false;
    bool espDistance = false;
    bool espSkeleton = false;
    bool espCount = false;
    bool espLine = false;
    bool espDebugAll = false;

    bool aimbot = false;
    bool bulletTrack = false;
    bool hideFov = false;
    bool aimVisibleOnly = false;
    bool aimNoRecoil = false;
    int  aimStrength = 0;
    int  aimTrigger = 0;
    int  aimTarget = 0;
    float aimFov = 150.f;
    float aim = 50.f;

    bool  hitboxEnabled = false;
    float hitboxScale = 1.5f;
    bool  timeSpeedEnabled = false;
    float timeSpeed = 1.0f;

    bool watermark = true;
};

extern State state;

void Init();
void Tick();

}
