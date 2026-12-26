// KovaHax CODM iOS tweak — anogs.framework patcher + UI overlay
// Patches anogs when it maps, then raises the floating KovaHax menu.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "KittyMemory/KittyMemory.h"
#import "KittyMemory/MemoryPatch.h"
#import "Bypass.h"
#import "UI/KovaOverlay.h"

static BOOL kova_patched = NO;
static BOOL kova_ui_up = NO;

static void KovaApplyPatches(void) {
    if (kova_patched) return;
    void *h = dlopen("@executable_path/Frameworks/anogs.framework/anogs", RTLD_NOW | RTLD_NOLOAD);
    if (!h) return;
    InitializeProtection();
    kova_patched = YES;
    NSLog(@"[KovaHax] anogs patches applied");
}

static void KovaBringUpUI(void) {
    if (kova_ui_up) return;
    if (![UIApplication sharedApplication]) return;
    [[KovaOverlay shared] attachToKeyWindow];
    kova_ui_up = YES;
    NSLog(@"[KovaHax] UI overlay attached. Three-finger tap to toggle.");
}

%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            KovaApplyPatches();
            KovaBringUpUI();
        });

        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *n) {
                        KovaApplyPatches();
                        KovaBringUpUI();
                    }];
    }
}
