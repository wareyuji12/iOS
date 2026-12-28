// ============================================================================
// KovaHax entry — loaded by CODM as a renamed framework (APMDeviceInfoSupport
// _dylib). Boot order (bypass REMOVED to isolate hang source):
//   1. Mach exception handler  (eats our own faults silently)
//   2. Crash log               (writes any SIGxxx to Documents)
//   3. Load proof              (logs identity)
//   4. UIKit overlay           (KovaOverlay / KovaESPView / KovaMenu)
// Everything after step 1 runs *inside* the mach safety net.
// ============================================================================
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <pthread.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import "KovaCrashLog.h"
#import "KovaMachHandler.h"
#import "UI/KovaOverlay.h"
#import "Game/KovaGameMemory.h"
#import "Game/Offsets.h"

static dispatch_once_t sLoadLogOnce;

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
    unsigned long baseVM = (unsigned long)((const uint8_t*)info.dli_fbase);
    unsigned long size = totalVM;
    KovaMach_SetSelfRange((const void*)baseVM, size);
}

static void KovaLoadProof(void) {
    dispatch_once(&sLoadLogOnce, ^{
        NSBundle *b = [NSBundle mainBundle];
        NSString *bid = b.bundleIdentifier ?: @"(unknown)";
        NSString *bv  = [b objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"(unknown)";
        NSString *bb  = [b objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"(unknown)";
        NSLog(@"[sys] =========================================");
        NSLog(@"[sys] KovaHax loaded (as APMDeviceInfoSupport) — NO BYPASS");
        NSLog(@"[sys] bundle  = %@", bid);
        NSLog(@"[sys] version = %@ (%@)", bv, bb);
        NSLog(@"[sys] =========================================");
    });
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
    KovaGM::Init();
    Offsets::Resolve();
    KovaBringUpUI(src);
}

__attribute__((constructor))
static void KovaInit(void) {
    @autoreleasepool {
        KovaMach_Install();
        KovaLearnSelfRange();
        KovaCrashLog_Install();
        KovaLoadProof();

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+0.5s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+2.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+5.0s"); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ KovaTick("t+10s"); });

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
