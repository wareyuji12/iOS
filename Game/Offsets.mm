#include "Offsets.h"
#include "KovaGameMemory.h"
#include "Unity.h"
#import <Foundation/Foundation.h>
#include <atomic>

namespace Offsets {

OffsetTable table = {};
static std::atomic<bool> s_resolved{false};

static void ResolveHardcoded() {

    table.Camera_get_main             = 0x92D4858;
    table.Camera_WorldToScreenPoint   = 0x92D42F8;
    table.Camera_INTERNAL_W2S         = 0x92D42B0;
    table.Camera_get_pixelWidth       = 0x92D3450;
    table.Camera_get_pixelHeight      = 0x92D3478;
    table.Camera_INTERNAL_get_V       = 0x92D3580;
    table.Camera_INTERNAL_get_P       = 0x92D36B8;

    table.Component_get_transform     = 0x92DA900;
    table.Transform_get_position      = 0x9334B50;
    table.Transform_INTERNAL_get_pos  = 0x935C9BC;
    table.Transform_get_childCount    = 0x9335090;
    table.Transform_GetChild          = 0x9335060;
    table.Object_get_name             = 0x9303710;
    table.Animator_GetBoneInternal    = 0x92C6D78;
    table.Time_set_timeScale          = 0x935BA44;
    table.Physics_Raycast             = 0x93222F0;

    table.GamePlay_get_Game           = 0x262A1E8;
    table.GamePlay_get_MatchGame      = 0x262A2BC;
    table.GamePlay_get_LocalPawn      = 0x262B3B0;

    table.Pawn_get_HeadPosition       = 0x1A5B3C0;
    table.Pawn_get_LastPawnPos        = 0x1A5BA48;
    table.Pawn_get_TeamId             = 0x1A5B6B4;
    table.Pawn_get_PlayerName         = 0x1A5B8E0;
    table.Pawn_get_IsBot              = 0x1A5B974;
    table.Pawn_SetAimRotation         = 0x1A6C714;
    table.Pawn_get_CurrentWeapon      = 0x1A2C658;
    table.Weapon_get_CurrentFireComponent = 0x2060550;

    table.AT_get_IsAlive              = 0x242087C;
    table.ATI_get_Health              = 0x24246BC;

    table.BaseGame_m_MatchInProgress  = 0x94;
    table.BaseGame_IsInShutDown       = 0x144;
    table.BaseGame_EnemyPawns         = 0x178;
    table.BaseGame_AllPawns           = 0x160;
    table.BaseGame_TeamPawns          = 0x170;

    table.AT_m_AttackableInfo         = 0x78;
    table.AT_m_AvatarColliderList     = 0xA8;
    table.ATI_m_Health                = 0x34;
    table.ATI_m_MaxHealth             = 0x38;
    table.ATI_m_Camp                  = 0x58;

    table.Pawn_m_HeadBone             = 0x310;
    table.Pawn_m_AnimationComponent   = 0x540;
    table.Pawn_m_IsAlive              = 0x550;
    table.Pawn_m_IsBot                = 0x5C1;
    table.Pawn_m_PlayerInfo           = 0x5C8;
    table.Pawn_m_LastPawnPos          = 0x5D0;
    table.Pawn_m_HeadTransform        = 0x608;
    table.Pawn_m_Mesh                 = 0x630;
    table.Pawn_m_ModelRoot            = 0x638;

    table.AC_m_PlayableAnimator       = 0x20;
    table.PI_m_TeamID                 = 0x120;
    table.PI_m_NickName               = 0x170;
}

void Resolve() {
    if (!s_resolved.load()) {
        KovaGM::Init();
        ResolveHardcoded();
        s_resolved.store(true);
        NSLog(@"[sys][OFF] resolved — codmBase=0x%lx Camera=0x%lx MatchGame=0x%lx LocalPawn=0x%lx",
              (unsigned long)KovaGM::CodmBase(),
              (unsigned long)table.Camera_get_main,
              (unsigned long)table.GamePlay_get_MatchGame,
              (unsigned long)table.GamePlay_get_LocalPawn);
    }
    Unity::Init();
}

bool EspReady() {
    return table.Camera_get_main
        && table.Camera_WorldToScreenPoint
        && table.GamePlay_get_LocalPawn
        && table.GamePlay_get_MatchGame
        && KovaGM::CodmBase() != 0;
}

bool AimReady() {
    return EspReady()
        && table.Pawn_get_HeadPosition
        && table.Pawn_SetAimRotation;
}

int ApplyRemoteJSON(const char*, int) { return 0; }

}
