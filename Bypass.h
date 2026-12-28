#pragma once
// ============================================================================
// KovaHax anogs bypass — minimal safe fishhook for arm64 anogs on iOS 26
//
// Key facts learned the hard way:
//   * anogs 1.6.59 is an arm64 slice (NOT arm64e). Its __got slots are
//     RAW function pointers. dyld fills them via classic bind opcodes
//     (LC_DYLD_INFO_ONLY), no PAC. Signing them with ptrauth corrupts.
//   * iOS 26 forbids __TEXT writes. AMFI SIGKILL.
//   * __got lives in __DATA_CONST (ro after load). mprotect(rw) is OK on
//     __DATA_CONST; iOS does not kill for that — only for __TEXT.
//   * Hooking AnoSDK exports causes server-side auto-ban. Never touch them.
//   * Overly aggressive stubs (mprotect==success w/o doing it, syscall==0,
//     vm_region==INVALID) break anogs' own init path and crash later.
//     Stubs must either forward or do a narrow, targeted neuter.
//
// Scope:
//   Only hook a short list of symbols that participate in anti-debug /
//   jailbreak-detect paths. Stubs forward the real call where possible
//   and only alter the result for the specific detection pattern.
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
#import <errno.h>
#import <stdarg.h>
#import <stdio.h>
#import <sys/time.h>
#import <fcntl.h>

#ifndef INDIRECT_SYMBOL_LOCAL
#define INDIRECT_SYMBOL_LOCAL 0x80000000u
#endif
#ifndef INDIRECT_SYMBOL_ABS
#define INDIRECT_SYMBOL_ABS 0x40000000u
#endif

#ifdef __cplusplus
extern "C" {
#endif
extern int  gKovaPatchesApplied;
extern int  gKovaHooksInstalled;
extern bool gKovaBypassActive;

// forward decl so our stubs can call the real libc without going through
// anogs' __got (which we may have hooked).
extern int proc_regionfilename(int, uint64_t, void*, uint32_t);
#ifdef __cplusplus
}
#endif

// ============================================================================
// ANOGS 1.6.59 REFERENCE OFFSETS — not used for patching (iOS forbids
// __TEXT writes). Documented so you know what's reachable via libc hooks.
//
//   sub_1850DC @ 0x1850DC   ban flag check (on fail → sub_129AB8, AnoSDKIoctl)
//   0x184DCC                branch inside sub_1850DC
//   sub_129AB8 @ 0x129AB8   ban reporter
//   sub_11D804 @ 0x11D804   CRC walker
//   sub_18DE60 @ 0x18DE60   10y / auto-ban fix point
//
// Their calls into libc land in anogs' __got, which this file rebinds.
// ============================================================================

// ============================================================================
// FORWARD HELPERS — call the REAL libc, bypassing anogs' __got rebinds.
// These resolve once via dlsym(RTLD_DEFAULT, ...) and cache the pointer.
// ============================================================================
#define KOVA_FWD(name, rettype, ...)                                     \
    typedef rettype (*name##_t)(__VA_ARGS__);                            \
    static name##_t KovaReal_##name = NULL;                              \
    static inline name##_t KovaResolve_##name(void) {                    \
        if (!KovaReal_##name) {                                          \
            KovaReal_##name = (name##_t)dlsym(RTLD_DEFAULT, #name);      \
        }                                                                \
        return KovaReal_##name;                                          \
    }

KOVA_FWD(sysctl,      int, int*, u_int, void*, size_t*, void*, size_t)
KOVA_FWD(sysctlbyname,int, const char*, void*, size_t*, void*, size_t)
KOVA_FWD(readlink,    ssize_t, const char*, char*, size_t)
KOVA_FWD(access,      int, const char*, int)
KOVA_FWD(stat,        int, const char*, struct stat*)
KOVA_FWD(dlopen,      void*, const char*, int)
KOVA_FWD(dladdr,      int, const void*, Dl_info*)
KOVA_FWD(proc_regionfilename, int, int, uint64_t, void*, uint32_t)
KOVA_FWD(fopen,       FILE*, const char*, const char*)
KOVA_FWD(open,        int, const char*, int, ...)
KOVA_FWD(mach_vm_region_recurse, kern_return_t,
         vm_map_t, vm_address_t*, vm_size_t*,
         natural_t*, vm_region_recurse_info_t, mach_msg_type_number_t*)
