#pragma once
// ============================================================================
// KovaHax anogs bypass — verified against anogs 1.6.59 arm64 slice
//
// Discipline:
//   * Every offset in this file was generated from the real anogs Mach-O
//     shipped in codm 1.6.59 (fat binary, arm64 slice @ file 0x244000).
//     File: anogs 1.6.59 build 6009 (uuid 4ccb5cad-...).
//   * Every BL callsite was verified to contain a BL opcode (top 6 bits 0x25)
//     targeting the expected libc stub.
//   * Every function-entry patch was verified to contain a real function
//     prologue (STP / SUB SP).
//
// What this does:
//   1. NOP the single kill/exit/memcpy_chk/task_info/task_get_special_port BLs
//      so anogs's direct "escalate ban to 10y / 30d / forever" paths become
//      no-ops. The server can still deliver a normal 3-7 day ban, but the
//      client cannot self-destruct or self-flag.
//   2. NOP every BL to ___stack_chk_fail / ___assert_rtn / ___cxa_guard_abort
//      so stack-canary + assertion + static-init aborts become no-ops.
//      (756 bulk NOPs total.)
//   3. NOP every BL to _sysctl / _sysctlbyname / _mach_vm_region_recurse /
//      _syscall that anogs uses for anti-debug / anti-hook detection.
//
// What this does NOT do:
//   * Does NOT patch _AnoSDKOnRecvData / _AnoSDKOnRecvSignature / _AnoSDKIoctl
//     dispatchers — server heartbeats must round-trip normally so the server
//     doesn't flag the account for "missing ack".
//   * Does NOT touch dlopen / dlsym — anogs legitimately loads its own modules.
//   * Does NOT patch __stubs section — iOS 26 refuses vm_protect WRITE on
//     stub pages, so stub rewrites fail. We NOP at the __text callsite instead.
// ============================================================================
#include "KittyMemory/MemoryPatch.h"
#include "KittyMemory/KittyMemory.h"
#include "CrashOffsets.h"
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
extern int gKovaPatchesApplied;
#ifdef __cplusplus
}
#endif

// ---------------------------------------------------------------------------
// KPatch: hex-based single-site patch wrapper (verbose logging).
// ---------------------------------------------------------------------------
static inline bool KPatch(const char* category,
                          uintptr_t off,
                          const char* hex) {
    bool ok = MemoryPatch::createWithHex("anogs", off, hex).Modify();
    NSLog(@"[KovaHax][AC] %s  anogs+0x%lX  %s",
          ok ? "OK " : "FAIL",
          (unsigned long)off, category);
    return ok;
}

// ---------------------------------------------------------------------------
// KNopBulk: NOP every file offset in the array. Single page unlock per site
// via KittyMemory::memWrite. Returns number of writes that succeeded.
// ---------------------------------------------------------------------------
static inline int KNopBulk(const uint32_t* offsets, int count, const char* label) {
    // ARM64 NOP = 0xD503201F little-endian = 1F 20 03 D5
    static const uint8_t NOP4[4] = { 0x1F, 0x20, 0x03, 0xD5 };
    int ok = 0;
    for (int i = 0; i < count; i++) {
        uintptr_t addr = KittyMemory::imageOffsetToAddress("anogs", offsets[i]);
        if (!addr) continue;
        if (KittyMemory::memWrite((void*)addr, NOP4, 4)) ok++;
    }
    NSLog(@"[KovaHax][AC] bulk NOP %-20s  %d/%d", label, ok, count);
    return ok;
}

// ---------------------------------------------------------------------------
// Entry: InitializeProtection
// Call once from Tweak.xm after anogs is confirmed mapped.
// ---------------------------------------------------------------------------
inline void InitializeProtection() {
    int ok = 0;

    // === DIRECT BAN-ESCALATION KILLS ====================================
    // Each one is anogs's own self-destruct path. NOP them so anogs
    // detection can fire but cannot kill the app or flag the account.

    // Auto-ban: the ONE BL _kill in anogs __text (process self-termination).
    if (KPatch("auto-ban    (NOP BL _kill)",             0x26A9C,  "1F 20 03 D5")) ok++;

    // Flagged-ban: the ONE BL _exit (clean exit used for "integrity failed").
    if (KPatch("flagged-ban (NOP BL _exit)",             0x9EC48,  "1F 20 03 D5")) ok++;

    // 10-year ban: the ONE BL ___memcpy_chk (deliberate buffer-overflow
    // abort used to tell server "client tampered -> 10y ban").
    if (KPatch("ban-10y     (NOP BL __memcpy_chk)",      0x185D7C, "1F 20 03 D5")) ok++;

    // 30-day ban (anti-debug branch): task_info / task_get_special_port.
    // When these return "debugger attached", anogs sets 30d flag.
    if (KPatch("ban-30d     (NOP BL _task_info)",        0x77AC,   "1F 20 03 D5")) ok++;
    if (KPatch("ban-30d     (NOP BL _task_get_spec)",    0x12B984, "1F 20 03 D5")) ok++;

    // Anti-hook detection: 2 BLs to _mach_vm_region_recurse used to scan
    // memory for hooks. NOP both.
    if (KPatch("anti-hook   (NOP BL _vm_region 1)",      0x1F9860, "1F 20 03 D5")) ok++;
    if (KPatch("anti-hook   (NOP BL _vm_region 2)",      0x209B74, "1F 20 03 D5")) ok++;

    // Raw syscall paths (ptrace / sigaction via syscall()). 2 callsites.
    if (KPatch("anti-debug  (NOP BL _syscall 1)",        0x22028C, "1F 20 03 D5")) ok++;
    if (KPatch("anti-debug  (NOP BL _syscall 2)",        0x22CB54, "1F 20 03 D5")) ok++;

    // === BULK CRASH-HANDLER NEUTRALIZERS ================================
    // 720 stack_chk_fail + 24 assert_rtn + 6 cxa_guard_abort + 6 sysctl/
    // sysctlbyname = 756 BLs. All NOP'd in one pass via memWrite.
    int bulkOk = KNopBulk(kCrashSites, kCrashSiteCount, "crash+anti-debug");
    ok += bulkOk;

    gKovaPatchesApplied = ok;
    NSLog(@"[KovaHax][AC] applied %d patches (9 named + %d bulk)",
          ok, bulkOk);
}
