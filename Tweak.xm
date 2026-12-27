// ============================================================================
// KovaHax CODM iOS — Phase 0 entry + load proof
// Built for ESign IPA injection (not MobileSubstrate jailbreak).
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <os/log.h>
#import <dlfcn.h>
#import <pthread.h>
#import <string.h>
#import "Bypass.h"
#import "UI/KovaOverlay.h"

// Phase gating flags
#ifndef KOVA_SAFE_MODE
#define KOVA_SAFE_MODE 0               // 0 = live bypass
#endif

static bool sPatchesDone = false;
static bool sEarlyDlsymDone = false;
static pthread_mutex_t sPatchMutex = PTHREAD_MUTEX_INITIALIZER;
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
    if (__atomic_load_n(&sPatchesDone, __ATOMIC_ACQUIRE)) return;

    pthread_mutex_lock(&sPatchMutex);
    if (__atomic_load_n(&sPatchesDone, __ATOMIC_RELAXED)) {
        pthread_mutex_unlock(&sPatchMutex);
        return;
    }

#if KOVA_SAFE_MODE
    __atomic_store_n(&sPatchesDone, true, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaAnogsMapped, false, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaPatchesApplied, 0, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaHooksInstalled, 0, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaBypassActive, false, __ATOMIC_RELEASE);
    NSLog(@"[KovaHax][AC] SAFE_MODE=1 — all anogs patches skipped");
    pthread_mutex_unlock(&sPatchMutex);
    return;
#else
    if (!sEarlyDlsymDone) {
        sEarlyDlsymDone = true;
        @try {
            int early = InitializeEarlyDlsymHook();
            if (early > 0) {
                __atomic_store_n(&gKovaPatchesApplied, early, __ATOMIC_RELEASE);
                __atomic_store_n(&gKovaBypassActive, true, __ATOMIC_RELEASE);
            }
            NSLog(@"[KovaHax][AC] early dlsym hook: %d slot(s)", early);
        } @catch (NSException *e) {
            NSLog(@"[KovaHax][AC] early dlsym exception: %@", e);
        }
    }

    if (!KovaIsImageMapped("anogs")) {
        NSLog(@"[KovaHax][AC] anogs not yet mapped — will retry");
        pthread_mutex_unlock(&sPatchMutex);
        return;
    }

    __atomic_store_n(&sPatchesDone, true, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaAnogsMapped, true, __ATOMIC_RELEASE);
    NSLog(@"[KovaHax][AC] anogs mapped — applying __DATA bypass...");
    @try {
        InitializeProtection();
        NSLog(@"[KovaHax][AC] patches applied: %d",
              __atomic_load_n(&gKovaPatchesApplied, __ATOMIC_RELAXED));
    } @catch (NSException *e) {
        NSLog(@"[KovaHax][AC] patch exception: %@", e);
    }
    pthread_mutex_unlock(&sPatchMutex);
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
        KovaApplyPatches();
        NSLog(@"[KovaHax] scheduling init ticks (0.1s, 0.5s, 2.0s, 5.0s, 10.0s, notifications)");

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaApplyPatches(); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+0.5s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+2.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+5.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+10.0s"); });

        NSOperationQueue *mq = [NSOperationQueue mainQueue];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil queue:mq
                    usingBlock:^(NSNotification *n) { (void)n; KovaTick("DidFinishLaunching"); }];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:mq
                    usingBlock:^(NSNotification *n) { (void)n; KovaTick("DidBecomeActive"); }];
        if (@available(iOS 13.0, *)) {
            [[NSNotificationCenter defaultCenter]
                addObserverForName:UISceneDidActivateNotification
                            object:nil queue:mq
                        usingBlock:^(NSNotification *n) { (void)n; KovaTick("SceneDidActivate"); }];
        }
    }
}
