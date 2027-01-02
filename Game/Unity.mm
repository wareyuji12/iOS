#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#include <cstring>
#include <cmath>
#include <cctype>
#include <atomic>
#include <unordered_map>
#include <vector>
#include <string>
#include <mach/mach_time.h>

namespace Unity {

typedef void* Il2CppMethodInfo;

typedef void*    (*StaticGetObj_t)(Il2CppMethodInfo*);
typedef void*    (*InstGetObj_t)(void*, Il2CppMethodInfo*);
typedef int32_t  (*InstGetI32_t)(void*, Il2CppMethodInfo*);
typedef uint32_t (*InstGetU32_t)(void*, Il2CppMethodInfo*);
typedef bool     (*InstGetBool_t)(void*, Il2CppMethodInfo*);
typedef Vector3  (*InstGetVec3_t)(void*, Il2CppMethodInfo*);
typedef void     (*TransformInternalGetPos_t)(void*, Vector3*, Il2CppMethodInfo*);
typedef void*    (*TransformGetChild_t)(void*, int32_t, Il2CppMethodInfo*);
typedef void*    (*AnimatorGetBone_t)(void*, int32_t, Il2CppMethodInfo*);
typedef Vector3  (*W2S_direct_t)(void*, Vector3, Il2CppMethodInfo*);
typedef void     (*W2S_internal_t)(void*, Vector3*, bool, Vector3*, Il2CppMethodInfo*);

struct Matrix4x4 { float m[16]; };
typedef void (*CameraInternalGetMat_t)(void*, Matrix4x4*, Il2CppMethodInfo*);

static std::atomic<float> s_uiW{0.f};
static std::atomic<float> s_uiH{0.f};
static std::atomic<float> s_uiScale{0.f};

static Matrix4x4           s_frameVP{};
static std::atomic<bool>   s_frameHasVP{false};
static float               s_frameUiW = 0.f;
static float               s_frameUiH = 0.f;
static int                 s_frameResolves = 0;
static std::atomic<void*>  s_frameCam{nullptr};
static std::atomic<bool>   s_frameMatchValid{false};

static void RefreshScreenMetrics() {
    if ([NSThread isMainThread]) {
        UIScreen *scr = [UIScreen mainScreen];
        CGSize sz = scr.bounds.size;
        s_uiW.store((float)sz.width, std::memory_order_relaxed);
        s_uiH.store((float)sz.height, std::memory_order_relaxed);
        s_uiScale.store((float)scr.scale, std::memory_order_relaxed);
    }
}

static std::atomic<bool> s_initCalled{false};
static std::atomic<bool> s_ready{false};
static uint64_t s_startTime = 0;
static std::atomic<int>  s_failStreak{0};
static std::atomic<uint64_t> s_backoffUntil{0};
static std::atomic<bool> s_preferInternalW2S{false};

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (mach_absolute_time() * tb.numer / tb.denom) / 1000000ull;
}

static bool ThrottleOK(const char* tag) {
    static NSMutableDictionary *lastLog = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lastLog = [NSMutableDictionary dictionary]; });
    @synchronized(lastLog) {
        NSString *k = [NSString stringWithUTF8String:tag];
        NSNumber *last = lastLog[k];
        uint64_t now = NowMs();
        if (last && now - last.unsignedLongLongValue < 5000ull) return false;
        lastLog[k] = @(now);
        return true;
    }
}

