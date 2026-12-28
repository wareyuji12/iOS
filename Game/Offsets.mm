#include "Offsets.h"
#include "KovaGameMemory.h"
#import <Foundation/Foundation.h>
#include <atomic>

namespace Offsets {

OffsetTable table = {};
static std::atomic<bool> s_resolved{false};

static void ResolveHardcoded() {
    // RVAs from Il2CppDumper against CODM iOS 1.6.59 Garena build 6009.
    // Add codm_base (0x100000000 on current link) at call time to get runtime addr.
    table.Camera_get_main             = 0x92D4858;
    table.Camera_WorldToScreenPoint   = 0x92D42F8;
    table.Component_get_transform     = 0x92DA900;
    table.Transform_get_position      = 0x9334B50;

    table.Pawn_get_HeadPosition       = 0x1A5B3C0;
    table.Pawn_get_LastPawnPos        = 0x1A5BA48;
    table.Pawn_get_TeamId             = 0x1A5B6B4;
    table.Pawn_get_PlayerName         = 0x1A5B8E0;

    table.AT_get_Health               = 0x242008C;
    table.AT_get_IsAlive              = 0x242087C;

    table.GamePlay_get_MatchGame      = 0x262A2BC;
    table.GamePlay_get_LocalPawn      = 0x262B3B0;

    // Field offsets already default-initialized in Offsets.h — same on iOS.
}

void Resolve() {
    if (s_resolved.load()) return;
    KovaGM::Init();
    ResolveHardcoded();
    s_resolved.store(true);
    NSLog(@"[sys][OFF] resolved — Camera=0x%lx LocalPawn=0x%lx MatchGame=0x%lx",
          (unsigned long)table.Camera_get_main,
          (unsigned long)table.GamePlay_get_LocalPawn,
          (unsigned long)table.GamePlay_get_MatchGame);
}

bool EspReady() {
    return table.Camera_get_main
        && table.Camera_WorldToScreenPoint
        && table.GamePlay_get_LocalPawn
        && table.GamePlay_get_MatchGame
        && KovaGM::CodmBase() != 0;
}

bool AimReady() { return EspReady() && table.Pawn_get_HeadPosition; }

int ApplyRemoteJSON(const char*, int) { return 0; }

} // namespace Offsets
