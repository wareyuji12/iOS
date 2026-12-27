#pragma once
// ============================================================================
// KovaHax anogs bypass — robust hook + file-offset hybrid
// Target: anogs 1.6.59 (fat Mach-O, arm64 slice @ file 0x244000)
//
// Three-stage defense:
//
//   STAGE 1 (hook)   — Rebind anogs's __la_symbol_ptr table.
//                      One 8-byte pointer swap kills ALL callsites of a libc
//                      import at once. 720 stack_chk_fail disappear with one
//                      write. Works regardless of __stubs codesign strictness
//                      because __DATA.__la_symbol_ptr is always writable.
//
//   STAGE 2 (AnoSDK) — Resolve _AnoSDKOnRecvSignature etc. via dlsym and
//                      overwrite the first 8 bytes with `MOV W0,#0 ; RET`.
//                      Blocks server-pushed ban flags at the client entry.
//
//   STAGE 3 (patch)  — File-offset NOP of the 9 named ban-escalation BL
//                      callsites that do NOT go through __la_symbol_ptr
//                      (direct kill / exit / memcpy_chk / task_info / syscall).
//                      These are the only patches that still need file offsets.
//
// What this does NOT do:
//   * Does NOT patch _AnoSDKIoctl / _AnoSDKOnRecvData — those must round-trip
//     or the server flags the account for "missing ack".
//   * Does NOT patch anogs's own __text pages beyond the 9 named sites.
// ============================================================================
#include "KittyMemory/KittyMemory.h"
#include "KittyMemory/MemoryPatch.h"
#import  <Foundation/Foundation.h>
#import  <mach-o/dyld.h>
#import  <mach-o/loader.h>
#import  <mach-o/nlist.h>
#import  <dlfcn.h>
#import  <string.h>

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
// Replacement stubs. Every anogs-triggered crash path lands in one of these.
// Signatures match the libc originals so the calling convention is safe.
// ---------------------------------------------------------------------------
static int  Kova_kill_noop(pid_t pid, int sig)              { (void)pid; (void)sig; return 0; }
static void Kova_exit_noop(int status)                      { (void)status; }
static void Kova_abort_noop(void)                           { }
static void Kova_stack_chk_fail_noop(void)                  { }
static void Kova_cxa_guard_abort_noop(void* guard)          { (void)guard; }
static void Kova_assert_rtn_noop(const char* func, const char* file, int line, const char* msg) {
    (void)func; (void)file; (void)line; (void)msg;
}
static int  Kova_sysctl_noop(int* name, unsigned int namelen, void* oldp,
                              size_t* oldlenp, void* newp, size_t newlen) {
    (void)name; (void)namelen; (void)oldp; (void)oldlenp; (void)newp; (void)newlen;
    return 0;
}
static int  Kova_sysctlbyname_noop(const char* name, void* oldp, size_t* oldlenp,
                                    void* newp, size_t newlen) {
    (void)name; (void)oldp; (void)oldlenp; (void)newp; (void)newlen;
    return 0;
}
// For memcpy_chk, actually perform the copy (anogs relies on it to move data)
// but skip the overflow abort. dest + src + len + dstlen.
static void* Kova_memcpy_chk_passthru(void* dst, const void* src, size_t len, size_t dstlen) {
    (void)dstlen;
    return memcpy(dst, src, len);
}
// task_info: return "no debugger attached"
static int  Kova_task_info_clean(void* task, unsigned int flavor, void* out, unsigned int* count) {
    (void)task; (void)flavor;
    if (out && count && *count >= 4) {
        memset(out, 0, (*count) * 4);
    }
    return 0;
}
// mach_vm_region_recurse: pretend "no region" so hook-scan finds nothing
static int  Kova_vm_region_recurse_blind(void* task, uint64_t* address, uint64_t* size,
                                          int* depth, int* info, unsigned int* infoCnt) {
    (void)task; (void)address; (void)size; (void)depth; (void)info; (void)infoCnt;
    return 1; // KERN_INVALID_ADDRESS — tells caller "no mapping here"
}
// syscall: pretend ptrace / sigaction call returned 0
static long Kova_syscall_noop(int num, ...) { (void)num; return 0; }
// readlink: clean length
static ssize_t Kova_readlink_blind(const char* path, char* buf, size_t sz) {
    (void)path; if (buf && sz) buf[0] = 0; return 0;
}

