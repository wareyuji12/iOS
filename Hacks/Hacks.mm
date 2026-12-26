#include "Hacks.h"
#import <Foundation/Foundation.h>

namespace Hacks {
    State state = {};

    void Init() {
        NSLog(@"[KovaHax] Hacks::Init — ready for codm offsets");
    }

    void Tick() {
        // When codm offsets are known, write memory patches here based on state.
        // e.g., if (state.speedhack) { apply_speed_patch(); }
        // For now this is a no-op so the menu is fully functional
        // without doing anything game-side.
    }
}
