#pragma once
#include <cstdint>

namespace Offsets {

static constexpr const char* kCodmVersion    = "1.6.59";
static constexpr const char* kCodmBuild      = "6009";
static constexpr const char* kCodmImageLeaf  = "codm";
static constexpr const char* kAnogsImageLeaf = "anogs";

struct OffsetTable {
    uintptr_t Camera_get_main                = 0x92D4858;
    uintptr_t Camera_WorldToScreenPoint      = 0x92D42F8;
    uintptr_t Camera_INTERNAL_W2S            = 0x92D42B0;
    uintptr_t Camera_get_pixelWidth          = 0x92D3450;
    uintptr_t Camera_get_pixelHeight         = 0x92D3478;
    uintptr_t Camera_INTERNAL_get_V          = 0x92D3580;
    uintptr_t Camera_INTERNAL_get_P          = 0x92D36B8;

    uintptr_t Component_get_transform        = 0x92DA900;
    uintptr_t Transform_get_position         = 0x9334B50;
    uintptr_t Transform_INTERNAL_get_pos     = 0x935C9BC;
    uintptr_t Transform_get_childCount       = 0x9335090;
    uintptr_t Transform_GetChild             = 0x9335060;
    uintptr_t Object_get_name                = 0x9303710;
    uintptr_t Animator_GetBoneInternal       = 0x92C6D78;
    uintptr_t Time_set_timeScale             = 0x935BA44;
    uintptr_t Physics_Raycast                = 0x93222F0;  // (origin, direction, maxDistance)

    uintptr_t GamePlay_get_Game              = 0x262A1E8;
    uintptr_t GamePlay_get_MatchGame         = 0x262A2BC;
    uintptr_t GamePlay_get_LocalPawn         = 0x262B3B0;

    uintptr_t Pawn_get_HeadPosition          = 0x1A5B3C0;
    uintptr_t Pawn_get_LastPawnPos           = 0x1A5BA48;
    uintptr_t Pawn_get_TeamId                = 0x1A5B6B4;
    uintptr_t Pawn_get_PlayerName            = 0x1A5B8E0;
    uintptr_t Pawn_get_IsBot                 = 0x1A5B974;
    uintptr_t Pawn_SetAimRotation            = 0x1A6C714;  // virtual, slot 294 — our aimbot entry point
    uintptr_t Pawn_get_CurrentWeapon         = 0x1A2C658;  // Pawn.get_CurrentWeapon → Weapon*
    uintptr_t Weapon_get_CurrentFireComponent = 0x2060550; // Weapon.get_CurrentFireComponent → WeaponFireComponent*

    uintptr_t AT_get_IsAlive                 = 0x242087C;
    uintptr_t ATI_get_Health                 = 0x24246BC;

    uintptr_t BaseGame_m_MatchInProgress     = 0x94;
    uintptr_t BaseGame_IsInShutDown          = 0x144;
    uintptr_t BaseGame_EnemyPawns            = 0x178;
    uintptr_t BaseGame_AllPawns              = 0x160;
    uintptr_t BaseGame_TeamPawns             = 0x170;

    uintptr_t AT_m_AttackableInfo            = 0x78;
    uintptr_t AT_m_AvatarColliderList        = 0xA8;
    uintptr_t ATI_m_Health                   = 0x34;
    uintptr_t ATI_m_MaxHealth                = 0x38;
    uintptr_t ATI_m_Camp                     = 0x58;

    uintptr_t Pawn_m_HeadBone                = 0x310;
    uintptr_t Pawn_m_AnimationComponent      = 0x540;
    uintptr_t Pawn_m_IsAlive                 = 0x550;
    uintptr_t Pawn_m_IsBot                   = 0x5C1;
    uintptr_t Pawn_m_PlayerInfo              = 0x5C8;
    uintptr_t Pawn_m_LastPawnPos             = 0x5D0;
    uintptr_t Pawn_m_HeadTransform           = 0x608;
    uintptr_t Pawn_m_Mesh                    = 0x630;
    uintptr_t Pawn_m_ModelRoot               = 0x638;

    uintptr_t AC_m_PlayableAnimator          = 0x20;
    uintptr_t PI_m_TeamID                    = 0x120;
    uintptr_t PI_m_NickName                  = 0x170;

    uintptr_t List_items_offset              = 0x10;
    uintptr_t List_size_offset               = 0x18;
    uintptr_t Array_data_offset              = 0x20;

    uintptr_t AimAssist_setAimTarget         = 0;
};

extern OffsetTable table;

bool EspReady();
bool AimReady();
void Resolve();
int  ApplyRemoteJSON(const char* json, int length);

}