// ---------------------------------------------------------------------------
// Rebind one import by name. Walks anogs's LC_SYMTAB + DYSYMTAB + indirect
// symbol table to find the __la_symbol_ptr slot for `symName`, then overwrites
// that 8-byte pointer with `replacement`. Returns true on success.
// ---------------------------------------------------------------------------
static bool KovaRebindImport(const char* symName, void* replacement) {
    const struct mach_header_64* hdr = KittyMemory::getBaseAddressByName("anogs");
    if (!hdr) return false;
    intptr_t slide = 0;
    // Find slide by scanning dyld's loaded images
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const struct mach_header* mh = _dyld_get_image_header(i);
        if ((const void*)mh == (const void*)hdr) {
            slide = _dyld_get_image_vmaddr_slide(i);
            break;
        }
    }

    // Walk load commands to find LC_SYMTAB, LC_DYSYMTAB, __la_symbol_ptr section
    const struct load_command* lc = (const struct load_command*)((const uint8_t*)hdr + sizeof(struct mach_header_64));
    const struct symtab_command* symtab = NULL;
    const struct dysymtab_command* dysym = NULL;
    uintptr_t linkedit_base = 0;
    uintptr_t laSymPtrVA = 0;
    size_t    laSymPtrSize = 0;
    uint32_t  laSymPtrReserved1 = 0;

    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if (lc->cmd == LC_SYMTAB)       symtab = (const struct symtab_command*)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysym = (const struct dysymtab_command*)lc;
        else if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64* seg = (const struct segment_command_64*)lc;
            if (strcmp(seg->segname, "__LINKEDIT") == 0) {
                linkedit_base = (uintptr_t)(seg->vmaddr + slide - seg->fileoff);
            }
            const struct section_64* sec = (const struct section_64*)(seg + 1);
            for (uint32_t s = 0; s < seg->nsects; s++) {
                if (strcmp(sec[s].sectname, "__la_symbol_ptr") == 0) {
                    laSymPtrVA        = sec[s].addr + slide;
                    laSymPtrSize      = sec[s].size;
                    laSymPtrReserved1 = sec[s].reserved1;
                }
            }
        }
        lc = (const struct load_command*)((const uint8_t*)lc + lc->cmdsize);
    }
    if (!symtab || !dysym || !linkedit_base || !laSymPtrVA) return false;

    const struct nlist_64* syms = (const struct nlist_64*)(linkedit_base + symtab->symoff);
    const char* strs            = (const char*)(linkedit_base + symtab->stroff);
    const uint32_t* indirect    = (const uint32_t*)(linkedit_base + dysym->indirectsymoff);

    size_t nPtrs = laSymPtrSize / 8;
    void** ptrs = (void**)laSymPtrVA;

    for (size_t i = 0; i < nPtrs; i++) {
        uint32_t symIdx = indirect[laSymPtrReserved1 + i];
        if (symIdx == 0x80000000u /*INDIRECT_SYMBOL_ABS*/ ||
            symIdx == 0x40000000u /*INDIRECT_SYMBOL_LOCAL*/ ||
            symIdx == (0x80000000u|0x40000000u)) continue;
        const char* name = strs + syms[symIdx].n_un.n_strx;
        if (strcmp(name, symName) == 0) {
            void* old = ptrs[i];
            if (KittyMemory::memWrite(&ptrs[i], &replacement, sizeof(void*))) {
                NSLog(@"[KovaHax][HOOK] %-30s  %p -> %p  OK", symName, old, replacement);
                return true;
            }
            NSLog(@"[KovaHax][HOOK] %-30s  WRITE FAIL",  symName);
            return false;
        }
    }
    NSLog(@"[KovaHax][HOOK] %-30s  NOT FOUND", symName);
    return false;
}

// ---------------------------------------------------------------------------
// Resolve an AnoSDK export via dlsym and overwrite first 8 bytes with
// `MOV W0,#0 ; RET` so the function short-circuits to return 0.
// ---------------------------------------------------------------------------
static bool KovaNeuterExport(const char* sym) {
    void* fn = dlsym(RTLD_DEFAULT, sym);
    if (!fn) {
        NSLog(@"[KovaHax][NEUT] %-28s  dlsym MISS", sym);
        return false;
    }
    // MOV W0,#0  = 0x52800000   RET = 0xD65F03C0
    static const uint8_t bytes[8] = { 0x00,0x00,0x80,0x52, 0xC0,0x03,0x5F,0xD6 };
    bool ok = KittyMemory::memWrite(fn, bytes, 8);
    NSLog(@"[KovaHax][NEUT] %-28s  @%p  %s", sym, fn, ok ? "OK" : "FAIL");
    return ok;
}

