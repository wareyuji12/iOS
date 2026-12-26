#pragma once

#include "KittyMemory/MemoryPatch.h"

// iOS CODM v1.6.59 - anogs.framework/anogs (arm64)
// 14 patches. Ghost mode + global ban + hold reports + all astral autos.

inline void InitializeProtection()
{
    // --- ghost mode + global ban (2) ---
    MemoryPatch::createWithHex("anogs", 0x0F233C, "00 00 80 52 C0 03 5F D6").Modify(); // _AnoSDKOnRecvData
    MemoryPatch::createWithHex("anogs", 0x02EBF0, "00 00 80 52 C0 03 5F D6").Modify(); // _AnoSDKOnRecvSignature

    // --- hold reports (7) ---
    MemoryPatch::createWithHex("anogs", 0x0F2304, "00 00 80 D2 C0 03 5F D6").Modify(); // _AnoSDKGetReportData
    MemoryPatch::createWithHex("anogs", 0x025C00, "00 00 80 D2 C0 03 5F D6").Modify(); // _AnoSDKGetReportData2
    MemoryPatch::createWithHex("anogs", 0x02EAD0, "00 00 80 D2 C0 03 5F D6").Modify(); // _AnoSDKGetReportData3
    MemoryPatch::createWithHex("anogs", 0x02EB9C, "00 00 80 D2 C0 03 5F D6").Modify(); // _AnoSDKGetReportData4
    MemoryPatch::createWithHex("anogs", 0x0F2320, "C0 03 5F D6").Modify();             // _AnoSDKDelReportData
    MemoryPatch::createWithHex("anogs", 0x02EB08, "C0 03 5F D6").Modify();             // _AnoSDKDelReportData3
    MemoryPatch::createWithHex("anogs", 0x02EBD8, "C0 03 5F D6").Modify();             // _AnoSDKDelReportData4

    // --- astral: fix auto-crash ---
    MemoryPatch::createWithHex("anogs", 0x026A9C, "1F 20 03 D5").Modify();             // NOP BL _kill
    MemoryPatch::createWithHex("anogs", 0x09EC48, "1F 20 03 D5").Modify();             // NOP BL _exit

    // --- astral: fix auto 10 year / auto-ban ---
    MemoryPatch::createWithHex("anogs", 0x185D7C, "1F 20 03 D5").Modify();             // NOP BL ___memcpy_chk

    // --- astral: fix ALL stack-canary auto-bans (stub nuke, 720 call sites fixed) ---
    MemoryPatch::createWithHex("anogs", 0x2418A0, "C0 03 5F D6 1F 20 03 D5 1F 20 03 D5").Modify();

    // --- bonus: C++ guard-abort stub nuke ---
    MemoryPatch::createWithHex("anogs", 0x24181C, "C0 03 5F D6 1F 20 03 D5 1F 20 03 D5").Modify();
}
