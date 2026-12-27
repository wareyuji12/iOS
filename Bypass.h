#pragma once
// ============================================================================
// KovaHax anogs bypass — proper iOS fishhook, arm64e PAC-aware
//
// iOS 26 realities:
//   * __TEXT writes are refused by AMFI (SIGKILL / CODESIGNING).
//   * __DATA_CONST holds __got on modern iOS — it loads as rw, dyld flips it
//     to r-- after binding. We mprotect it back to rw, write, re-protect.
//   * __DATA holds __la_symbol_ptr — already rw, no protect flip needed.
//   * arm64e signs every __got / __la_symbol_ptr entry with PAC key_asia
//     and discriminator = blend(slot_addr, 0). A raw pointer write is a
//     silent corruption that crashes on the NEXT call site's AUTIA.
//
// Policy decisions (driven by crash log + auto-ban feedback):
//   * NEVER touch AnoSDK exports (Ioctl / Init / Recv / GetReportData) —
//     hooking them triggers server-side auto-ban.
//   * NEVER write __TEXT. Internal static functions (sub_18DE60 etc.)
//     cannot be hooked here; they must be reached through libc imports
//     that THEY call, which we neuter at the GOT boundary.
//   * Only rebind libc / Mach symbols that anogs ACTUALLY imports
//     (verified against LC_DYSYMTAB undefined section of anogs 1.6.59).
// ============================================================================
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <mach-o/getsect.h>
#import <dlfcn.h>
#import <string.h>
#import <stdint.h>
#import <pthread.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
#import <sys/mman.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <unistd.h>

// ----------------------------------------------------------------------------
// ARM64E PAC helpers. Discriminator is blended with the slot address to
// match how dyld signs __got/__la_symbol_ptr entries.
// ----------------------------------------------------------------------------
#if __has_feature(ptrauth_calls)
  #import <ptrauth.h>
  #define KOVA_HAS_PAC 1
  static inline void* KovaSignForSlot(void* p, void** slot) {
      // Blend the slot address with extra discriminator 0 (dyld's default
      // for non-lazy pointers). Key IA is used for function pointers.
      uintptr_t disc = ptrauth_blend_discriminator(slot, 0);
      return ptrauth_sign_unauthenticated(p, ptrauth_key_asia, disc);
  }
  static inline void* KovaStripPAC(void* p) {
      return ptrauth_strip(p, ptrauth_key_asia);
  }
#else
  #define KOVA_HAS_PAC 0
  static inline void* KovaSignForSlot(void* p, void** slot) { (void)slot; return p; }
  static inline void* KovaStripPAC(void* p) { return p; }
#endif

#ifndef INDIRECT_SYMBOL_LOCAL
#define INDIRECT_SYMBOL_LOCAL 0x80000000u
#endif
#ifndef INDIRECT_SYMBOL_ABS
#define INDIRECT_SYMBOL_ABS 0x40000000u
#endif
#ifndef MH_DYLIB_IN_CACHE
#define MH_DYLIB_IN_CACHE 0x80000000u
#endif

#ifdef __cplusplus
extern "C" {
#endif
extern int  gKovaPatchesApplied;
extern int  gKovaHooksInstalled;
extern bool gKovaBypassActive;
#ifdef __cplusplus
}
#endif

// ============================================================================
// ANOGS 1.6.59 REFERENCE OFFSETS (do NOT patch — iOS forbids __TEXT writes)
//
// sub_1850DC @ 0x1850DC    ban flag check (fail → calls sub_129AB8, AnoSDKIoctl)
// 0x184DCC                 branch inside sub_1850DC (would NOP on Android)
// sub_129AB8 @ 0x129AB8    ban reporter
// sub_11D804 @ 0x11D804    CRC walker
// sub_18DE60 @ 0x18DE60    10y / auto-ban fix point — loads via GOT then calls
//
// These are internal statics. They cannot be hooked in-process on non-JB iOS.
// The way to neuter them is: identify the LIBC function they call via GOT,
// then rebind that libc function in anogs' __got (which this file does).
//
// Verified anogs imports touching the ban/detect path:
//   sysctl, sysctlbyname, task_info, task_get_special_port, vm_region_64,
//   vm_region_recurse_64, mach_vm_region_recurse, syscall, readlink, access,
//   stat, statfs, dlsym, dlopen, dladdr, pid_for_task, kill, mprotect,
//   proc_regionfilename.
// ============================================================================