KOVA_FWD(gettimeofday, int, struct timeval*, void*)

// ---------------------------------------------------------------------------
// Our own dylib's load range — so we can tell when anogs is scanning us.
// ---------------------------------------------------------------------------
static uintptr_t sKovaSelfBase = 0;
static size_t    sKovaSelfSize = 0;

static void KovaComputeSelfRange(void) {
    if (sKovaSelfBase) return;
    Dl_info info;
    if (dladdr((void*)&KovaComputeSelfRange, &info) && info.dli_fbase) {
        sKovaSelfBase = (uintptr_t)info.dli_fbase;
        // walk mach-o segments to sum __TEXT + __DATA + __DATA_CONST + __LINKEDIT
        const struct mach_header_64* mh = (const struct mach_header_64*)info.dli_fbase;
        if (mh->magic == MH_MAGIC_64) {
            const uint8_t* p = (const uint8_t*)mh + sizeof(*mh);
            uintptr_t low = (uintptr_t)-1;
            uintptr_t high = 0;
            for (uint32_t i = 0; i < mh->ncmds; i++) {
                const struct load_command* lc = (const struct load_command*)p;
                if (lc->cmd == LC_SEGMENT_64) {
                    const struct segment_command_64* seg = (const struct segment_command_64*)lc;
                    uintptr_t segLo = (uintptr_t)(seg->vmaddr);
                    uintptr_t segHi = segLo + (uintptr_t)seg->vmsize;
                    if (segLo < low)  low = segLo;
                    if (segHi > high) high = segHi;
                }
                p += lc->cmdsize;
            }
            if (low != (uintptr_t)-1 && high > low) {
                intptr_t slide = sKovaSelfBase - low;
                sKovaSelfBase = low + slide;
                sKovaSelfSize = high - low;
            }
        }
    }
}

static inline bool KovaAddrInSelf(uintptr_t a) {
    if (!sKovaSelfBase || !sKovaSelfSize) return false;
    return a >= sKovaSelfBase && a < sKovaSelfBase + sKovaSelfSize;
}

// ============================================================================
// CLOAK TOKENS — any path / symbol / dylib name containing these is hidden.
// Cover the install_name, the dylib file, the overlay bundle, old names, etc.
// ============================================================================
static inline bool KovaIsCloakedPath(const char* s) {
    if (!s) return false;
    if (strstr(s, "KovaHax"))    return true;
    if (strstr(s, "kovahax"))    return true;
    if (strstr(s, "Kova"))       return true;
    if (strstr(s, "Substrate"))  return true;
    if (strstr(s, "MobileSubstrate")) return true;
    if (strstr(s, "Cycript"))    return true;
    return false;
}

// Map (image_count) → (cloaked_count) and (visible_index) → (real_index).
// We compute these lazily per call because the loaded set can change (lazy
// dlopens from the game). Writing to a cache would be race-prone.
static uint32_t KovaCloakRealIndexForVisible(uint32_t visible) {
    uint32_t total = _dyld_image_count();
    uint32_t v = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char* n = _dyld_get_image_name(i);
        if (n && KovaIsCloakedPath(n)) continue;
        if (v == visible) return i;
        v++;
    }
    return total;  // out of range
}

// ============================================================================
// STUBS — forward real call, scrub ONLY the detection signal.
// ============================================================================

static int Kova_sysctl_noop(int* name, u_int namelen, void* oldp,
                            size_t* oldlenp, void* newp, size_t newlen) {
    sysctl_t real = KovaResolve_sysctl();
    int ret = real ? real(name, namelen, oldp, oldlenp, newp, newlen)
                   : sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (ret == 0 && name && namelen >= 4 &&
        name[0] == CTL_KERN && name[1] == KERN_PROC && name[2] == KERN_PROC_PID &&
        oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
        ((struct kinfo_proc*)oldp)->kp_proc.p_flag &= ~P_TRACED;
    }
    return ret;
}