static void ThrottleLog(const char* tag, NSString *fmt, ...) NS_FORMAT_FUNCTION(2, 3);
static void ThrottleLog(const char* tag, NSString *fmt, ...) {
    if (!ThrottleOK(tag)) return;
    va_list args;
    va_start(args, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    NSLog(@"[sys][Unity][%s] %@", tag, s);
}

typedef void* (*il2cpp_domain_get_t)();
typedef void* (*il2cpp_thread_attach_t)(void*);
static il2cpp_domain_get_t    s_domain_get = nullptr;
static il2cpp_thread_attach_t s_thread_attach = nullptr;
static thread_local bool s_tlsAttached = false;

static void TryResolveIl2CppAttach() {
    if (s_domain_get && s_thread_attach) return;
    s_domain_get    = (il2cpp_domain_get_t)dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    s_thread_attach = (il2cpp_thread_attach_t)dlsym(RTLD_DEFAULT, "il2cpp_thread_attach");
    NSLog(@"[sys][Unity] dlsym il2cpp_domain_get=%p  thread_attach=%p",
          s_domain_get, s_thread_attach);
}

void ThreadAttach() {
    if (s_tlsAttached) return;
    TryResolveIl2CppAttach();
    if (!s_domain_get || !s_thread_attach) return;
    void* dom = s_domain_get();
    if (!dom) return;
    s_thread_attach(dom);
    s_tlsAttached = true;
    NSLog(@"[sys][Unity] il2cpp_thread_attach OK on thread");
}

bool Init() {
    RefreshScreenMetrics();
    if (s_initCalled.load()) return s_ready.load();
    s_initCalled.store(true);
    KovaGM::Init();
    bool ok = (KovaGM::CodmBase() != 0);
    s_ready.store(ok);
    s_startTime = NowMs();
    TryResolveIl2CppAttach();
    NSLog(@"[sys][Unity] Init — ready=%d codmBase=0x%lx attachSym=%d",
          ok, (unsigned long)KovaGM::CodmBase(), s_thread_attach != nullptr);
    if (!ok) s_initCalled.store(false);
    return ok;
}

bool Ready() {
    if (!s_initCalled.load()) Init();
    if (!s_ready.load() || KovaGM::CodmBase() == 0) return false;
    if (NowMs() - s_startTime < 15000ull) return false;
    if (NowMs() < s_backoffUntil.load()) return false;
    return true;
}

static void* s_lastMatchGame = nullptr;
void* MatchGamePtr() { return s_lastMatchGame; }

void* FindClass(const char*, const char*, const char*) { return nullptr; }
int32_t FieldOffset(void*, const char*) { return -1; }

static inline void* Fn(uintptr_t rva) {
    uintptr_t b = KovaGM::CodmBase();
    return (b && rva) ? (void*)(b + rva) : nullptr;
}

static inline bool SanePointer(void* p) {
    uintptr_t v = (uintptr_t)p;
    return v >= 0x100000000ull && v < 0x800000000000ull;
}

template <typename T>
static inline T SafeRead(void* obj, uintptr_t off, T fallback = T{}) {
    if (!SanePointer(obj)) return fallback;
    T out{};
    if (!KovaGM::ReadBytes((uintptr_t)obj + off, &out, sizeof(T))) return fallback;
    return out;
}

static inline bool SaneUnityObject(void* obj) {
    if (!SanePointer(obj)) return false;
    void* klass  = SafeRead<void*>(obj, 0);
    void* cached = SafeRead<void*>(obj, 0x10); // UnityEngine.Object.m_CachedPtr
    return SanePointer(klass) && cached != nullptr;
}

struct CachedPawn {
    void*   meshPtr       = nullptr;
    void*   playerInfoPtr = nullptr;
    void*   rootTransform = nullptr;
    void*   bones[BONE_COUNT] = {};
    bool    bonesResolved = false;
    bool    hasTeam       = false;
    int32_t teamId        = -1;
    bool    hasName       = false;
    char    name[64]      = {};
};

static std::unordered_map<void*, CachedPawn> s_pawnCache;

void ClearFrameCaches() {
    s_pawnCache.clear();
    s_frameHasVP = false;
    s_frameCam = nullptr;
    s_frameMatchValid = false;
}

static bool ReadIl2CppStringUtf8(void* strObj, char* outBuf, size_t outCap) {
    if (!outBuf || outCap == 0) return false;
    outBuf[0] = '\0';
    if (!SanePointer(strObj)) return false;
    int32_t len = SafeRead<int32_t>(strObj, 0x10, 0);
    if (len <= 0 || len > 96) return false;
    char16_t u16[97] = {};
    if (!KovaGM::ReadBytes((uintptr_t)strObj + 0x14, u16, (size_t)len * sizeof(char16_t))) {
        return false;
    }
    NSString *s = [[NSString alloc] initWithCharacters:(const unichar*)u16 length:(NSUInteger)len];
    if (!s || s.length == 0) return false;
    const char* utf8 = s.UTF8String;
    if (!utf8 || !utf8[0]) return false;
    std::snprintf(outBuf, outCap, "%s", utf8);
    return true;
}

static inline void NoteSuccess() { s_failStreak.store(0); }
static inline void NoteFailure() {
    int n = s_failStreak.fetch_add(1) + 1;
    if (n >= 5) {
        s_backoffUntil.store(NowMs() + 3000ull);
        s_failStreak.store(0);
        ThrottleLog("backoff", @"5 fails in a row — backoff 3s");
    }
}

bool InMatch() {
    if (!Ready()) {
        if (s_lastMatchGame) { s_lastMatchGame = nullptr; ClearFrameCaches(); }
        return false;
    }
    void* fn = Fn(Offsets::table.GamePlay_get_MatchGame);
    if (!fn) {
        if (s_lastMatchGame) { s_lastMatchGame = nullptr; ClearFrameCaches(); }
        return false;
    }
    void* g = ((StaticGetObj_t)fn)(nullptr);
    if (!SanePointer(g)) {
        if (s_lastMatchGame) { s_lastMatchGame = nullptr; ClearFrameCaches(); }
        return false;
    }
    if (SafeRead<bool>(g, Offsets::table.BaseGame_IsInShutDown, true)) {
        if (s_lastMatchGame) { s_lastMatchGame = nullptr; ClearFrameCaches(); }
        return false;
    }
    void* pMain = Fn(Offsets::table.Camera_get_main);
    void* cam = pMain ? ((StaticGetObj_t)pMain)(nullptr) : nullptr;
    if (!SaneUnityObject(cam)) {
        if (s_lastMatchGame) { s_lastMatchGame = nullptr; ClearFrameCaches(); }
        return false;
    }
    if (g != s_lastMatchGame) {
        ClearFrameCaches();
        s_lastMatchGame = g;
    }
    s_frameCam.store(cam);
    return true;
}

bool BeginFrame(float uiW, float uiH) {
    s_frameHasVP = false;
    s_frameResolves = 0;
    s_frameUiW = uiW;
    s_frameUiH = uiH;
    RefreshScreenMetrics();

    s_frameMatchValid = false;

    if (!InMatch() || uiW <= 0.f || uiH <= 0.f) return false;
    s_frameMatchValid = true;

    void* cam = s_frameCam.load();
    if (!cam) return false;

    void* pGetV = Fn(Offsets::table.Camera_INTERNAL_get_V);
    void* pGetP = Fn(Offsets::table.Camera_INTERNAL_get_P);
    if (!pGetV || !pGetP) return false;

    Matrix4x4 V{}, P{};
    ((CameraInternalGetMat_t)pGetV)(cam, &V, nullptr);
    ((CameraInternalGetMat_t)pGetP)(cam, &P, nullptr);

    Matrix4x4 VP{};
    for (int col = 0; col < 4; ++col) {
        for (int row = 0; row < 4; ++row) {
            float sum = 0.f;
            for (int k = 0; k < 4; ++k) {
                sum += P.m[k * 4 + row] * V.m[col * 4 + k];
            }
            if (!std::isfinite(sum)) return false;
            VP.m[col * 4 + row] = sum;
        }
    }

    float traceCheck = fabsf(VP.m[0]) + fabsf(VP.m[5]) + fabsf(VP.m[10]) + fabsf(VP.m[15]);
    if (traceCheck < 1e-5f) return false;

    s_frameVP = VP;
    s_frameHasVP = true;
    NoteSuccess();
    return true;
}

bool FrameMatchValid() { return s_frameMatchValid.load(); }

bool ProjectUIKit(Vector3 world, float screenWpt, float screenHpt, Vector3& outUIKit) {
    if (s_frameHasVP && screenWpt > 0.f && screenHpt > 0.f) {
        const float* m = s_frameVP.m;
        float cx = m[0]*world.x + m[4]*world.y + m[8]*world.z  + m[12];
        float cy = m[1]*world.x + m[5]*world.y + m[9]*world.z  + m[13];
        float cw = m[3]*world.x + m[7]*world.y + m[11]*world.z + m[15];
        if (!std::isfinite(cx) || !std::isfinite(cy) || !std::isfinite(cw) || cw <= 0.01f) {
            return false;
        }
        float invW = 1.0f / cw;
        float ndcX = cx * invW;
        float ndcY = cy * invW;
        outUIKit.x = (ndcX * 0.5f + 0.5f) * screenWpt;
        outUIKit.y = (0.5f - ndcY * 0.5f) * screenHpt;
        outUIKit.z = cw;
        return std::isfinite(outUIKit.x) && std::isfinite(outUIKit.y);
    }

    Vector3 s = WorldToScreen(world);
    if (s.z <= 0.f || !std::isfinite(s.x) || !std::isfinite(s.y)) return false;
    outUIKit = { s.x, screenHpt - s.y, s.z };
    return true;
}

Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};

    // Fast path: VP matrix cached by BeginFrame. BeginFrame already called
    // Ready() and RefreshScreenMetrics(), so we can skip them here — this is
    // the hot path called per-pawn.
    if (s_frameHasVP && s_frameUiW > 0.f && s_frameUiH > 0.f) {
        const float* m = s_frameVP.m;
        float cx = m[0]*world.x + m[4]*world.y + m[8]*world.z  + m[12];
        float cy = m[1]*world.x + m[5]*world.y + m[9]*world.z  + m[13];
        float cw = m[3]*world.x + m[7]*world.y + m[11]*world.z + m[15];
        if (!std::isfinite(cx) || !std::isfinite(cy) || !std::isfinite(cw) || cw <= 0.01f) {
            return sentinel;
        }
        float invW = 1.0f / cw;
        return {
            (cx * invW * 0.5f + 0.5f) * s_frameUiW,
            (cy * invW * 0.5f + 0.5f) * s_frameUiH,
            cw
        };
    }

    // Slow fallback: IL2CPP call to Camera.WorldToScreenPoint.
    if (!Ready()) return sentinel;
    RefreshScreenMetrics();

    void* cam = s_frameCam.load();
    if (!SaneUnityObject(cam)) {
        void* pMain = Fn(Offsets::table.Camera_get_main);
        if (!pMain) return sentinel;
        cam = ((StaticGetObj_t)pMain)(nullptr);
        if (!SaneUnityObject(cam)) { NoteFailure(); return sentinel; }
    }

    Vector3 out{};
    if (s_preferInternalW2S.load() && Offsets::table.Camera_INTERNAL_W2S) {
        void* pI = Fn(Offsets::table.Camera_INTERNAL_W2S);
        ((W2S_internal_t)pI)(cam, &world, false, &out, nullptr);
    } else {
        void* pW = Fn(Offsets::table.Camera_WorldToScreenPoint);
        if (!pW) return sentinel;
        out = ((W2S_direct_t)pW)(cam, world, nullptr);
    }

    if (!std::isfinite(out.x) || !std::isfinite(out.y) || !std::isfinite(out.z)) {
        NoteFailure();
        if (!s_preferInternalW2S.load() && Offsets::table.Camera_INTERNAL_W2S) {
            s_preferInternalW2S.store(true);
            ThrottleLog("W2S", @"direct returned NaN — switching to INTERNAL_CALL");
        }
        return sentinel;
    }

    int32_t camW = 0, camH = 0;
    if (Offsets::table.Camera_get_pixelWidth && Offsets::table.Camera_get_pixelHeight) {
        void* pW = Fn(Offsets::table.Camera_get_pixelWidth);
        void* pH = Fn(Offsets::table.Camera_get_pixelHeight);
        if (pW && pH) {
            camW = ((InstGetI32_t)pW)(cam, nullptr);
            camH = ((InstGetI32_t)pH)(cam, nullptr);
        }
    }

    float uiW = s_uiW.load(std::memory_order_relaxed);
    float uiH = s_uiH.load(std::memory_order_relaxed);
    float uiScale = s_uiScale.load(std::memory_order_relaxed);
    if (camW > 0 && camH > 0 && uiW > 0.f && uiH > 0.f) {
        out.x *= (uiW / (float)camW);
        out.y *= (uiH / (float)camH);
    } else if (uiScale > 0.f) {
        out.x /= uiScale;
        out.y /= uiScale;
    }

    NoteSuccess();
    return out;
}