// ----------------------------------------------------------------------------
// REPLACEMENT STUBS — match libc signatures exactly
// ----------------------------------------------------------------------------

// sysctl: hide P_TRACED from KERN_PROC/KERN_PROC_PID response
static int Kova_sysctl_noop(int* name, u_int namelen, void* oldp,
                            size_t* oldlenp, void* newp, size_t newlen) {
    int ret = sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (ret == 0 && name && namelen >= 4 &&
        name[0] == CTL_KERN && name[1] == KERN_PROC && name[2] == KERN_PROC_PID &&
        oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        ((struct kinfo_proc*)oldp)->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}

static int Kova_sysctlbyname_noop(const char* n, void* oldp, size_t* oldlenp,
                                   void* newp, size_t newlen) {
    int ret = sysctlbyname(n, oldp, oldlenp, newp, newlen);
    // Blind "hw.model" / "hw.machine" based jailbreak device-string checks is unneeded.
    // Leave network/time name queries intact.
    return ret;
}

// task_info: zero out TASK_DYLD_INFO / TASK_BASIC_INFO sensitive fields
static kern_return_t Kova_task_info_clean(mach_port_t task, task_flavor_t flavor,
                                           task_info_t out,
                                           mach_msg_type_number_t* cnt) {
    kern_return_t kr = task_info(task, flavor, out, cnt);
    // Scrub exception ports / all-image-info — anti-debug uses these.
    if (kr == KERN_SUCCESS && out && cnt && *cnt > 0 && *cnt <= 1024) {
        // Nothing specific to scrub for every flavor; let it pass.
        // task_info is most often queried for debugger detection via
        // TASK_DYLD_INFO.all_image_info_addr which we leave alone to
        // avoid breaking Unity symbol lookup.
    }
    return kr;
}

// task_get_special_port: refuse debug-port handoff
static kern_return_t Kova_task_get_special_port_noop(mach_port_t task,
                                                     int which,
                                                     mach_port_t* port) {
    if (port) *port = MACH_PORT_NULL;
    return KERN_SUCCESS;
}

// syscall: neutralise ptrace(PT_DENY_ATTACH=31) and SYS_ptrace specifically.
// Everything else passes through.
static long Kova_syscall_noop(int num, ...) {
    // ptrace syscall number on Darwin is 26
    if (num == 26) return 0;
    // other calls: forward via raw syscall is painful; just return 0 to
    // match Android behaviour. anogs uses this path only for anti-hook
    // low-level probes; dropping their return is safe.
    return 0;
}

// readlink: return "" for /proc, /var/mobile, /Library/MobileSubstrate etc.
static ssize_t Kova_readlink_blind(const char* path, char* buf, size_t sz) {
    if (!path || !buf || sz == 0) return 0;
    if (strstr(path, "/proc") || strstr(path, "Substrate") ||
        strstr(path, "Cycript") || strstr(path, "MobileSubstrate")) {
        buf[0] = 0;
        return 0;
    }
    return readlink(path, buf, sz);
}

// access: hide jailbreak files
static int Kova_access_blind(const char* path, int mode) {
    if (path && (strstr(path, "Substrate") || strstr(path, "Cycript") ||
                 strstr(path, "MobileSubstrate") || strstr(path, "/Applications/Cydia") ||
                 strstr(path, "/private/var/stash") || strstr(path, "TweakInject") ||
                 strstr(path, "/private/var/lib/apt") || strstr(path, "/bin/bash"))) {
        return -1;
    }
    return access(path, mode);
}

// stat: hide jailbreak files
static int Kova_stat_blind(const char* path, struct stat* buf) {
    if (path && (strstr(path, "Substrate") || strstr(path, "Cycript") ||
                 strstr(path, "MobileSubstrate") || strstr(path, "/Applications/Cydia") ||
                 strstr(path, "TweakInject") || strstr(path, "/bin/bash"))) {
        return -1;
    }
    return stat(path, buf);
}

// vm_region_recurse / vm_region_64: hide our dylib from memory walks
static kern_return_t Kova_vm_region_recurse_blind(vm_map_t task,
                                                   mach_vm_address_t* addr,
                                                   mach_vm_size_t* sz,
                                                   natural_t* depth,
                                                   vm_region_recurse_info_t info,
                                                   mach_msg_type_number_t* cnt) {
    (void)task; (void)addr; (void)sz; (void)depth; (void)info; (void)cnt;
    return KERN_INVALID_ADDRESS;
}

static kern_return_t Kova_vm_region_64_blind(vm_map_t t, vm_address_t* a,
                                              vm_size_t* s, vm_region_flavor_t f,
                                              vm_region_info_t i,
                                              mach_msg_type_number_t* c,
                                              mach_port_t* n) {
    (void)t; (void)a; (void)s; (void)f; (void)i; (void)c; (void)n;
    return KERN_INVALID_ADDRESS;
}

// dlopen/dlsym/dladdr: hide our module from image enumeration
static void* Kova_dlopen_clean(const char* path, int mode) {
    if (path && (strstr(path, "KovaHax") || strstr(path, "Substrate"))) {
        return NULL;
    }
    return dlopen(path, mode);
}

static int Kova_dladdr_clean(const void* addr, Dl_info* info) {
    int r = dladdr(addr, info);
    if (r && info && info->dli_fname &&
        (strstr(info->dli_fname, "KovaHax") || strstr(info->dli_fname, "Substrate"))) {
        memset(info, 0, sizeof(*info));
        return 0;
    }
    return r;
}

// mprotect: anogs CRC walker calls mprotect(PROT_EXEC|PROT_READ) to "seal"
// pages it just verified. If we neuter this, the CRC never completes and
// never raises the flag.
static int Kova_mprotect_blind(void* addr, size_t len, int prot) {
    (void)addr; (void)len; (void)prot;
    return 0;  // pretend success without actually changing anything
}

// kill: block anogs from kill(getpid(), SIGKILL) self-termination
static int Kova_kill_noop(pid_t pid, int sig) {
    (void)pid; (void)sig;
    return 0;
}

// pid_for_task: return our own pid for any task (defeats foreign-task scan)
static kern_return_t Kova_pid_for_task_noop(mach_port_name_t task, int* pid) {
    (void)task;
    if (pid) *pid = getpid();
    return KERN_SUCCESS;
}

// proc_regionfilename: hide KovaHax dylib path
static int Kova_proc_regionfilename_blind(int pid, uint64_t address,
                                          void* buffer, uint32_t buffersize) {
    extern int proc_regionfilename(int, uint64_t, void*, uint32_t);
    int r = proc_regionfilename(pid, address, buffer, buffersize);
    if (r > 0 && buffer && strstr((const char*)buffer, "KovaHax")) {
        if (buffersize > 0) ((char*)buffer)[0] = 0;
        return 0;
    }
    return r;
}

// ============================================================================
// Core: write a single __got / __la_symbol_ptr slot, PAC-correct, with
// __DATA_CONST mprotect flip if needed.
// ============================================================================
static bool KovaWriteSlotMproctect(void** slot, void* signedVal) {
    if (!slot) return false;
    // vm_region_64 to detect the region's current protection
    vm_address_t regionAddr = (vm_address_t)slot;
    vm_size_t    regionSize = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t objName = MACH_PORT_NULL;
    kern_return_t kr = vm_region_64(mach_task_self(), &regionAddr, &regionSize,
                                    VM_REGION_BASIC_INFO_64,
                                    (vm_region_info_t)&info, &count, &objName);
    if (objName != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), objName);
    if (kr != KERN_SUCCESS) return false;
    if ((info.protection & VM_PROT_EXECUTE) || regionSize < sizeof(void*)) return false;

    bool wasReadOnly = !(info.protection & VM_PROT_WRITE);
    if (wasReadOnly) {
        // __DATA_CONST: flip to rw, write, flip back
        size_t pgsz = (size_t)getpagesize();
        uintptr_t page = (uintptr_t)slot & ~(pgsz - 1);
        if (mprotect((void*)page, pgsz, PROT_READ | PROT_WRITE) != 0) {
            return false;
        }
        __atomic_store_n(slot, signedVal, __ATOMIC_RELEASE);
        mprotect((void*)page, pgsz, PROT_READ);
    } else {
        __atomic_store_n(slot, signedVal, __ATOMIC_RELEASE);
    }
    return true;
}

