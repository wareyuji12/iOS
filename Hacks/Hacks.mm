#include "Hacks.h"
#include "../Game/Unity.h"
#import <Foundation/Foundation.h>

namespace Hacks {
    State state = {};

    void Init() {
        NSLog(@"[sys] Hacks::Init — ready for codm offsets");
    }

    void Tick() {
        static bool timeWasOn = false;
        if (state.timeSpeedEnabled) {
            Unity::SetTimeScale(state.timeSpeed);
            timeWasOn = true;
        } else if (timeWasOn) {
            Unity::SetTimeScale(1.0f);  // restore on toggle-off
            timeWasOn = false;
        }
    }
}
