#include "ESP.h"
#include "Unity.h"
#include "Offsets.h"
#include "../Hacks/Hacks.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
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

static const int MAX_PAWNS = 32;
struct PawnSlot {
    void*         ptr;
    Unity::Vector3 feetW, headW;
    Unity::Vector3 feetVel, headVel;
    float         health;
    int           team;
    bool          isBot;
    bool          dead;
    double        lastPosTime;
    bool          valid;
};

static PawnSlot        s_pawns[MAX_PAWNS];
static int             s_pawnCount = 0;
static int             s_posRR = 0;
static int             s_fieldRR = 0;
static double          s_lastEnumTime = 0;
static Unity::Vector3  s_localPos = {0,0,0};
static int             s_localTeam = -1;

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer / tb.denom) / 1000000ull;
}

static void ReEnumPawns(double now) {
    void* local = Unity::LocalPlayer();
    s_localPos = local ? Unity::PlayerPosition(local) : (Unity::Vector3){0,0,0};
    s_localTeam = local ? Unity::PlayerTeam(local) : -1;

    void* list[MAX_PAWNS * 2] = {};
    int n = Unity::EnumerateOtherPlayers(list, MAX_PAWNS * 2);

    PawnSlot preserved[MAX_PAWNS];
    int preservedN = 0;
    memcpy(preserved, s_pawns, sizeof(s_pawns));
    preservedN = s_pawnCount;

    memset(s_pawns, 0, sizeof(s_pawns));
    int out = 0;

    for (int i = 0; i < n && out < MAX_PAWNS; i++) {
        void* p = list[i];
        if (!p || p == local) continue;

        int preservedIdx = -1;
        for (int j = 0; j < preservedN; j++) {
            if (preserved[j].ptr == p) { preservedIdx = j; break; }
        }

        if (preservedIdx >= 0) {
            s_pawns[out] = preserved[preservedIdx];
        } else {
            s_pawns[out].ptr = p;
            s_pawns[out].valid = false;
            s_pawns[out].lastPosTime = 0;
        }
        out++;
    }
    s_pawnCount = out;
    s_lastEnumTime = now;
}

static void RefreshPosition(int idx, double now) {
    PawnSlot& s = s_pawns[idx];
    if (!s.ptr) return;

    Unity::Vector3 newFeet = Unity::PlayerPosition(s.ptr);
    Unity::Vector3 newHead = Unity::PlayerHeadPosition(s.ptr);

    if (s.valid && s.lastPosTime > 0) {
        double dt = now - s.lastPosTime;
        if (dt > 0.01 && dt < 2.0) {
            float inv = 1.0f / (float)dt;
            s.feetVel = {(newFeet.x - s.feetW.x) * inv,
                         (newFeet.y - s.feetW.y) * inv,
                         (newFeet.z - s.feetW.z) * inv};
            s.headVel = {(newHead.x - s.headW.x) * inv,
                         (newHead.y - s.headW.y) * inv,
                         (newHead.z - s.headW.z) * inv};
        }
    }
    s.feetW = newFeet;
    s.headW = newHead;
    s.lastPosTime = now;
    s.valid = true;
}

static void RefreshFields(int idx) {
    PawnSlot& s = s_pawns[idx];
    if (!s.ptr) return;
    s.dead   = Unity::PlayerIsDead(s.ptr);
    s.team   = Unity::PlayerTeam(s.ptr);
    s.isBot  = Unity::PlayerIsBot(s.ptr);
    s.health = Unity::PlayerHealth(s.ptr);
}

static void IncrementalUpdate(double now) {
    if (!Offsets::EspReady()) return;
    if (!Unity::FrameMatchValid()) { s_pawnCount = 0; return; }

    Unity::ThreadAttach();

    if (now - s_lastEnumTime > 0.5) {
        @try { ReEnumPawns(now); } @catch (...) {}
    }

    if (s_pawnCount <= 0) return;

    for (int k = 0; k < 2; k++) {
        int idx = s_posRR % s_pawnCount;
        s_posRR++;
        @try { RefreshPosition(idx, now); } @catch (...) {}
    }

    int fidx = s_fieldRR % s_pawnCount;
    s_fieldRR++;
    @try { RefreshFields(fidx); } @catch (...) {}
}

void StartSnapshot() {}
void StopSnapshot() {}

