#pragma once
// ============================================================================
// KovaHax anogs bypass — pure __DATA, zero __TEXT writes
// Target: anogs 1.6.59 (fat Mach-O, arm64 slice)
//
// iOS 26 code-signing monitor kills processes that modify signed __TEXT pages.
// Every previous crash came from memWrite/mprotect touching __TEXT.
// This version writes ONLY to __DATA sections (__la_symbol_ptr / __got).
//
// Two-stage defense:
//
//   STAGE 1 — Rebind anogs's __la_symbol_ptr + __got.
//             One 8-byte pointer swap kills ALL callsites of a libc import.
//             720 __stack_chk_fail callsites die from one write.
//             13 imports + 3 extra detection imports = 16 total.
//
//   STAGE 2 — Hook dlsym so AnoSDK exports resolve to our stubs.
//             Also scan all loaded images for already-resolved AnoSDK
//             pointers in __la_symbol_ptr / __got and replace them.
//             No __TEXT write needed — the game/engine never sees the
//             real AnoSDK report/signature functions.
//
// What this does NOT touch:
//   * __TEXT of anogs (no memWrite, no NOP, no MOV+RET to code pages)
//   * AnoSDKIoctl / AnoSDKOnRecvData — must round-trip or server flags
// ============================================================================
#include "KittyMemory/KittyMemory.h"
#include "KittyMemory/MemoryPatch.h"
#import  <Foundation/Foundation.h>
#import  <mach-o/dyld.h>
#import  <mach-o/loader.h>
#import  <mach-o/nlist.h>
#import  <dlfcn.h>
#import  <string.h>
#import  <mach/mach.h>
#import  <sys/sysctl.h>

#ifdef __cplusplus
extern "C" {
#endif
extern int  gKovaPatchesApplied;
extern int  gKovaHooksInstalled;
extern bool gKovaBypassActive;
#ifdef __cplusplus
}
#endif

// ---------------------------------------------------------------------------
// Replacement stubs — every anogs crash/detection path lands here.
// Signatures match the libc originals so calling convention is safe.
// ---------------------------------------------------------------------------

// crash prevention
static int  Kova_kill_noop(pid_t pid, int sig)              { (void)pid; (void)sig; return 0; }
static void Kova_exit_noop(int status)                      { (void)status; }
static void Kova_abort_noop(void)                           { }
static void Kova_stack_chk_fail_noop(void)                  { }
static void Kova_cxa_guard_abort_noop(void* guard)          { (void)guard; }
static void Kova_assert_rtn_noop(const char* func, const char* file,
                                  int line, const char* msg) {
    (void)func; (void)file; (void)line; (void)msg;
}

// memcpy_chk: do the copy but skip overflow abort
static void* Kova_memcpy_chk_passthru(void* dst, const void* src,
                                       size_t len, size_t dstlen) {
    (void)dstlen;
    return memcpy(dst, src, len);
}

// anti-debug: return clean task_info (no debugger)
static kern_return_t Kova_task_info_clean(mach_port_t task, task_flavor_t flavor,
                                           task_info_t out, mach_msg_type_number_t* cnt) {
    (void)task; (void)flavor;
    if (out && cnt && *cnt >= 4) memset(out, 0, (*cnt) * sizeof(integer_t));
    return KERN_SUCCESS;
}

// anti-hook scan: pretend no region
static kern_return_t Kova_vm_region_recurse_blind(
    vm_map_t task, mach_vm_address_t* addr, mach_vm_size_t* sz,
    natural_t* depth, vm_region_recurse_info_t info, mach_msg_type_number_t* cnt) {
    (void)task; (void)addr; (void)sz; (void)depth; (void)info; (void)cnt;
    return KERN_INVALID_ADDRESS;
}

