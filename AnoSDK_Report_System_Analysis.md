# AnoSDK v1.6.59 (libanogs.so) Report System Analysis

## Overview

Tencent AnoSDK (ACE/AntiGameOL) uses a multi-layered report system to collect anti-cheat telemetry from the client and send it to the server. The library exports 4 distinct report-fetching APIs and 3 corresponding delete APIs, each following a different internal path.

The entire codebase is heavily obfuscated with **Control Flow Flattening (CFF)** — functions use large switch-like state machines with integer magic constants as state variables, making direct reading difficult.

---

## Exported Report API Surface

### Report Generation

| API | Inner Function | Description |
|-----|---------------|-------------|
| `AnoSDKGetReportData` | `sub_1B286C` | Primary report — vtable dispatch via context+80 |
| `AnoSDKGetReportData2` | `sub_1B7C1C` | Complex report — counter-tracked, uses dispatch cmd 1 |
| `AnoSDKGetReportData3` | `sub_1BC370` | Multi-command report — dispatch cmds 50, 37, 103 |
| `AnoSDKGetReportData4(type)` | `sub_1BCCC4` | Type-parameterized report — dispatch cmd 59 or 106 |

### Report Deletion (Free)

| API | Inner Function |
|-----|---------------|
| `AnoSDKDelReportData` | calls `loc_1B1FE4` |
| `AnoSDKDelReportData3` | calls `sub_1BCC30` |
| `AnoSDKDelReportData4` | similar free pattern |

### Other

| API | Description |
|-----|-------------|
| `AnoSDKIoctl(cmd, data)` | Control interface — CFF wrapper, delegates to `sub_1B8F48` |
| `AnoSDKOnRecvSignature` | Server-to-client signature/command handling |
| `AnoSDKFree` | General memory free |

---

## Global State Architecture

### Central SDK Context: `qword_550300`

This is the **main SDK context struct pointer**, checked for null before virtually every operation.

| Offset | Type | Usage |
|--------|------|-------|
| +24 | Function pointer | Checked in GetReportData2 flow |
| +48 | Function pointer | Used in some report paths |
| +56 | Function pointer | Report submission (sub_1B2E30) |
| +64 | Function pointer | Alternate report submission (sub_1B31B0) |
| +80 | Function pointer | Primary report generation (GetReportData) |
| +136 | Unknown | Referenced in report flows |
| +272 | Unknown | Referenced in report flows |

### Report Tracking Globals

| Variable | Type | Purpose |
|----------|------|---------|
| `word_550260` | uint16 | Report counter/sequence ID (GetReportData2) |
| `qword_550262` | pointer | Report data pointer (GetReportData2) |
| `dword_5502F0` | int | Invocation counter, **capped at 5** |
| `byte_5502F4` | byte | Processing flag (set to 1 during report gen) |
| `byte_54FE08` | byte | Secondary state flag |
| `qword_550308` | pointer | Secondary context struct (vtable at +40) |

---

## Internal Command Dispatch: `loc_1B5D90`

A critical internal function called **~51 times** throughout the library. Acts as a command dispatcher/IPC mechanism for report operations.

### Known Command IDs

| Command ID | Used By | Purpose |
|-----------|---------|---------|
| 1 | GetReportData2 | Populate report data |
| 37 | GetReportData3 | Secondary data collection |
| 50 | GetReportData3 | Data collection (with size param 63) |
| 59 | GetReportData4 | Type-specific report generation |
| 60 | DelReportData | Report data cleanup |
| 103 | GetReportData3 | Additional data (param -23 / 0xFFFFFFE9) |
| 106 | GetReportData4 | Alternate path (param -38 / 0xFFFFFFDA) |

---

## Report Data Entry System (`sub_4BF1EC` pipeline)

The report data collection uses a **typed entry system**. Each detection module calls `sub_4BF1EC` with a struct containing:

```
struct ReportEntry {
    uint32_t type_and_category;  // packed: high 32 bits = type, low 32 = category
    uint32_t id;                  // entry ID within category  
    char     data[248];           // key=value formatted string, max 246 chars
};
```