static int Kova_sysctlbyname_noop(const char* n, void* oldp, size_t* oldlenp,
                                   void* newp, size_t newlen) {
    sysctlbyname_t real = KovaResolve_sysctlbyname();
    return real ? real(n, oldp, oldlenp, newp, newlen)
                : sysctlbyname(n, oldp, oldlenp, newp, newlen);
}

// task_get_special_port: refuse to hand over debug port. Safe because
// games never legitimately call this for themselves.
static kern_return_t Kova_task_get_special_port_noop(mach_port_t task,
                                                     int which,
                                                     mach_port_t* port) {
    (void)task; (void)which;
    if (port) *port = MACH_PORT_NULL;
    return KERN_SUCCESS;
}

// readlink: forward normally, but return "" for well-known hook paths.
static ssize_t Kova_readlink_blind(const char* path, char* buf, size_t sz) {
    if (path && buf && sz > 0 &&
        (strstr(path, "/proc/") || strstr(path, "Substrate") ||
         strstr(path, "Cycript") || strstr(path, "MobileSubstrate"))) {
        buf[0] = 0;
        return 0;
    }
    readlink_t real = KovaResolve_readlink();
    return real ? real(path, buf, sz) : readlink(path, buf, sz);
}

// access: hide classic JB files from existence checks.
static int Kova_access_blind(const char* path, int mode) {
    if (path && (strstr(path, "Substrate") || strstr(path, "Cycript") ||
                 strstr(path, "MobileSubstrate") || strstr(path, "/Applications/Cydia") ||
                 strstr(path, "TweakInject") || strstr(path, "/private/var/stash") ||
                 strstr(path, "/private/var/lib/apt") || strstr(path, "/bin/bash") ||
                 strstr(path, "/usr/sbin/sshd") || strstr(path, "/etc/apt"))) {
        return -1;
    }
    access_t real = KovaResolve_access();
    return real ? real(path, mode) : access(path, mode);
}

// stat: same filter, forward real stat for everything else.
static int Kova_stat_blind(const char* path, struct stat* buf) {
    if (path && (strstr(path, "Substrate") || strstr(path, "Cycript") ||
                 strstr(path, "MobileSubstrate") || strstr(path, "/Applications/Cydia") ||
                 strstr(path, "TweakInject") || strstr(path, "/bin/bash") ||
                 strstr(path, "/usr/sbin/sshd"))) {
        return -1;
    }
    stat_t real = KovaResolve_stat();
    return real ? real(path, buf) : stat(path, buf);
}

// dlopen: refuse to open our own dylib / Substrate.
static void* Kova_dlopen_clean(const char* path, int mode) {
    if (path && (strstr(path, "KovaHax") || strstr(path, "Substrate"))) {
        return NULL;
    }
    dlopen_t real = KovaResolve_dlopen();
    return real ? real(path, mode) : dlopen(path, mode);
}

// dladdr: hide KovaHax/Substrate dylibs from pointer-to-module lookups.
static int Kova_dladdr_clean(const void* addr, Dl_info* info) {
    dladdr_t real = KovaResolve_dladdr();
    int r = real ? real(addr, info) : dladdr(addr, info);
    if (r && info && info->dli_fname &&
        (strstr(info->dli_fname, "KovaHax") || strstr(info->dli_fname, "Substrate"))) {
        memset(info, 0, sizeof(*info));
        return 0;
    }
    return r;
}

// proc_regionfilename: hide our dylib path from region walks.
static int Kova_proc_regionfilename_blind(int pid, uint64_t address,
                                          void* buffer, uint32_t buffersize) {
    proc_regionfilename_t real = KovaResolve_proc_regionfilename();
    int r = real ? real(pid, address, buffer, buffersize)
                 : proc_regionfilename(pid, address, buffer, buffersize);
    if (r > 0 && buffer && KovaIsCloakedPath((const char*)buffer)) {
        if (buffersize > 0) ((char*)buffer)[0] = 0;
        return 0;
    }
    return r;
}

