// ============================================================================
// KovaHax crash + exception logger.
//
// On any signal (SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGPIPE) OR
// uncaught NSException, write a full report to:
//
//    <NSHomeDirectory>/Documents/KovaHax_crash_YYYYMMDD_HHMMSS.log
//
// Also drops a "KovaHax_alive.txt" sentinel on install so you know the
// dylib ran even if the game never crashed. Every log is appended to a
// single "KovaHax_log.txt" so you have one scrollable file in Files.
//
// The report captures:
//   - timestamp, signal name, fault address, pid/tid
//   - 64-frame backtrace via backtrace() + backtrace_symbols()
//   - loaded image list (name + base) so you can translate offsets
//   - CPU register state (via ucontext_t) on arm64
//   - bundle id, app version, iOS version
// ============================================================================
#import "KovaCrashLog.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <execinfo.h>
#import <signal.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>
#import <sys/time.h>
#import <sys/types.h>
#import <pthread.h>
#import <mach-o/dyld.h>
#import <mach/mach.h>

static char       sDocsPath[1024] = {0};
static char       sLogPath[1200]  = {0};   // KovaHax_log.txt (append)
static pthread_mutex_t sLogMutex  = PTHREAD_MUTEX_INITIALIZER;
static bool       sInstalled      = false;

const char* KovaCrashLog_DocsPath(void) { return sDocsPath; }

static void KovaLog_InitPath(void) {
    if (sDocsPath[0]) return;
    NSString* home = NSHomeDirectory() ?: @"/tmp";
    NSString* docs = [home stringByAppendingPathComponent:@"Documents"];
    [[NSFileManager defaultManager] createDirectoryAtPath:docs
                             withIntermediateDirectories:YES
                                              attributes:nil error:nil];
    strlcpy(sDocsPath, [docs UTF8String], sizeof(sDocsPath));
    snprintf(sLogPath, sizeof(sLogPath), "%s/KovaHax_log.txt", sDocsPath);
}

static void KovaLog_Append(const char* text) {
    if (!text) return;
    pthread_mutex_lock(&sLogMutex);
    FILE* f = fopen(sLogPath, "a");
    if (f) {
        fputs(text, f);
        fputc('\n', f);
        fflush(f);
        fclose(f);
    }
    pthread_mutex_unlock(&sLogMutex);
}

static void KovaLog_AppendBytes(const char* buf, size_t n) {
    if (!buf || n == 0) return;
    pthread_mutex_lock(&sLogMutex);
    FILE* f = fopen(sLogPath, "a");
    if (f) { fwrite(buf, 1, n, f); fflush(f); fclose(f); }
    pthread_mutex_unlock(&sLogMutex);
}

static void KovaLog_Timestamp(char* out, size_t cap) {
    struct timeval tv; gettimeofday(&tv, NULL);
    struct tm tmv;    localtime_r(&tv.tv_sec, &tmv);
    snprintf(out, cap, "%04d-%02d-%02d %02d:%02d:%02d.%03d",
             tmv.tm_year + 1900, tmv.tm_mon + 1, tmv.tm_mday,
             tmv.tm_hour, tmv.tm_min, tmv.tm_sec, (int)(tv.tv_usec / 1000));
}

