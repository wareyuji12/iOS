// ============================================================================
// KovaHax CODM iOS — Phase 0 entry + load proof
// Built for ESign IPA injection (not MobileSubstrate jailbreak).
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <dlfcn.h>
#import "KittyMemory/KittyMemory.h"
#import "KittyMemory/MemoryPatch.h"
#import "Bypass.h"
#import "UI/KovaOverlay.h"

// Phase gating flags
#ifndef KOVA_SAFE_MODE
#define KOVA_SAFE_MODE 1               // 1 = skip anogs patches
#endif
#ifndef KOVA_USE_REFERENCE_UI
#define KOVA_USE_REFERENCE_UI 0        // 1 = VideoReferenceUI, 0 = SimpleMenu
#endif

static dispatch_once_t sPatchOnce;
static dispatch_once_t sUiOnce;
static dispatch_once_t sLoadLogOnce;
BOOL  gKovaAnogsMapped = NO;
int   gKovaPatchesApplied = 0;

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
        NSLog(@"[KovaHax] SAFE_MODE= %d   USE_REFERENCE_UI= %d", KOVA_SAFE_MODE, KOVA_USE_REFERENCE_UI);
        NSLog(@"[KovaHax] =========================================");
    });
}

static void KovaApplyPatches(void) {
#if KOVA_SAFE_MODE
    dispatch_once(&sPatchOnce, ^{
        NSLog(@"[KovaHax][AC] SAFE_MODE=1 — all anogs patches skipped");
        gKovaAnogsMapped = NO;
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
        gKovaAnogsMapped = YES;
        NSLog(@"[KovaHax][AC] anogs mapped at %p — applying patches...", h);
        @try {
            InitializeProtection();
            gKovaPatchesApplied = 14; // count maintained in Bypass.h
            NSLog(@"[KovaHax][AC] patches applied: %d", gKovaPatchesApplied);
        } @catch (NSException *e) {
            NSLog(@"[KovaHax][AC] patch exception: %@", e);
        }
    });
#endif
}

static void KovaBringUpUI(void) {
    dispatch_once(&sUiOnce, ^{
        if (![UIApplication sharedApplication]) {
            NSLog(@"[KovaHax][UI] UIApplication not ready, retry later");
            sUiOnce = 0;
            return;
        }
        NSLog(@"[KovaHax][UI] UIApplication ready — booting overlay");
        [[KovaOverlay shared] boot];
    });
}

static void KovaTick(const char* src) {
    NSLog(@"[KovaHax][tick] source=%s", src);
    KovaApplyPatches();
    KovaBringUpUI();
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
                    usingBlock:^(NSNotification *n) { KovaTick("DidFinishLaunching"); }];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:nil
                    usingBlock:^(NSNotification *n) { KovaTick("DidBecomeActive"); }];
    }
}
