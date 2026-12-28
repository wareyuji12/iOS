#pragma once
#include <cstdint>

namespace Offsets {

static constexpr const char* kCodmVersion    = "1.6.59";
static constexpr const char* kCodmBuild      = "6009";
static constexpr const char* kCodmImageLeaf  = "codm";
static constexpr const char* kAnogsImageLeaf = "anogs";

struct OffsetTable {
    uintptr_t Camera_get_main                = 0;
    uintptr_t Camera_WorldToScreenPoint      = 0;
    uintptr_t Camera_INTERNAL_W2S            = 0;

    uintptr_t Component_get_transform        = 0;
    uintptr_t Transform_get_position         = 0;

    uintptr_t GamePlay_get_Game              = 0;
    uintptr_t GamePlay_get_MatchGame         = 0;
    uintptr_t GamePlay_get_LocalPawn         = 0;

    uintptr_t Pawn_get_HeadPosition          = 0;
    uintptr_t Pawn_get_LastPawnPos           = 0;
    uintptr_t Pawn_get_TeamId                = 0;
    uintptr_t Pawn_get_PlayerName            = 0;
    uintptr_t Pawn_get_IsBot                 = 0;

    uintptr_t AT_get_IsAlive                 = 0;
    uintptr_t ATI_get_Health                 = 0;

    uintptr_t BaseGame_EnemyPawns            = 0x178;
    uintptr_t BaseGame_AllPawns              = 0x160;
    uintptr_t BaseGame_TeamPawns             = 0x170;

    uintptr_t AT_m_AttackableInfo            = 0x18;
    uintptr_t ATI_m_Health                   = 0x34;
    uintptr_t ATI_m_MaxHealth                = 0x38;

    uintptr_t Pawn_m_IsAlive                 = 0x550;
    uintptr_t Pawn_m_IsBot                   = 0x5C1;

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
