#include "ESP.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <algorithm>
#include <mach/mach_time.h>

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

// Unity screen space is (0,0) bottom-left with y up. UIKit / KovaESPView is
// (0,0) top-left with y down. Flip y against the view's height.
static inline Unity::Vector3 UnityToUIKit(Unity::Vector3 v, float screenHpt) {
    return { v.x, screenHpt - v.y, v.z };
}

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer / tb.denom) / 1000000ull;
}

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt) {
    out.clear();
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master off"; return; }
    if (!Offsets::EspReady()) { s_skipReason = "offsets unresolved"; return; }

    // Match-active gate — refreshes the cached MatchGame* every tick.
    // Silent when in lobby (no log spam, no IL2CPP calls).
    if (!Unity::InMatch()) { s_skipReason = "not in match"; return; }

    void* local = Unity::LocalPlayer();
    int localTeam = local ? Unity::PlayerTeam(local) : -1;
    Unity::Vector3 localPos = local ? Unity::PlayerPosition(local) : (Unity::Vector3){0,0,0};

    void* list[64] = {};
    int rawCount = Unity::EnumerateOtherPlayers(list, 64);
    if (rawCount <= 0) { s_skipReason = "no enemies in list"; return; }

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;
    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t debugCyan = Pack( 40, 200, 230, 200);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    const bool userDebug = Hacks::state.espDebugAll;
    int drawn = 0;
    float sampleX = 0, sampleY = 0;

    // Two-pass: first pass with filters; if filtered to zero but we had raw
    // pawns, fall back to unfiltered debug draw so SOMETHING shows (spec: auto
    // fallback).
    for (int pass = 0; pass < 2; pass++) {
        const bool debugPass = userDebug || (pass == 1);

        for (int i = 0; i < rawCount; i++) {
            void* p = list[i];
            if (!p) continue;
            if (p == local && !debugPass) continue;
            if (!debugPass && Unity::PlayerIsDead(p)) continue;

            bool isBot = Unity::PlayerIsBot(p);
            int team = Unity::PlayerTeam(p);
            if (!debugPass && !isBot && team == localTeam) continue;

            Unity::Vector3 feetW = Unity::PlayerPosition(p);
            Unity::Vector3 headW = Unity::PlayerHeadPosition(p);
            float d2 = Dist2(localPos.x, localPos.y, localPos.z, feetW.x, feetW.y, feetW.z);
            if (!debugPass && d2 > maxDist2) continue;

            // Unity screen → UIKit screen (flip Y)
            Unity::Vector3 sFeet = UnityToUIKit(Unity::WorldToScreen(feetW), screenHpt);
            Unity::Vector3 sHead = UnityToUIKit(Unity::WorldToScreen(headW), screenHpt);
            if (sFeet.z <= 0 || sHead.z <= 0) continue;  // behind camera
            if (!std::isfinite(sFeet.x) || !std::isfinite(sHead.x)) continue;
            if (sFeet.x < 0 || sFeet.x > screenWpt) continue;
            if (sHead.y > screenHpt || sFeet.y < 0) continue;

            float boxH = fabsf(sHead.y - sFeet.y);
            if (boxH < 2.f) continue;
            float boxW = boxH * 0.4f;
            float cx = (sFeet.x + sHead.x) * 0.5f;

            uint32_t color = debugPass && pass == 1 ? debugCyan : (isBot ? botGreen : playerRed);

            if (Hacks::state.espBox || debugPass) {
                out.push_back(MakeBox(cx - boxW * 0.5f, sHead.y, boxW, boxH, color, 2.0f));
            }

            if (Hacks::state.espHealth && !debugPass) {
                float hp = std::max(0.f, std::min(1.f, Unity::PlayerHealth(p) / 100.f));
                out.push_back(MakeFill(cx - boxW * 0.5f - 6, sHead.y, 4, boxH, healthBg));
                uint32_t hpc = Pack((uint8_t)(230 * (1.f - hp)),
                                     (uint8_t)(220 * hp), 20, 220);
                out.push_back(MakeFill(cx - boxW * 0.5f - 6,
                                       sHead.y + boxH * (1.f - hp),
                                       4, boxH * hp, hpc));
            }

            if (Hacks::state.espDistance && !debugPass) {
                char buf[32];
                std::snprintf(buf, sizeof(buf), "%s%.0fm",
                              isBot ? "[B] " : "", std::sqrt(d2));
                out.push_back(MakeText(cx, sHead.y + boxH + 2, buf, color));
            }

            if (Hacks::state.espLine && !debugPass) {
                out.push_back(MakeLine(screenWpt * 0.5f, screenHpt * 0.9f,
                                        cx, (sFeet.y + sHead.y) * 0.5f, color, 1.4f));
            }

            sampleX = cx; sampleY = (sFeet.y + sHead.y) * 0.5f;
            drawn++;
        }

        // Only run the second (debug fallback) pass if the first produced
        // nothing AND we had raw pawns AND user hasn't already forced debug.
        if (drawn > 0 || userDebug) break;
    }

    // 1/sec throttled status log — matches spec format
    static uint64_t lastLogMs = 0;
    uint64_t now = NowMs();
    if (now - lastLogMs > 1000ull) {
        lastLogMs = now;
        NSLog(@"[KovaHax][ESP] base=0x%lx match=%p size=%d drawn=%d sample=(%.1f,%.1f)",
              (unsigned long)KovaGM::CodmBase(),
              Unity::MatchGamePtr(),
              rawCount, drawn, sampleX, sampleY);
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible enemies";
}

const char* LastSkipReason() { return s_skipReason; }

} // namespace ESP
