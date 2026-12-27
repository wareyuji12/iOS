// ============================================================================
// KovaHax CODM iOS — Phase 0 entry + load proof
// Built for ESign IPA injection (not MobileSubstrate jailbreak).
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <dlfcn.h>
#import <string.h>
#import "KittyMemory/KittyMemory.h"
#import "KittyMemory/MemoryPatch.h"
#import "Bypass.h"
#import "UI/KovaOverlay.h"

// Phase gating flags
#ifndef KOVA_SAFE_MODE
#define KOVA_SAFE_MODE 1               // 1 = skip anogs patches
#endif

static dispatch_once_t sPatchOnce;
static dispatch_once_t sLoadLogOnce;
extern "C" {
    bool gKovaAnogsMapped = false;
    int  gKovaPatchesApplied = 0;
    int  gKovaHooksInstalled = 0;
    bool gKovaBypassActive = false;
}

// Phase 0.3: Load proof — fires once, as early as possible.
static void KovaLoadProof(void) {
    dispatch_once(&sLoadLogOnce, ^{
        NSBundle *b = [NSBundle mainBundle];
        NSString *bid = b.bundleIdentifier ?: @"(unknown)";
        NSString *bv  = [b objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"(unknown)";
        NSString *bb  = [b objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"(unknown)";
        NSLog(@"[KovaHax] =========================================");
        NSLog(@"[KovaHax] dylib loaded");
        NSLog(@"[KovaHax] bundle   = %@", bid);
        NSLog(@"[KovaHax] version  = %@ (%@)", bv, bb);
        NSLog(@"[KovaHax] SAFE_MODE= %d", KOVA_SAFE_MODE);
        NSLog(@"[KovaHax] =========================================");
    });
}

static void KovaApplyPatches(void) {
#if KOVA_SAFE_MODE
    dispatch_once(&sPatchOnce, ^{
        NSLog(@"[KovaHax][AC] SAFE_MODE=1 — all anogs patches skipped");
        gKovaAnogsMapped = false;
        gKovaPatchesApplied = 0;
    });
#else
    dispatch_once(&sPatchOnce, ^{
        void *h = dlopen("@executable_path/Frameworks/anogs.framework/anogs",
                         RTLD_NOW | RTLD_NOLOAD);
        if (!h) {
            NSLog(@"[KovaHax][AC] anogs not yet mapped — will retry");
            sPatchOnce = 0;
            return;
        }
        gKovaAnogsMapped = true;
        NSLog(@"[KovaHax][AC] anogs mapped at %p — applying patches...", h);
        @try {
            InitializeProtection();
            NSLog(@"[KovaHax][AC] patches applied: %d", gKovaPatchesApplied);
        } @catch (NSException *e) {
            NSLog(@"[KovaHax][AC] patch exception: %@", e);
        }
    });
#endif
}

static void KovaBringUpUI(const char* src) {
    if (![UIApplication sharedApplication]) {
        NSLog(@"[KovaHax][UI] UIApplication not ready (%s), retry later", src);
        return;
    }
    BOOL allowNoScene = (src && strcmp(src, "t+5.0s") == 0);
    [[KovaOverlay shared] bootAllowingNoScene:allowNoScene];
}

static void KovaTick(const char* src) {
    NSLog(@"[KovaHax][tick] source=%s", src);
    KovaApplyPatches();
    KovaBringUpUI(src);
}

__attribute__((constructor))
static void KovaInit(void) {
    @autoreleasepool {
        KovaLoadProof();
        NSLog(@"[KovaHax] scheduling init ticks (0.5s, 2.0s, 5.0s, notifications)");

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+0.5s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+2.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+5.0s"); });

        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; KovaTick("DidFinishLaunching"); }];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { (void)n; KovaTick("DidBecomeActive"); }];
        if (@available(iOS 13.0, *)) {
            [[NSNotificationCenter defaultCenter]
                addObserverForName:UISceneDidActivateNotification
                            object:nil queue:nil
                        usingBlock:^(NSNotification *n) { (void)n; KovaTick("SceneDidActivate"); }];
        }
    }
}