// sysctl: return clean (no debugger via P_TRACED)
static int Kova_sysctl_noop(int* name, u_int namelen, void* oldp,
                             size_t* oldlenp, void* newp, size_t newlen) {
    if (name && namelen >= 4 && name[0] == CTL_KERN && name[1] == KERN_PROC
        && name[2] == KERN_PROC_PID) {
        if (oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
            struct kinfo_proc* kp = (struct kinfo_proc*)oldp;
            int ret = sysctl(name, namelen, oldp, oldlenp, newp, newlen);
            kp->kp_proc.p_flag &= ~P_TRACED;
            return ret;
        }
    }
    return sysctl(name, namelen, oldp, oldlenp, newp, newlen);
}

static int Kova_sysctlbyname_noop(const char* n, void* oldp, size_t* oldlenp,
                                   void* newp, size_t newlen) {
    return sysctlbyname(n, oldp, oldlenp, newp, newlen);
}

// syscall: block ptrace/sigaction
static long Kova_syscall_noop(int num, ...) { (void)num; return 0; }

// readlink: return empty
static ssize_t Kova_readlink_blind(const char* path, char* buf, size_t sz) {
    (void)path; if (buf && sz) buf[0] = 0; return 0;
}

// extra detection: task_get_special_port
static kern_return_t Kova_task_get_special_port_noop(
    mach_port_t task, int which, mach_port_t* port) {
    (void)task; (void)which;
    if (port) *port = MACH_PORT_NULL;
    return KERN_SUCCESS;
}

// extra detection: thread_get_state (anti-debug)
static kern_return_t Kova_thread_get_state_noop(
    thread_act_t thread, thread_state_flavor_t flavor,
    thread_state_t state, mach_msg_type_number_t* cnt) {
    (void)thread; (void)flavor;
    if (state && cnt) memset(state, 0, (*cnt) * sizeof(natural_t));
    return KERN_SUCCESS;
}

// extra detection: csops (codesign query)
static int Kova_csops_noop(pid_t pid, unsigned int ops, void* useraddr, size_t usersize) {
    (void)pid; (void)ops; (void)useraddr; (void)usersize;
    return 0;
}

// ---------------------------------------------------------------------------
// AnoSDK export stubs — returned when game tries to resolve these via dlsym
// ---------------------------------------------------------------------------
static int Kova_AnoSDK_ReturnZero(void)       { return 0; }
static int Kova_AnoSDK_Recv_Noop(const void* data, int len) {
    (void)data; (void)len; return 0;
}

// ---------------------------------------------------------------------------
// Rebind one import in a specific Mach-O image's __la_symbol_ptr + __got.
// Writes ONLY to __DATA — zero __TEXT modification.
// ---------------------------------------------------------------------------
static int KovaRebindInImage(const struct mach_header_64* hdr, intptr_t slide,
                              const char* symName, void* replacement) {
    int count = 0;
    const struct load_command* lc =
        (const struct load_command*)((const uint8_t*)hdr + sizeof(struct mach_header_64));

    const struct symtab_command* symtab = NULL;
    const struct dysymtab_command* dysym = NULL;
    uintptr_t linkedit_base = 0;

    // section descriptors for __la_symbol_ptr and __got
    struct { uintptr_t va; size_t size; uint32_t reserved1; } sections[2];
    int nSections = 0;

    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if (lc->cmd == LC_SYMTAB)        symtab = (const struct symtab_command*)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysym  = (const struct dysymtab_command*)lc;
        else if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strcmp(seg->segname, "__LINKEDIT") == 0) {
                linkedit_base = (uintptr_t)(seg->vmaddr + slide - seg->fileoff);
            }
            const struct section_64* sec = (const struct section_64*)(seg + 1);
            for (uint32_t s = 0; s < seg->nsects && nSections < 2; s++) {
                if (strcmp(sec[s].sectname, "__la_symbol_ptr") == 0 ||
                    strcmp(sec[s].sectname, "__got") == 0) {
                    sections[nSections].va        = sec[s].addr + slide;
                    sections[nSections].size      = sec[s].size;
                    sections[nSections].reserved1 = sec[s].reserved1;
                    nSections++;
                }
            }
        }
        lc = (const struct load_command*)((const uint8_t*)lc + lc->cmdsize);
    }
    if (!symtab || !dysym || !linkedit_base || nSections == 0) return 0;

    const struct nlist_64* syms = (const struct nlist_64*)(linkedit_base + symtab->symoff);
    const char* strs            = (const char*)(linkedit_base + symtab->stroff);
    const uint32_t* indirect    = (const uint32_t*)(linkedit_base + dysym->indirectsymoff);

    for (int sec = 0; sec < nSections; sec++) {
        size_t nPtrs = sections[sec].size / sizeof(void*);
        void** ptrs  = (void**)sections[sec].va;
        for (size_t j = 0; j < nPtrs; j++) {
            uint32_t symIdx = indirect[sections[sec].reserved1 + j];
            if (symIdx == 0x80000000u || symIdx == 0x40000000u ||
                symIdx == (0x80000000u | 0x40000000u)) continue;
            if (symIdx >= symtab->nsyms) continue;
            const char* name = strs + syms[symIdx].n_un.n_strx;
            if (strcmp(name, symName) == 0) {
                if (KittyMemory::memWrite(&ptrs[j], &replacement, sizeof(void*))) {
                    count++;
                }
            }
        }
    }
    return count;
}

