#pragma once
// ============================================================================
// Phase 5 — KovaHax Offset Table
// Target: CODM iOS v1.6.59 (Garena com.garena.game.codm, build 6009)
// Binary: codm (Payload/codm.app/codm, arm64 slice)
// Resolution strategy:
//   codm base = _dyld_get_image_header for leaf-name "codm"
//   runtime address = base + static_offset
//
// Every field is stamped with its PURPOSE and HOW_VERIFIED:
//   V = verified against disassembly or runtime log
//   S = resolved by signature/byte scan
//   0 = UNRESOLVED (feature self-disables; menu shows warning)
//
// NEVER hand out a fake nonzero value. 0 = skip feature cleanly.
// ============================================================================
#include <cstdint>

namespace Offsets {

// ---- Codm version stamp -----------------------------------------------------
static constexpr const char* kCodmVersion = "1.6.59";
static constexpr const char* kCodmBuild   = "6009";

// ---- Binary / image resolution ---------------------------------------------
static constexpr const char* kCodmImageLeaf  = "codm";                // Mach-O leaf name
static constexpr const char* kAnogsImageLeaf = "anogs";               // framework leaf
static constexpr const char* kUnityImageLeaf = "UnityFramework";      // if Unity is a dylib; else same as codm

// ---- IL2CPP runtime exports (resolved via dlsym on the codm image) ---------
// If the symbol is present (il2cpp statically linked), these cover 99 % of cases.
static constexpr const char* kSymIl2CppDomainGet         = "il2cpp_domain_get";
static constexpr const char* kSymIl2CppDomainGetAssemblies = "il2cpp_domain_get_assemblies";
static constexpr const char* kSymIl2CppAssemblyGetImage  = "il2cpp_assembly_get_image";
static constexpr const char* kSymIl2CppImageGetName      = "il2cpp_image_get_name";
static constexpr const char* kSymIl2CppClassFromName     = "il2cpp_class_from_name";
static constexpr const char* kSymIl2CppClassGetMethods   = "il2cpp_class_get_methods";
static constexpr const char* kSymIl2CppClassGetFieldFromName = "il2cpp_class_get_field_from_name";
static constexpr const char* kSymIl2CppFieldGetOffset    = "il2cpp_field_get_offset";
static constexpr const char* kSymIl2CppObjectNew         = "il2cpp_object_new";
static constexpr const char* kSymIl2CppRuntimeInvoke     = "il2cpp_runtime_invoke";
static constexpr const char* kSymIl2CppThreadAttach      = "il2cpp_thread_attach";
static constexpr const char* kSymIl2CppThreadDetach      = "il2cpp_thread_detach";
static constexpr const char* kSymIl2CppResolvedMethod    = "il2cpp_resolved_method";
static constexpr const char* kSymIl2CppResolveIcall      = "il2cpp_resolve_icall";

// ---- Static-offset fallback table (filled in during offset campaign) -------
// These are RVAs into the codm Mach-O __TEXT when IL2CPP symbols are stripped.
// kSig_* are signature prefixes used for byte-scan resolution.
struct OffsetTable {
    uintptr_t il2cpp_init              = 0;           // 0 = unresolved
    const char* sig_il2cpp_init        = nullptr;

    // Unity engine
    uintptr_t Camera_main              = 0;
    uintptr_t Camera_WorldToScreenPoint = 0;
    uintptr_t Input_GetMousePosition   = 0;

    // Player / pawn
    uintptr_t PlayerCharacter_class    = 0;
    uintptr_t PlayerCharacter_position = 0;  // field offset within instance
    uintptr_t PlayerCharacter_health   = 0;
    uintptr_t PlayerCharacter_team     = 0;
    uintptr_t PlayerCharacter_name     = 0;
    uintptr_t PlayerCharacter_bones    = 0;
    uintptr_t PlayerCharacter_isLocal  = 0;
    uintptr_t PlayerCharacter_isDead   = 0;

    // Player list (global)
    uintptr_t PlayerManager_instance   = 0;  // static field holding the manager
    uintptr_t PlayerManager_playerList = 0;  // list offset within the manager

    // Weapon
    uintptr_t WeaponFire_component     = 0;
    uintptr_t Weapon_spread            = 0;
    uintptr_t Weapon_recoil            = 0;

    // Aim write (angle)
    uintptr_t AimAssist_setAimTarget   = 0;
};

inline OffsetTable table;

// ---- Convenience helper: is Offsets ready enough for a feature? ------------
inline bool EspReady() {
    return table.Camera_main && table.Camera_WorldToScreenPoint &&
           table.PlayerCharacter_position && table.PlayerCharacter_isDead &&
           table.PlayerManager_instance && table.PlayerManager_playerList;
}
inline bool AimReady() {
    return EspReady() && table.PlayerCharacter_bones && table.AimAssist_setAimTarget;
}

} // namespace Offsets