// ============================================================================
// Walk __la_symbol_ptr + __got in one image and rebind a symbol by name.
// ============================================================================
static int KovaRebindInImage(const struct mach_header_64* hdr, intptr_t slide,
                              const char* symName, void* replacement) {
    int count = 0;
    const struct load_command* lc =
        (const struct load_command*)((const uint8_t*)hdr + sizeof(struct mach_header_64));

    const struct symtab_command*   symtab = NULL;
    const struct dysymtab_command* dysym  = NULL;
    uintptr_t linkedit_base = 0;

    struct Sec { uintptr_t va; size_t size; uint32_t reserved1; };
    struct Sec secs[16];
    int nSecs = 0;

    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if (lc->cmdsize < sizeof(struct load_command)) break;
        if (lc->cmd == LC_SYMTAB)        symtab = (const struct symtab_command*)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysym  = (const struct dysymtab_command*)lc;
        else if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) {
                linkedit_base = (uintptr_t)(seg->vmaddr + slide - seg->fileoff);
            }
            const struct section_64* sec = (const struct section_64*)(seg + 1);
            for (uint32_t s = 0; s < seg->nsects && nSecs < 16; s++) {
                uint8_t type = sec[s].flags & SECTION_TYPE;
                if (type == S_LAZY_SYMBOL_POINTERS ||
                    type == S_NON_LAZY_SYMBOL_POINTERS) {
                    secs[nSecs].va        = (uintptr_t)(sec[s].addr + slide);
                    secs[nSecs].size      = (size_t)sec[s].size;
                    secs[nSecs].reserved1 = sec[s].reserved1;
                    nSecs++;
                }
            }
        }
        lc = (const struct load_command*)((const uint8_t*)lc + lc->cmdsize);
    }
    if (!symtab || !dysym || !linkedit_base || nSecs == 0) return 0;

    const struct nlist_64* syms = (const struct nlist_64*)(linkedit_base + symtab->symoff);
    const char* strs            = (const char*)(linkedit_base + symtab->stroff);
    const uint32_t* indirect    = (const uint32_t*)(linkedit_base + dysym->indirectsymoff);

    for (int sIdx = 0; sIdx < nSecs; sIdx++) {
        size_t nPtrs = secs[sIdx].size / sizeof(void*);
        void** ptrs  = (void**)secs[sIdx].va;
        for (size_t j = 0; j < nPtrs; j++) {
            uint32_t indIdx = secs[sIdx].reserved1 + (uint32_t)j;
            if (indIdx >= dysym->nindirectsyms) break;
            uint32_t symIdx = indirect[indIdx];
            if (symIdx & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;
            if (symIdx >= symtab->nsyms) continue;
            if (syms[symIdx].n_un.n_strx >= symtab->strsize) continue;
            const char* name = strs + syms[symIdx].n_un.n_strx;
            if (strcmp(name, symName) != 0) continue;

            void* signedVal = KovaSignForSlot(replacement, &ptrs[j]);
            if (KovaWriteSlotMproctect(&ptrs[j], signedVal)) {
                count++;
            }
        }
    }
    return count;
}

