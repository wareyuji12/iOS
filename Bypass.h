#pragma once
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

extern int proc_regionfilename(int, uint64_t, void*, uint32_t);
#ifdef __cplusplus
}
#endif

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
KOVA_FWD(memset, void*, void*, int, size_t)

static uintptr_t sKovaSelfBase = 0;
static size_t    sKovaSelfSize = 0;

static void KovaComputeSelfRange(void) {
    if (sKovaSelfBase) return;
    Dl_info info;
    if (dladdr((void*)&KovaComputeSelfRange, &info) && info.dli_fbase) {
        sKovaSelfBase = (uintptr_t)info.dli_fbase;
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

static uint32_t KovaCloakRealIndexForVisible(uint32_t visible) {
    uint32_t total = _dyld_image_count();
    uint32_t v = 0;
    for (uint32_t i = 0; i < total; i++) {
        const char* n = _dyld_get_image_name(i);
        if (n && KovaIsCloakedPath(n)) continue;
        if (v == visible) return i;
        v++;
    }
    return total;
}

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

static kern_return_t Kova_task_get_special_port_noop(mach_port_t task,
                                                     int which,
                                                     mach_port_t* port) {
    (void)task; (void)which;
    if (port) *port = MACH_PORT_NULL;
    return KERN_SUCCESS;
}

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

static void* Kova_dlopen_clean(const char* path, int mode) {
    if (path && (strstr(path, "KovaHax") || strstr(path, "Substrate"))) {
        return NULL;
    }
    dlopen_t real = KovaResolve_dlopen();
    return real ? real(path, mode) : dlopen(path, mode);
}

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

static FILE* Kova_fopen_clean(const char* path, const char* mode) {
    if (KovaIsCloakedPath(path)) { errno = ENOENT; return NULL; }
    fopen_t real = KovaResolve_fopen();
    return real ? real(path, mode) : fopen(path, mode);
}

static int Kova_open_clean(const char* path, int flags, ...) {
    if (KovaIsCloakedPath(path)) { errno = ENOENT; return -1; }
    mode_t m = 0;
    if (flags & O_CREAT) {
        va_list ap; va_start(ap, flags);
        m = (mode_t)va_arg(ap, int);
        va_end(ap);
    }
    open_t real = KovaResolve_open();
    return real ? real(path, flags, m) : open(path, flags, m);
}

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
    if (info.protection & VM_PROT_EXECUTE) return false;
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

static uint64_t sKovaLastTvMs = 0;

static int Kova_gettimeofday_antiabort(struct timeval* , void* ) {
    (void)sKovaLastTvMs;
    return -1;
}

static void* Kova_memset_hook(void* dest, int val, size_t n) {
    memset_t real = KovaResolve_memset();
    return real ? real(dest, val, n) : memset(dest, val, n);
}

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

inline void InitializeProtection() {
    __atomic_store_n(&gKovaBypassActive, false, __ATOMIC_RELEASE);
    (void)KovaResolve_gettimeofday();
    (void)KovaResolve_memset();
    KovaComputeSelfRange();
    NSLog(@"[sys][AC] self dylib range: 0x%lx + %zu bytes",
          (unsigned long)sKovaSelfBase, sKovaSelfSize);

    struct { const char* sym; void* stub; const char* tag; } kImports[] = {
        { "_gettimeofday", (void*)Kova_gettimeofday_antiabort, "gettimeofday (return -1)" },
        { "_memset",       (void*)Kova_memset_hook,            "memset (no-write)"        },
    };
    const int nImports = (int)(sizeof(kImports) / sizeof(kImports[0]));

    int totalSlots = 0;
    int imagesHit = 0;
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

inline bool KovaIsImageMapped(const char* name) {
    return KovaIsImageMappedByName(name);
}
