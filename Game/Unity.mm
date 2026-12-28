#include "Unity.h"
#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <cstring>

namespace Unity {

// Enumeration uses GamePlay.get_MatchGame() → BaseGame.EnemyPawns (field 0x178)
// → iterate List<Pawn*>. Matches Astr's CODM 1.6.59 pattern.

static bool s_ready = false;
static bool s_initCalled = false;

bool Init() {
    if (s_initCalled) return s_ready;
    s_initCalled = true;
    KovaGM::Init();
    s_ready = (KovaGM::CodmBase() != 0);
    NSLog(@"[sys][Unity] Init — ready=%d codmBase=0x%lx",
          s_ready, (unsigned long)KovaGM::CodmBase());
    if (!s_ready) s_initCalled = false;
    return s_ready;
}

bool Ready() { return s_ready && KovaGM::CodmBase() != 0; }

void* FindClass(const char*, const char*, const char*) { return nullptr; }
int32_t FieldOffset(void*, const char*) { return -1; }

static inline void* Fn(uintptr_t rva) {
    uintptr_t b = KovaGM::CodmBase();
    return (b && rva) ? (void*)(b + rva) : nullptr;
}

// Safe field read. All pointer derefs are naked — the Mach exception handler
// will swallow any SIGBUS from bad ptrs that happens INSIDE our dylib; game
// pointers that arrive stale here still crash in codm (handler can't cover).
// To minimize that risk we null-check every step.
template <typename T>
static inline T ReadField(void* obj, uintptr_t off, T fallback = T{}) {
    if (!obj) return fallback;
    return *(T*)((uintptr_t)obj + off);
}

// -------- Camera --------
Vector3 WorldToScreen(Vector3 world) {
    Vector3 sentinel{0, 0, -1};
    void* pMain = Fn(Offsets::table.Camera_get_main);
    void* pW2S  = Fn(Offsets::table.Camera_WorldToScreenPoint);
    if (!pMain || !pW2S) return sentinel;

    typedef void* (*GetMainFn)();
    void* cam = ((GetMainFn)pMain)();
    if (!cam) return sentinel;

    typedef Vector3 (*W2SFn)(void*, Vector3);
    return ((W2SFn)pW2S)(cam, world);
}

// -------- Local pawn --------
void* LocalPlayer() {
    void* fn = Fn(Offsets::table.GamePlay_get_LocalPawn);
    if (!fn) return nullptr;
    typedef void* (*StaticFn)();
    return ((StaticFn)fn)();
}

int32_t LocalTeam() { return PlayerTeam(LocalPlayer()); }

// -------- Pawn accessors --------
Vector3 PlayerPosition(void* player) {
    // Use Transform → position (more reliable than m_HeadBone offset)
    if (!player) return {0, 0, 0};
    void* pGetT = Fn(Offsets::table.Component_get_transform);
    void* pGetP = Fn(Offsets::table.Transform_get_position);
    if (!pGetT || !pGetP) return {0, 0, 0};
    typedef void* (*GetTFn)(void*);
    typedef Vector3 (*GetPFn)(void*);
    void* t = ((GetTFn)pGetT)(player);
    if (!t) return {0, 0, 0};
    return ((GetPFn)pGetP)(t);
}

Vector3 PlayerHeadPosition(void* player) {
    if (!player) return {0, 0, 0};
    void* fn = Fn(Offsets::table.Pawn_get_HeadPosition);
    if (!fn) return PlayerPosition(player);
    typedef Vector3 (*Fn3)(void*);
    return ((Fn3)fn)(player);
}

float PlayerHealth(void* player) {
    // Field read path: Pawn → AttackableInfo → m_Health
    if (!player) return 0.f;
    void* info = ReadField<void*>(player, Offsets::table.AT_m_AttackableInfo);
    if (!info) return 0.f;
    return ReadField<float>(info, Offsets::table.ATInfo_m_Health);
}

int32_t PlayerTeam(void* player) {
    if (!player) return -1;
    void* fn = Fn(Offsets::table.Pawn_get_TeamId);
    if (!fn) return -1;
    typedef uint32_t (*GetFn)(void*);
    return (int32_t)((GetFn)fn)(player);
}

bool PlayerIsDead(void* player) {
    if (!player) return true;
    // Pawn.m_IsAlive is a BOOL field at 0x550
    return !ReadField<bool>(player, Offsets::table.Pawn_m_IsAlive);
}

bool PlayerIsBot(void* player) {
    if (!player) return false;
    return ReadField<bool>(player, Offsets::table.Pawn_m_IsBot);
}

bool PlayerIsLocal(void* player) {
    void* lp = LocalPlayer();
    return lp && lp == player;
}

NSString* PlayerName(void* /*player*/) { return @"?"; }

// -------- Enumerate enemy pawns --------
int EnumerateOtherPlayers(void** outPlayers, int capacity) {
    if (!outPlayers || capacity <= 0) return 0;

    // Get MatchGame (static)
    void* pMG = Fn(Offsets::table.GamePlay_get_MatchGame);
    if (!pMG) return 0;
    typedef void* (*StaticFn)();
    void* game = ((StaticFn)pMG)();
    if (!game) return 0;

    // EnemyPawns field (ptr to List<Pawn*>) at offset 0x178
    void* list = ReadField<void*>(game, Offsets::table.BaseGame_EnemyPawns);
    if (!list) return 0;

    // List<T>: _items at +0x10, _size at +0x18
    void* items = ReadField<void*>(list, Offsets::table.List_items_offset);
    int32_t size = ReadField<int32_t>(list, Offsets::table.List_size_offset);
    if (!items || size <= 0 || size > 256) return 0;

    // IL2CppArray<T>: vector starts at +0x20 after the array header
    void** array = (void**)((uintptr_t)items + Offsets::table.Array_data_offset);

    int n = 0;
    for (int i = 0; i < size && n < capacity; i++) {
        void* p = array[i];
        if (p) outPlayers[n++] = p;
    }
    return n;
}

} // namespace Unity
