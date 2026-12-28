#include "ESP.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include "KovaGameMemory.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <algorithm>

namespace ESP {

static const char* s_skipReason = "idle";
static float s_maxDist = 300.f;

float MaxDistance() { return s_maxDist; }
void SetMaxDistance(float meters) { s_maxDist = std::max(10.f, std::min(800.f, meters)); }

static inline float Dist2(float ax, float ay, float az, float bx, float by, float bz) {
    float dx = ax - bx, dy = ay - by, dz = az - bz;
    return dx*dx + dy*dy + dz*dz;
}

static inline uint32_t Pack(uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    return ((uint32_t)r << 24) | ((uint32_t)g << 16) | ((uint32_t)b << 8) | a;
}

static inline Prim MakeBox(float x, float y, float w, float h, uint32_t rgba, float thick) {
    Prim p{}; p.kind = PRIM_BOX; p.x = x; p.y = y; p.w = w; p.h = h;
    p.rgba = rgba; p.thickness = thick; return p;
}
static inline Prim MakeLine(float x1, float y1, float x2, float y2, uint32_t rgba, float thick) {
    Prim p{}; p.kind = PRIM_LINE; p.x = x1; p.y = y1; p.w = x2; p.h = y2;
    p.rgba = rgba; p.thickness = thick; return p;
}
static inline Prim MakeFill(float x, float y, float w, float h, uint32_t rgba) {
    Prim p{}; p.kind = PRIM_RECTFILL; p.x = x; p.y = y; p.w = w; p.h = h;
    p.rgba = rgba; return p;
}
static inline Prim MakeText(float x, float y, const char* t, uint32_t rgba) {
    Prim p{}; p.kind = PRIM_TEXT; p.x = x; p.y = y; p.rgba = rgba;
    std::snprintf(p.text, sizeof(p.text), "%s", t ? t : "");
    return p;
}

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt) {
    out.clear();
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master off"; return; }
    if (!Offsets::EspReady()) { s_skipReason = "offsets unresolved"; return; }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "local player null"; return; }
    int localTeam = Unity::PlayerTeam(local);
    Unity::Vector3 localPos = Unity::PlayerPosition(local);

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) { s_skipReason = "no enemies in list"; return; }

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;

    // Astr-style colors: red for human players, green for bots
    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    int drawn = 0;
    const bool debugAll = Hacks::state.espDebugAll;

    for (int i = 0; i < n; i++) {
        void* p = list[i];
        if (!p) continue;
        if (p == local && !debugAll) continue;
        if (!debugAll && Unity::PlayerIsDead(p)) continue;

        bool isBot = Unity::PlayerIsBot(p);
        int team = Unity::PlayerTeam(p);
        if (!debugAll && !isBot && team == localTeam) continue;

        Unity::Vector3 feet = Unity::PlayerPosition(p);
        Unity::Vector3 head = Unity::PlayerHeadPosition(p);
        float d2 = Dist2(localPos.x, localPos.y, localPos.z, feet.x, feet.y, feet.z);
        if (d2 > maxDist2) continue;

        Unity::Vector3 sFeet = Unity::WorldToScreen(feet);
        Unity::Vector3 sHead = Unity::WorldToScreen(head);
        if (sFeet.z <= 0 || sHead.z <= 0) continue;
        if (!std::isfinite(sFeet.x) || !std::isfinite(sHead.x)) continue;

        float boxH = fabsf(sHead.y - sFeet.y);
        if (boxH < 2.f) continue;
        float boxW = boxH * 0.4f;
        float cx = (sFeet.x + sHead.x) * 0.5f;

        uint32_t color = isBot ? botGreen : playerRed;

        if (Hacks::state.espBox) {
            out.push_back(MakeBox(cx - boxW * 0.5f, sHead.y, boxW, boxH, color, 2.0f));
        }

        if (Hacks::state.espHealth) {
            float hp = std::max(0.f, std::min(1.f, Unity::PlayerHealth(p) / 100.f));
            out.push_back(MakeFill(cx - boxW * 0.5f - 6, sHead.y, 4, boxH, healthBg));
            uint32_t hpc = Pack((uint8_t)(230 * (1.f - hp)),
                                 (uint8_t)(220 * hp), 20, 220);
            out.push_back(MakeFill(cx - boxW * 0.5f - 6,
                                   sHead.y + boxH * (1.f - hp),
                                   4, boxH * hp, hpc));
        }

        if (Hacks::state.espDistance) {
            char buf[32];
            std::snprintf(buf, sizeof(buf), "%s%.0fm", isBot ? "[B] " : "", std::sqrt(d2));
            out.push_back(MakeText(cx, sHead.y + boxH + 2, buf, color));
        }

        if (Hacks::state.espLine) {
            out.push_back(MakeLine(screenWpt * 0.5f, screenHpt * 0.9f,
                                    cx, (sFeet.y + sHead.y) * 0.5f, color, 1.4f));
        }

        drawn++;
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible enemies";
}

const char* LastSkipReason() { return s_skipReason; }

} // namespace ESP