### Entry Format

Data is formatted as **pipe-delimited key=value pairs**:
```
"id=%d|%s"              — generic entry
"sdk_ver=%s"            — e.g. "7.7.58.42114"
"name=%s|rate=%.2f|is_root=%d"  — process/app with root flag
"path=%s"               — file path detection
"key=%s|allow=%d"       — permission/key check result
"|emulator_name="       — emulator detection field
```

### Report Type IDs (from packed 64-bit constants)

The high 32 bits of the struct's first field encode the **report category**:

| Type ID (hex) | Category | Evidence |
|--------------|----------|----------|
| 0x01 | System/Timing | PID + timestamp entries |
| 0x02 | Permission/Key checks | `key=%s\|allow=%d` |
| 0x03 | SDK Version/Init | `sdk_ver=7.7.58.42114` |
| 0x08 | Suspicious process/lib | Generic path/name entries |
| 0x09 | Environment detection | Encrypted format string |
| 0x0C | Multi-field detection | Complex format with 6+ params |
| 0x0F | Process detection | Encrypted format string |
| 0x10 | Library/module detection | Encrypted format string |
| 0x12 | String/signature match | Raw string passed through |
| 0x13 | Environment variable | Encrypted format string |
| 0x16 | Root/process analysis | `name=%s\|rate=%.2f\|is_root=%d` |
| 0x17 | Root/binary detection | Encrypted format with bool + string |
| 0x18 | File path detection | `path=%s` |

---

## Report Serialization Pipeline

```
Detection Module
    |
    v
sub_4BF1EC(context, entry)        — Entry point: checks context+153 flag
    |
    v
sub_4BF280(context, type, data)   — Serializer:
    |                                  - Checks context+152 flag OR sub_4C07DC()
    |                                  - Validates data length <= 255 bytes
    |                                  - Calls sub_22DC40() to encode/encrypt data
    |                                  - If sub_4C07DC(): formats as "%d|%s" and sends via sub_4C07B8()
    |                                  - If context+152: iterates linked list of handlers,
    |                                    calls vtable+24 on each with (type, encoded_data)
    v
Report Buffer (accumulated entries)
    |
    v
GetReportData* APIs (fetch accumulated buffer for game to send to server)
    |
    v
sub_1B2E30 / sub_1B31B0           — Report submission functions
    |                                  - Read struct fields: data ptr, size, secondary ptr, state
    |                                  - Call sub_47BBAC / sub_47BEA8 for final processing
    v
Server
```

---

## Report Submission Structs

### sub_1B2E30 (via context+56)
```
struct ReportSubmitA {
    // offset +4:  char*    data_ptr
    // offset +12: uint32_t data_size
    // offset +16: void*    secondary_ptr
    // offset +24: int      state
};
```

### sub_1B31B0 (via context+64)
```
struct ReportSubmitB {
    // offset +0:  void*    data_ptr (qword)
    // offset +8:  uint32_t data_size
    // offset +12: void*    secondary_ptr
    // offset +20: int      state
};
```

---

## Detection Data Collected

### Confirmed from Strings

| Detection | Evidence |
|-----------|----------|
| **Emulator detection** | `"\|emulator_name="` — appended to report with emulator name |
| **Root detection** | `"is_root=%d"` in process reports, `path=%s` for su binary paths |
| **SDK version tracking** | `"sdk_ver=7.7.58.42114"` sent in every report cycle |
| **Process monitoring** | `"name=%s\|rate=%.2f"` — process name with suspicion rate score |
| **File system scanning** | `"path=%s"` — suspicious file paths |
| **Permission auditing** | `"key=%s\|allow=%d"` — Android permission states |
| **Touch/Input recording** | `"AddTouchEvent"`, `"RecordTouch"`, `"OnRecord"` command parsing |
| **Clicker detection** | `"AllowClickerPicture"` — auto-clicker detection |
| **User identity** | `game_id`, `app_id`, `uin` (QQ/WeChat ID), `world_id`, `role_id` |
| **Game status** | `game_status` (1=in-lobby, 2=in-game, 3=paused/background) |
| **Fake ID detection** | `"FakeOpenId3"`, `"test_open_id"` — fake identity checks |

