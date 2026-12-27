#pragma once
// ============================================================================
// Phase 4 — anogs bypass (hardened, fail-closed)
// Target: CODM iOS 1.6.59 anogs.framework/anogs (arm64)
//
// Discipline:
//   * Every patch is logged with category + file-offset + success/fail.
//   * No patch retry — if MemoryPatch returns false, we log and move on.
//   * No shotgun. Only documented sites for this specific anogs build.
//
// Call once from Tweak.xm after dlopen(anogs) succeeds.
// The caller MUST keep KOVA_SAFE_MODE = 1 until Phase 1-3 verified on device.
// ============================================================================
#include "KittyMemory/MemoryPatch.h"
#import <Foundation/Foundation.h>

// Number of patches considered "applied" when every Modify() returned true.
#ifdef __cplusplus
extern "C" {
#endif
extern int gKovaPatchesApplied;
#ifdef __cplusplus
}
#endif

// Each patch returns true on success, false on failure.
// Logs category + offset for console debugging.
static inline bool KPatch(const char* category,
                          uintptr_t off,
                          const char* hex) {
    bool ok = MemoryPatch::createWithHex("anogs", off, hex).Modify();
    NSLog(@"[KovaHax][AC] %s  anogs+0x%lX  %s",
          ok ? "OK " : "FAIL",
          (unsigned long)off, category);
    return ok;
}

inline void InitializeProtection() {
    int ok = 0;

    // --------------------------------------------------------------- recv-sig
    if (KPatch("recv-sig    (OnRecvData RET0)",      0x0F233C, "00 00 80 52 C0 03 5F D6")) ok++;
    if (KPatch("recv-sig    (OnRecvSignature RET0)", 0x02EBF0, "00 00 80 52 C0 03 5F D6")) ok++;

    // ------------------------------------------------------------- report-hold
    if (KPatch("report-hold (GetReportData  RET0)",  0x0F2304, "00 00 80 D2 C0 03 5F D6")) ok++;
    if (KPatch("report-hold (GetReportData2 RET0)",  0x025C00, "00 00 80 D2 C0 03 5F D6")) ok++;
    if (KPatch("report-hold (GetReportData3 RET0)",  0x02EAD0, "00 00 80 D2 C0 03 5F D6")) ok++;
    if (KPatch("report-hold (GetReportData4 RET0)",  0x02EB9C, "00 00 80 D2 C0 03 5F D6")) ok++;
    if (KPatch("report-hold (DelReportData  RET )",  0x0F2320, "C0 03 5F D6")) ok++;
    if (KPatch("report-hold (DelReportData3 RET )",  0x02EB08, "C0 03 5F D6")) ok++;
    if (KPatch("report-hold (DelReportData4 RET )",  0x02EBD8, "C0 03 5F D6")) ok++;

    // --------------------------------------------------------------- crash-kill
    if (KPatch("crash-kill  (NOP BL _kill)",         0x026A9C, "1F 20 03 D5")) ok++;
    if (KPatch("crash-kill  (NOP BL _exit)",         0x09EC48, "1F 20 03 D5")) ok++;

    // ----------------------------------------------------------------- ban-10y
    if (KPatch("ban-10y     (NOP BL __memcpy_chk)",  0x185D7C, "1F 20 03 D5")) ok++;

    // ------------------------------------------------------------- canary-stub
    if (KPatch("canary-stub (__stack_chk_fail -> RET)", 0x2418A0, "C0 03 5F D6 1F 20 03 D5 1F 20 03 D5")) ok++;
    if (KPatch("canary-stub (__cxa_guard_abort -> RET)", 0x24181C, "C0 03 5F D6 1F 20 03 D5 1F 20 03 D5")) ok++;

    gKovaPatchesApplied = ok;
    NSLog(@"[KovaHax][AC] applied %d/14 patches", ok);
}
