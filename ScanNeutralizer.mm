#include "ScanNeutralizer.h"
#include "Hook/hook.h"
#import <Foundation/Foundation.h>
#include <stddef.h>
#include <stdint.h>
#include <atomic>
#include <dispatch/dispatch.h>
#include <mach-o/dyld.h>
#include <string.h>

// ── Image names ─────────────────────────────────────────────────────

static const char* const kSN_Anogs = "anogs";
static const char* const kSN_Anort = "anort";

// ── Native image offsets (unslid) ───────────────────────────────────
// 0 disables a hook. Only non-zero offsets are installed.

static const uintptr_t kSN_Offset0 = 0x14B66C;  // anogs: __DATA/__LINKEDIT CRC hasher
static const uintptr_t kSN_Offset1 = 0x1BBD14;  // anogs: vm_region memory scanner
static const uintptr_t kSN_Offset2 = 0x1F93FC;  // anogs: is-module-loaded checker
static const uintptr_t kSN_Offset3 = 0x185A10;  // anogs: -[ScreenShot getBufFromImage:] (kills perma-ban evidence)
static const uintptr_t kSN_Offset4 = 0x59F0;    // anort: scan listener
static const uintptr_t kSN_Offset5 = 0x2CA38;   // anort: scan scheduler

// ── Replacement stubs ───────────────────────────────────────────────

static std::atomic<int>  g_installedCount(0);
static std::atomic_flag  g_installing = ATOMIC_FLAG_INIT;
static std::atomic<bool> g_delayStarted(false);
static std::atomic<bool> g_delayElapsed(false);

static bool SN_ReturnFalse0(void* v) { (void)v; return false; }
static bool SN_ReturnFalse1(void* v) { (void)v; return false; }
static bool SN_ReturnFalse2(void* v) { (void)v; return false; }
static bool SN_ReturnFalse3(void* v) { (void)v; return false; }
static bool SN_ReturnFalse5(void* v) { (void)v; return false; }

static bool SN_DelayedFalse4(void* v) {
    (void)v;
    if (!g_delayStarted.exchange(true)) {
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)),
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0),
            ^{ g_delayElapsed.store(true); });
    }
    return !g_delayElapsed.load();
}

// ── Resolve slide + offset ──────────────────────────────────────────

static uintptr_t SN_AbsoluteAddress(const char* image, uintptr_t offset) {
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char* path = _dyld_get_image_name(i);
        if (!path) continue;
        const char* name = strrchr(path, '/');
        name = name ? name + 1 : path;
        if (strcmp(name, image) == 0)
            return (uintptr_t)_dyld_get_image_header(i) + offset;
    }
    return 0;
}

// ── Hook table and installer ────────────────────────────────────────

struct SNHookSpec {
    const char* image;
    uintptr_t   offset;
    void*       replacement;
};

static bool SN_InstallHooks(void) {
    if (g_installedCount.load() == 6) return true;
    if (g_installing.test_and_set()) return false;

    const SNHookSpec specs[] = {
        { kSN_Anogs, kSN_Offset0, (void*)&SN_ReturnFalse0  },
        { kSN_Anogs, kSN_Offset1, (void*)&SN_ReturnFalse1  },
        { kSN_Anogs, kSN_Offset2, (void*)&SN_ReturnFalse2  },
        { kSN_Anogs, kSN_Offset3, (void*)&SN_ReturnFalse3  },
        { kSN_Anort, kSN_Offset4, (void*)&SN_DelayedFalse4 },
        { kSN_Anort, kSN_Offset5, (void*)&SN_ReturnFalse5  },
    };

    void* targets[6] = {};
    void* replacements[6] = {};
    int count = 0;

    for (const auto& spec : specs) {
        if (!spec.image || spec.offset == 0 || count >= 6) continue;

        uintptr_t target = SN_AbsoluteAddress(spec.image, spec.offset);
        if (target == 0) continue;

        targets[count] = (void*)target;
        replacements[count] = spec.replacement;
        ++count;
    }

    bool installed = count == g_installedCount.load();

    if (count > g_installedCount.load()) {
        installed = hook(targets, replacements, count);
        if (installed) {
            g_installedCount.store(count);
            NSLog(@"[sys][SN] hook() installed %d HW breakpoints", count);
        } else {
            NSLog(@"[sys][SN] hook() failed for %d targets", count);
        }
    }

    g_installing.clear();
    return installed;
}

// ── dyld callback (catches late-loaded anogs/anort) ─────────────────

static void SN_ImageAdded(const struct mach_header* header, intptr_t slide) {
    (void)header; (void)slide;
    SN_InstallHooks();
}

// ── Public API ──────────────────────────────────────────────────────

void ScanNeutralizer_Install(void) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _dyld_register_func_for_add_image(SN_ImageAdded);
#pragma clang diagnostic pop
    SN_InstallHooks();
    NSLog(@"[sys][SN] ScanNeutralizer installed (dyld callback registered)");
}

void ScanNeutralizer_Retry(void) {
    SN_InstallHooks();
}