// ---------------------------------------------------------------------------
// Rebind a symbol across a specific image (by name).
// ---------------------------------------------------------------------------
static int KovaRebindImport(const char* imageName, const char* symName, void* replacement) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (strcmp(base, imageName) != 0) continue;

        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);

        int n = KovaRebindInImage((const struct mach_header_64*)mh, slide,
                                   symName, replacement);
        if (n > 0) {
            NSLog(@"[KovaHax][HOOK] %-30s  in %-20s  %d slot(s)", symName, imageName, n);
        }
        return n;
    }
    return 0;
}

// ---------------------------------------------------------------------------
// Rebind a symbol across ALL loaded images.
// ---------------------------------------------------------------------------
static int KovaRebindGlobal(const char* symName, void* replacement) {
    int total = 0;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        total += KovaRebindInImage((const struct mach_header_64*)mh, slide,
                                    symName, replacement);
    }
    if (total > 0) {
        NSLog(@"[KovaHax][HOOK] %-30s  GLOBAL  %d slot(s)", symName, total);
    }
    return total;
}

// ---------------------------------------------------------------------------
// dlsym interception — stage 2 core mechanism.
// When the game calls dlsym for AnoSDK exports, we return our stubs.
// This avoids any __TEXT writes entirely.
// ---------------------------------------------------------------------------
static void* (*sOriginal_dlsym)(void* handle, const char* symbol) = NULL;

