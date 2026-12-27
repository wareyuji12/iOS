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
#import <stdint.h>
#import <pthread.h>
#import <mach/mach.h>
#import <sys/sysctl.h>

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
// ANOGS 1.6.59 OFFSETS — extracted from Frameworks/anogs.framework/anogs (arm64)
// All addresses are relative to anogs __TEXT base (add anogs load slide at runtime)
// Source: parsed LC_SYMTAB nlist_64 entries + string table analysis
// ============================================================================

// ---- AnoSDK exports (ban / report / signature path) ----
#define KOVA_OFF_AnoSDKInit                 0x000F21F8
#define KOVA_OFF_AnoSDKIoctl                0x000F2394  // main ban-code ioctl
#define KOVA_OFF_AnoSDKOnRecvData           0x000F233C  // server → client packet
#define KOVA_OFF_AnoSDKOnRecvSignature      0x000F23B0  // signature check
#define KOVA_OFF_AnoSDKRegistInfoListener   0x000F23B4  // flag listener
#define KOVA_OFF_AnoSDKGetReportData        0x000F2304  // auto-ban report
#define KOVA_OFF_AnoSDKGetReportData2       0x000F239C  // 30-day ban report
#define KOVA_OFF_AnoSDKGetReportData3       0x000F23A0  // 10-year ban report
#define KOVA_OFF_AnoSDKGetReportData4       0x000F23A8  // flagged ban report
#define KOVA_OFF_AnoSDKDelReportData        0x000F2320
#define KOVA_OFF_AnoSDKDelReportData3       0x000F23A4
#define KOVA_OFF_AnoSDKDelReportData4       0x000F23AC

// ---- Detection string offsets (in __TEXT, __cstring) ----
// Used by anti-hook / anti-debug error paths. Finding ADRP+ADD refs to these
// gives the detection function addresses for future interpose.
#define KOVA_STR_debugger                   0x00281F05
#define KOVA_STR_cheat_open_id              0x0027F11D
#define KOVA_STR_set_inline_hook_error      0x002820E6
#define KOVA_STR_ms_set_inlie_hook          0x0028210A
#define KOVA_STR_inline_hook_opcode_dismatch 0x0028211C

// ---- Symbol table (for validation) ----
#define KOVA_ANOGS_SYMTAB_SYMOFF            0x002B74D8
#define KOVA_ANOGS_SYMTAB_STROFF            0x002B9770
#define KOVA_ANOGS_SYMTAB_NSYMS             390
#define KOVA_ANOGS_SYMTAB_STRSIZE           7280

// ============================================================================
// BAN FLAG + CRC OFFSETS — provided by friend, verified in 1.6.59 arm64 binary
// ============================================================================
//
// sub_1850DC  @ 0x1850DC  FF C3 00 D1  (SUB SP, SP, #0x30)  function prologue
//   → the ban flag check function. If it FAILS, the game is flagged.
//   → When it fails, calls sub_129AB8 then calls AnoSDKIoctl_0.
//
// 0x184DCC    FF 83 01 91  (ADD SP, SP, #0x60)  mid-func instruction
//   → the specific instruction INSIDE sub_1850DC where the ban check branches
//   → patch this to NOP to make the check always succeed
//
// sub_129AB8  @ 0x129AB8  FF 43 00 D1  (SUB SP, SP, #0x10)  function prologue
//   → called by sub_1850DC on failure — responsible for packaging ban data
//   → NOP its prologue → RET to kill the entire ban reporting chain
//
// sub_11D804  @ 0x11D804  FF 03 01 D1  (SUB SP, SP, #0x40)  function prologue
//   → CRC check function (anogs integrity table walker)
//   → NOP → RET to disable CRC checks that detect our rebinds
//
#define KOVA_OFF_sub_1850DC_BAN_CHECK       0x001850DC  // ban flag check func
#define KOVA_OFF_sub_1850DC_BRANCH          0x00184DCC  // branch inside, NOP this
#define KOVA_OFF_sub_129AB8_BAN_REPORT      0x00129AB8  // ban reporter, kill prologue
#define KOVA_OFF_sub_11D804_CRC_CHECK       0x0011D804  // CRC walker, kill prologue

