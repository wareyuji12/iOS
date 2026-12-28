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
#include <atomic>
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

struct PawnSnap {
    void*         pawn;
    Unity::Vector3 feetW, headW;
    Unity::Vector3 feetVel, headVel;
    float         health;
    int           team;
    bool          isBot;
};

static const int MAX_PAWNS = 32;
struct SnapFrame {
    PawnSnap pawns[MAX_PAWNS];
    int      count;
    Unity::Vector3 localPos;
    int      localTeam;
    double   captureTime;
};

static SnapFrame s_frameA{};
static SnapFrame s_frameB{};
static std::atomic<int> s_active{0};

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

    void* list[MAX_PAWNS * 2] = {};
    int n = Unity::EnumerateOtherPlayers(list, MAX_PAWNS * 2);
    if (n <= 0) return;

    int inactiveIdx = (s_active.load(std::memory_order_acquire) == 0) ? 1 : 0;
    SnapFrame& dst = inactiveIdx == 0 ? s_frameA : s_frameB;
    const SnapFrame& prev = inactiveIdx == 0 ? s_frameB : s_frameA;

    double now = CACurrentMediaTime();
    double dt = (prev.captureTime > 0) ? (now - prev.captureTime) : 0;

    int out = 0;
    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;

    for (int i = 0; i < n && out < MAX_PAWNS; i++) {
        void* p = list[i];
        if (!p || p == local) continue;

        bool alive = !Unity::PlayerIsDead(p);
        if (!alive) continue;

        Unity::Vector3 feet = Unity::PlayerPosition(p);
        Unity::Vector3 head = Unity::PlayerHeadPosition(p);
        int team            = Unity::PlayerTeam(p);
        bool isBot          = Unity::PlayerIsBot(p);
        float hp            = Unity::PlayerHealth(p);

        float d2 = Dist2(localPos.x, localPos.y, localPos.z, feet.x, feet.y, feet.z);
        if (d2 > maxDist2) continue;
        if (!isBot && team == localTeam) continue;

        Unity::Vector3 feetVel{0,0,0}, headVel{0,0,0};
        if (dt > 0.01 && dt < 2.0) {
            for (int k = 0; k < prev.count; k++) {
                if (prev.pawns[k].pawn == p) {
                    float inv = 1.0f / (float)dt;
                    feetVel = {(feet.x - prev.pawns[k].feetW.x) * inv,
                               (feet.y - prev.pawns[k].feetW.y) * inv,
                               (feet.z - prev.pawns[k].feetW.z) * inv};
                    headVel = {(head.x - prev.pawns[k].headW.x) * inv,
                               (head.y - prev.pawns[k].headW.y) * inv,
                               (head.z - prev.pawns[k].headW.z) * inv};
                    break;
                }
            }
        }

        PawnSnap& s = dst.pawns[out++];
        s.pawn    = p;
        s.feetW   = feet;
        s.headW   = head;
        s.feetVel = feetVel;
        s.headVel = headVel;
        s.health  = hp;
        s.team    = team;
        s.isBot   = isBot;
    }

    dst.count = out;
    dst.localPos = localPos;
    dst.localTeam = localTeam;
    dst.captureTime = now;

    s_active.store(inactiveIdx, std::memory_order_release);
}

void StartSnapshot() {
    if (s_snapTimer) return;
    s_snapQueue = dispatch_queue_create("com.kova.esp.snap",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,
                                                 QOS_CLASS_USER_INITIATED, 0));
    s_snapTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, s_snapQueue);
    dispatch_source_set_timer(s_snapTimer, DISPATCH_TIME_NOW,
                               200ull * NSEC_PER_MSEC, 20ull * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(s_snapTimer, ^{
        @try { TakeSnapshot(); } @catch (...) {}
    });
    dispatch_resume(s_snapTimer);
    NSLog(@"[sys][ESP] snapshot thread started (200ms, lock-free)");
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

    int act = s_active.load(std::memory_order_acquire);
    const SnapFrame* src = (act == 0) ? &s_frameA : &s_frameB;
    if (src->count <= 0) { s_skipReason = "no snapshot"; return; }

    double now = CACurrentMediaTime();
    float age = (float)(now - src->captureTime);
    if (age < 0 || age > 1.0f) age = 0;

    const uint32_t playerRed = Pack(255,  40,  40, 230);
    const uint32_t botGreen  = Pack( 40, 230,  80, 220);
    const uint32_t healthBg  = Pack(  0,   0,   0, 160);

    int drawn = 0;
    float sampleX = 0, sampleY = 0;
    int cnt = src->count;
    Unity::Vector3 localPos = src->localPos;

    for (int i = 0; i < cnt; i++) {
        PawnSnap ps = src->pawns[i];

        Unity::Vector3 feetW = {
            ps.feetW.x + ps.feetVel.x * age,
            ps.feetW.y + ps.feetVel.y * age,
            ps.feetW.z + ps.feetVel.z * age,
        };
        Unity::Vector3 headW = {
            ps.headW.x + ps.headVel.x * age,
            ps.headW.y + ps.headVel.y * age,
            ps.headW.z + ps.headVel.z * age,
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
    uint64_t nowMs = NowMs();
    if (nowMs - lastLogMs > 2000ull) {
        lastLogMs = nowMs;
        NSLog(@"[KovaHax][ESP] base=0x%lx match=%p snap=%d drawn=%d age=%.2fs sample=(%.1f,%.1f)",
              (unsigned long)KovaGM::CodmBase(),
              Unity::MatchGamePtr(),
              cnt, drawn, age, sampleX, sampleY);
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible";
}

const char* LastSkipReason() { return s_skipReason; }

}