// ---------------------------------------------------------------------------
// Entry: InitializeProtection
// Three stages, logged independently. Each stage is fail-soft: one failure
// does not block the rest.
// ---------------------------------------------------------------------------
inline void InitializeProtection() {
    int hooks = 0, neuters = 0, patches = 0;
    gKovaBypassActive = false;

    // === STAGE 1: hook libc imports anogs uses to self-destruct ===========
    NSLog(@"[KovaHax][AC] === STAGE 1: __la_symbol_ptr rebind ===");
    if (KovaRebindImport("_kill",                   (void*)Kova_kill_noop))           hooks++;
    if (KovaRebindImport("_exit",                   (void*)Kova_exit_noop))           hooks++;
    if (KovaRebindImport("_abort",                  (void*)Kova_abort_noop))          hooks++;
    if (KovaRebindImport("___stack_chk_fail",       (void*)Kova_stack_chk_fail_noop)) hooks++;
    if (KovaRebindImport("___assert_rtn",           (void*)Kova_assert_rtn_noop))     hooks++;
    if (KovaRebindImport("___cxa_guard_abort",      (void*)Kova_cxa_guard_abort_noop))hooks++;
    if (KovaRebindImport("___memcpy_chk",           (void*)Kova_memcpy_chk_passthru))hooks++;
    if (KovaRebindImport("_sysctl",                 (void*)Kova_sysctl_noop))         hooks++;
    if (KovaRebindImport("_sysctlbyname",           (void*)Kova_sysctlbyname_noop))   hooks++;
    if (KovaRebindImport("_task_info",              (void*)Kova_task_info_clean))     hooks++;
    if (KovaRebindImport("_mach_vm_region_recurse", (void*)Kova_vm_region_recurse_blind)) hooks++;
    if (KovaRebindImport("_syscall",                (void*)Kova_syscall_noop))        hooks++;
    if (KovaRebindImport("_readlink",               (void*)Kova_readlink_blind))      hooks++;

    gKovaHooksInstalled = hooks;
    NSLog(@"[KovaHax][AC] stage1 hooks: %d/13", hooks);

    // === STAGE 2: neuter AnoSDK server-flag ingest entries ===============
    NSLog(@"[KovaHax][AC] === STAGE 2: AnoSDK export neutralize ===");
    // Only neutralize the ones that CAN set ban flags without breaking comms:
    //   OnRecvSignature   = server-pushed anti-cheat verdicts
    //   GetReportData*    = client->server flag reports (keep server blind)
    //   DelReportData*    = post-send cleanup, safe to short-circuit
    //   RegistInfoListener= ban-notify callback registration
    if (KovaNeuterExport("AnoSDKOnRecvSignature")) neuters++;
    if (KovaNeuterExport("AnoSDKGetReportData"))   neuters++;
    if (KovaNeuterExport("AnoSDKGetReportData2"))  neuters++;
    if (KovaNeuterExport("AnoSDKGetReportData3"))  neuters++;
    if (KovaNeuterExport("AnoSDKGetReportData4"))  neuters++;
    if (KovaNeuterExport("AnoSDKDelReportData"))   neuters++;
    if (KovaNeuterExport("AnoSDKDelReportData3"))  neuters++;
    if (KovaNeuterExport("AnoSDKDelReportData4"))  neuters++;
    if (KovaNeuterExport("AnoSDKRegistInfoListener")) neuters++;
    NSLog(@"[KovaHax][AC] stage2 neuters: %d/9", neuters);

    // === STAGE 3: file-offset NOP of named kill paths =====================
    // Only patches not addressable via __la_symbol_ptr (direct inline, not
    // through stub). These are backup — stage 1 should already catch them.
    NSLog(@"[KovaHax][AC] === STAGE 3: file-offset backup NOPs ===");
    static const struct { uintptr_t off; const char* tag; } kBackup[] = {
        { 0x26A9C,  "auto-ban kill"    },
        { 0x9EC48,  "flagged exit"     },
        { 0x185D7C, "ban-10y memcpy"   },
        { 0x77AC,   "ban-30d task_info"},
        { 0x12B984, "ban-30d get_spec" },
        { 0x1F9860, "anti-hook vmr1"   },
        { 0x209B74, "anti-hook vmr2"   },
        { 0x22028C, "anti-debug sys1"  },
        { 0x22CB54, "anti-debug sys2"  },
    };
    for (size_t i = 0; i < sizeof(kBackup)/sizeof(kBackup[0]); i++) {
        bool ok = MemoryPatch::createWithHex("anogs", kBackup[i].off, "1F 20 03 D5").Modify();
        NSLog(@"[KovaHax][AC] patch %-24s @0x%lX  %s",
              kBackup[i].tag, (unsigned long)kBackup[i].off, ok ? "OK" : "FAIL");
        if (ok) patches++;
    }
    NSLog(@"[KovaHax][AC] stage3 patches: %d/9", patches);

    // === SUMMARY ==========================================================
    gKovaPatchesApplied = hooks + neuters + patches;
    gKovaBypassActive = (hooks >= 8);  // tolerate a few hook misses
    NSLog(@"[KovaHax][AC] ============================================");
    NSLog(@"[KovaHax][AC] BYPASS %s — hooks:%d  neuters:%d  patches:%d",
          gKovaBypassActive ? "ACTIVE" : "DEGRADED",
          hooks, neuters, patches);
    NSLog(@"[KovaHax][AC] ============================================");
}