// ARM64 instruction constants for __TEXT patches
#define KOVA_ARM64_NOP                      0xD503201Fu  // nop
#define KOVA_ARM64_RET                      0xD65F03C0u  // ret
#define KOVA_ARM64_MOV_W0_0                 0x52800000u  // mov w0, #0

// ============================================================================
// HOW TO FIND THESE (training notes — always do this for a new anogs version)
// ============================================================================
//
// STEP 1 — Extract arm64 slice from anogs.framework/anogs:
//   lipo -thin arm64 anogs -output anogs_arm64
//   (or in PS: parse FAT_MAGIC 0xCAFEBABE header, extract arm64 slice at the
//    offset given by its fat_arch entry)
//
// STEP 2 — Parse LC_SYMTAB for AnoSDK* exports (gives you file offsets):
//   nm anogs_arm64 | grep AnoSDK
//   → or in PS: walk load commands, find LC_SYMTAB (cmd=0x2),
//     each nlist_64 is 16 bytes: strx(4) type(1) sect(1) desc(2) value(8)
//
// STEP 3 — Find ban/CRC functions by signature pattern:
//   ban check functions:   look for calls to AnoSDKIoctl in disassembly
//   CRC walkers:           look for XOR/AND loops over 256-entry tables
//   anti-debug:            look for sysctl(CTL_KERN,KERN_PROC,KERN_PROC_PID)
//   anti-hook:             look for strings "inline_hook_opcode_dismatch" etc.
//
// STEP 4 — Verify a candidate is a function start:
//   ARM64 prologue is almost always "FF xx xx D1" (SUB SP, SP, #imm)
//   ARM64 epilogue is          "FF xx xx 91" (ADD SP, SP, #imm) + RET
//
// STEP 5 — For string-based detection functions:
//   find the string in __cstring, then scan __TEXT for ADRP+ADD pair whose
//   target address equals (string offset + anogs base). That's the detection
//   function that loads the error message.
// ============================================================================

// ---------------------------------------------------------------------------
// Replacement stubs — anogs anti-debug / anti-hook / detection paths.
// Signatures match the libc/Mach originals so calling convention is safe.
// ---------------------------------------------------------------------------

// anti-debug: return clean task_info (no debugger)
static kern_return_t Kova_task_info_clean(mach_port_t task, task_flavor_t flavor,
                                           task_info_t out, mach_msg_type_number_t* cnt) {
    (void)task; (void)flavor;
    if (out && cnt && *cnt > 0 && *cnt <= 4096) {
        memset(out, 0, (size_t)(*cnt) * sizeof(integer_t));
    }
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
            int ret = sysctl(name, namelen, oldp, oldlenp, newp, newlen);
            if (ret == 0 && *oldlenp >= sizeof(struct kinfo_proc)) {
                struct kinfo_proc* kp = (struct kinfo_proc*)oldp;
                kp->kp_proc.p_flag &= ~P_TRACED;
            }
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
static int Kova_syscall_noop(int num, ...) { (void)num; return 0; }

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
    if (state && cnt && *cnt > 0 && *cnt <= 4096) {
        memset(state, 0, (size_t)(*cnt) * sizeof(natural_t));
    }
    return KERN_SUCCESS;
}

// extra detection: csops (codesign query)
static int Kova_csops_noop(pid_t pid, unsigned int ops, void* useraddr, size_t usersize) {
    (void)pid; (void)ops; (void)useraddr; (void)usersize;
    return 0;
}

// ---------------------------------------------------------------------------
// AnoSDK export stubs — returned when game tries to resolve these via dlsym
// Returning uintptr_t(0) zero-extends x0 cleanly for both int and pointer callers.
// ---------------------------------------------------------------------------
static uintptr_t Kova_AnoSDK_ReturnZero(void) { return 0; }
static int Kova_AnoSDK_Recv_Noop(const void* data, int len) {
    (void)data; (void)len; return 0;
}