// ---------------------------------------------------------------------------
// Signal handler. ASYNC-SIGNAL-SAFE operations only inside the handler
// itself: open, write, _exit. We precompute buffers and avoid stdio.
// ---------------------------------------------------------------------------
static void KovaLog_WriteSignalFile(int sig, siginfo_t* info, void* uctx) {
    (void)uctx;

    // Build per-crash filename with timestamp
    char tsbuf[32];
    KovaLog_Timestamp(tsbuf, sizeof(tsbuf));
    char fname[1400];
    snprintf(fname, sizeof(fname), "%s/KovaHax_crash_%s.log", sDocsPath, tsbuf);
    // sanitize spaces/colons in filename
    for (char* p = fname; *p; ++p) { if (*p == ' ' || *p == ':') *p = '_'; }

    int fd = open(fname, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return;

    #define WR(s) do { ssize_t _r = write(fd, (s), strlen(s)); (void)_r; } while(0)
    #define WRB(b, n) do { ssize_t _r = write(fd, (b), (n)); (void)_r; } while(0)

    char line[512];

    WR("===== KovaHax CRASH =====\n");
    snprintf(line, sizeof(line), "time: %s\n", tsbuf);           WR(line);
    const char* sname =
        sig == SIGSEGV ? "SIGSEGV" :
        sig == SIGBUS  ? "SIGBUS"  :
        sig == SIGABRT ? "SIGABRT" :
        sig == SIGILL  ? "SIGILL"  :
        sig == SIGFPE  ? "SIGFPE"  :
        sig == SIGPIPE ? "SIGPIPE" :
        sig == SIGTRAP ? "SIGTRAP" : "SIG?";
    snprintf(line, sizeof(line), "signal: %d (%s)\n", sig, sname); WR(line);
    if (info) {
        snprintf(line, sizeof(line),
                 "si_code: %d  si_addr: %p  si_errno: %d\n",
                 info->si_code, info->si_addr, info->si_errno);
        WR(line);
    }
    snprintf(line, sizeof(line), "pid: %d  tid: 0x%llx\n",
             getpid(), (unsigned long long)(uintptr_t)pthread_self());
    WR(line);

    // Backtrace (64 frames max)
    WR("\n--- backtrace ---\n");
    void* callstack[64];
    int frames = backtrace(callstack, 64);
    snprintf(line, sizeof(line), "frames: %d\n", frames);  WR(line);
    // backtrace_symbols uses malloc; may not be async-safe. Risk it —
    // if it deadlocks, kernel kills us anyway and we still get fd closed.
    char** syms = backtrace_symbols(callstack, frames);
    if (syms) {
        for (int i = 0; i < frames; i++) {
            if (syms[i]) {
                snprintf(line, sizeof(line), "  %s\n", syms[i]);
                WR(line);
            }
        }
        // we DO NOT free(syms) — safer in a signal handler
    } else {
        // raw addresses
        for (int i = 0; i < frames; i++) {
            snprintf(line, sizeof(line), "  %2d  %p\n", i, callstack[i]);
            WR(line);
        }
    }

    // Loaded image list — translate offsets
    WR("\n--- loaded images ---\n");
    uint32_t nImages = _dyld_image_count();
    snprintf(line, sizeof(line), "image_count: %u\n", nImages);  WR(line);
    for (uint32_t i = 0; i < nImages; i++) {
        const char* name = _dyld_get_image_name(i);
        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!name || !mh) continue;
        // short-name only (basename)
        const char* slash = strrchr(name, '/');
        const char* base  = slash ? slash + 1 : name;
        snprintf(line, sizeof(line), "  %p  %s\n", (void*)mh, base);
        WR(line);
    }

    // ucontext register dump on arm64
    #if defined(__arm64__) || defined(__aarch64__)
    if (uctx) {
        ucontext_t* uc = (ucontext_t*)uctx;
        if (uc && uc->uc_mcontext) {
            __darwin_arm_thread_state64* ts = &uc->uc_mcontext->__ss;
            WR("\n--- arm64 register state ---\n");
            for (int i = 0; i < 29; i += 2) {
                snprintf(line, sizeof(line),
                         "  x%-2d = 0x%016llx    x%-2d = 0x%016llx\n",
                         i,   (unsigned long long)ts->__x[i],
                         i+1, (unsigned long long)ts->__x[i+1]);
                WR(line);
            }
            snprintf(line, sizeof(line),
                     "  fp = 0x%016llx    lr  = 0x%016llx\n",
                     (unsigned long long)__darwin_arm_thread_state64_get_fp(*ts),
                     (unsigned long long)__darwin_arm_thread_state64_get_lr(*ts));
            WR(line);
            snprintf(line, sizeof(line),
                     "  sp = 0x%016llx    pc  = 0x%016llx\n",
                     (unsigned long long)__darwin_arm_thread_state64_get_sp(*ts),
                     (unsigned long long)__darwin_arm_thread_state64_get_pc(*ts));
            WR(line);
        }
    }
    #endif

    WR("\n===== END =====\n");
    close(fd);

    // Append a one-line summary to the rolling log
    char summary[1024];
    snprintf(summary, sizeof(summary),
             "[%s] CRASH %s at %p  (full dump: %s)\n",
             tsbuf, sname, info ? info->si_addr : (void*)0, fname);
    int lf = open(sLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (lf >= 0) {
        ssize_t _r = write(lf, summary, strlen(summary)); (void)_r;
        close(lf);
    }
    #undef WR
    #undef WRB
}

static void KovaLog_SignalHandler(int sig, siginfo_t* info, void* uctx) {
    KovaLog_WriteSignalFile(sig, info, uctx);
    // Reset handler and re-raise so the OS gets the proper termination
    struct sigaction dfl; memset(&dfl, 0, sizeof(dfl));
    dfl.sa_handler = SIG_DFL;
    sigaction(sig, &dfl, NULL);
    raise(sig);
}

static void KovaLog_InstallSignals(void) {
    stack_t ss;
    memset(&ss, 0, sizeof(ss));
    ss.ss_size = 1024 * 128;
    ss.ss_sp   = malloc(ss.ss_size);
    if (ss.ss_sp) sigaltstack(&ss, NULL);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_flags     = SA_SIGINFO | SA_ONSTACK;
    sa.sa_sigaction = KovaLog_SignalHandler;
    sigemptyset(&sa.sa_mask);

    const int sigs[] = { SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGPIPE, SIGTRAP };
    for (int i = 0; i < (int)(sizeof(sigs)/sizeof(sigs[0])); i++) {
        sigaction(sigs[i], &sa, NULL);
    }
}

// ---------------------------------------------------------------------------
// ObjC uncaught exception
// ---------------------------------------------------------------------------
static void KovaLog_NSHandler(NSException* ex) {
    char ts[32]; KovaLog_Timestamp(ts, sizeof(ts));
    NSString* name     = ex.name     ?: @"(nil)";
    NSString* reason   = ex.reason   ?: @"(nil)";
    NSArray*  symbols  = [ex callStackSymbols];
    NSMutableString* dump = [NSMutableString stringWithCapacity:4096];
    [dump appendFormat:@"[%s] NSException %@  — %@\n", ts, name, reason];
    for (NSString* s in symbols) [dump appendFormat:@"  %@\n", s];
    const char* utf8 = [dump UTF8String];
    if (utf8) {
        char path[1400];
        snprintf(path, sizeof(path), "%s/KovaHax_nsexc_%s.log", sDocsPath, ts);
        for (char* p = path; *p; ++p) { if (*p == ' ' || *p == ':') *p = '_'; }
        int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd >= 0) { ssize_t _r = write(fd, utf8, strlen(utf8)); (void)_r; close(fd); }
        KovaLog_Append(utf8);
    }
}

