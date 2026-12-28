#pragma once

namespace Aimbot {
    void Tick(float screenWpt, float screenHpt);

    float FovRadius();
    bool FovVisible();

    const char* LastSkipReason();
}
