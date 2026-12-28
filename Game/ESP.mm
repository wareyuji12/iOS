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
#include <atomic>
#include <mutex>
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

struct PawnSnapshot {
    void* pawn;
    Unity::Vector3 feetW;
    Unity::Vector3 headW;
    float health;
    int   team;
    bool  isBot;
};

struct SnapshotFrame {
    std::vector<PawnSnapshot> pawns;
    Unity::Vector3 localPos{0,0,0};
    int localTeam = -1;
    bool valid = false;
};

static SnapshotFrame s_snapA, s_snapB;
static std::atomic<int> s_active{0};
static std::mutex       s_writeMutex;
static dispatch_source_t s_snapTimer = nullptr;
static dispatch_queue_t  s_snapQueue = nullptr;

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer / tb.denom) / 1000000ull;
}

static void TakeSnapshot() {
    if (!Hacks::state.esp) return;
    if (!Offsets::EspReady()) return;
    if (!Unity::InMatch()) return;

    Unity::ThreadAttach();

    void* local = Unity::LocalPlayer();
    Unity::Vector3 localPos = local ? Unity::PlayerPosition(local) : (Unity::Vector3){0,0,0};
    int localTeam = local ? Unity::PlayerTeam(local) : -1;

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) return;

    std::lock_guard<std::mutex> lk(s_writeMutex);
    SnapshotFrame& dst = (s_active.load() == 0) ? s_snapB : s_snapA;
    dst.pawns.clear();
    dst.pawns.reserve(n);
    dst.localPos = localPos;
    dst.localTeam = localTeam;

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;

    for (int i = 0; i < n; i++) {
        void* p = list[i];
        if (!p || p == local) continue;
        if (Unity::PlayerIsDead(p)) continue;

        PawnSnapshot ps;
        ps.pawn   = p;
        ps.feetW  = Unity::PlayerPosition(p);
        ps.headW  = Unity::PlayerHeadPosition(p);
        ps.health = Unity::PlayerHealth(p);
        ps.team   = Unity::PlayerTeam(p);
        ps.isBot  = Unity::PlayerIsBot(p);

        float d2 = Dist2(localPos.x, localPos.y, localPos.z,
                         ps.feetW.x, ps.feetW.y, ps.feetW.z);
        if (d2 > maxDist2) continue;
        if (!ps.isBot && ps.team == localTeam) continue;

        dst.pawns.push_back(ps);
    }

    dst.valid = true;
    s_active.store((&dst == &s_snapA) ? 0 : 1);
}

void StartSnapshot() {
    if (s_snapTimer) return;
    s_snapQueue = dispatch_queue_create("com.kova.esp.snap",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                                 QOS_CLASS_USER_INITIATED, 0));
    s_snapTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, s_snapQueue);
    dispatch_source_set_timer(s_snapTimer, DISPATCH_TIME_NOW,
                               250ull * NSEC_PER_MSEC, 20ull * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(s_snapTimer, ^{
        @try { TakeSnapshot(); } @catch (...) {}
    });
    dispatch_resume(s_snapTimer);
    NSLog(@"[sys][ESP] snapshot thread started (250ms)");
}

void StopSnapshot() {
    if (!s_snapTimer) return;
    dispatch_source_cancel(s_snapTimer);
    s_snapTimer = nullptr;
    s_snapQueue = nullptr;
}

static inline Unity::Vector3 UnityToUIKit(Unity::Vector3 v, float screenHpt) {
    return { v.x, screenHpt - v.y, v.z };
}

void Collect(std::vector<Prim>& out, float screenWpt, float screenHpt) {
    out.clear();
    if (screenWpt <= 0.f || screenHpt <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master off"; return; }

    std::vector<PawnSnapshot> snapshot;
    Unity::Vector3 localPos;
    {
        std::lock_guard<std::mutex> lk(s_writeMutex);
        const SnapshotFrame* src = (s_active.load() == 0) ? &s_snapA : &s_snapB;
        if (!src->valid || src->pawns.empty()) { s_skipReason = "no snapshot"; return; }
        snapshot = src->pawns;
        localPos = src->localPos;
    }

    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    int drawn = 0;
    float sampleX = 0, sampleY = 0;

    for (const auto& ps : snapshot) {
        Unity::Vector3 sFeet = UnityToUIKit(Unity::WorldToScreen(ps.feetW), screenHpt);
        Unity::Vector3 sHead = UnityToUIKit(Unity::WorldToScreen(ps.headW), screenHpt);
        if (sFeet.z <= 0 || sHead.z <= 0) continue;
        if (!std::isfinite(sFeet.x) || !std::isfinite(sHead.x)) continue;
        if (sFeet.x < 0 || sFeet.x > screenWpt) continue;
        if (sHead.y > screenHpt || sFeet.y < 0) continue;

        float boxH = fabsf(sHead.y - sFeet.y);
        if (boxH < 2.f) continue;
        float boxW = boxH * 0.4f;
        float cx = (sFeet.x + sHead.x) * 0.5f;

        uint32_t color = ps.isBot ? botGreen : playerRed;

        if (Hacks::state.espBox) {
            out.push_back(MakeBox(cx - boxW * 0.5f, sHead.y, boxW, boxH, color, 2.0f));
        }
        if (Hacks::state.espHealth) {
            float hp = std::max(0.f, std::min(1.f, ps.health / 100.f));
            out.push_back(MakeFill(cx - boxW * 0.5f - 6, sHead.y, 4, boxH, healthBg));
            uint32_t hpc = Pack((uint8_t)(230 * (1.f - hp)),
                                 (uint8_t)(220 * hp), 20, 220);
            out.push_back(MakeFill(cx - boxW * 0.5f - 6,
                                   sHead.y + boxH * (1.f - hp),
                                   4, boxH * hp, hpc));
        }
        if (Hacks::state.espDistance) {
            float d = sqrtf(Dist2(localPos.x, localPos.y, localPos.z,
                                   ps.feetW.x, ps.feetW.y, ps.feetW.z));
            char buf[32];
            std::snprintf(buf, sizeof(buf), "%s%.0fm", ps.isBot ? "[B] " : "", d);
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
    uint64_t now = NowMs();
    if (now - lastLogMs > 2000ull) {
        lastLogMs = now;
        NSLog(@"[KovaHax][ESP] base=0x%lx match=%p size=%zu drawn=%d sample=(%.1f,%.1f)",
              (unsigned long)KovaGM::CodmBase(),
              Unity::MatchGamePtr(),
              snapshot.size(), drawn, sampleX, sampleY);
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible";
}

const char* LastSkipReason() { return s_skipReason; }

}
