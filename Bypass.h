#pragma once
// ============================================================================
// KovaHax anogs bypass — pure __DATA, direct pointer writes
// No KittyMemory. No vm_protect. No crash handlers.
// ============================================================================
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <dlfcn.h>
#import <string.h>
#import <mach/mach.h>
#import <sys/sysctl.h>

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

    struct { uintptr_t va; size_t size; uint32_t reserved1; } sections[8];
    int nSections = 0;

    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if (lc->cmdsize < sizeof(struct load_command)) break;
        if (lc->cmd == LC_SYMTAB)        symtab = (const struct symtab_command*)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysym  = (const struct dysymtab_command*)lc;
        else if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strcmp(seg->segname, "__LINKEDIT") == 0) {
                linkedit_base = (uintptr_t)(seg->vmaddr + slide - seg->fileoff);
            }
            const struct section_64* sec = (const struct section_64*)(seg + 1);
            for (uint32_t s = 0; s < seg->nsects && nSections < 8; s++) {
                uint8_t type = sec[s].flags & SECTION_TYPE;
                if (type == S_LAZY_SYMBOL_POINTERS ||
                    type == S_NON_LAZY_SYMBOL_POINTERS) {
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
            uint32_t indIdx = sections[sec].reserved1 + (uint32_t)j;
            if (indIdx >= dysym->nindirectsyms) break;
            uint32_t symIdx = indirect[indIdx];
            if (symIdx == 0x80000000u || symIdx == 0x40000000u ||
                symIdx == (0x80000000u | 0x40000000u)) continue;
            if (symIdx >= symtab->nsyms) continue;
            if (syms[symIdx].n_un.n_strx >= symtab->strsize) continue;
            const char* name = strs + syms[symIdx].n_un.n_strx;
            if (strcmp(name, symName) == 0) {
                ptrs[j] = replacement;
                count++;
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
        // Skip dyld shared cache system frameworks (MH_DYLIB_IN_CACHE = 0x80000000)
        if (mh->flags & 0x80000000u) continue;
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
    return sOriginal_dlsym ? sOriginal_dlsym(handle, symbol) : NULL;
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

    struct { const char* sym; void* stub; const char* tag; } kImports[] = {
        { "_kill",                    (void*)Kova_kill_noop,              "kill"              },
        { "_exit",                    (void*)Kova_exit_noop,              "exit"              },
        { "_abort",                   (void*)Kova_abort_noop,             "abort"             },
        { "___stack_chk_fail",        (void*)Kova_stack_chk_fail_noop,    "stack_chk_fail"    },
        { "___assert_rtn",            (void*)Kova_assert_rtn_noop,        "assert_rtn"        },
        { "___cxa_guard_abort",       (void*)Kova_cxa_guard_abort_noop,   "cxa_guard_abort"   },
        { "___memcpy_chk",            (void*)Kova_memcpy_chk_passthru,    "memcpy_chk"        },
        { "_sysctl",                  (void*)Kova_sysctl_noop,            "sysctl"            },
        { "_sysctlbyname",            (void*)Kova_sysctlbyname_noop,      "sysctlbyname"      },
        { "_task_info",               (void*)Kova_task_info_clean,        "task_info"         },
        { "_mach_vm_region_recurse",  (void*)Kova_vm_region_recurse_blind,"vm_region_recurse" },
        { "_syscall",                 (void*)Kova_syscall_noop,           "syscall"           },
        { "_readlink",                (void*)Kova_readlink_blind,         "readlink"          },
        { "_task_get_special_port",   (void*)Kova_task_get_special_port_noop,"task_get_special_port"},
        { "_thread_get_state",        (void*)Kova_thread_get_state_noop,  "thread_get_state"  },
        { "_csops",                   (void*)Kova_csops_noop,             "csops"             },
    };
    int nImports = sizeof(kImports) / sizeof(kImports[0]);

    for (int i = 0; i < nImports; i++) {
        int n = KovaRebindImport("anogs", kImports[i].sym, kImports[i].stub);
        if (n > 0) {
            hooks++;
            NSLog(@"[KovaHax][OK]   %-24s  %d slot(s)", kImports[i].tag, n);
        } else {
            NSLog(@"[KovaHax][MISS] %-24s  not in anogs", kImports[i].tag);
        }
    }

    gKovaHooksInstalled = hooks;
    NSLog(@"[KovaHax][AC] stage1: %d/%d imports hooked", hooks, nImports);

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
    gKovaBypassActive = (hooks >= 4);
    NSLog(@"[KovaHax][AC] ============================================");
    NSLog(@"[KovaHax][AC] BYPASS %s — hooks:%d  dlsym:%d  sdk:%d",
          gKovaBypassActive ? "ACTIVE" : "DEGRADED",
          hooks, dlsymHooked, alreadyResolved);
    NSLog(@"[KovaHax][AC] mode: __DATA only (direct write, no mprotect)");
    NSLog(@"[KovaHax][AC] ============================================");
}
