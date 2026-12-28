#pragma once
// ============================================================================
// Offsets — CODM iOS 1.6.59 Garena (com.garena.game.codm, build 6009)
//
// Layout:
//   codm base = _dyld_get_image_header for leaf "codm"
//   runtime address = codm_base + static_offset
//
// Resolution pipeline (all executed by Offsets::Resolve()):
//   Stage A — hardcoded fallback (what IDA says — user drops values in .mm)
//   Stage B — runtime ARM64 byte-signature scan (self-heal across minor builds)
//   Stage C — remote JSON (future, after login handshake)
//
// Fields are zero by default. 0 = unresolved → feature self-disables cleanly.
// ============================================================================
#include <cstdint>

namespace Offsets {

static constexpr const char* kCodmVersion    = "1.6.59";
static constexpr const char* kCodmBuild      = "6009";
static constexpr const char* kCodmImageLeaf  = "codm";
static constexpr const char* kAnogsImageLeaf = "anogs";

// IL2CPP symbol names used for dlsym lookup (if codm exports them).
static constexpr const char* kSymIl2CppDomainGet               = "il2cpp_domain_get";
static constexpr const char* kSymIl2CppDomainGetAssemblies     = "il2cpp_domain_get_assemblies";
static constexpr const char* kSymIl2CppAssemblyGetImage        = "il2cpp_assembly_get_image";
static constexpr const char* kSymIl2CppImageGetName            = "il2cpp_image_get_name";
static constexpr const char* kSymIl2CppClassFromName           = "il2cpp_class_from_name";
static constexpr const char* kSymIl2CppClassGetMethods         = "il2cpp_class_get_methods";
static constexpr const char* kSymIl2CppClassGetFieldFromName   = "il2cpp_class_get_field_from_name";
static constexpr const char* kSymIl2CppFieldGetOffset          = "il2cpp_field_get_offset";
static constexpr const char* kSymIl2CppObjectNew               = "il2cpp_object_new";
static constexpr const char* kSymIl2CppRuntimeInvoke           = "il2cpp_runtime_invoke";
static constexpr const char* kSymIl2CppThreadAttach            = "il2cpp_thread_attach";
static constexpr const char* kSymIl2CppThreadDetach            = "il2cpp_thread_detach";
static constexpr const char* kSymIl2CppResolvedMethod          = "il2cpp_resolved_method";
static constexpr const char* kSymIl2CppResolveIcall            = "il2cpp_resolve_icall";

// CODM uses virtual getters for everything — not raw field offsets.
// So we store RVAs of the methods and call them as function pointers.
struct OffsetTable {
    // --- Camera (UnityEngine.Camera, methods — call as function pointers) ---
    uintptr_t Camera_main                    = 0;   // static: () -> Camera*
    uintptr_t Camera_WorldToScreenPoint      = 0;   // instance: (Camera*, Vector3) -> Vector3
    uintptr_t Camera_fieldOfView             = 0;
    uintptr_t Input_GetMousePosition         = 0;

    // --- Pawn / AttackableTarget (virtual getters) ---
    uintptr_t Pawn_getHealth                 = 0;   // instance: (Pawn*) -> float
    uintptr_t Pawn_getCamp                   = 0;   // instance: (Pawn*) -> int (team)
    uintptr_t Pawn_getIsAlive                = 0;   // instance: (Pawn*) -> bool
    uintptr_t Pawn_isDead                    = 0;   // instance: (Pawn*) -> bool
    uintptr_t Pawn_getTargetCenterPos        = 0;   // instance: (Pawn*) -> Vector3
    uintptr_t Pawn_getTargetTopPos           = 0;   // instance: (Pawn*) -> Vector3 (head)

    // --- Pawn list / local (filled when we find the right global) ---
    uintptr_t Pawn_getLocalPawn              = 0;   // static: () -> Pawn*
    uintptr_t PawnManager_getAllPawns        = 0;   // iterator source
    uintptr_t PawnManager_instance_ptr       = 0;   // __data offset to singleton

    // --- Weapon / Aim ---
    uintptr_t WeaponFire_component           = 0;
    uintptr_t Weapon_spread                  = 0;
    uintptr_t Weapon_recoil                  = 0;
    uintptr_t AimAssist_setAimTarget         = 0;
    uintptr_t AimAssist_instance             = 0;

    // --- Legacy raw-field names kept for existing Unity.mm until it's rewritten
    uintptr_t il2cpp_init                         = 0;
    uintptr_t il2cpp_resolve_icall                = 0;
    uintptr_t il2cpp_class_from_name              = 0;
    uintptr_t il2cpp_class_get_field_from_name    = 0;
    uintptr_t il2cpp_domain_get_assemblies        = 0;
    uintptr_t il2cpp_assembly_get_image           = 0;
    uintptr_t PlayerCharacter_class          = 0;
    uintptr_t PlayerCharacter_position       = 0;
    uintptr_t PlayerCharacter_health         = 0;
    uintptr_t PlayerCharacter_team           = 0;
    uintptr_t PlayerCharacter_name           = 0;
    uintptr_t PlayerCharacter_bones          = 0;
    uintptr_t PlayerCharacter_isLocal        = 0;
    uintptr_t PlayerCharacter_isDead         = 0;
    uintptr_t PlayerCharacter_weapon         = 0;
    uintptr_t PlayerManager_instance         = 0;
    uintptr_t PlayerManager_playerList       = 0;
    uintptr_t PlayerManager_localPlayer      = 0;
};

extern OffsetTable table;

// Feature gates — safe to call anytime.
bool EspReady();
bool AimReady();

// Resolution pipeline (idempotent — safe to call every tick).
void Resolve();

// Apply offsets from a JSON blob fetched from the backend. Returns # of keys
// consumed. Accepts hex ("0x1234") or decimal values.
int ApplyRemoteJSON(const char* json, int length);

} // namespace Offsets
