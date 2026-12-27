#include "ESP.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <algorithm>

namespace ESP {

static const char* s_skipReason = "idle";
static float s_maxDist = 150.f;

float MaxDistance() { return s_maxDist; }
void SetMaxDistance(float meters) { s_maxDist = std::max(10.f, std::min(500.f, meters)); }

static inline float Dist2(float ax, float ay, float az, float bx, float by, float bz) {
    float dx = ax - bx, dy = ay - by, dz = az - bz;
    return dx*dx + dy*dy + dz*dz;
}

static inline uint32_t Pack(uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    return ((uint32_t)r << 24) | ((uint32_t)g << 16) | ((uint32_t)b << 8) | a;
}

static inline Prim MakeBox(float x, float y, float w, float h, uint32_t rgba, float thickness) {
    Prim p{}; p.kind = PRIM_BOX; p.x = x; p.y = y; p.w = w; p.h = h;
    p.rgba = rgba; p.thickness = thickness; return p;
}
static inline Prim MakeLine(float x1, float y1, float x2, float y2, uint32_t rgba, float thickness) {
    Prim p{}; p.kind = PRIM_LINE; p.x = x1; p.y = y1; p.w = x2; p.h = y2;
    p.rgba = rgba; p.thickness = thickness; return p;
}
static inline Prim MakeRectFill(float x, float y, float w, float h, uint32_t rgba) {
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
    if (!Unity::Ready()) { s_skipReason = "unity not ready"; return; }
    if (!Offsets::EspReady()) { s_skipReason = "offsets unresolved"; return; }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "local player null"; return; }
    int localTeam = Unity::PlayerTeam(local);
    Unity::Vector3 localPos = Unity::PlayerPosition(local);

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) { s_skipReason = "no players"; return; }

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;
    const uint32_t enemyRed = Pack(230, 30, 30, 220);
    const uint32_t bgBlack  = Pack(0,   0,  0,  180);
    int drawn = 0;

    for (int i = 0; i < n; ++i) {
        void* p = list[i];
        if (!p) continue;
        if (Unity::PlayerIsLocal(p)) continue;
        if (Unity::PlayerIsDead(p))  continue;
        int team = Unity::PlayerTeam(p);
        if (team == localTeam) continue;

        Unity::Vector3 pw = Unity::PlayerPosition(p);
        float d2 = Dist2(localPos.x, localPos.y, localPos.z, pw.x, pw.y, pw.z);
        if (d2 > maxDist2) continue;

        Unity::Vector3 feet = Unity::WorldToScreen(pw);
        if (feet.z <= 0 || !std::isfinite(feet.x) || !std::isfinite(feet.y)) continue;
        Unity::Vector3 head = Unity::WorldToScreen({pw.x, pw.y + 1.8f, pw.z});
        if (head.z <= 0 || !std::isfinite(head.x) || !std::isfinite(head.y)) continue;

        const float boxH = fabsf(head.y - feet.y);
        if (boxH < 2.0f) continue;
        const float boxW = boxH * 0.35f;
        const float cx = (head.x + feet.x) * 0.5f;
        const float cy = head.y;

        if (Hacks::state.espBox) {
            out.push_back(MakeBox(cx - boxW * 0.5f, cy, boxW, boxH, enemyRed, 2.0f));
        }

        if (Hacks::state.espHealth) {
            float hp = std::max(0.f, std::min(1.f, Unity::PlayerHealth(p) / 100.f));
            out.push_back(MakeRectFill(cx - boxW * 0.5f - 6, cy, 4, boxH, bgBlack));
            uint32_t barCol = Pack((uint8_t)(230 * (1.f - hp)),
                                    (uint8_t)(220 * hp), 20, 220);
            out.push_back(MakeRectFill(cx - boxW * 0.5f - 6,
                                       cy + boxH * (1.f - hp),
                                       4, boxH * hp, barCol));
        }

        if (Hacks::state.espDistance) {
            char buf[32]; std::snprintf(buf, sizeof(buf), "%.0fm", std::sqrt(d2));
            out.push_back(MakeText(cx, cy + boxH + 2, buf, enemyRed));
        }

        if (Hacks::state.espLine) {
            out.push_back(MakeLine(screenWpt * 0.5f, screenHpt * 0.9f,
                                    cx, cy + boxH * 0.5f, enemyRed, 1.5f));
        }

        drawn++;
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible enemies";
}

const char* LastSkipReason() { return s_skipReason; }

} // namespace ESP