static inline Unity::Vector3 UnityToUIKit(Unity::Vector3 v, float screenHpt) {
    return { v.x, screenHpt - v.y, v.z };
}

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt) {
    out.clear();
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master off"; return; }

    Unity::BeginFrame(screenWpt, screenHpt);

    double now = CACurrentMediaTime();
    @try { IncrementalUpdate(now); } @catch (...) {}

    if (s_pawnCount <= 0) { s_skipReason = "no pawns"; return; }

    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    const float maxDist2 = s_maxDist * s_maxDist;
    int drawn = 0;
    float sampleX = 0, sampleY = 0;

    for (int i = 0; i < s_pawnCount; i++) {
        PawnSlot s = s_pawns[i];
        if (!s.valid || s.dead) continue;
        if (!s.isBot && s.team == s_localTeam) continue;

        float d2 = Dist2(s_localPos.x, s_localPos.y, s_localPos.z,
                         s.feetW.x, s.feetW.y, s.feetW.z);
        if (d2 > maxDist2) continue;

        float age = (float)(now - s.lastPosTime);
        if (age < 0 || age > 0.8f) age = 0;

        Unity::Vector3 feetW = {
            s.feetW.x + s.feetVel.x * age,
            s.feetW.y + s.feetVel.y * age,
            s.feetW.z + s.feetVel.z * age,
        };
        Unity::Vector3 headW = {
            s.headW.x + s.headVel.x * age,
            s.headW.y + s.headVel.y * age,
            s.headW.z + s.headVel.z * age,
        };

        Unity::Vector3 sFeet = UnityToUIKit(Unity::WorldToScreen(feetW), screenHpt);
        Unity::Vector3 sHead = UnityToUIKit(Unity::WorldToScreen(headW), screenHpt);
        if (sFeet.z <= 0 || sHead.z <= 0) continue;
        if (!std::isfinite(sFeet.x) || !std::isfinite(sHead.x)) continue;
        if (sFeet.x < -200 || sFeet.x > screenWpt + 200) continue;
        if (sHead.y > screenHpt + 200 || sFeet.y < -200) continue;

        float boxH = fabsf(sHead.y - sFeet.y);
        if (boxH < 2.f) continue;
        float boxW = boxH * 0.4f;
        float cx = (sFeet.x + sHead.x) * 0.5f;

        uint32_t color = s.isBot ? botGreen : playerRed;

        if (Hacks::state.espBox) {
            out.push_back(MakeBox(cx - boxW * 0.5f, sHead.y, boxW, boxH, color, 2.0f));
        }
        if (Hacks::state.espHealth) {
            float hp = std::max(0.f, std::min(1.f, s.health / 100.f));
            out.push_back(MakeFill(cx - boxW * 0.5f - 6, sHead.y, 4, boxH, healthBg));
            uint32_t hpc = Pack((uint8_t)(230 * (1.f - hp)),
                                 (uint8_t)(220 * hp), 20, 220);
            out.push_back(MakeFill(cx - boxW * 0.5f - 6,
                                   sHead.y + boxH * (1.f - hp),
                                   4, boxH * hp, hpc));
        }
        if (Hacks::state.espDistance) {
            float d = sqrtf(d2);
            char buf[32];
            std::snprintf(buf, sizeof(buf), "%s%.0fm", s.isBot ? "[B] " : "", d);
            out.push_back(MakeText(cx, sHead.y + boxH + 2, buf, color));
        }
        if (Hacks::state.espLine) {
            out.push_back(MakeLine(screenWpt * 0.5f, screenHpt * 0.9f,
                                    cx, (sFeet.y + sHead.y) * 0.5f, color, 1.4f));
        }
        sampleX = cx; sampleY = (sFeet.y + sHead.y) * 0.5f;
        drawn++;
    }

    static uint64_t lastLogMs = 0;
    uint64_t nowMs = NowMs();
    if (nowMs - lastLogMs > 10000ull) {
        lastLogMs = nowMs;
        NSLog(@"[KovaHax][ESP] base=0x%lx match=%p pawns=%d drawn=%d sample=(%.1f,%.1f)",
              (unsigned long)KovaGM::CodmBase(),
              Unity::MatchGamePtr(),
              s_pawnCount, drawn, sampleX, sampleY);
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible";
}

const char* LastSkipReason() { return s_skipReason; }

}