static inline CachedPawn& GetCachedPawn(void* player) {
    CachedPawn& entry = s_pawnCache[player];
    void* pi = SafeRead<void*>(player, Offsets::table.Pawn_m_PlayerInfo);
    if (pi != entry.playerInfoPtr) {
        entry.playerInfoPtr = pi;
        entry.hasTeam = false;
        entry.hasName = false;
    }
    void* mesh = SafeRead<void*>(player, Offsets::table.Pawn_m_Mesh);
    if (!SaneUnityObject(mesh)) {
        mesh = SafeRead<void*>(player, Offsets::table.Pawn_m_ModelRoot);
    }
    if (mesh != entry.meshPtr) {
        entry.meshPtr = mesh;
        entry.bonesResolved = false;
        std::memset(entry.bones, 0, sizeof(entry.bones));
    }
    return entry;
}

void* LocalPlayer() {
    if (!Ready()) return nullptr;
    void* fn = Fn(Offsets::table.GamePlay_get_LocalPawn);
    if (!fn) return nullptr;
    void* p = ((StaticGetObj_t)fn)(nullptr);
    return SaneUnityObject(p) ? p : nullptr;
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

// ─── Aim helpers ─────────────────────────────────────────────────────────

typedef void (*SetAimRotation_t)(void* self, Quaternion value, Il2CppMethodInfo*);

Quaternion LookRotationYawPitch(Vector3 from, Vector3 to) {
    float dx = to.x - from.x;
    float dy = to.y - from.y;
    float dz = to.z - from.z;
    float len = std::sqrt(dx*dx + dy*dy + dz*dz);
    if (!std::isfinite(len) || len < 1e-4f) return {0, 0, 0, 1};
    dx /= len; dy /= len; dz /= len;

    // Unity YXZ Euler: Qy * Qx. yaw rotates +Z toward +X, pitch tilts up/down.
    float yaw = std::atan2(dx, dz);
    float pitch = -std::asin(std::max(-1.f, std::min(1.f, dy)));
    float hy = yaw * 0.5f, hp = pitch * 0.5f;
    float cy = std::cos(hy), sy = std::sin(hy);
    float cp = std::cos(hp), sp = std::sin(hp);
    return { cy*sp, sy*cp, -sy*sp, cy*cp };
}

Quaternion SlerpQuat(Quaternion a, Quaternion b, float t) {
    float dot = a.x*b.x + a.y*b.y + a.z*b.z + a.w*b.w;
    if (dot < 0.f) { b = { -b.x, -b.y, -b.z, -b.w }; dot = -dot; }
    if (dot > 0.9995f) {
        Quaternion out = {
            a.x + t*(b.x - a.x),
            a.y + t*(b.y - a.y),
            a.z + t*(b.z - a.z),
            a.w + t*(b.w - a.w),
        };
        float n = std::sqrt(out.x*out.x + out.y*out.y + out.z*out.z + out.w*out.w);
        if (n < 1e-6f) return {0, 0, 0, 1};
        return { out.x/n, out.y/n, out.z/n, out.w/n };
    }
    float theta0 = std::acos(dot);
    float theta  = theta0 * t;
    float s0 = std::sin(theta0 - theta) / std::sin(theta0);
    float s1 = std::sin(theta)         / std::sin(theta0);
    return {
        a.x*s0 + b.x*s1,
        a.y*s0 + b.y*s1,
        a.z*s0 + b.z*s1,
        a.w*s0 + b.w*s1,
    };
}

Quaternion GetPawnAimRotation(void* pawn) {
    // m_AimRotation is a plain Quaternion at 0x388 — read it directly.
    if (!SaneUnityObject(pawn)) return {0, 0, 0, 1};
    Quaternion q{};
    if (!KovaGM::ReadBytes((uintptr_t)pawn + 0x388, &q, sizeof(q))) return {0, 0, 0, 1};
    float n = q.x*q.x + q.y*q.y + q.z*q.z + q.w*q.w;
    if (!std::isfinite(n) || n < 1e-6f) return {0, 0, 0, 1};
    return q;
}

bool SetPawnAimRotation(void* pawn, Quaternion q) {
    if (!SaneUnityObject(pawn)) return false;
    if (!std::isfinite(q.x) || !std::isfinite(q.y) ||
        !std::isfinite(q.z) || !std::isfinite(q.w)) return false;

    // Direct field write — bypasses vtable so overrides in derived pawn
    // types (OpenWorldPlayerPawn overrides slot 294) don't matter, and
    // dodges any input-rate clamping Pawn.SetAimRotation might do inside.
    // These are the four aim-rotation fields the game reads: m_AimRotation
    // is replicated to the server, m_AimRotationLocal / m_SimulatedAimRotation
    // drive the local view, m_MoveDataAimRotation is what the next MoveData
    // packet carries.
    uintptr_t base = (uintptr_t)pawn;
    *((Quaternion*)(base + 0x388)) = q;  // m_AimRotation
    *((Quaternion*)(base + 0x3B8)) = q;  // m_AimRotationLocal
    *((Quaternion*)(base + 0x3C8)) = q;  // m_SimulatedAimRotation
    *((Quaternion*)(base + 0x3E4)) = q;  // m_MoveDataAimRotation

    // Belt-and-braces: also call the virtual Pawn.SetAimRotation so any
    // animation/notification side effects fire. If the pawn is actually a
    // derived type with its own override, we still miss the override —
    // but the direct write above already set every field the override would
    // touch.
    void* fn = Fn(Offsets::table.Pawn_SetAimRotation);
    if (fn) ((SetAimRotation_t)fn)(pawn, q, nullptr);
    return true;
}

// ─── Recoil kill ─────────────────────────────────────────────────────────

typedef void* (*GetWeapon_t)(void* self, Il2CppMethodInfo*);
typedef void* (*GetFireComp_t)(void* self, Il2CppMethodInfo*);

// SaneUnityObject rejects non-UnityEngine.Object managed classes because they
// have no m_CachedPtr at 0x10. WeaponFireComponent is a plain managed object,
// so we check only the Il2CppClass* at offset 0.
static inline bool SaneManagedObject(void* obj) {
    if (!SanePointer(obj)) return false;
    void* klass = SafeRead<void*>(obj, 0);
    return SanePointer(klass);
}

// Read klass->name (Il2CppClass::name at 0x10 in Unity 2020 IL2CPP) and look
// for a substring. Used to gate punch-angle writes to hitscan fire components
// whose layout we actually know.
static bool KlassNameHas(void* obj, const char* needle) {
    if (!SaneManagedObject(obj)) return false;
    void* klass = SafeRead<void*>(obj, 0);
    const char* name = SafeRead<const char*>(klass, 0x10);
    if (!SanePointer((void*)name)) return false;
    char buf[64] = {};
    if (!KovaGM::ReadBytes((uintptr_t)name, buf, sizeof(buf) - 1)) return false;
    return std::strstr(buf, needle) != nullptr;
}

bool KillPawnRecoil(void* pawn) {
    if (!SaneUnityObject(pawn)) return false;

    void* getWeaponFn = Fn(Offsets::table.Pawn_get_CurrentWeapon);
    void* getFireFn   = Fn(Offsets::table.Weapon_get_CurrentFireComponent);
    if (!getWeaponFn || !getFireFn) return false;

    void* weapon = ((GetWeapon_t)getWeaponFn)(pawn, nullptr);
    if (!SaneUnityObject(weapon)) return false;

    void* fire = ((GetFireComp_t)getFireFn)(weapon, nullptr);
    if (!SaneManagedObject(fire)) return false;

    // Only WeaponFireComponent_Instant (and its subclasses, e.g. _InstantDualWield)
    // has the punch-angle cluster at 0x400–0x42C. Projectile / grenade fire
    // components reuse those offsets for unrelated data, and clobbering them
    // crashes or desyncs.
    if (!KlassNameHas(fire, "Instant")) return false;

    uintptr_t base = (uintptr_t)fire;
    // All Vector2 (x = pitch, y = yaw). Zeroing them every tick stops any
    // accumulated recoil from pushing the view and keeps new shots from
    // adding fresh kick.
    *((float*)(base + 0x400)) = 0.f;  *((float*)(base + 0x404)) = 0.f;  // m_BeforeRecoverPunchAngle
    *((float*)(base + 0x408)) = 0.f;  *((float*)(base + 0x40C)) = 0.f;  // m_BeforeRecoverCoefPunchAngle
    *((float*)(base + 0x410)) = 0.f;  *((float*)(base + 0x414)) = 0.f;  // m_PunchAngle
    *((float*)(base + 0x418)) = 0.f;  *((float*)(base + 0x41C)) = 0.f;  // m_DeltaPunchAngle
    *((float*)(base + 0x428)) = 0.f;  *((float*)(base + 0x42C)) = 0.f;  // m_CoefPunchAngle
    return true;
}

static inline bool ReadTransformPos(void* t, Vector3& outPos) {
    if (!SaneUnityObject(t)) return false;
    void* pInt = Fn(Offsets::table.Transform_INTERNAL_get_pos);
    if (pInt) {
        ((TransformInternalGetPos_t)pInt)(t, &outPos, nullptr);
    } else {
        void* pGetP = Fn(Offsets::table.Transform_get_position);
        if (!pGetP) return false;
        outPos = ((InstGetVec3_t)pGetP)(t, nullptr);
    }
    return std::isfinite(outPos.x) && std::isfinite(outPos.y) && std::isfinite(outPos.z);
}

Vector3 PlayerPosition(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return {0, 0, 0};
    CachedPawn& entry = GetCachedPawn(player);
    if (!SaneUnityObject(entry.rootTransform)) {
        void* pGetT = Fn(Offsets::table.Component_get_transform);
        if (!pGetT) return {0, 0, 0};
        void* t = ((InstGetObj_t)pGetT)(player, nullptr);
        if (!SaneUnityObject(t)) return {0, 0, 0};
        entry.rootTransform = t;
    }
    Vector3 pos{};
    if (ReadTransformPos(entry.rootTransform, pos)) return pos;
    entry.rootTransform = nullptr;
    return {0, 0, 0};
}

Vector3 PlayerHeadPosition(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return {0, 0, 0};
    void* headT = SafeRead<void*>(player, Offsets::table.Pawn_m_HeadBone);
    if (!SaneUnityObject(headT)) {
        headT = SafeRead<void*>(player, Offsets::table.Pawn_m_HeadTransform);
    }
    Vector3 head{};
    if (ReadTransformPos(headT, head) && !(head.x == 0.f && head.y == 0.f && head.z == 0.f)) {
        return head;
    }
    void* fn = Fn(Offsets::table.Pawn_get_HeadPosition);
    if (fn) {
        head = ((InstGetVec3_t)fn)(player, nullptr);
        if (std::isfinite(head.x) && std::isfinite(head.y) && std::isfinite(head.z) &&
            !(head.x == 0.f && head.y == 0.f && head.z == 0.f)) {
            return head;
        }
    }
    Vector3 pos = PlayerPosition(player);
    return {pos.x, pos.y + 1.6f, pos.z};
}

static int MatchBoneName(const std::string& raw) {
    std::string lo;
    lo.reserve(raw.size());
    for (char c : raw) lo.push_back((char)std::tolower((unsigned char)c));

    std::string s;
    s.reserve(lo.size());
    for (char c : lo) {
        if (c != '_' && c != ' ' && c != '-') s.push_back(c);
    }
    if (s.empty()) return -1;

    auto has = [&](const char* sub) { return s.find(sub) != std::string::npos; };
    auto hasLo = [&](const char* sub) { return lo.find(sub) != std::string::npos; };

    if (has("weapon") || has("gun") || has("ik") || has("grip") || has("hold") ||
        has("roll") || has("twist") || has("socket") || has("helmet") ||
        has("headset") || has("camera") || has("sight")) {
        return -1;
    }

    if (has("head")) return BONE_HEAD;
    if (has("neck")) return BONE_NECK;
    if (has("pelvis") || has("hips")) return BONE_PELVIS;
    if (has("spine2") || has("upperchest") || has("chest")) return BONE_CHEST;
    if (has("spine1") || has("spine")) return BONE_CHEST;

    bool isLeft  = has("left")  || hasLo("_l_") || hasLo(" l ") ||
                   (lo.size() >= 2 && lo.compare(0, 2, "l_") == 0) ||
                   has("bip01l") || has("bip001l") ||
                   (s.size() >= 2 && s[0] == 'l' && (has("larm") || has("lforearm") || has("lhand") || has("lthigh") || has("lcalf") || has("lfoot") || has("lleg")));
    bool isRight = has("right") || hasLo("_r_") || hasLo(" r ") ||
                   (lo.size() >= 2 && lo.compare(0, 2, "r_") == 0) ||
                   has("bip01r") || has("bip001r") ||
                   (s.size() >= 2 && s[0] == 'r' && (has("rarm") || has("rforearm") || has("rhand") || has("rthigh") || has("rcalf") || has("rfoot") || has("rleg")));

    if (isLeft) {
        if (has("forearm") || has("lowerarm") || has("elbow")) return BONE_L_ELBOW;
        if (has("hand") || has("wrist")) return BONE_L_HAND;
        if (has("upperarm") || has("arm") || has("shoulder")) return BONE_L_SHOULDER;
        if (has("thigh") || has("upleg") || has("upperleg")) return BONE_L_THIGH;
        if (has("calf") || has("lowerleg") || has("shin") || has("knee") || has("leg")) return BONE_L_KNEE;
        if (has("foot") || has("ankle")) return BONE_L_FOOT;
    }
    if (isRight) {
        if (has("forearm") || has("lowerarm") || has("elbow")) return BONE_R_ELBOW;
        if (has("hand") || has("wrist")) return BONE_R_HAND;
        if (has("upperarm") || has("arm") || has("shoulder")) return BONE_R_SHOULDER;
        if (has("thigh") || has("upleg") || has("upperleg")) return BONE_R_THIGH;
        if (has("calf") || has("lowerleg") || has("shin") || has("knee") || has("leg")) return BONE_R_KNEE;
        if (has("foot") || has("ankle")) return BONE_R_FOOT;
    }
    return -1;
}

static void ResolveSkeletonBones(void* player, CachedPawn& entry) {
    entry.bonesResolved = true;

    void* headT = SafeRead<void*>(player, Offsets::table.Pawn_m_HeadBone);
    if (!SaneUnityObject(headT)) headT = SafeRead<void*>(player, Offsets::table.Pawn_m_HeadTransform);
    if (SaneUnityObject(headT)) entry.bones[BONE_HEAD] = headT;

    // 1) Fast pure-memory read of AttackableTarget.m_AvatarColliderList
    void* avList = SafeRead<void*>(player, Offsets::table.AT_m_AvatarColliderList);
    if (SanePointer(avList)) {
        void* items = SafeRead<void*>(avList, Offsets::table.List_items_offset);
        int32_t sz  = SafeRead<int32_t>(avList, Offsets::table.List_size_offset);
        if (SanePointer(items) && sz > 0 && sz <= 64) {
            for (int32_t i = 0; i < sz; ++i) {
                void* ac = SafeRead<void*>((void*)((uintptr_t)items + Offsets::table.Array_data_offset + i * sizeof(void*)), 0);
                if (!SanePointer(ac)) continue;
                void* parentT = SafeRead<void*>(ac, 0x40);
                if (!SaneUnityObject(parentT)) continue;
                void* nameStr = SafeRead<void*>(ac, 0x48);
                char nb[64] = {};
                if (ReadIl2CppStringUtf8(nameStr, nb, sizeof(nb))) {
                    int b = MatchBoneName(nb);
                    if (b >= 0 && !entry.bones[b]) entry.bones[b] = parentT;
                }
            }
        }
    }

    // 2) Try PlayableAnimator (HumanBodyBones) if available
    void* animComp = SafeRead<void*>(player, Offsets::table.Pawn_m_AnimationComponent);
    void* animator = SanePointer(animComp) ? SafeRead<void*>(animComp, Offsets::table.AC_m_PlayableAnimator) : nullptr;
    void* pGetBone = Fn(Offsets::table.Animator_GetBoneInternal);
    if (SaneUnityObject(animator) && pGetBone) {
        static const struct { int id; int human; } kMap[] = {
            { BONE_HEAD, 10 }, { BONE_NECK, 9 }, { BONE_CHEST, 8 }, { BONE_PELVIS, 0 },
            { BONE_L_SHOULDER, 13 }, { BONE_L_ELBOW, 15 }, { BONE_L_HAND, 17 },
            { BONE_R_SHOULDER, 14 }, { BONE_R_ELBOW, 16 }, { BONE_R_HAND, 18 },
            { BONE_L_THIGH, 1 }, { BONE_L_KNEE, 3 }, { BONE_L_FOOT, 5 },
            { BONE_R_THIGH, 2 }, { BONE_R_KNEE, 4 }, { BONE_R_FOOT, 6 },
        };
        for (const auto& m : kMap) {
            if (!entry.bones[m.id]) {
                void* bt = ((AnimatorGetBone_t)pGetBone)(animator, m.human, nullptr);
                if (SaneUnityObject(bt)) entry.bones[m.id] = bt;
            }
        }
    }

    // 3) If major bones still missing, BFS Pawn.m_Mesh / m_ModelRoot once
    bool needWalk = !entry.bones[BONE_PELVIS] || !entry.bones[BONE_L_THIGH] ||
                    !entry.bones[BONE_L_KNEE] || !entry.bones[BONE_L_SHOULDER];
    void* rootT = SaneUnityObject(entry.meshPtr) ? entry.meshPtr : entry.rootTransform;
    void* pChildCnt = Fn(Offsets::table.Transform_get_childCount);
    void* pGetChild = Fn(Offsets::table.Transform_GetChild);
    void* pGetName  = Fn(Offsets::table.Object_get_name);
    if (needWalk && SaneUnityObject(rootT) && pChildCnt && pGetChild && pGetName) {
        std::vector<void*> q;
        q.reserve(128);
        q.push_back(rootT);
        for (size_t qi = 0; qi < q.size() && q.size() < 128; ++qi) {
            void* t = q[qi];
            void* nameStr = ((InstGetObj_t)pGetName)(t, nullptr);
            char nb[64] = {};
            if (ReadIl2CppStringUtf8(nameStr, nb, sizeof(nb))) {
                int b = MatchBoneName(nb);
                if (b >= 0 && !entry.bones[b]) entry.bones[b] = t;
            }
            int32_t cnt = ((InstGetI32_t)pChildCnt)(t, nullptr);
            if (cnt < 0 || cnt > 64) continue;
            for (int32_t c = 0; c < cnt && q.size() < 128; ++c) {
                void* ch = ((TransformGetChild_t)pGetChild)(t, c, nullptr);
                if (SaneUnityObject(ch)) q.push_back(ch);
            }
        }
    }
}

int PlayerSkeleton(void* player, Vector3 outWorld[BONE_COUNT], bool outValid[BONE_COUNT]) {
    for (int i = 0; i < BONE_COUNT; ++i) outValid[i] = false;
    if (!Ready() || !SaneUnityObject(player)) return 0;

    CachedPawn& entry = GetCachedPawn(player);
    if (!entry.bonesResolved) {
        if (s_frameResolves >= 2) return 0;
        s_frameResolves++;
        ResolveSkeletonBones(player, entry);
    }

    Vector3 rootPos = PlayerPosition(player);
    int validCount = 0;
    for (int i = 0; i < BONE_COUNT; ++i) {
        void* bt = entry.bones[i];
        if (!bt) continue;
        if (!SaneUnityObject(bt)) {
            entry.bones[i] = nullptr;
            continue;
        }
        Vector3 wp{};
        if (!ReadTransformPos(bt, wp)) continue;
        float dx = wp.x - rootPos.x;
        float dy = wp.y - rootPos.y;
        float dz = wp.z - rootPos.z;
        if ((dx*dx + dy*dy + dz*dz) > 12.25f) continue; // > 3.5m sanity bound
        outWorld[i] = wp;
        outValid[i] = true;
        validCount++;
    }
    return validCount;
}

float PlayerHealth(void* player) {
    if (!SanePointer(player)) return 0.f;
    void* info = SafeRead<void*>(player, Offsets::table.AT_m_AttackableInfo);
    return SafeRead<float>(info, Offsets::table.ATI_m_Health);
}

float PlayerMaxHealth(void* player) {
    if (!SanePointer(player)) return 100.f;
    void* info = SafeRead<void*>(player, Offsets::table.AT_m_AttackableInfo);
    float mh = SafeRead<float>(info, Offsets::table.ATI_m_MaxHealth, 100.f);
    return mh > 0.f ? mh : 100.f;
}

int32_t PlayerTeam(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return -1;
    CachedPawn& entry = GetCachedPawn(player);
    if (entry.hasTeam) return entry.teamId;

    void* fn = Fn(Offsets::table.Pawn_get_TeamId);
    if (fn) {
        entry.teamId = (int32_t)((InstGetU32_t)fn)(player, nullptr);
        entry.hasTeam = true;
        return entry.teamId;
    }
    void* info = SafeRead<void*>(player, Offsets::table.AT_m_AttackableInfo);
    if (SanePointer(info)) {
        entry.teamId = SafeRead<int32_t>(info, Offsets::table.ATI_m_Camp, -1);
        entry.hasTeam = true;
        return entry.teamId;
    }
    return -1;
}

bool PlayerIsDead(void* player) {
    if (!SanePointer(player)) return true;
    return !SafeRead<bool>(player, Offsets::table.Pawn_m_IsAlive);
}

bool PlayerIsBot(void* player) {
    if (!SanePointer(player)) return false;
    return SafeRead<bool>(player, Offsets::table.Pawn_m_IsBot);
}

bool PlayerIsLocal(void* player) {
    void* lp = LocalPlayer();
    return lp && lp == player;
}

NSString* PlayerName(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return @"?";
    CachedPawn& entry = GetCachedPawn(player);
    if (entry.hasName) {
        return [NSString stringWithUTF8String:entry.name] ?: @"?";
    }

    // Try pure-memory read from PlayerInfo.m_NickName first (zero IL2CPP calls)
    if (SanePointer(entry.playerInfoPtr)) {
        void* nickStr = SafeRead<void*>(entry.playerInfoPtr, Offsets::table.PI_m_NickName);
        if (ReadIl2CppStringUtf8(nickStr, entry.name, sizeof(entry.name))) {
            entry.hasName = true;
            return [NSString stringWithUTF8String:entry.name] ?: @"?";
        }
    }

    void* fn = Fn(Offsets::table.Pawn_get_PlayerName);
    if (fn) {
        void* strObj = ((InstGetObj_t)fn)(player, nullptr);
        if (ReadIl2CppStringUtf8(strObj, entry.name, sizeof(entry.name))) {
            entry.hasName = true;
            return [NSString stringWithUTF8String:entry.name] ?: @"?";
        }
    }
    std::snprintf(entry.name, sizeof(entry.name), "?");
    entry.hasName = true;
    return @"?";
}

int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0 || !Ready()) return 0;

    void* game = s_lastMatchGame;
    if (!SanePointer(game)) {
        return 0;
    }

    for (int attempt = 0; attempt < 2; attempt++) {
        uintptr_t listOff = attempt == 0 ? Offsets::table.BaseGame_EnemyPawns
                                          : Offsets::table.BaseGame_AllPawns;
        void* list = SafeRead<void*>(game, listOff);
        if (!SanePointer(list)) continue;

        void* items = SafeRead<void*>(list, Offsets::table.List_items_offset);
        int32_t size = SafeRead<int32_t>(list, Offsets::table.List_size_offset);

        if (!SanePointer(items) || size <= 0) continue;
        if (size > 256) { NoteFailure(); continue; }

        int n = 0;
        for (int i = 0; i < size && n < capacity; i++) {
            uintptr_t slot = (uintptr_t)items + Offsets::table.Array_data_offset
                               + i * sizeof(void*);
            void* p = SafeRead<void*>((void*)slot, 0);
            if (SaneUnityObject(p)) outPlayers[n++] = p;
        }
        if (n > 0) { NoteSuccess(); return n; }
    }

    return 0;
}

