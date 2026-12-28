#pragma once
// ============================================================================
// Offsets — CODM iOS 1.6.59 Garena (com.garena.game.codm, build 6009)
// Layout confirmed against Astr Android source (same IL2CPP struct layout).
// RVAs are iOS-specific (codm statically-linked Unity, unlike Android).
// ============================================================================
#include <cstdint>

namespace Offsets {

static constexpr const char* kCodmVersion    = "1.6.59";
static constexpr const char* kCodmBuild      = "6009";
static constexpr const char* kCodmImageLeaf  = "codm";
static constexpr const char* kAnogsImageLeaf = "anogs";

struct OffsetTable {
    // --- METHOD RVAs (call as function pointers) ---
    // UnityEngine.Camera
    uintptr_t Camera_get_main                = 0;   // () -> Camera*
    uintptr_t Camera_WorldToScreenPoint      = 0;   // (Camera*, Vector3) -> Vector3
    // UnityEngine.Component / Transform
    uintptr_t Component_get_transform        = 0;   // (Component*) -> Transform*
    uintptr_t Transform_get_position         = 0;   // (Transform*) -> Vector3
    // GameBase.Pawn virtual getters
    uintptr_t Pawn_get_HeadPosition          = 0;   // (Pawn*) -> Vector3
    uintptr_t Pawn_get_LastPawnPos           = 0;   // (Pawn*) -> Vector3  (feet)
    uintptr_t Pawn_get_TeamId                = 0;   // (Pawn*) -> uint
    uintptr_t Pawn_get_PlayerName            = 0;   // (Pawn*) -> String*
    // AttackableTarget virtual
    uintptr_t AT_get_Health                  = 0;   // (AT*) -> float (legacy — prefer field read)
    uintptr_t AT_get_IsAlive                 = 0;   // (AT*) -> bool
    // GameEngine.GamePlay (static)
    uintptr_t GamePlay_get_MatchGame         = 0;   // () -> MatchGame*
    uintptr_t GamePlay_get_LocalPawn         = 0;   // () -> Pawn*

    // --- FIELD offsets (direct instance reads — same on iOS + Android) ---
    uintptr_t Pawn_m_PlayerInfo              = 0x5C8;   // ptr to PlayerInfo
    uintptr_t Pawn_m_IsBot                   = 0x5C1;   // bool
    uintptr_t Pawn_m_IsAlive                 = 0x550;   // bool
    uintptr_t Pawn_m_IsFadeOut               = 0x5C0;   // bool
    uintptr_t Pawn_m_Mesh                    = 0x630;   // ptr
    uintptr_t Pawn_m_HeadBone                = 0x310;   // ptr Transform
    uintptr_t PlayerInfo_m_NickName          = 0x170;   // ptr String
    uintptr_t PlayerInfo_m_VestValue         = 0x608;   // int armor
    uintptr_t PlayerInfo_m_VestMaxValue      = 0x60C;   // int
    uintptr_t AT_m_AttackableInfo            = 0x78;    // ptr to AttackableTargetInfo
    uintptr_t ATInfo_m_Health                = 0x34;    // float WITHIN AttackableTargetInfo
    uintptr_t ATInfo_m_MaxHealth             = 0x38;    // float WITHIN AttackableTargetInfo
    uintptr_t BaseGame_EnemyPawns            = 0x178;   // ptr to List<Pawn*> WITHIN MatchGame

    // --- IL2CPP List<T> layout (standard, version-independent on IL2CPP) ---
    uintptr_t List_items_offset              = 0x10;    // ptr to Il2CppArray
    uintptr_t List_size_offset               = 0x18;    // int32 count
    uintptr_t Array_data_offset              = 0x20;    // T[] vector starts here

    // --- Aim (RVA not dumped yet — leave 0 so Aimbot.mm compiles) ---
    uintptr_t AimAssist_setAimTarget         = 0;
};

extern OffsetTable table;

bool EspReady();
bool AimReady();
void Resolve();
int  ApplyRemoteJSON(const char* json, int length);

} // namespace Offsets
