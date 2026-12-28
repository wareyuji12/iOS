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

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer / tb.denom) / 1000000ull;
}

static void EmitSkeleton(std::vector<Prim>& out,
                         void* player,
                         float screenWpt, float screenHpt,
                         uint32_t rgba) {
    Unity::Vector3 bw[Unity::BONE_COUNT];
    bool bv[Unity::BONE_COUNT];
    if (Unity::PlayerSkeleton(player, bw, bv) < 4) return;

    Unity::Vector3 bs[Unity::BONE_COUNT];
    bool sp[Unity::BONE_COUNT] = {};
    for (int b = 0; b < Unity::BONE_COUNT; ++b) {
        if (bv[b]) sp[b] = Unity::ProjectUIKit(bw[b], screenWpt, screenHpt, bs[b]);
    }

    auto link = [&](int a, int b) {
        if (sp[a] && sp[b]) {
            out.push_back(MakeLine(bs[a].x, bs[a].y, bs[b].x, bs[b].y, rgba, 1.25f));
        }
    };

    if (sp[Unity::BONE_NECK]) {
        link(Unity::BONE_HEAD, Unity::BONE_NECK);
        link(Unity::BONE_NECK, Unity::BONE_CHEST);
        link(Unity::BONE_NECK, Unity::BONE_L_SHOULDER);
        link(Unity::BONE_NECK, Unity::BONE_R_SHOULDER);
    } else {
        link(Unity::BONE_HEAD, Unity::BONE_CHEST);
        link(Unity::BONE_CHEST, Unity::BONE_L_SHOULDER);
        link(Unity::BONE_CHEST, Unity::BONE_R_SHOULDER);
    }

    link(Unity::BONE_CHEST, Unity::BONE_PELVIS);

    link(Unity::BONE_L_SHOULDER, Unity::BONE_L_ELBOW);
    link(Unity::BONE_L_ELBOW,    Unity::BONE_L_HAND);
    link(Unity::BONE_R_SHOULDER, Unity::BONE_R_ELBOW);
    link(Unity::BONE_R_ELBOW,    Unity::BONE_R_HAND);

    link(Unity::BONE_PELVIS,     Unity::BONE_L_THIGH);
    link(Unity::BONE_L_THIGH,    Unity::BONE_L_KNEE);
    link(Unity::BONE_L_KNEE,     Unity::BONE_L_FOOT);

    link(Unity::BONE_PELVIS,     Unity::BONE_R_THIGH);
    link(Unity::BONE_R_THIGH,    Unity::BONE_R_KNEE);
    link(Unity::BONE_R_KNEE,     Unity::BONE_R_FOOT);
}

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt) {
    out.clear();
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master off"; return; }
    if (!Offsets::EspReady()) { s_skipReason = "offsets unresolved"; return; }

    if (!Unity::BeginFrame(screenWpt, screenHpt)) { s_skipReason = "not in match"; return; }

    void* local = Unity::LocalPlayer();
    int localTeam = local ? Unity::PlayerTeam(local) : -1;
    Unity::Vector3 localPos = local ? Unity::PlayerPosition(local) : (Unity::Vector3){0,0,0};

    void* list[128] = {};
    int rawCount = Unity::EnumerateOtherPlayers(list, 128);
    if (rawCount <= 0) { s_skipReason = "no enemies in list"; return; }

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;
    const float skelMaxDist2 = 150.f * 150.f;
    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t debugCyan = Pack( 40, 200, 230, 200);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    const bool debugPass = Hacks::state.espDebugAll;
    int drawn = 0;
    int enemyCount = 0;
    float sampleX = 0, sampleY = 0;

    for (int i = 0; i < rawCount; i++) {
        void* p = list[i];
        if (!p) continue;
        if (p == local && !debugPass) continue;
        if (!debugPass && Unity::PlayerIsDead(p)) continue;

        bool isBot = Unity::PlayerIsBot(p);
        int team = Unity::PlayerTeam(p);
        if (!debugPass && !isBot && team == localTeam) continue;

        enemyCount++;

        Unity::Vector3 feetW = Unity::PlayerPosition(p);
        float d2 = Dist2(localPos.x, localPos.y, localPos.z, feetW.x, feetW.y, feetW.z);
        if (!debugPass && d2 > maxDist2) continue;

        Unity::Vector3 sFeet{};
        if (!Unity::ProjectUIKit(feetW, screenWpt, screenHpt, sFeet)) continue;

        Unity::Vector3 headW = Unity::PlayerHeadPosition(p);
        Unity::Vector3 sHead{};
        if (!Unity::ProjectUIKit(headW, screenWpt, screenHpt, sHead)) continue;

        float topY = std::min(sHead.y, sFeet.y);
        float botY = std::max(sHead.y, sFeet.y);
        float boxH = botY - topY;
        if (boxH < 2.f) continue;
        float boxW = boxH * 0.4f;
        float cx = (sFeet.x + sHead.x) * 0.5f;

        if (cx + boxW * 0.5f < 0 || cx - boxW * 0.5f > screenWpt) continue;
        if (topY > screenHpt || botY < 0) continue;

        uint32_t color = debugPass ? debugCyan : (isBot ? botGreen : playerRed);

        if (Hacks::state.espBox || debugPass) {
            out.push_back(MakeBox(cx - boxW * 0.5f, topY, boxW, boxH, color, 2.0f));
        }

        if (Hacks::state.espSkeleton && (debugPass || d2 <= skelMaxDist2)) {
            EmitSkeleton(out, p, screenWpt, screenHpt, color);
        }

        if (Hacks::state.espHealth && !debugPass) {
            float maxHp = Unity::PlayerMaxHealth(p);
            if (maxHp <= 0.f) maxHp = 100.f;
            float hp = std::max(0.f, std::min(1.f, Unity::PlayerHealth(p) / maxHp));
            out.push_back(MakeFill(cx - boxW * 0.5f - 6, topY, 4, boxH, healthBg));
            uint32_t hpc = hp > 0.65f ? Pack( 40, 220,  60, 225)
                         : hp > 0.35f ? Pack(235, 200,  30, 225)
                         : hp > 0.15f ? Pack(245, 120,  20, 225)
                                      : Pack(235,  40,  40, 225);
            out.push_back(MakeFill(cx - boxW * 0.5f - 6,
                                   topY + boxH * (1.f - hp),
                                   4, boxH * hp, hpc));
        }

        if ((Hacks::state.espName || Hacks::state.espDistance) && !debugPass) {
            char buf[32];
            if (Hacks::state.espName && Hacks::state.espDistance) {
                NSString *name = Unity::PlayerName(p);
                std::snprintf(buf, sizeof(buf), "%.16s %.0fm",
                              name ? name.UTF8String : "?", std::sqrt(d2));
                out.push_back(MakeText(cx, topY - 14, buf, color));
            } else if (Hacks::state.espName) {
                NSString *name = Unity::PlayerName(p);
                out.push_back(MakeText(cx, topY - 14, name ? name.UTF8String : "?", color));
            } else {
                std::snprintf(buf, sizeof(buf), "%s%.0fm",
                              isBot ? "[B] " : "", std::sqrt(d2));
                out.push_back(MakeText(cx, botY + 2, buf, color));
            }
        }

        if (Hacks::state.espLine && !debugPass) {
            out.push_back(MakeLine(screenWpt * 0.5f, screenHpt * 0.9f,
                                    cx, (topY + botY) * 0.5f, color, 1.4f));
        }

        sampleX = cx; sampleY = (topY + botY) * 0.5f;
        drawn++;
    }

    if (Hacks::state.espCount) {
        char cbuf[32];
        std::snprintf(cbuf, sizeof(cbuf), "Enemies: %d", enemyCount);
        out.push_back(MakeText(screenWpt * 0.5f, 24.f, cbuf, Pack(255, 255, 255, 240)));
    }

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

}
