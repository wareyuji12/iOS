#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#include <cstring>
#include <cmath>
#include <atomic>
#include <mach/mach_time.h>

namespace Unity {

typedef void* Il2CppMethodInfo;

typedef void*    (*StaticGetObj_t)(Il2CppMethodInfo*);
typedef void*    (*InstGetObj_t)(void*, Il2CppMethodInfo*);
typedef int32_t  (*InstGetI32_t)(void*, Il2CppMethodInfo*);
typedef uint32_t (*InstGetU32_t)(void*, Il2CppMethodInfo*);
typedef bool     (*InstGetBool_t)(void*, Il2CppMethodInfo*);
typedef Vector3  (*InstGetVec3_t)(void*, Il2CppMethodInfo*);
typedef Vector3  (*W2S_direct_t)(void*, Vector3, Il2CppMethodInfo*);
typedef void     (*W2S_internal_t)(void*, Vector3*, bool, Vector3*, Il2CppMethodInfo*);

static std::atomic<float> s_uiW{0.f};
static std::atomic<float> s_uiH{0.f};
static std::atomic<float> s_uiScale{0.f};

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

static void ThrottleLog(const char* tag, NSString *msg) {
    static NSMutableDictionary *lastLog = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lastLog = [NSMutableDictionary dictionary]; });
    @synchronized(lastLog) {
        NSString *k = [NSString stringWithUTF8String:tag];
        NSNumber *last = lastLog[k];
        uint64_t now = NowMs();
        if (last && now - last.unsignedLongLongValue < 5000ull) return;
        lastLog[k] = @(now);
    }
    NSLog(@"[sys][Unity][%s] %@", tag, msg);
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

bool InMatch() {
    if (!Ready()) { s_lastMatchGame = nullptr; return false; }
    void* fn = Fn(Offsets::table.GamePlay_get_MatchGame);
    if (!fn) { s_lastMatchGame = nullptr; return false; }
    void* g = ((StaticGetObj_t)fn)(nullptr);
    s_lastMatchGame = SanePointer(g) ? g : nullptr;
    return s_lastMatchGame != nullptr;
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

Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    if (!Ready()) return sentinel;
    RefreshScreenMetrics();

    void* pMain = Fn(Offsets::table.Camera_get_main);
    if (!pMain) return sentinel;
    void* cam = ((StaticGetObj_t)pMain)(nullptr);
    if (!SaneUnityObject(cam)) { NoteFailure(); return sentinel; }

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

void* LocalPlayer() {
    if (!Ready()) return nullptr;
    void* fn = Fn(Offsets::table.GamePlay_get_LocalPawn);
    if (!fn) return nullptr;
    void* p = ((StaticGetObj_t)fn)(nullptr);
    return SaneUnityObject(p) ? p : nullptr;
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

Vector3 PlayerPosition(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return {0, 0, 0};
    void* pGetT = Fn(Offsets::table.Component_get_transform);
    void* pGetP = Fn(Offsets::table.Transform_get_position);
    if (!pGetT || !pGetP) return {0, 0, 0};
    void* t = ((InstGetObj_t)pGetT)(player, nullptr);
    if (!SaneUnityObject(t)) return {0, 0, 0};
    return ((InstGetVec3_t)pGetP)(t, nullptr);
}

Vector3 PlayerHeadPosition(void* player) {
    if (!Ready() || !SaneUnityObject(player)) return {0, 0, 0};
    void* fn = Fn(Offsets::table.Pawn_get_HeadPosition);
    if (!fn) return PlayerPosition(player);
    Vector3 head = ((InstGetVec3_t)fn)(player, nullptr);
    if (!std::isfinite(head.x) || !std::isfinite(head.y) || !std::isfinite(head.z) ||
        (head.x == 0.f && head.y == 0.f && head.z == 0.f)) {
        Vector3 pos = PlayerPosition(player);
        return {pos.x, pos.y + 1.6f, pos.z};
    }
    return head;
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
    void* fn = Fn(Offsets::table.Pawn_get_TeamId);
    if (!fn) return -1;
    return (int32_t)((InstGetU32_t)fn)(player, nullptr);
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
    void* fn = Fn(Offsets::table.Pawn_get_PlayerName);
    if (!fn) return @"?";
    void* strObj = ((InstGetObj_t)fn)(player, nullptr);
    if (!SanePointer(strObj)) return @"?";
    int32_t len = SafeRead<int32_t>(strObj, 0x10, 0);
    if (len <= 0 || len > 64) return @"?";
    char16_t buf[65] = {};
    if (!KovaGM::ReadBytes((uintptr_t)strObj + 0x14, buf, (size_t)len * sizeof(char16_t))) {
        return @"?";
    }
    NSString *s = [[NSString alloc] initWithCharacters:(const unichar*)buf length:(NSUInteger)len];
    return (s && s.length > 0) ? s : @"?";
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

        ThrottleLog("enum",
            ([NSString stringWithFormat:@"attempt=%d listOff=0x%lx list=%p items=%p size=%d",
                attempt, (unsigned long)listOff, list, items, size]));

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

}