static const struct {
    const char* name;
    void*       stub;
} kNeuteredExports[] = {
    { "AnoSDKOnRecvSignature",   (void*)Kova_AnoSDK_Recv_Noop   },
    { "AnoSDKGetReportData",     (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKGetReportData2",    (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKGetReportData3",    (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKGetReportData4",    (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKDelReportData",     (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKDelReportData3",    (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKDelReportData4",    (void*)Kova_AnoSDK_ReturnZero  },
    { "AnoSDKRegistInfoListener",(void*)Kova_AnoSDK_ReturnZero  },
};
static const int kNeuteredCount = sizeof(kNeuteredExports) / sizeof(kNeuteredExports[0]);

static void* Kova_dlsym_hook(void* handle, const char* symbol) {
    if (symbol) {
        for (int i = 0; i < kNeuteredCount; i++) {
            if (strcmp(symbol, kNeuteredExports[i].name) == 0) {
                NSLog(@"[KovaHax][DLSYM] intercepted %s → stub", symbol);
                return kNeuteredExports[i].stub;
            }
        }
    }
    return sOriginal_dlsym(handle, symbol);
}

// ---------------------------------------------------------------------------
// Entry: InitializeProtection
// Two stages, all __DATA writes. No __TEXT modification.
// ---------------------------------------------------------------------------
inline void InitializeProtection() {
    int hooks = 0;
    int dlsymHooked = 0;
    gKovaBypassActive = false;

    // === STAGE 1: rebind libc imports in anogs ==============================
    NSLog(@"[KovaHax][AC] === STAGE 1: __la_symbol_ptr + __got rebind ===");

    struct { const char* sym; void* stub; } kImports[] = {
        { "_kill",                    (void*)Kova_kill_noop              },
        { "_exit",                    (void*)Kova_exit_noop             },
        { "_abort",                   (void*)Kova_abort_noop            },
        { "___stack_chk_fail",        (void*)Kova_stack_chk_fail_noop   },
        { "___assert_rtn",            (void*)Kova_assert_rtn_noop       },
        { "___cxa_guard_abort",       (void*)Kova_cxa_guard_abort_noop  },
        { "___memcpy_chk",            (void*)Kova_memcpy_chk_passthru   },
        { "_sysctl",                  (void*)Kova_sysctl_noop           },
        { "_sysctlbyname",            (void*)Kova_sysctlbyname_noop     },
        { "_task_info",               (void*)Kova_task_info_clean       },
        { "_mach_vm_region_recurse",  (void*)Kova_vm_region_recurse_blind },
        { "_syscall",                 (void*)Kova_syscall_noop          },
        { "_readlink",                (void*)Kova_readlink_blind        },
        { "_task_get_special_port",   (void*)Kova_task_get_special_port_noop },
        { "_thread_get_state",        (void*)Kova_thread_get_state_noop },
        { "_csops",                   (void*)Kova_csops_noop            },
    };
    int nImports = sizeof(kImports) / sizeof(kImports[0]);

    for (int i = 0; i < nImports; i++) {
        int n = KovaRebindImport("anogs", kImports[i].sym, kImports[i].stub);
        if (n > 0) hooks++;
    }

    gKovaHooksInstalled = hooks;
    NSLog(@"[KovaHax][AC] stage1 hooks: %d/%d", hooks, nImports);

    // === STAGE 2: intercept AnoSDK export resolution ========================
    NSLog(@"[KovaHax][AC] === STAGE 2: dlsym hook + global AnoSDK rebind ===");

    // 2a: save original dlsym before we hook it
    sOriginal_dlsym = dlsym;

    // 2b: hook dlsym in ALL loaded images so future resolutions hit our filter
    dlsymHooked = KovaRebindGlobal("_dlsym", (void*)Kova_dlsym_hook);
    NSLog(@"[KovaHax][AC] dlsym hooked in %d image slot(s)", dlsymHooked);

    // 2c: scan all images for already-resolved AnoSDK pointers and replace
    int alreadyResolved = 0;
    for (int i = 0; i < kNeuteredCount; i++) {
        char prefixed[64];
        snprintf(prefixed, sizeof(prefixed), "_%s", kNeuteredExports[i].name);
        int n = KovaRebindGlobal(prefixed, kNeuteredExports[i].stub);
        if (n > 0) alreadyResolved += n;
    }
    NSLog(@"[KovaHax][AC] AnoSDK pre-resolved slots replaced: %d", alreadyResolved);

    // === SUMMARY ============================================================
    gKovaPatchesApplied = hooks + (dlsymHooked > 0 ? 1 : 0) + alreadyResolved;
    gKovaBypassActive = (hooks >= 10);
    NSLog(@"[KovaHax][AC] ============================================");
    NSLog(@"[KovaHax][AC] BYPASS %s — hooks:%d  dlsym:%d  resolved:%d",
          gKovaBypassActive ? "ACTIVE" : "DEGRADED",
          hooks, dlsymHooked, alreadyResolved);
    NSLog(@"[KovaHax][AC] ============================================");
}
