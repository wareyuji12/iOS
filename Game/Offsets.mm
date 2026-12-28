#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/getsect.h>
#include <string.h>
#include <atomic>

namespace Offsets {

OffsetTable table = {};
static std::atomic<bool> s_resolved{false};

// ---- Stage A: hardcoded fallback (from Il2CppDumper dump of CODM 1.6.59) ----
// RVAs = offset from codm image base (0x100000000). Methods — calling conv
// is standard IL2CPP C ABI: instance methods take this* as first arg, no
// hidden arg.
static void ResolveHardcoded() {
    // --- Camera (UnityEngine.Camera, GameBase is where CODM extends it) ---
    table.Camera_main                = 0x92D4858;  // static Camera.get_main()
    table.Camera_WorldToScreenPoint  = 0x92D42F8;  // instance (1-arg Vector3)

    // --- Pawn (via AttackableTarget virtual getters) ---
    table.Pawn_getHealth             = 0x242008C;
    table.Pawn_getCamp               = 0x2420834;  // team
    table.Pawn_getIsAlive            = 0x242087C;
    table.Pawn_isDead                = 0x2420884;  // bool IsDead()
    table.Pawn_getTargetCenterPos    = 0x2420A34;  // Vector3 body center
    table.Pawn_getTargetTopPos       = 0x2420AD0;  // Vector3 head

    // --- Local pawn (BRPlayerPawn static, mode-specific but works for MP too) ---
    table.Pawn_getLocalPawn          = 0x14830C4;

    // TODO once dumped: Pawn list enumeration (need PawnManager singleton)
    // table.PawnManager_instance_ptr = 0x...;
    // table.PawnManager_getAllPawns  = 0x...;
}

// ---- Stage B: runtime pattern scan ----
static bool PatternMatch(const uint8_t* mem, size_t memLen,
                          const uint8_t* pat, const char* mask,
                          uintptr_t* outFound) {
    size_t plen = strlen(mask);
    if (plen == 0 || memLen < plen) return false;
    for (size_t i = 0; i + plen <= memLen; i++) {
        bool ok = true;
        for (size_t j = 0; j < plen; j++) {
            if (mask[j] == 'x' && mem[i + j] != pat[j]) { ok = false; break; }
        }
        if (ok) { *outFound = i; return true; }
    }
    return false;
}

static void ResolvePatternScan() {
    uintptr_t codm = KovaGM::CodmBase();
    if (!codm) return;

    const struct mach_header_64* mh = (const struct mach_header_64*)codm;
    unsigned long textSize = 0;
    uint8_t* textPtr = getsectiondata(mh, "__TEXT", "__text", &textSize);
    if (!textPtr || textSize == 0) return;

    (void)textPtr; (void)textSize; (void)PatternMatch;
    // Example (fill once you have an IDA session on codm):
    //   const uint8_t pat[] = {0xF8, 0x5F, 0xBC, 0xA9, 0xF6, 0x57, 0x01, 0xA9};
    //   const char*   mask  = "xxxxxxxx";
    //   uintptr_t found = 0;
    //   if (PatternMatch(textPtr, textSize, pat, mask, &found)) {
    //       table.Camera_WorldToScreenPoint = found;
    //   }
}

// ---- Stage C: remote JSON ----
static bool ParseHexOrDec(const char* s, uintptr_t* out) {
    if (!s || !out) return false;
    while (*s == ' ' || *s == '\t' || *s == ':' || *s == '"') s++;
    uintptr_t v = 0;
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        s += 2;
        while (*s) {
            char c = *s;
            uintptr_t d;
            if (c >= '0' && c <= '9') d = c - '0';
            else if (c >= 'a' && c <= 'f') d = 10 + c - 'a';
            else if (c >= 'A' && c <= 'F') d = 10 + c - 'A';
            else break;
            v = (v << 4) | d;
            s++;
        }
    } else {
        while (*s >= '0' && *s <= '9') { v = v * 10 + (*s - '0'); s++; }
    }
    *out = v;
    return true;
}

static bool FindKey(const char* json, int len, const char* key, uintptr_t* out) {
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char* found = strstr(json, pat);
    if (!found || (found - json) >= len) return false;
    const char* colon = strchr(found, ':');
    if (!colon) return false;
    return ParseHexOrDec(colon + 1, out);
}

int ApplyRemoteJSON(const char* json, int length) {
    if (!json || length <= 0) return 0;
    int n = 0;
    #define KOVA_SET(key) if (FindKey(json, length, #key, &table.key)) n++;
    KOVA_SET(il2cpp_init)
    KOVA_SET(il2cpp_resolve_icall)
    KOVA_SET(il2cpp_class_from_name)
    KOVA_SET(il2cpp_class_get_field_from_name)
    KOVA_SET(Camera_main)
    KOVA_SET(Camera_WorldToScreenPoint)
    KOVA_SET(Camera_fieldOfView)
    KOVA_SET(PlayerManager_instance)
    KOVA_SET(PlayerManager_playerList)
    KOVA_SET(PlayerManager_localPlayer)
    KOVA_SET(PlayerCharacter_position)
    KOVA_SET(PlayerCharacter_health)
    KOVA_SET(PlayerCharacter_team)
    KOVA_SET(PlayerCharacter_isLocal)
    KOVA_SET(PlayerCharacter_isDead)
    KOVA_SET(PlayerCharacter_bones)
    KOVA_SET(PlayerCharacter_weapon)
    KOVA_SET(Weapon_spread)
    KOVA_SET(Weapon_recoil)
    KOVA_SET(WeaponFire_component)
    KOVA_SET(AimAssist_setAimTarget)
    KOVA_SET(AimAssist_instance)
    #undef KOVA_SET
    NSLog(@"[sys][OFF] applied %d keys from remote JSON", n);
    return n;
}

// ---- Public API ----
void Resolve() {
    if (s_resolved.load()) return;
    KovaGM::Init();
    ResolveHardcoded();
    ResolvePatternScan();
    s_resolved.store(true);
    NSLog(@"[sys][OFF] resolved — Camera=0x%lx PlayerMgr=0x%lx",
          (unsigned long)table.Camera_main,
          (unsigned long)table.PlayerManager_instance);
}

bool EspReady() {
    return table.Camera_main
        && table.Camera_WorldToScreenPoint
        && table.Pawn_getTargetCenterPos
        && table.Pawn_isDead
        && table.Pawn_getLocalPawn;
}

bool AimReady() {
    return EspReady() && table.Pawn_getTargetTopPos;
}

} // namespace Offsets