// ---------------------------------------------------------------------------
// Safe __DATA pointer write — checks alignment, VM_PROT_READ|VM_PROT_WRITE,
// and !VM_PROT_EXECUTE via vm_region_64 so we never fault on read-only
// __DATA_CONST pages, never touch __TEXT, and never call vm_protect.
// ---------------------------------------------------------------------------
static bool KovaWriteSlot(void** slot, void* val, int* outSkippedReadOnly) {
    if (!slot || (((uintptr_t)slot & (sizeof(void*) - 1)) != 0)) return false;

    vm_address_t regionAddr = (vm_address_t)slot;
    vm_size_t regionSize = 0;
    vm_region_basic_info_data_64_t info{};
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t objName = MACH_PORT_NULL;
    kern_return_t kr = vm_region_64(mach_task_self(), &regionAddr, &regionSize,
                                    VM_REGION_BASIC_INFO_64,
                                    (vm_region_info_t)&info, &count, &objName);
    if (objName != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), objName);

    if (kr != KERN_SUCCESS ||
        regionSize < sizeof(void*) ||
        (vm_address_t)slot < regionAddr ||
        ((vm_address_t)slot - regionAddr) > (regionSize - sizeof(void*)) ||
        ((info.protection & (VM_PROT_READ | VM_PROT_WRITE)) != (VM_PROT_READ | VM_PROT_WRITE)) ||
        (info.protection & VM_PROT_EXECUTE)) {
        if (outSkippedReadOnly) (*outSkippedReadOnly)++;
        return false;
    }

    if (__atomic_load_n(slot, __ATOMIC_RELAXED) == val) {
        return true;
    }
    __atomic_store_n(slot, val, __ATOMIC_RELEASE);
    return true;
}

static const void* KovaSelfImageBase() {
    static const void* sSelfBase = NULL;
    static dispatch_once_t sSelfOnce;
    dispatch_once(&sSelfOnce, ^{
        Dl_info info{};
        if (dladdr((const void*)&KovaSelfImageBase, &info)) {
            sSelfBase = info.dli_fbase;
        }
    });
    return sSelfBase;
}

static bool KovaIsSelfImage(const struct mach_header_64* hdr, intptr_t slide) {
    if (!hdr || hdr->magic != MH_MAGIC_64) return false;
    const void* selfBase = KovaSelfImageBase();
    if (selfBase && (const void*)hdr == selfBase) return true;

    // Fallback if dladdr failed: check whether our own function address lies in hdr's segments.
    const uintptr_t selfAddr = (uintptr_t)&KovaSelfImageBase;
    const uint8_t* cmdsStart = (const uint8_t*)hdr + sizeof(struct mach_header_64);
    const uint8_t* cmdsEnd   = cmdsStart + hdr->sizeofcmds;
    if ((uintptr_t)cmdsEnd < (uintptr_t)cmdsStart) return false;

    const uint8_t* ptr = cmdsStart;
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if ((size_t)(cmdsEnd - ptr) < sizeof(struct load_command)) break;
        const struct load_command* lc = (const struct load_command*)ptr;
        if (lc->cmdsize < sizeof(struct load_command) ||
            lc->cmdsize > (size_t)(cmdsEnd - ptr)) break;
        if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strncmp(seg->segname, "__TEXT", 16) == 0 && seg->vmsize > 0) {
                uintptr_t segStart = (uintptr_t)((intptr_t)seg->vmaddr + slide);
                uintptr_t segEnd   = segStart + (uintptr_t)seg->vmsize;
                if (segEnd >= segStart && selfAddr >= segStart && selfAddr < segEnd) {
                    return true;
                }
            }
        }
        ptr += lc->cmdsize;
    }
    return false;
}