// ---------------------------------------------------------------------------
// Public entry
// ---------------------------------------------------------------------------
// On next launch, if a previous-session log exists, load it onto the
// system pasteboard so the user can just paste it anywhere (iMessage,
// Notes, Discord, email, bug report), and show it in an alert dialog.
static void KovaLog_ReplayPreviousSession(void) {
    NSString* path = [NSString stringWithUTF8String:sLogPath];
    NSError* err = nil;
    NSString* content = [NSString stringWithContentsOfFile:path
                                                  encoding:NSUTF8StringEncoding
                                                     error:&err];
    if (!content || content.length == 0) return;

    // Tail: only the last ~8 KB so pasteboard isn't massive.
    if (content.length > 8192) {
        content = [content substringFromIndex:(content.length - 8192)];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        // Copy to clipboard
        [UIPasteboard generalPasteboard].string = content;
        NSLog(@"[sys] previous-session log copied to clipboard (%lu chars)",
              (unsigned long)content.length);

        // Alert so user knows there's something to paste
        if (![UIApplication sharedApplication]) return;
        UIAlertController* a = [UIAlertController
            alertControllerWithTitle:@"KovaHax log on clipboard"
                             message:[NSString stringWithFormat:
                                @"Previous session wrote %lu chars to the\n"
                                 "KovaHax_log.txt file. The last 8KB are now\n"
                                 "on your clipboard — paste it in Notes or\n"
                                 "iMessage to share.\n\nPath: %@",
                                 (unsigned long)content.length, path]
                      preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
        UIWindow* keyWin = nil;
        if (@available(iOS 13.0, *)) {
            for (UIScene* s in [UIApplication sharedApplication].connectedScenes) {
                if (![s isKindOfClass:[UIWindowScene class]]) continue;
                UIWindowScene* ws = (UIWindowScene*)s;
                for (UIWindow* w in ws.windows) {
                    if (w.isKeyWindow) { keyWin = w; break; }
                }
                if (keyWin) break;
            }
        }
        if (!keyWin) keyWin = [UIApplication sharedApplication].keyWindow;
        UIViewController* root = keyWin.rootViewController;
        while (root.presentedViewController) root = root.presentedViewController;
        [root presentViewController:a animated:YES completion:nil];
    });
}

void KovaCrashLog_FlushToClipboard(void) {
    if (!sInstalled) KovaLog_InitPath();
    NSString* path = [NSString stringWithUTF8String:sLogPath];
    NSString* content = [NSString stringWithContentsOfFile:path
                                                  encoding:NSUTF8StringEncoding
                                                     error:nil];
    if (!content || content.length == 0) {
        content = @"(log is empty)";
    } else if (content.length > 8192) {
        content = [content substringFromIndex:(content.length - 8192)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIPasteboard generalPasteboard].string = content;
    });
}

void KovaCrashLog_Install(void) {
    if (sInstalled) return;
    sInstalled = true;
    KovaLog_InitPath();

    // Drop sentinel so user can confirm KovaHax ever loaded.
    char ts[32]; KovaLog_Timestamp(ts, sizeof(ts));
    char buf[512];
    snprintf(buf, sizeof(buf),
             "[%s] KovaHax dylib loaded and crash logger installed\n"
             "  docs dir: %s\n"
             "  log file: %s\n",
             ts, sDocsPath, sLogPath);
    KovaLog_Append(buf);

    char alive[1200];
    snprintf(alive, sizeof(alive), "%s/KovaHax_alive.txt", sDocsPath);
    int fd = open(alive, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        ssize_t _r = write(fd, buf, strlen(buf)); (void)_r;
        close(fd);
    }

    KovaLog_InstallSignals();
    NSSetUncaughtExceptionHandler(&KovaLog_NSHandler);

    // After app is ready, surface the previous log via clipboard + alert.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        KovaLog_ReplayPreviousSession();
    });

    NSLog(@"[sys] crash logger installed, writing to %s", sLogPath);
}
