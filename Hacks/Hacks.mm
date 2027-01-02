#include "Hacks.h"
#include "../Game/Unity.h"
#import <Foundation/Foundation.h>

namespace Hacks {
    State state = {};

    void Init() {
        NSLog(@"[sys] Hacks::Init — ready for codm offsets");
    }

    void Tick() {
        if (state.timeSpeedEnabled) {
            Unity::SetTimeScale(state.timeSpeed);
        } else {
            static bool wasOn = false;
            if (wasOn) { Unity::SetTimeScale(1.0f); wasOn = false; }
            wasOn = state.timeSpeedEnabled;
        }
    }
}
