#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <cstring>
#include <cmath>
#include <atomic>
#include <mach/mach_time.h>

namespace Unity {

// ============================================================================
// Hang/crash defense layers:
//
// 1. StartupGrace()    — no IL2CPP calls before t+15s. CODM needs time to
//                        finish anogs init + load the match. Early calls hit
//                        half-initialized managers and crash deep inside codm.
// 2. SafeRead<T>()     — uses mach_vm_read_overwrite instead of naked deref.
//                        Bad pointers return a fallback instead of SIGBUS.
//                        No cost to game — we only read a few words per frame.
// 3. SanePointer()     — validates that a pointer looks like a userland heap
//                        address before we deref anything through it.
// 4. Dead-switch       — after N consecutive enumerate failures, back off for
//                        a few seconds. Keeps a broken offset from pegging the
//                        CPU.
// ============================================================================

static std::atomic<bool> s_initCalled{false};
static std::atomic<bool> s_ready{false};
static uint64_t s_startTime = 0;
static std::atomic<int>  s_failStreak{0};
static std::atomic<uint64_t> s_backoffUntil{0};

static uint64_t NowMs() {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    uint64_t t = mach_absolute_time();
    return (t * tb.numer / tb.denom) / 1000000ull;
}

bool Init() {
    if (s_initCalled.load()) return s_ready.load();
    s_initCalled.store(true);
    KovaGM::Init();
    bool ok = (KovaGM::CodmBase() != 0);
    s_ready.store(ok);
    s_startTime = NowMs();
    NSLog(@"[sys][Unity] Init — ready=%d codmBase=0x%lx",
          ok, (unsigned long)KovaGM::CodmBase());
    if (!ok) s_initCalled.store(false);
    return ok;
}

bool Ready() {
    if (!s_ready.load() || KovaGM::CodmBase() == 0) return false;
    // Grace period: no IL2CPP calls before t+15s
    if (NowMs() - s_startTime < 15000ull) return false;
    // Backoff window after repeated failures
    if (NowMs() < s_backoffUntil.load()) return false;
    return true;
}

void* FindClass(const char*, const char*, const char*) { return nullptr; }
int32_t FieldOffset(void*, const char*) { return -1; }

static inline void* Fn(uintptr_t rva) {
    uintptr_t b = KovaGM::CodmBase();
    return (b && rva) ? (void*)(b + rva) : nullptr;
}

// Userland heap addresses on iOS are in the range roughly
// 0x100000000..0x800000000000. Reject nulls and tiny values that are
// obviously tagged/sentinel.
static inline bool SanePointer(void* p) {
    uintptr_t v = (uintptr_t)p;
    return v >= 0x100000000ull && v < 0x800000000000ull;
}

// Safe field read via mach_vm_read_overwrite. On failure returns fallback.
template <typename T>
static inline T SafeRead(void* obj, uintptr_t off, T fallback = T{}) {
    if (!SanePointer(obj)) return fallback;
    T out{};
    if (!KovaGM::ReadBytes((uintptr_t)obj + off, &out, sizeof(T))) return fallback;
    return out;
}

static inline void NoteSuccess() { s_failStreak.store(0); }
static inline void NoteFailure() {
    int n = s_failStreak.fetch_add(1) + 1;
    if (n >= 5) {
        // Back off for 3 seconds — stops ESP from thrashing if offsets are wrong
        s_backoffUntil.store(NowMs() + 3000ull);
        s_failStreak.store(0);
        NSLog(@"[sys][Unity] 5 fails in a row — backoff 3s");
    }
}

// -------- Camera --------
Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    if (!Ready()) return sentinel;

    void* pMain = Fn(Offsets::table.Camera_get_main);
    void* pW2S  = Fn(Offsets::table.Camera_WorldToScreenPoint);
    if (!pMain || !pW2S) return sentinel;

    typedef void* (*GetMainFn)();
    void* cam = ((GetMainFn)pMain)();
    if (!SanePointer(cam)) { NoteFailure(); return sentinel; }

    typedef Vector3 (*W2SFn)(void*, Vector3);
    Vector3 r = ((W2SFn)pW2S)(cam, world);
    if (!std::isfinite(r.x) || !std::isfinite(r.y)) { NoteFailure(); return sentinel; }
    NoteSuccess();
    return r;
}

// -------- Local pawn --------
void* LocalPlayer() {
    if (!Ready()) return nullptr;
    void* fn = Fn(Offsets::table.GamePlay_get_LocalPawn);
    if (!fn) return nullptr;
    typedef void* (*StaticFn)();
    void* p = ((StaticFn)fn)();
    return SanePointer(p) ? p : nullptr;
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

// -------- Pawn accessors --------
Vector3 PlayerPosition(void* player) {
    if (!Ready() || !SanePointer(player)) return {0, 0, 0};
    void* pGetT = Fn(Offsets::table.Component_get_transform);
    void* pGetP = Fn(Offsets::table.Transform_get_position);
    if (!pGetT || !pGetP) return {0, 0, 0};
    typedef void* (*GetTFn)(void*);
    typedef Vector3 (*GetPFn)(void*);
    void* t = ((GetTFn)pGetT)(player);
    if (!SanePointer(t)) return {0, 0, 0};
    return ((GetPFn)pGetP)(t);
}

Vector3 PlayerHeadPosition(void* player) {
    if (!Ready() || !SanePointer(player)) return {0, 0, 0};
    void* fn = Fn(Offsets::table.Pawn_get_HeadPosition);
    if (!fn) return PlayerPosition(player);
    typedef Vector3 (*Fn3)(void*);
    return ((Fn3)fn)(player);
}

float PlayerHealth(void* player) {
    if (!Ready() || !SanePointer(player)) return 0.f;
    // Field chain: Pawn → AttackableInfo → m_Health (all via SafeRead)
    void* info = SafeRead<void*>(player, Offsets::table.AT_m_AttackableInfo);
    return SafeRead<float>(info, Offsets::table.ATInfo_m_Health);
}

int32_t PlayerTeam(void* player) {
    if (!Ready() || !SanePointer(player)) return -1;
    void* fn = Fn(Offsets::table.Pawn_get_TeamId);
    if (!fn) return -1;
    typedef uint32_t (*GetFn)(void*);
    return (int32_t)((GetFn)fn)(player);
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

// -------- Enumerate enemy pawns --------
int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0 || !Ready()) return 0;

    void* pMG = Fn(Offsets::table.GamePlay_get_MatchGame);
    if (!pMG) return 0;
    typedef void* (*StaticFn)();
    void* game = ((StaticFn)pMG)();
    if (!SanePointer(game)) { NoteFailure(); return 0; }

    void* list = SafeRead<void*>(game, Offsets::table.BaseGame_EnemyPawns);
    if (!SanePointer(list)) { NoteFailure(); return 0; }

    void* items = SafeRead<void*>(list, Offsets::table.List_items_offset);
    int32_t size = SafeRead<int32_t>(list, Offsets::table.List_size_offset);
    if (!SanePointer(items) || size <= 0 || size > 256) {
        if (size > 256 || size < 0) NoteFailure();
        return 0;
    }

    int n = 0;
    for (int i = 0; i < size && n < capacity; i++) {
        void* slot = (void*)((uintptr_t)items + Offsets::table.Array_data_offset + i * sizeof(void*));
        void* p = SafeRead<void*>(slot, 0);
        if (SanePointer(p)) outPlayers[n++] = p;
    }
    NoteSuccess();
    return n;
}

} // namespace Unity