// fopen: refuse to open our dylib / Substrate files.
static FILE* Kova_fopen_clean(const char* path, const char* mode) {
    if (KovaIsCloakedPath(path)) { errno = ENOENT; return NULL; }
    fopen_t real = KovaResolve_fopen();
    return real ? real(path, mode) : fopen(path, mode);
}

// open: same.
static int Kova_open_clean(const char* path, int flags, ...) {
    if (KovaIsCloakedPath(path)) { errno = ENOENT; return -1; }
    mode_t m = 0;
    if (flags & O_CREAT) {
        va_list ap; va_start(ap, flags);
        m = (mode_t)va_arg(ap, int);
        va_end(ap);
    }
    // open is variadic — use the resolved real pointer which handles this.
    open_t real = KovaResolve_open();
    return real ? real(path, flags, m) : open(path, flags, m);
}

// ============================================================================
// DYLD CLOAK — hide our image from image enumeration.
// ============================================================================
static uint32_t Kova_dyld_image_count_cloaked(void) {
    uint32_t total = _dyld_image_count();
    uint32_t hidden = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char* n = _dyld_get_image_name(i);
        if (n && KovaIsCloakedPath(n)) hidden++;
    }
    return total - hidden;
}

static const char* Kova_dyld_get_image_name_cloaked(uint32_t idx) {
    uint32_t real = KovaCloakRealIndexForVisible(idx);
    if (real >= _dyld_image_count()) return NULL;
    return _dyld_get_image_name(real);
}

static const struct mach_header* Kova_dyld_get_image_header_cloaked(uint32_t idx) {
    uint32_t real = KovaCloakRealIndexForVisible(idx);
    if (real >= _dyld_image_count()) return NULL;
    return _dyld_get_image_header(real);
}

static intptr_t Kova_dyld_get_image_vmaddr_slide_cloaked(uint32_t idx) {
    uint32_t real = KovaCloakRealIndexForVisible(idx);
    if (real >= _dyld_image_count()) return 0;
    return _dyld_get_image_vmaddr_slide(real);
}

// Address → image lookup. Hide if address is in our dylib.
typedef const struct mach_header* (*dyld_hdr_contain_addr_t)(const void*);
static dyld_hdr_contain_addr_t KovaReal_dyld_hdr_contain_addr = NULL;
static const struct mach_header* Kova_dyld_image_header_for_addr(const void* addr) {
    uintptr_t a = (uintptr_t)addr;
    if (KovaAddrInSelf(a)) return NULL;
    if (!KovaReal_dyld_hdr_contain_addr) {
        KovaReal_dyld_hdr_contain_addr = (dyld_hdr_contain_addr_t)
            dlsym(RTLD_DEFAULT, "dyld_image_header_containing_address");
    }
    return KovaReal_dyld_hdr_contain_addr
        ? KovaReal_dyld_hdr_contain_addr(addr)
        : NULL;
}

// Smart vm_region_recurse: forward real call, but if the returned region
// overlaps OUR dylib, skip it so the walker thinks we're not there.
static kern_return_t Kova_mach_vm_region_recurse_smart(
    vm_map_t task, vm_address_t* addr, vm_size_t* sz,
    natural_t* depth, vm_region_recurse_info_t info,
    mach_msg_type_number_t* cnt) {
    mach_vm_region_recurse_t real = KovaResolve_mach_vm_region_recurse();
    kern_return_t kr = real ? real(task, addr, sz, depth, info, cnt)
                            : vm_region_recurse_64(task, addr, sz, depth, info, cnt);
    if (kr == KERN_SUCCESS && addr && sKovaSelfBase && sKovaSelfSize) {
        uintptr_t regLo = (uintptr_t)*addr;
        uintptr_t regHi = regLo + (uintptr_t)(sz ? *sz : 0);
        if (regHi > sKovaSelfBase && regLo < sKovaSelfBase + sKovaSelfSize) {
            *addr = (vm_address_t)(sKovaSelfBase + sKovaSelfSize);
            if (sz) *sz = 0;
            return real ? real(task, addr, sz, depth, info, cnt)
                        : vm_region_recurse_64(task, addr, sz, depth, info, cnt);
        }
    }
    return kr;
}

