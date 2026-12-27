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

// ---- Stage A: hardcoded fallback (user fills in from IDA + Il2CppDumper) ----
static void ResolveHardcoded() {
    // Example once you dump from IDA + Il2CppDumper:
    //
    //   table.il2cpp_init                       = 0x01A00000;
    //   table.il2cpp_class_from_name            = 0x01A04000;
    //   table.il2cpp_class_get_field_from_name  = 0x01A08000;
    //
    //   table.Camera_main                       = 0x01B00000;
    //   table.Camera_WorldToScreenPoint         = 0x01B00400;
    //   table.Camera_fieldOfView                = 0x01B00800;
    //
    //   table.PlayerManager_instance            = 0x08A00000;  // __data
    //   table.PlayerManager_playerList          = 0x18;
    //   table.PlayerManager_localPlayer         = 0x20;
    //
    //   table.PlayerCharacter_position          = 0x60;
    //   table.PlayerCharacter_health            = 0x74;
    //   table.PlayerCharacter_team              = 0x80;
    //   table.PlayerCharacter_isLocal           = 0x8C;
    //   table.PlayerCharacter_isDead            = 0x8D;
    //   table.PlayerCharacter_bones             = 0xA0;
    //   table.PlayerCharacter_weapon            = 0xB8;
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
        && table.PlayerCharacter_position
        && table.PlayerCharacter_isDead
        && table.PlayerManager_instance
        && table.PlayerManager_playerList;
}

bool AimReady() {
    return EspReady()
        && table.PlayerCharacter_bones
        && table.AimAssist_setAimTarget;
}

} // namespace Offsets