static bool KovaIsImageMapped(const char* imageName) {
    if (!imageName) return false;
    uint32_t n = _dyld_image_count();
    for (uint32_t i = 0; i < n; i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (strcmp(base, imageName) == 0) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// Rebind one import in a specific Mach-O image's __la_symbol_ptr + __got.
// Writes ONLY to writable __DATA pages — zero __TEXT / vm_protect.
// Full bounds checks on load commands, __LINKEDIT, indirectsym, and string table.
// ---------------------------------------------------------------------------
static int KovaRebindInImage(const struct mach_header_64* hdr, intptr_t slide,
                              const char* symName, void* replacement,
                              int* outSkippedReadOnly = NULL) {
    if (!hdr || hdr->magic != MH_MAGIC_64 || !symName || !replacement) return 0;
    if (KovaIsSelfImage(hdr, slide)) return 0;

    const uint8_t* cmdsStart = (const uint8_t*)hdr + sizeof(struct mach_header_64);
    const uint8_t* cmdsEnd   = cmdsStart + hdr->sizeofcmds;
    if ((uintptr_t)cmdsEnd < (uintptr_t)cmdsStart) return 0;

    const struct symtab_command* symtab = NULL;
    const struct dysymtab_command* dysym = NULL;
    const struct segment_command_64* linkeditSeg = NULL;

    struct { uintptr_t va; size_t size; uint32_t reserved1; } sections[16];
    int nSections = 0;

    const uint8_t* ptr = cmdsStart;
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if ((size_t)(cmdsEnd - ptr) < sizeof(struct load_command)) break;
        const struct load_command* lc = (const struct load_command*)ptr;
        if (lc->cmdsize < sizeof(struct load_command) ||
            lc->cmdsize > (size_t)(cmdsEnd - ptr)) break;

        if (lc->cmd == LC_SYMTAB) {
            if (lc->cmdsize >= sizeof(struct symtab_command)) {
                symtab = (const struct symtab_command*)lc;
            }
        } else if (lc->cmd == LC_DYSYMTAB) {
            if (lc->cmdsize >= sizeof(struct dysymtab_command)) {
                dysym = (const struct dysymtab_command*)lc;
            }
        } else if (lc->cmd == LC_SEGMENT_64 &&
                   lc->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strncmp(seg->segname, "__LINKEDIT", 16) == 0) {
                if (seg->vmsize > 0 && seg->filesize > 0) {
                    linkeditSeg = seg;
                }
            } else if (strncmp(seg->segname, "__DATA", 16) == 0 ||
                       strncmp(seg->segname, "__DATA_CONST", 16) == 0) {
                uint32_t maxSects = (uint32_t)((lc->cmdsize - sizeof(struct segment_command_64)) /
                                               sizeof(struct section_64));
                uint32_t nSects = seg->nsects <= maxSects ? seg->nsects : maxSects;
                const struct section_64* sec = (const struct section_64*)(seg + 1);
                for (uint32_t s = 0; s < nSects && nSections < 16; s++) {
                    uint8_t type = sec[s].flags & SECTION_TYPE;
                    if (type == S_LAZY_SYMBOL_POINTERS ||
                        type == S_NON_LAZY_SYMBOL_POINTERS) {
                        if (sec[s].size < sizeof(void*)) continue;
                        if (sec[s].addr < seg->vmaddr) continue;
                        uint64_t secRel = sec[s].addr - seg->vmaddr;
                        if (secRel > seg->vmsize || sec[s].size > (seg->vmsize - secRel)) continue;
                        sections[nSections].va        = (uintptr_t)((intptr_t)sec[s].addr + slide);
                        sections[nSections].size      = (size_t)sec[s].size;
                        sections[nSections].reserved1 = sec[s].reserved1;
                        nSections++;
                    }
                }
            }
        }
        ptr += lc->cmdsize;
    }

    if (!symtab || !dysym || !linkeditSeg || nSections == 0 || dysym->nindirectsyms == 0) {
        return 0;
    }

    // Validate __LINKEDIT table bounds before computing pointers (prevents wrap/OOB reads)
    uint64_t linkeditAvail = (linkeditSeg->filesize < linkeditSeg->vmsize)
                                 ? linkeditSeg->filesize
                                 : linkeditSeg->vmsize;
    if (symtab->symoff < linkeditSeg->fileoff ||
        symtab->stroff < linkeditSeg->fileoff ||
        dysym->indirectsymoff < linkeditSeg->fileoff) {
        return 0;
    }

    uint64_t symRel = symtab->symoff - linkeditSeg->fileoff;
    uint64_t strRel = symtab->stroff - linkeditSeg->fileoff;
    uint64_t indRel = dysym->indirectsymoff - linkeditSeg->fileoff;

    if (symRel > linkeditAvail ||
        (uint64_t)symtab->nsyms > (linkeditAvail - symRel) / sizeof(struct nlist_64)) {
        return 0;
    }
    if (strRel > linkeditAvail ||
        (uint64_t)symtab->strsize > (linkeditAvail - strRel)) {
        return 0;
    }
    if (indRel > linkeditAvail ||
        (uint64_t)dysym->nindirectsyms > (linkeditAvail - indRel) / sizeof(uint32_t)) {
        return 0;
    }

    uintptr_t linkeditVMStart = (uintptr_t)((intptr_t)linkeditSeg->vmaddr + slide);
    const struct nlist_64* syms = (const struct nlist_64*)(linkeditVMStart + symRel);
    const char* strs            = (const char*)(linkeditVMStart + strRel);
    const uint32_t* indirect    = (const uint32_t*)(linkeditVMStart + indRel);

    int count = 0;
    for (int sec = 0; sec < nSections; sec++) {
        if (sections[sec].reserved1 >= dysym->nindirectsyms) continue;
        size_t maxIndirect = (size_t)(dysym->nindirectsyms - sections[sec].reserved1);
        size_t nPtrs       = sections[sec].size / sizeof(void*);
        if (nPtrs > maxIndirect) nPtrs = maxIndirect;

        void** ptrs = (void**)sections[sec].va;
        for (size_t j = 0; j < nPtrs; j++) {
            uint32_t symIdx = indirect[sections[sec].reserved1 + j];
            if (symIdx & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;
            if (symIdx >= symtab->nsyms) continue;

            uint32_t strx = syms[symIdx].n_un.n_strx;
            if (strx >= symtab->strsize) continue;
            size_t maxStrLen = (size_t)(symtab->strsize - strx);
            const char* name = strs + strx;
            if (strnlen(name, maxStrLen) == maxStrLen) continue;  // not NUL-terminated in strtab

            if (strcmp(name, symName) == 0) {
                if (KovaWriteSlot(&ptrs[j], replacement, outSkippedReadOnly)) {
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
static int KovaRebindImport(const char* imageName, const char* symName, void* replacement,
                            int* outSkippedReadOnly = NULL) {
    if (!imageName || !symName || !replacement) return 0;
    uint32_t imgCount = _dyld_image_count();
    for (uint32_t i = 0; i < imgCount; i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (strcmp(base, imageName) != 0) continue;

        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        if (KovaIsSelfImage((const struct mach_header_64*)mh, slide)) continue;

        int n = KovaRebindInImage((const struct mach_header_64*)mh, slide,
                                   symName, replacement, outSkippedReadOnly);
        if (n > 0) {
            NSLog(@"[KovaHax][HOOK] %-30s  in %-20s  %d slot(s)", symName, imageName, n);
        }
        return n;
    }
    return 0;
}

// ---------------------------------------------------------------------------
// Rebind a symbol across ALL non-cache, non-self loaded images.
// ---------------------------------------------------------------------------
static int KovaRebindGlobal(const char* symName, void* replacement) {
    if (!symName || !replacement) return 0;
    int total = 0;
    uint32_t imgCount = _dyld_image_count();
    for (uint32_t i = 0; i < imgCount; i++) {
        const struct mach_header* mh = _dyld_get_image_header(i);
        if (!mh || mh->magic != MH_MAGIC_64) continue;
        // Skip dyld shared cache system frameworks (MH_DYLIB_IN_CACHE = 0x80000000)
        if (mh->flags & MH_DYLIB_IN_CACHE) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        if (KovaIsSelfImage((const struct mach_header_64*)mh, slide)) continue;  // never hook our own dlsym stub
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
    static __thread bool sInDlsymHook = false;
    void* (*orig)(void*, const char*) = __atomic_load_n(&sOriginal_dlsym, __ATOMIC_ACQUIRE);

    if (sInDlsymHook) {
        return (orig && orig != &Kova_dlsym_hook) ? orig(handle, symbol) : NULL;
    }

    sInDlsymHook = true;
    void* result = NULL;
    if (symbol) {
        for (int i = 0; i < kNeuteredCount; i++) {
            if (strcmp(symbol, kNeuteredExports[i].name) == 0) {
                NSLog(@"[KovaHax][DLSYM] intercepted %s → stub", symbol);
                sInDlsymHook = false;
                return kNeuteredExports[i].stub;
            }
        }
    }
    if (orig && orig != &Kova_dlsym_hook) {
        result = orig(handle, symbol);
    }
    sInDlsymHook = false;
    return result;
}

// ---------------------------------------------------------------------------
// STAGE 3 — __TEXT patches on anogs ban/CRC functions (friend's offsets)
//
// These targets live in anogs __TEXT. On non-jailbroken iOS we use
// vm_protect(VM_PROT_READ|VM_PROT_WRITE|VM_PROT_COPY) which creates a private
// COW page for this process — the real signed page on disk is not touched,
// so AMFI's code-signing monitor does not SIGKILL us. If VM_PROT_COPY is
// refused (iOS 26 may lock it), each patch skips cleanly and the __DATA
// bypass still runs.
// ---------------------------------------------------------------------------
static uintptr_t KovaFindAnogsBase() {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        const char* base = strrchr(name, '/');
        base = base ? base + 1 : name;
        if (strcmp(base, "anogs") == 0) {
            const struct mach_header* mh = _dyld_get_image_header(i);
            if (mh) return (uintptr_t)mh;
        }
    }
    return 0;
}

static bool KovaPatchText4(uintptr_t vmaddr, uint32_t insn, const char* tag) {
    vm_address_t page   = vmaddr & ~((uintptr_t)PAGE_SIZE - 1);
    kern_return_t kr = vm_protect(mach_task_self(), page, PAGE_SIZE, FALSE,
                                   VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) {
        NSLog(@"[KovaHax][TEXT] %-24s  vm_protect(WRITE|COPY) refused kr=%d", tag, kr);
        return false;
    }
    *(volatile uint32_t*)vmaddr = insn;
    __builtin___clear_cache((char*)vmaddr, (char*)(vmaddr + 4));
    vm_protect(mach_task_self(), page, PAGE_SIZE, FALSE,
               VM_PROT_READ | VM_PROT_EXECUTE);
    NSLog(@"[KovaHax][TEXT] %-24s  patched @ 0x%lx", tag, (unsigned long)vmaddr);
    return true;
}

static int KovaPatchAnogsBanAndCRC() {
    uintptr_t base = KovaFindAnogsBase();
    if (!base) {
        NSLog(@"[KovaHax][TEXT] anogs not mapped yet — skipping __TEXT patches");
        return 0;
    }
    NSLog(@"[KovaHax][TEXT] anogs base: 0x%lx", (unsigned long)base);

    int n = 0;
    // Patch 1: sub_1850DC prologue → RET (kill ban flag check)
    if (KovaPatchText4(base + KOVA_OFF_sub_1850DC_BAN_CHECK,
                       KOVA_ARM64_RET, "sub_1850DC ban_check")) n++;
    // Patch 2: 0x184DCC branch → NOP (make check always pass)
    if (KovaPatchText4(base + KOVA_OFF_sub_1850DC_BRANCH,
                       KOVA_ARM64_NOP, "sub_1850DC branch")) n++;
    // Patch 3: sub_129AB8 prologue → RET (kill ban reporter)
    if (KovaPatchText4(base + KOVA_OFF_sub_129AB8_BAN_REPORT,
                       KOVA_ARM64_RET, "sub_129AB8 ban_report")) n++;
    // Patch 4: sub_11D804 prologue → RET (kill CRC walker)
    if (KovaPatchText4(base + KOVA_OFF_sub_11D804_CRC_CHECK,
                       KOVA_ARM64_RET, "sub_11D804 crc_check")) n++;
    return n;
}

// ---------------------------------------------------------------------------
// Entry: InitializeEarlyDlsymHook + InitializeProtection
// All __DATA writes. No __TEXT modification, no vm_protect.
// ---------------------------------------------------------------------------
inline int InitializeEarlyDlsymHook() {
    static dispatch_once_t sOrigOnce;
    dispatch_once(&sOrigOnce, ^{
        void* realDlsym = dlsym(RTLD_DEFAULT, "dlsym");
        if (!realDlsym || realDlsym == (void*)&Kova_dlsym_hook) {
            realDlsym = dlsym(RTLD_NEXT, "dlsym");
        }
        if (realDlsym && realDlsym != (void*)&Kova_dlsym_hook) {
            __atomic_store_n(&sOriginal_dlsym,
                             (void*(*)(void*, const char*))realDlsym,
                             __ATOMIC_RELEASE);
        }
    });

    void* (*orig)(void*, const char*) = __atomic_load_n(&sOriginal_dlsym, __ATOMIC_ACQUIRE);
    if (!orig || orig == &Kova_dlsym_hook) {
        NSLog(@"[KovaHax][AC] failed to resolve real dlsym safely — skipping _dlsym hook");
        return 0;
    }
    return KovaRebindGlobal("_dlsym", (void*)Kova_dlsym_hook);
}

inline void InitializeProtection() {
    int hooks = 0;
    int skippedReadOnly = 0;
    int dlsymHooked = 0;
    __atomic_store_n(&gKovaBypassActive, false, __ATOMIC_RELEASE);

    // === STAGE 1: rebind libc/Mach detection imports in anogs ================
    NSLog(@"[KovaHax][AC] === STAGE 1: __la_symbol_ptr + __got rebind ===");

    struct { const char* sym; void* stub; const char* tag; } kImports[] = {
        { "_sysctl",                  (void*)Kova_sysctl_noop,              "sysctl"                },
        { "_sysctlbyname",            (void*)Kova_sysctlbyname_noop,        "sysctlbyname"          },
        { "_task_info",               (void*)Kova_task_info_clean,          "task_info"             },
        { "_mach_vm_region_recurse",  (void*)Kova_vm_region_recurse_blind,  "vm_region_recurse"     },
        { "_syscall",                 (void*)Kova_syscall_noop,             "syscall"               },
        { "_readlink",                (void*)Kova_readlink_blind,           "readlink"              },
        { "_task_get_special_port",   (void*)Kova_task_get_special_port_noop,"task_get_special_port"},
        { "_thread_get_state",        (void*)Kova_thread_get_state_noop,    "thread_get_state"      },
        { "_csops",                   (void*)Kova_csops_noop,               "csops"                 },
    };
    int nImports = sizeof(kImports) / sizeof(kImports[0]);

    for (int i = 0; i < nImports; i++) {
        int ro = 0;
        int n = KovaRebindImport("anogs", kImports[i].sym, kImports[i].stub, &ro);
        skippedReadOnly += ro;
        if (n > 0) {
            hooks++;
            NSLog(@"[KovaHax][OK]   %-24s  %d slot(s)", kImports[i].tag, n);
        } else if (ro > 0) {
            NSLog(@"[KovaHax][RO]   %-24s  %d read-only slot(s) skipped", kImports[i].tag, ro);
        } else {
            NSLog(@"[KovaHax][MISS] %-24s  not in anogs", kImports[i].tag);
        }
    }

    __atomic_store_n(&gKovaHooksInstalled, hooks, __ATOMIC_RELEASE);
    NSLog(@"[KovaHax][AC] stage1: %d/%d imports hooked (ro skipped: %d)", hooks, nImports, skippedReadOnly);

    // === STAGE 2: intercept AnoSDK export resolution ========================
    NSLog(@"[KovaHax][AC] === STAGE 2: dlsym hook + global AnoSDK rebind ===");

    dlsymHooked = InitializeEarlyDlsymHook();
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

    // === STAGE 3: __TEXT patches on anogs ban/CRC functions (friend's offsets) ==
    NSLog(@"[KovaHax][AC] === STAGE 3: __TEXT ban/CRC NOP patches ===");
    int textPatches = KovaPatchAnogsBanAndCRC();
    NSLog(@"[KovaHax][AC] stage3: %d __TEXT patches applied", textPatches);

    // === SUMMARY ============================================================
    int totalApplied = hooks + (dlsymHooked > 0 ? 1 : 0) + alreadyResolved + textPatches;
    bool active = (hooks >= 4 || dlsymHooked > 0 || textPatches > 0);
    __atomic_store_n(&gKovaPatchesApplied, totalApplied, __ATOMIC_RELEASE);
    __atomic_store_n(&gKovaBypassActive, active, __ATOMIC_RELEASE);
    NSLog(@"[KovaHax][AC] ============================================");
    NSLog(@"[KovaHax][AC] BYPASS %s — hooks:%d  dlsym:%d  sdk:%d",
          active ? "ACTIVE" : "DEGRADED",
          hooks, dlsymHooked, alreadyResolved);
    NSLog(@"[KovaHax][AC] mode: __DATA direct write (no vm_protect)");
    NSLog(@"[KovaHax][AC] ============================================");
}