// ─── Time speed ──────────────────────────────────────────────────────────

typedef void (*TimeSetScale_t)(float, Il2CppMethodInfo*);

void SetTimeScale(float value) {
    if (!std::isfinite(value)) return;
    if (value < 0.1f) value = 0.1f;
    if (value > 3.0f) value = 3.0f;
    void* fn = Fn(Offsets::table.Time_set_timeScale);
    if (!fn) return;
    ThreadAttach();
    ((TimeSetScale_t)fn)(value, nullptr);
}

// ─── Visibility (Physics.Raycast) ────────────────────────────────────────

typedef bool (*PhysicsRaycast3_t)(Vector3, Vector3, float, Il2CppMethodInfo*);

bool IsVisible(Vector3 from, Vector3 to) {
    void* fn = Fn(Offsets::table.Physics_Raycast);
    if (!fn) return true;  // fail-open

    float dx = to.x - from.x, dy = to.y - from.y, dz = to.z - from.z;
    float distSq = dx*dx + dy*dy + dz*dz;
    if (distSq < 0.25f) return true;  // under 0.5m — too close to raycast meaningfully
    float dist = sqrtf(distSq);
    float inv = 1.0f / dist;
    Vector3 dir = {dx * inv, dy * inv, dz * inv};

    // Push origin 0.4m toward the target so we clear the shooter's own
    // body collider (Physics.Raycast has no "ignore self" primitive here).
    const float selfSkip = 0.4f;
    Vector3 origin = { from.x + dir.x * selfSkip,
                       from.y + dir.y * selfSkip,
                       from.z + dir.z * selfSkip };
    // 90% of remaining distance — stops before the target's own collider
    // is crossed (otherwise every enemy would read as "blocked by itself").
    float rayLen = (dist - selfSkip) * 0.90f;
    if (rayLen <= 0.1f) return true;

    ThreadAttach();
    bool hit = ((PhysicsRaycast3_t)fn)(origin, dir, rayLen, nullptr);
    return !hit;
}

}