### Init Info Struct (logged by sub_4D8A8C)
```
struct InitInfo {
    uint32_t size;              // must be 16
    uint32_t game_id;
    void*    send_data_to_svr;  // callback for SDK -> server comms
};
```

### User Info Struct (logged by sub_4D8B4C, size=212)
```
struct UserInfo {
    uint32_t size;              // offset +0, must be 212
    uint32_t entry_id;          // offset +4, valid: 1 or 2
    uint32_t uin_type;          // offset +8, 1=int, 2=string
    union {
        uint32_t uin_int;       // offset +12 (if type==1)
        char     uin_str[64];   // offset +12 (if type==2)
    };
    uint32_t app_id_type;       // offset +76
    union {
        uint32_t app_id_int;    // offset +80 (if type==1)
        char     app_id_str[64];// offset +80 (if type==2)
    };
    uint32_t world_id;          // offset +144
    char     role_id[64];       // offset +148
};
```

---

## Anti-Tamper Protections

### Self-Destruct Mechanism
Found in `sub_1B82DC` (report handler):
```c
getpid();
kill(pid, 9);  // SIGKILL — immediate process termination
```
Triggers if tampering is detected during report generation.

### Report Buffer Allocation
`sub_1B82DC` allocates **1198 bytes** via `sub_4E04E8(1198)` for the report buffer — this is the maximum report payload size per cycle.

### Invocation Throttling
`dword_5502F0` caps GetReportData2 invocations at **5 per cycle**, preventing abuse/flooding of the report channel.

### Debug Logging
Protected by log level checks:
- Level `0x44` (68) — standard debug logging
- Level `0x11` (17) — verbose/trace logging
- Format: `"get2:%d, %p"` logs sequence number and data pointer

---

## Command Parser (sub_1BBDF4 area, lines 63680+)

Parses string commands from the server, dispatching to detection modules:

| Command String | Handler | Purpose |
|---------------|---------|---------|
| `"AddTouchEvent"` | Touch recording module | Enable touch event capture |
| `"RecordTouch"` | Touch recording | Start recording touch data |
| `"OnRecord"` | Recording state | Recording state change |
| `"AllowClickerPicture"` | Clicker detection | Auto-clicker screenshot |
| `"ReportComplaint"` | Complaint system | Player report/complaint |
| (encrypted 46303) | String comparison | Encrypted command match |
| (encrypted 13308) | String comparison | Encrypted command match |
| (encrypted 25757) | String comparison | Encrypted command match |
| (encrypted 49248) | String comparison | Encrypted command match |

Commands are colon-delimited (`"command:param"`) and dispatched through the CFF state machine.

---

## Summary

The AnoSDK report system is a **multi-stage pipeline**:

1. **Detection modules** collect data (emulator, root, process, file, permission, input)
2. **Entries** are formatted as pipe-delimited key=value strings with type IDs
3. **`sub_4BF1EC`** validates and routes entries through `sub_4BF280`
4. **`sub_4BF280`** encrypts via `sub_22DC40`, then dispatches to handler chain
5. **Report buffer** accumulates entries (max 1198 bytes per cycle)
6. **`GetReportData*` APIs** let the game fetch the accumulated buffer
7. **Game sends buffer to server** via its own network layer
8. **Server can send commands back** via `AnoSDKOnRecvSignature` / command parser
9. **Anti-tamper** self-destructs (`SIGKILL`) if report generation is tampered with

The 4 report variants serve different purposes:
- **Report1**: Standard periodic telemetry
- **Report2**: Counter-tracked, throttled (max 5), with sequence IDs
- **Report3**: Multi-command aggregated report (3 dispatch commands)
- **Report4**: On-demand type-specific report (caller specifies detection category)
