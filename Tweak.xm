// KovaHax CODM iOS — anogs bypass + floating menu overlay
// Hook timeline:
//   dyld loads anogs.framework/anogs very early.
//   Our ctor runs at load time (before UIApplicationMain for MobileSubstrate tweaks).
//   We patch anogs on a delayed main-queue block so dlopen can resolve it.
//   We boot the UI once UIApplication is up.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "KittyMemory/KittyMemory.h"
#import "KittyMemory/MemoryPatch.h"
#import "Bypass.h"
#import "UI/KovaOverlay.h"

// DIAGNOSTIC MODE: 1 = skip all anogs patches (UI-only), 0 = full bypass
#ifndef KOVA_SAFE_MODE
#define KOVA_SAFE_MODE 1
#endif

static dispatch_once_t sPatchOnce;
static dispatch_once_t sUiOnce;

static void KovaApplyPatches(void) {
#if KOVA_SAFE_MODE
    dispatch_once(&sPatchOnce, ^{
        NSLog(@"[KovaHax] SAFE MODE: patches skipped (UI-only diagnostic build)");
    });
#else
    dispatch_once(&sPatchOnce, ^{
        void *h = dlopen("@executable_path/Frameworks/anogs.framework/anogs",
                         RTLD_NOW | RTLD_NOLOAD);
        if (!h) {
            NSLog(@"[KovaHax] anogs not mapped yet, will retry");
            sPatchOnce = 0;
            return;
        }
        NSLog(@"[KovaHax] anogs mapped at %p, applying 14 patches...", h);
        @try {
            InitializeProtection();
            NSLog(@"[KovaHax] Patches applied.");
        } @catch (NSException *e) {
            NSLog(@"[KovaHax] Patch exception: %@", e);
        }
    });
#endif
}

static void KovaBringUpUI(void) {
    dispatch_once(&sUiOnce, ^{
        if (![UIApplication sharedApplication]) {
            sUiOnce = 0;
            return;
        }
        [[KovaOverlay shared] boot];
    });
}

static void KovaTick(void) {
    KovaApplyPatches();
    KovaBringUpUI();
}

%ctor {
    @autoreleasepool {
        NSLog(@"[KovaHax] Tweak loaded. Scheduling init.");
        // First attempt after 0.5s — gives dyld a chance to finish mapping anogs.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick(); });
        // And again after 2s for late-mapped cases.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick(); });
        // On app-ready and on foreground.
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { KovaTick(); }];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { KovaTick(); }];
    }
}