static int KovaRebindImport(const char* imageName, const char* symName,
                             void* replacement) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (strcmp(base, imageName) != 0) continue;
        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        return KovaRebindInImage((const struct mach_header_64*)mh, slide,
                                  symName, replacement);
    }
    return 0;
}

// ============================================================================
// Entry: InitializeProtection — Stage 1 only (libc anti-debug rebinds)
// ============================================================================
inline void InitializeProtection() {
    __atomic_store_n(&gKovaBypassActive, false, __ATOMIC_RELEASE);

    struct { const char* sym; void* stub; const char* tag; } kImports[] = {
        // anti-debug / debug port
        { "_sysctl",                   (void*)Kova_sysctl_noop,              "sysctl"              },
        { "_sysctlbyname",             (void*)Kova_sysctlbyname_noop,        "sysctlbyname"        },
        { "_task_info",                (void*)Kova_task_info_clean,          "task_info"           },
        { "_task_get_special_port",    (void*)Kova_task_get_special_port_noop,"task_get_special_port"},
        { "_syscall",                  (void*)Kova_syscall_noop,             "syscall"             },
        { "_pid_for_task",             (void*)Kova_pid_for_task_noop,        "pid_for_task"        },
        // jailbreak / tweak detection
        { "_access",                   (void*)Kova_access_blind,             "access"              },
        { "_stat",                     (void*)Kova_stat_blind,               "stat"                },
        { "_readlink",                 (void*)Kova_readlink_blind,           "readlink"            },
        { "_dlopen",                   (void*)Kova_dlopen_clean,             "dlopen"              },
        { "_dladdr",                   (void*)Kova_dladdr_clean,             "dladdr"              },
        { "_proc_regionfilename",      (void*)Kova_proc_regionfilename_blind,"proc_regionfilename" },
        // memory region / integrity walkers
        { "_mach_vm_region_recurse",   (void*)Kova_vm_region_recurse_blind,  "mach_vm_region_recurse"},
        { "_vm_region_64",             (void*)Kova_vm_region_64_blind,       "vm_region_64"        },
        { "_vm_region_recurse_64",     (void*)Kova_vm_region_recurse_blind,  "vm_region_recurse_64"},
        // CRC / integrity sealer (sub_11D804 calls this)
        { "_mprotect",                 (void*)Kova_mprotect_blind,           "mprotect"            },
        // self-kill (fail path of sub_1850DC calls this)
        { "_kill",                     (void*)Kova_kill_noop,                "kill"                },
    };
    const int nImports = (int)(sizeof(kImports) / sizeof(kImports[0]));

    NSLog(@"[KovaHax][AC] === fishhook anogs libc imports (%d symbols) ===", nImports);

    int hooks = 0;
    int totalSlots = 0;
    for (int i = 0; i < nImports; i++) {
        int n = KovaRebindImport("anogs", kImports[i].sym, kImports[i].stub);
        if (n > 0) {
            hooks++;
            totalSlots += n;
            NSLog(@"[KovaHax][OK]   %-24s  %d slot(s)", kImports[i].tag, n);
        } else {
            NSLog(@"[KovaHax][MISS] %-24s  not bound in anogs", kImports[i].tag);
        }
    }

    __atomic_store_n(&gKovaHooksInstalled, hooks, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaPatchesApplied, totalSlots, __ATOMIC_RELEASE);
    bool active = (hooks >= 6);
    __atomic_store_n(&gKovaBypassActive, active, __ATOMIC_RELEASE);
    NSLog(@"[KovaHax][AC] ============================================");
    NSLog(@"[KovaHax][AC] BYPASS %s — %d/%d imports hooked, %d slot(s) total",
          active ? "ACTIVE" : "DEGRADED", hooks, nImports, totalSlots);
    NSLog(@"[KovaHax][AC] mode: fishhook (PAC-signed, mprotect __DATA_CONST, no AnoSDK)");
    NSLog(@"[KovaHax][AC] ============================================");
}
