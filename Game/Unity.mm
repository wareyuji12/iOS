#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#include <cstring>
#include <cmath>
#include <atomic>
#include <mach/mach_time.h>

namespace Unity {

// ============================================================================
// CODM IL2CPP arm64 calling convention:
//   - Every IL2CPP-generated C function takes a hidden Il2CppMethodInfo*
//     as its LAST argument. Passing nullptr works for non-generic, non-
//     reflective methods (which is all we touch here).
//   - Instance methods: `this` in x0, rest after, methodInfo last.
//   - Static methods: args start in x0, methodInfo last.
//   - Vector3 (12 bytes, POD) is passed/returned by value via GPR pair
//     per AAPCS. For WorldToScreenPoint, the INTERNAL_CALL variant with
//     ref/out params is used as a safety fallback.
// ============================================================================

typedef void* Il2CppMethodInfo;

typedef void*    (*StaticGetObj_t)(Il2CppMethodInfo*);
typedef void*    (*InstGetObj_t)(void*, Il2CppMethodInfo*);
typedef uint32_t (*InstGetU32_t)(void*, Il2CppMethodInfo*);
typedef bool     (*InstGetBool_t)(void*, Il2CppMethodInfo*);
typedef Vector3  (*InstGetVec3_t)(void*, Il2CppMethodInfo*);
typedef Vector3  (*W2S_direct_t)(void*, Vector3, Il2CppMethodInfo*);
typedef void     (*W2S_internal_t)(void*, Vector3*, bool, Vector3*, Il2CppMethodInfo*);

// --- debug state ---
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

// Throttled logger — logs at most every 5 seconds per tag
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

// IL2CPP thread attach — kemhour confirmed required. Resolve via dlsym at
// runtime; CODM may or may not export these but Unity native-plugin surface
// usually keeps them visible.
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

// Public: call before any IL2CPP method invoke on the current thread.
// Idempotent (TLS flag) so it only pays dlsym + attach once per thread.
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
    if (!s_ready.load() || KovaGM::CodmBase() == 0) return false;
    // 15s grace period lets anogs finish init before we touch IL2CPP
    if (NowMs() - s_startTime < 15000ull) return false;
    if (NowMs() < s_backoffUntil.load()) return false;
    return true;
}

// Cached MatchGame — refreshed each InMatch() call. Null = not in a match.
static void* s_lastMatchGame = nullptr;
void* MatchGamePtr() { return s_lastMatchGame; }
// InMatch() is defined BELOW Fn/SanePointer (after SafeRead helpers).

void* FindClass(const char*, const char*, const char*) { return nullptr; }
int32_t FieldOffset(void*, const char*) { return -1; }

static inline void* Fn(uintptr_t rva) {
    uintptr_t b = KovaGM::CodmBase();
    return (b && rva) ? (void*)(b + rva) : nullptr;
}

// Userland heap pointers on iOS arm64 land in 0x100000000..0x800000000000.
// Anything outside that is almost certainly garbage/tagged/stale.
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

// InMatch — refresh MatchGame cache (defined here where Fn+SanePointer exist)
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

// -------- Camera / WorldToScreen --------
Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    if (!Ready()) return sentinel;

    void* pMain = Fn(Offsets::table.Camera_get_main);
    if (!pMain) return sentinel;
    void* cam = ((StaticGetObj_t)pMain)(nullptr);
    if (!SanePointer(cam)) { NoteFailure(); return sentinel; }

    Vector3 out{};
    if (s_preferInternalW2S.load() && Offsets::table.Camera_INTERNAL_W2S) {
        // INTERNAL_CALL out-param form (safer ABI)
        void* pI = Fn(Offsets::table.Camera_INTERNAL_W2S);
        ((W2S_internal_t)pI)(cam, &world, false, &out, nullptr);
    } else {
        void* pW = Fn(Offsets::table.Camera_WorldToScreenPoint);
        if (!pW) return sentinel;
        out = ((W2S_direct_t)pW)(cam, world, nullptr);
    }

    if (!std::isfinite(out.x) || !std::isfinite(out.y) || !std::isfinite(out.z)) {
        NoteFailure();
        // Try the OTHER variant next tick
        if (!s_preferInternalW2S.load() && Offsets::table.Camera_INTERNAL_W2S) {
            s_preferInternalW2S.store(true);
            ThrottleLog("W2S", @"direct returned NaN — switching to INTERNAL_CALL");
        }
        return sentinel;
    }
    NoteSuccess();
    return out;
}

// -------- Local pawn --------
void* LocalPlayer() {
    if (!Ready()) return nullptr;
    void* fn = Fn(Offsets::table.GamePlay_get_LocalPawn);
    if (!fn) return nullptr;
    void* p = ((StaticGetObj_t)fn)(nullptr);
    return SanePointer(p) ? p : nullptr;
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

// -------- Pawn accessors --------
Vector3 PlayerPosition(void* player) {
    if (!Ready() || !SanePointer(player)) return {0, 0, 0};
    // Pawn → Component.get_transform → Transform.get_position
    void* pGetT = Fn(Offsets::table.Component_get_transform);
    void* pGetP = Fn(Offsets::table.Transform_get_position);
    if (!pGetT || !pGetP) return {0, 0, 0};
    void* t = ((InstGetObj_t)pGetT)(player, nullptr);
    if (!SanePointer(t)) return {0, 0, 0};
    return ((InstGetVec3_t)pGetP)(t, nullptr);
}

Vector3 PlayerHeadPosition(void* player) {
    if (!Ready() || !SanePointer(player)) return {0, 0, 0};
    void* fn = Fn(Offsets::table.Pawn_get_HeadPosition);
    if (!fn) return PlayerPosition(player);
    return ((InstGetVec3_t)fn)(player, nullptr);
}

float PlayerHealth(void* player) {
    if (!SanePointer(player)) return 0.f;
    // Field chain: Pawn → AttackableInfo (@+0x18) → m_Health (@+0x34)
    void* info = SafeRead<void*>(player, Offsets::table.AT_m_AttackableInfo);
    return SafeRead<float>(info, Offsets::table.ATI_m_Health);
}

int32_t PlayerTeam(void* player) {
    if (!Ready() || !SanePointer(player)) return -1;
    void* fn = Fn(Offsets::table.Pawn_get_TeamId);
    if (!fn) return -1;
    return (int32_t)((InstGetU32_t)fn)(player, nullptr);
}

bool PlayerIsDead(void* player) {
    if (!SanePointer(player)) return true;
    // Field read via mach_vm — never crashes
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

NSString* PlayerName(void* /*player*/) { return @"?"; }

// -------- Enumerate --------
int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0 || !Ready()) return 0;

    void* game = s_lastMatchGame;
    if (!SanePointer(game)) {
        // Lobby / menu — no match live. Silent return, no backoff, no log spam.
        return 0;
    }

    // Try EnemyPawns first, then AllPawns if empty (debug fallback per user spec)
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
            if (SanePointer(p)) outPlayers[n++] = p;
        }
        if (n > 0) { NoteSuccess(); return n; }
    }

    return 0;
}

} // namespace Unity