// ============================================================================
// Core: write one __got / __la_symbol_ptr slot. anogs is arm64 (no PAC),
// so we write the RAW pointer. We only unlock __DATA_CONST pages; __TEXT
// and read-only-no-write-ever regions are skipped.
// ============================================================================
static bool KovaWriteSlot(void** slot, void* val) {
    if (!slot) return false;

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
    if (info.protection & VM_PROT_EXECUTE) return false;   // never touch __TEXT
    if (regionSize < sizeof(void*)) return false;

    bool wasReadOnly = !(info.protection & VM_PROT_WRITE);
    if (wasReadOnly) {
        size_t pgsz = (size_t)getpagesize();
        uintptr_t page = (uintptr_t)slot & ~(pgsz - 1);
        if (mprotect((void*)page, pgsz, PROT_READ | PROT_WRITE) != 0) {
            return false;
        }
        __atomic_store_n(slot, val, __ATOMIC_RELEASE);
        mprotect((void*)page, pgsz, PROT_READ);
    } else {
        __atomic_store_n(slot, val, __ATOMIC_RELEASE);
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

            if (KovaWriteSlot(&ptrs[j], replacement)) count++;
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
// ANTI-CRASH — anort gettimeofday hook (kemhour's trick)
//
// anort has an internal integrity thread that calls gettimeofday to measure
// how long a specific check takes. If the elapsed delta exceeds a threshold
// (e.g., because a cheat paused the process, caught a signal, or any of
// anort's instrumented funcs ran slow) anort calls abort() → CODM dies.
//
// Our stub forwards the real time but CLAMPS any large deltas, keeping
// anort's "max elapsed" counter under its abort threshold.
// ============================================================================
static uint64_t sKovaLastTvMs = 0;

static int Kova_gettimeofday_antiabort(struct timeval* tv, void* tz) {
    gettimeofday_t real = KovaResolve_gettimeofday();
    int r = real ? real(tv, tz) : gettimeofday(tv, tz);
    if (r == 0 && tv) {
        uint64_t nowMs = (uint64_t)tv->tv_sec * 1000ull + (uint64_t)tv->tv_usec / 1000ull;
        if (sKovaLastTvMs != 0) {
            uint64_t delta = nowMs - sKovaLastTvMs;
            // Anort's abort threshold is around ~500 ms of accumulated delay.
            // Clamp any single delta to 50 ms so the elapsed counter stays small.
            if (delta > 50) {
                uint64_t clamped = sKovaLastTvMs + 50;
                tv->tv_sec  = clamped / 1000;
                tv->tv_usec = (clamped % 1000) * 1000;
                nowMs = clamped;
            }
        }
        sKovaLastTvMs = nowMs;
    }
    return r;
}

// Convenience: test if an image name is mapped.
static bool KovaIsImageMappedByName(const char* imageName) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char* n = _dyld_get_image_name(i);
        if (!n) continue;
        const char* base = strrchr(n, '/');
        base = base ? base + 1 : n;
        if (strcmp(base, imageName) == 0) return true;
    }
    return false;
}

