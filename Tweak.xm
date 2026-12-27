// ============================================================================
// KovaHax entry — loaded by CODM as a renamed framework (APMDeviceInfoSupport
// _dylib). Boot order:
//   1. Mach exception handler  (eats our own faults silently)
//   2. Crash log               (writes any SIGxxx to Documents)
//   3. Load proof              (logs identity)
//   4. anogs __DATA bypass     (fishhook cloak in Bypass.h)
//   5. UIKit overlay           (KovaOverlay / KovaESPView / KovaMenu)
// Everything after step 1 runs *inside* the mach safety net.
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <pthread.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import "Bypass.h"
#import "KovaCrashLog.h"
#import "KovaMachHandler.h"
#import "KovaMetaRip.h"
#import "UI/KovaOverlay.h"
#import "Game/KovaGameMemory.h"
#import "Game/Offsets.h"

#ifndef KOVA_SAFE_MODE
#define KOVA_SAFE_MODE 0
#endif

static bool sPatchesDone = false;
static pthread_mutex_t sPatchMutex = PTHREAD_MUTEX_INITIALIZER;
static dispatch_once_t sLoadLogOnce;

extern "C" {
    bool gKovaAnogsMapped    = false;
    int  gKovaPatchesApplied = 0;
    int  gKovaHooksInstalled = 0;
    bool gKovaBypassActive   = false;
}

// Find our own dylib's base + size in memory, for the Mach handler range check.
static void KovaLearnSelfRange(void) {
    Dl_info info;
    if (dladdr((const void*)&KovaLearnSelfRange, &info) == 0 || !info.dli_fbase) return;

    const struct mach_header_64* mh = (const struct mach_header_64*)info.dli_fbase;
    unsigned long totalVM = 0;
    const struct load_command* lc = (const struct load_command*)((const uint8_t*)mh + sizeof(*mh));
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* sc = (const struct segment_command_64*)lc;
            unsigned long end = (unsigned long)sc->vmaddr + (unsigned long)sc->vmsize;
            if (end > totalVM) totalVM = end;
        }
        lc = (const struct load_command*)((const uint8_t*)lc + lc->cmdsize);
    }
    // vmaddr is file-relative; add dli_fbase to get runtime base.
    unsigned long baseVM = (unsigned long)((const uint8_t*)info.dli_fbase);
    unsigned long size = totalVM;  // totalVM already covers from 0
    KovaMach_SetSelfRange((const void*)baseVM, size);
}

static void KovaLoadProof(void) {
    dispatch_once(&sLoadLogOnce, ^{
        NSBundle *b = [NSBundle mainBundle];
        NSString *bid = b.bundleIdentifier ?: @"(unknown)";
        NSString *bv  = [b objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"(unknown)";
        NSString *bb  = [b objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"(unknown)";
        NSLog(@"[sys] =========================================");
        NSLog(@"[sys] KovaHax loaded (as APMDeviceInfoSupport)");
        NSLog(@"[sys] bundle  = %@", bid);
        NSLog(@"[sys] version = %@ (%@)", bv, bb);
        NSLog(@"[sys] SAFE    = %d", KOVA_SAFE_MODE);
        NSLog(@"[sys] =========================================");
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
    NSLog(@"[sys][AC] SAFE_MODE — bypass skipped");
#else
    if (!KovaIsImageMapped("anogs")) {
        pthread_mutex_unlock(&sPatchMutex);
        return;
    }
    __atomic_store_n(&sPatchesDone, true, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaAnogsMapped, true, __ATOMIC_RELEASE);
    NSLog(@"[sys][AC] anogs mapped — installing __DATA cloak");
    @try {
        InitializeProtection();
        NSLog(@"[sys][AC] patches applied=%d",
              __atomic_load_n(&gKovaPatchesApplied, __ATOMIC_RELAXED));
    } @catch (NSException *e) {
        NSLog(@"[sys][AC] exception: %@", e);
    }
#endif
    pthread_mutex_unlock(&sPatchMutex);
}

static void KovaBringUpUI(const char* src) {
    if (![UIApplication sharedApplication]) {
        NSLog(@"[sys][UI] app not ready (%s)", src);
        return;
    }
    [[KovaOverlay shared] boot];
}

static void KovaTick(const char* src) {
    NSLog(@"[sys][tick] %s", src);
    KovaApplyPatches();
    KovaGM::Init();          // learn codm base (cheap/idempotent)
    Offsets::Resolve();      // hardcoded/scan/remote stages (idempotent)
    KovaBringUpUI(src);
}

__attribute__((constructor))
static void KovaInit(void) {
    @autoreleasepool {
        KovaMach_Install();        // 1 — crash safety net first
        KovaLearnSelfRange();      // 2 — so handler only swallows our faults
        KovaCrashLog_Install();    // 3 — still log what we can't swallow
        KovaLoadProof();           // 4
        KovaApplyPatches();        // 5 — try early (anogs probably not up yet)

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+0.5s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+2.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+5.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+10s"); });
        // Metadata ripper — fires once at t+20s, gives il2cpp_init time to
        // decrypt global-metadata in memory. Saves to Documents + share sheet.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaMetaRip_Scan(); });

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
