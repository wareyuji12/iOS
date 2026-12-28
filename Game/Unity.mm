#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <cstring>

namespace Unity {

// CODM uses virtual getters, not raw fields. Each "offset" is an RVA to a
// method we call via function pointer. Base = codm image base + RVA.

static bool s_initCalled = false;
static bool s_ready = false;

bool Init() {
    if (s_initCalled) return s_ready;
    s_initCalled = true;
    KovaGM::Init();
    s_ready = (KovaGM::CodmBase() != 0);
    NSLog(@"[sys][Unity] Init — ready=%d codmBase=0x%lx",
          s_ready, (unsigned long)KovaGM::CodmBase());
    if (!s_ready) s_initCalled = false;  // allow retry
    return s_ready;
}

bool Ready() { return s_ready && KovaGM::CodmBase() != 0; }

// Legacy stubs kept so other code compiles. Not used with CODM (no public il2cpp).
void* FindClass(const char*, const char*, const char*) { return nullptr; }
int32_t FieldOffset(void*, const char*) { return -1; }

// ------------- helpers -------------
// Get absolute function address from RVA.
static inline void* Fn(uintptr_t rva) {
    uintptr_t base = KovaGM::CodmBase();
    return (base && rva) ? (void*)(base + rva) : nullptr;
}

// ------------- Camera -------------
Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    void* pMain = Fn(Offsets::table.Camera_main);
    void* pW2S  = Fn(Offsets::table.Camera_WorldToScreenPoint);
    if (!pMain || !pW2S) return sentinel;

    typedef void* (*GetMainFn)();
    void* cam = ((GetMainFn)pMain)();
    if (!cam) return sentinel;

    // IL2CPP ABI on arm64: struct returns up to 16 bytes are returned in x0/x1.
    // Vector3 is 12 bytes → passed in x0 as a packed value. We declare it as a
    // regular C ABI call.
    typedef Vector3 (*W2SFn)(void*, Vector3);
    Vector3 out = ((W2SFn)pW2S)(cam, world);
    return out;
}

// ------------- Pawn accessors (virtual methods — this* in x0) -------------
Vector3 PlayerPosition(void* player) {
    void* fn = Fn(Offsets::table.Pawn_getTargetCenterPos);
    if (!player || !fn) return {0, 0, 0};
    typedef Vector3 (*GetVec3Fn)(void*);
    return ((GetVec3Fn)fn)(player);
}

float PlayerHealth(void* player) {
    void* fn = Fn(Offsets::table.Pawn_getHealth);
    if (!player || !fn) return 0.f;
    typedef float (*GetFloatFn)(void*);
    return ((GetFloatFn)fn)(player);
}

int32_t PlayerTeam(void* player) {
    void* fn = Fn(Offsets::table.Pawn_getCamp);
    if (!player || !fn) return -1;
    typedef int32_t (*GetIntFn)(void*);
    return ((GetIntFn)fn)(player);
}

bool PlayerIsDead(void* player) {
    void* fn = Fn(Offsets::table.Pawn_isDead);
    if (!player) return true;
    if (!fn) {
        // Fall back to inverted IsAlive
        void* alive = Fn(Offsets::table.Pawn_getIsAlive);
        if (!alive) return false;
        typedef bool (*GetBoolFn)(void*);
        return !((GetBoolFn)alive)(player);
    }
    typedef bool (*GetBoolFn)(void*);
    return ((GetBoolFn)fn)(player);
}

bool PlayerIsLocal(void* player) {
    void* local = LocalPlayer();
    return local && local == player;
}

NSString* PlayerName(void* /*player*/) { return @"?"; }

// ------------- Local pawn + list -------------
void* LocalPlayer() {
    void* fn = Fn(Offsets::table.Pawn_getLocalPawn);
    if (!fn) return nullptr;
    typedef void* (*StaticFn)();
    return ((StaticFn)fn)();
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0) return 0;
    // No pawn-list dumper found yet — return just the local player so ESP has
    // SOMETHING to draw (its own box at the local-player position, proves
    // the Camera + Pawn pipeline works). Replace once PawnManager singleton
    // offset is extracted.
    void* lp = LocalPlayer();
    if (!lp) return 0;
    outPlayers[0] = lp;
    return 1;
}

} // namespace Unity