// ============================================================================
// Entry: InitializeProtection — SURGICAL anort anti-crash hook only.
//
// Per kemhour: anort has a gettimeofday-based crash watchdog that calls
// abort() when it sees anomalous timing. Rebind ONLY anort's _gettimeofday
// import to a time-clamping stub. Everything else (global cloak, dyld enum
// hooks) is disabled while we isolate the hang source.
// ============================================================================
inline void InitializeProtection() {
    __atomic_store_n(&gKovaBypassActive, false, __ATOMIC_RELEASE);

    (void)KovaResolve_gettimeofday();
    KovaComputeSelfRange();
    NSLog(@"[sys][AC] self dylib range: 0x%lx + %zu bytes",
          (unsigned long)sKovaSelfBase, sKovaSelfSize);

    struct { const char* sym; void* stub; const char* tag; } kImports[] = {
        { "_gettimeofday", (void*)Kova_gettimeofday_antiabort, "gettimeofday (anti-crash)" },
    };
    const int nImports = (int)(sizeof(kImports) / sizeof(kImports[0]));

    NSLog(@"[sys][AC] === surgical anort anti-crash hook ===");

    int totalSlots = 0;
    int imagesHit = 0;

    // Rebind ONLY in anort — surgical, no global cloak.
    for (int i = 0; i < nImports; i++) {
        int n = KovaRebindImport("anort", kImports[i].sym, kImports[i].stub);
        if (n > 0) {
            totalSlots += n;
            imagesHit++;
            NSLog(@"[sys][OK]   anort %-28s %d slot(s)", kImports[i].tag, n);
        } else {
            NSLog(@"[sys][MISS] anort %-28s not bound", kImports[i].tag);
        }
    }
    goto done_rebinds;

    // Dead code below — kept for future when we know this is safe, then expand.
    uint32_t imgCount = _dyld_image_count();
    for (uint32_t img = 0; img < imgCount; img++) {
        const struct mach_header_64* mh =
            (const struct mach_header_64*)_dyld_get_image_header(img);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        if ((uintptr_t)mh == sKovaSelfBase) continue;

    // Walk EVERY loaded image. Skip only our own dylib + the system libs
    // we're rebinding into (would create infinite loop on our stubs).
    uint32_t imgCount = _dyld_image_count();
    for (uint32_t img = 0; img < imgCount; img++) {
        const struct mach_header_64* mh =
            (const struct mach_header_64*)_dyld_get_image_header(img);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        if ((uintptr_t)mh == sKovaSelfBase) continue;  // don't rebind self

        const char* fullPath = _dyld_get_image_name(img);
        if (!fullPath) continue;
        const char* base = strrchr(fullPath, '/');
        base = base ? base + 1 : fullPath;

        // Skip libSystem / Foundation / UIKit — these ARE the targets of
        // our stubs' forwarding calls. Rebinding them would create loops.
        if (strncmp(base, "libsystem", 9) == 0) continue;
        if (strncmp(base, "libdyld",   7) == 0) continue;
        if (strncmp(base, "libobjc",   7) == 0) continue;
        if (strncmp(base, "libc++",    6) == 0) continue;

        intptr_t slide = _dyld_get_image_vmaddr_slide(img);
        int imgSlots = 0;
        for (int i = 0; i < nImports; i++) {
            int n = KovaRebindInImage(mh, slide, kImports[i].sym, kImports[i].stub);
            if (n > 0) imgSlots += n;
        }
        if (imgSlots > 0) {
            totalSlots += imgSlots;
            imagesHit++;
            NSLog(@"[sys][OK]   %-28s %d slot(s) cloaked", base, imgSlots);
        }
    }

done_rebinds:
    __atomic_store_n(&gKovaHooksInstalled, imagesHit, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaPatchesApplied, totalSlots, __ATOMIC_RELEASE);
    bool active = (imagesHit >= 1);
    __atomic_store_n(&gKovaBypassActive, active, __ATOMIC_RELEASE);
    NSLog(@"[sys][AC] ============================================");
    NSLog(@"[sys][AC] ANTI-CRASH %s — %d images, %d slot(s) total",
          active ? "ACTIVE" : "FAILED", imagesHit, totalSlots);
    NSLog(@"[sys][AC] mode: surgical anort gettimeofday hook");
    NSLog(@"[sys][AC] ============================================");
}

// Tweak.xm uses this.
inline bool KovaIsImageMapped(const char* name) {
    return KovaIsImageMappedByName(name);
}
