# AnoSDK 1.6.59 — anosdkioctl_0, CRC Verification & Global Ban Analysis

## 1. anosdkioctl_0 (0x1B5D90)

### Location
- **Address**: `0x1B5D90` — a CFF dispatcher entry inside `sub_1B53F8` (line 58969)
- Not a standalone function — it's a JUMPOUT target within the control-flow-flattened state machine of `sub_1B53F8`

### Entry Points (3 callers jump to 0x1B5D90)

| Caller | Line | Condition |
|--------|------|-----------|
| `sub_1BCC30` (0x1BCC30) | 62214 | Guard: `dispatch+235 == 0` (dispatch context not flagged) |
| Anonymous (~0x1BF4xx) | 62424 | Called as `loc_1B5D90(60, v6, 0, 0, 0)` — 5 args, first is command code 60 |
| Anonymous (~0x1C3xxx) | 66439 | Inside a CRC/hash computation function (hash formula: `(v36 ^ v34) - (v33 ^ 0x1F) * v34 - v35 - 8870`) |

### What anosdkioctl_0 Does (sub_1B53F8 dispatcher)

1. **Reads server config struct** from `a1`:
   - `a1+4` → module type/ID → stored to dispatch+792 via `sub_22EE70()`
   - `a1+8` → v18 (branched on: values 1 and 2)
   - `a1+12` → stored to `dword_54FDC0` (global device config)
   - `a1+76` → v17 (branched on: values 1 and 2)
   - `a1+80` → stored to `dword_54FDC4`
   - `a1+80..143` (64 bytes) → copied to `xmmword_54FDC8/unk_54FDD8/xmmword_54FDE8` (128-byte config block)
   - `a1+144` → stored to dispatch+796 via `sub_22EF54()`
   - `a1+148` → passed to `sub_22EF64()` (dispatch writer with branch on null)

2. **Writes to globals**:
   - `dword_54FDC0` ← a1+12 (device/session identifier)
   - `dword_54FDC4` ← a1+80 (device config field)
   - `xmmword_54FDC8` block ← a1+80..143 (64-byte config blob, copied to report structs later)

3. **Sets initialization flags**:
   - `byte_550208 = 1` (ioctl0 initialized)
   - `byte_55020C = 0` (reset state)

4. **Calls `sub_200E88()`**: Launches the report thread via `sub_201A54(&unk_93903, 9)` — starts the periodic report/heartbeat system

5. **Vtable dispatch**: Reads function pointer from `qword_550300 + 104`, calls it with `a1` — polymorphic handler based on context type

### Global Data Flow from ioctl_0

The config block at `xmmword_54FDC8` (64 bytes from server) flows to:
- **Report struct builder** (line 97425): `sub_497BF4(context+1124, &xmmword_54FDC8, 64)` — copied into report payloads
- **Another report builder** (line 116976): same 64-byte copy into report at offset+1124
- **Config check** (line 108648): read as reference data

`dword_54FDC0` and `dword_54FDC4` flow to:
- **Report struct** (line 116957-116963): `context+1320 = dword_54FDC0`, `context+1352 = dword_54FDC4`
- Both are **device fingerprint identifiers** sent with every report to correlate the client identity

---

## 2. Kernel Driver Interface

### Device Open — `sub_2C7E4C` (0x2C7E4C, line 306342) + `sub_2C8E64` (0x2C8E64, line 306781)

```
device_path = sub_4E04E8(40398)   // decrypt device path (key 40398)
fd = open(device_path, O_RDWR|O_NONBLOCK)  // flags = 524290
```

### Version Check
```
ioctl(fd, 0xC0046209, &version)   // query driver version
// expects version == 8
```

### Mode Set
```
ioctl(fd, 0x40046205, &mode)      // set operation mode
// mode = 15 (all features enabled)
```

### Data Exchange
```
ioctl(fd, 0xC0306201, &data)      // read/write data exchange
// retry loop on EINTR (errno == 4)
// handles read/write buffer pointers from two objects (a3, a4)
```

### Memory Mapping — `sub_2C7DE8` (0x2C7DE8, line 306312)
```
page_size = sysconf(40)           // _SC_PAGESIZE
mmap(NULL, 0x200000 - 2*page_size, PROT_READ, MAP_PRIVATE|MAP_ANONYMOUS, fd, 0)
```
Sets up 2MB shared memory region for high-speed data exchange with kernel driver.

### Script-Layer ioctl Wrapper — `sub_2BB7E0` (0x2BB7E0, line 296040)
Generic ioctl wrapper accessible from the Lua/script layer. Takes 8 args, calls `ioctl(fd, request, args...)`.

### ioctl Code Summary

| Code | Direction | Purpose |
|------|-----------|---------|
| `0xC0046209` | R/W | Version query (expects 8) |
| `0x40046205` | Write | Set mode (15 = all features) |
| `0xC0306201` | R/W | Data exchange (48-byte struct, retry on EINTR) |

---

## 3. CRC/Checksum Verification Chain

### Primary CRC Check — `sub_44A714` (0x44A714, line 534846) [ALREADY PATCHED]

**Entry check**:
1. `module_ptr+69` bit 0 — enabled flag (must be set for check to run)
2. `module_ptr+464` bit 0 — already-verified flag (skip if set)

**CRC flow**:
1. Calls `sub_44A048()` (actual CRC comparison) — dispatches based on `module_ptr+1` (module type):
   - Type 0: 16-byte CRC with alignment fixup
   - Type 2: 8-byte CRC
   - Type 3: 16-byte CRC
   - Type 8: 16-byte CRC with alignment fixup (uses `sub_44D688`)
   - Type 9: 16-byte CRC
   - Type 12: 8-byte CRC with alignment fixup (uses `sub_44DCB4`)

2. Calls `sub_44A3F0()` first — the **CRC data reader** (also patched in bypass.h)

3. If CRC mismatches, calls `sub_44AACC()` for **secondary verification**:
   - Complex multi-loop comparison with offset walking
   - Confirms the mismatch is real (not a timing artifact)

4. On confirmed mismatch:
   - Sets `module_ptr+464 = 1` (mark as tampered)
   - Increments `dword_55A590` (global CRC fail counter)
   - Reads timing data from `module_ptr+120` and `module_ptr+440`
   - Calls `sub_3711B4()` to **report the detection**
   - Switch on `module_ptr+4` (module type) → different report categories:
     - Case 1, 3, 4, default → different severity classifications

### 7 CRC Callers (all patched via sub_44A714 patch)

| Offset | Line | Context |
|--------|------|---------|
| 0x307FD4 | 338462 | CRC callback from report system (uses `sub_307FD4` as callback to `sub_44A714`) |
| 0x30XXXX | 339610 | Module integrity scan |
| 0x30XXXX | 340216 | Periodic integrity check |
| 0x33XXXX | 350667 | File-based integrity scan |
| 0x44XXXX | 515259 | Inner CRC dispatch |
| 0x44A714 | 534846 | Direct call (self-reference in decompiler listing) |
| 0x44XXXX | 535226 | Secondary CRC path |

### CRC Error Reporting — line 385321
```
sub_36B078(a1, "ms_data_crc", "mrpcs_data_crc_error")
```
CRC data error in the MRPCS protocol layer. Part of a switch with 4 cases:
- Case 0: CRC error
- Case 1: Length error
- Case 2: Module name length error
- Case 3: (default)

Uses one-shot flags (`byte_52C5DD/DE/DF/E0`) — each error type reported only once.

### File Integrity Check — `sub_45B334` (0x45B334, line 542068) [ALREADY PATCHED]

Takes a file path, `stat()`s it, hashes via `sub_2E4AA8()`, validates via `sub_45B03C()`, reads via `sub_367DAC()`. This is the **binary integrity checker** — reads and CRC-hashes module files from disk and compares against expected values.

---

## 4. Global Ban Mechanics (Client-Side)

### Ban State Architecture

The global ban system operates through **3 layers on the client**:

#### Layer A: Dispatch Context Ban Flag (dispatch+64)

- **Reader**: `sub_22E208()` (0x22E208) — returns `byte` at dispatch+64
- **Writer**: `sub_22E1FC()` (0x22E1FC) — sets dispatch+64 = 1
- **Activator**: `sub_203CD4()` (0x203CD4, line 121840) — the **ban activation function**:
  ```
  sub_4B6344(1)                    // acquire lock
  dispatch->vtable_func(dispatch)  // call virtual teardown
  sub_1CF238(context, 0)           // reset module context
  sub_1B3828()                     // process ban state
  sub_22E1FC(dispatch)             // SET BAN FLAG = 1
  sub_4B6668(1)                    // release lock
  ```
- **Checker** (line 119329-119341): `sub_200FEC()` reads dispatch via `sub_2CDCCC()`, calls `sub_22E208()`, branches on result — if ban flag is set (bit 0 = 1), takes path 2 (restricted mode), else path 7 (normal)

#### Layer B: Ban Status Code (dispatch+128)

- **Reader**: `sub_22F364()` (0x22F364) — returns `dword` at dispatch+128
- **Specific check**: `sub_22F36C()` — checks if dispatch+128 == **2005** (active ban code)
- Code 2005 is the **"global ban active"** sentinel value
- Other values seen: 0 (clean), various error codes

#### Layer C: Driver-Based Ban State (sub_1B3828)

`sub_1B3828` (0x1B3828, line 58137) is the **kernel driver ban check coordinator**:

1. Calls `sub_222B68()` — initializes driver connection singleton at `qword_550B58`:
   - Uses `pthread_once(&dword_550B60, sub_222C58)` for thread-safe init
   - Allocates 0xB0-byte driver context with 256-byte buffer
   - Stores at context+2904

2. Calls `sub_223388()` — the **driver ban query**:
   ```
   key_data = sub_4DA108(409)       // decrypt key data (key 409)
   dispatch = sub_2CDCCC()          // get dispatch context
   connected = sub_22F4E0()         // check: sub_1C3908() != 0 (driver connected?)
   result = sub_222DEC(a1, key_data, !connected, 1)  // query ban state
   ```

3. Checks `byte_550218` — **local ban detection flag**:
   - If 0: no ban detected yet
   - Set to 1 when ban is confirmed
   - Used as a latch — once set, stays set for the session

4. Compares ban code with magic value **11898**:
   - `v45 = sub_22F364(dispatch)` reads dispatch+128
   - Complex obfuscated comparison against 11898
   - If match detected → triggers ban enforcement

5. On ban detected:
   - Calls `sub_40DF08()` — gets enforcement handler
   - If handler exists, calls vtable function at handler+16 (enforcement action)
   - Calls `sub_2D4184(sub_4B9DA0)` — posts ban enforcement callback

### Ban Enforcement Flow

```
Server sends ban command via ioctl
  → sub_1B53F8 (ioctl_0 dispatcher) receives at a1
    → copies device IDs to globals (dword_54FDC0, dword_54FDC4, xmmword_54FDC8)
    → sets byte_550208 = 1
    → calls sub_200E88() → starts report thread
    → calls sub_203CD4() → activates ban:
      → sub_1B3828() → queries kernel driver for ban state
        → sub_222B68() → init driver connection
        → sub_223388() → query ban via encrypted key 409
        → sub_22F364() → read dispatch+128 (ban status code)
        → if ban code matches → byte_550218 = 1 → enforcement handler
      → sub_22E1FC() → sets dispatch+64 = 1 (ban flag)
```

### Device Fingerprinting (for persistent bans)

All fingerprint strings are **encrypted** (no plaintext Android ID, IMEI, etc. in binary). The fingerprint data flows through:

1. `dword_54FDC0` — primary device identifier (from ioctl_0 a1+12)
2. `dword_54FDC4` — secondary device identifier (from ioctl_0 a1+80)
3. `xmmword_54FDC8` — 64-byte device fingerprint blob (from ioctl_0 a1+80..143)

These are assembled into every report at:
- Report struct offset 1320 = dword_54FDC0
- Report struct offset 1352 = dword_54FDC4
- Report struct offset 1124 = 64-byte copy of xmmword_54FDC8

The **kernel driver** collects hardware identifiers (the encrypted device path at key 40398 leads to a custom `/dev/` node), correlates them server-side, and returns ban state through the ioctl data exchange.

### Key Globals for Ban System

| Global | Type | Purpose |
|--------|------|---------|
| `qword_550300` | ptr | Main ioctl0 context — vtable at +80, +104 |
| `dword_54FDC0` | int | Device ID (from server via ioctl0) |
| `dword_54FDC4` | int | Device config (from server via ioctl0) |
| `xmmword_54FDC8` | 128b | 64-byte device fingerprint blob |
| `byte_550208` | byte | ioctl0 initialized flag (1 = active) |
| `byte_55020C` | byte | Reset flag |
| `byte_550218` | byte | Ban detected latch (1 = banned) |
| `qword_550B58` | ptr | Driver connection singleton |
| `dword_550B60` | int | pthread_once guard for driver init |

---

## 5. What's Already Patched vs What's Not

### Already Covered by bypass.h

| Component | Offset | Status |
|-----------|--------|--------|
| CRC check function | 0x44A714 | ✅ Patched (MOV W0, #0; RET) |
| CRC data reader | 0x44A3F0 | ✅ Patched (MOV X0, #0; RET) |
| Ban data assembly | 0x45B334 | ✅ Patched (MOV W0, #0; RET) |
| Ghost mode (4 layers) | 0x4CAA00, 0x2AB4D0, 0x2AAFF4, 0x2AB634 | ✅ Patched |
| Detection reporters | 7 callers | ✅ Patched |

### NOT Patched — Global Ban Vectors

| Component | Offset | Risk | Action |
|-----------|--------|------|--------|
| Ban activation (`sub_203CD4`) | 0x203CD4 | **HIGH** | Server can trigger full ban sequence |
| Ban flag writer (`sub_22E1FC`) | 0x22E1FC | MEDIUM | Directly sets dispatch+64 = 1 |
| Ban state coordinator (`sub_1B3828`) | 0x1B3828 | **HIGH** | Queries kernel driver for ban, sets byte_550218 |
| Driver ban query (`sub_223388`) | 0x223388 | HIGH | Queries driver with encrypted key 409 |
| Driver init (`sub_222B68`) | 0x222B68 | LOW | Only initializes connection |
| Ban status reader (`sub_22F364`) | 0x22F364 | LOW | Read-only, not actionable alone |
| Ban status writer (dispatch+128) | Various | MEDIUM | Multiple write paths set ban code |
| `byte_550208` check (`sub_21AEB0`) | 0x21AEB0 | LOW | Mode selector (15 if init'd, 10 if not) |

### Recommended Additional Patches for Global Ban Protection

**Priority 1 — Kill ban activation:**
```
0x203CD4 → MOV W0, #0; RET  ("00 00 80 52 C0 03 5F D6")
```
This is the master ban activator. Killing it prevents `sub_22E1FC()` from ever setting dispatch+64 = 1, and prevents `sub_1B3828()` from running the driver ban check.

**Priority 2 — Kill ban state coordinator:**
```
0x1B3828 → RET  ("C0 03 5F D6")
```
If `sub_203CD4` is somehow called through another path, this prevents the kernel driver ban query from executing.

**Priority 3 — Kill ban flag writer:**
```
0x22E1FC → RET  ("C0 03 5F D6")
```
Failsafe — even if something reaches `sub_22E1FC()`, the ban flag at dispatch+64 is never set.

**Priority 4 — Kill driver ban query:**
```
0x223388 → MOV X0, #0; RET  ("00 00 80 D2 C0 03 5F D6")
```
Returns 0 (no ban) from driver query. Covers any path that calls the driver check independently.

---

## 6. ioctl Code Breakdown

### ioctl Request Encoding

Format: `_IOC(dir, type, nr, size)`
- `0xC0046209` = `_IOWR('b', 9, 4)` — read+write, type 'b' (0x62), nr 9, size 4 bytes
- `0x40046205` = `_IOW('b', 5, 4)` — write-only, type 'b', nr 5, size 4 bytes
- `0xC0306201` = `_IOWR('b', 1, 48)` — read+write, type 'b', nr 1, size 48 bytes

All use type 0x62 ('b') — the Tencent kernel driver's registered type. The 48-byte exchange struct at ioctl code 1 is the primary data channel between userspace and kernel.

### Driver Expectations

| Check | Value | Meaning |
|-------|-------|---------|
| Version | 8 | Driver protocol v8 |
| Mode | 15 | All features enabled (bitmask: CRC + ban + fingerprint + hook) |
| Shared mem | 2MB | Mmap'd region for bulk data |

---

## 7. Summary

**anosdkioctl_0** is the server-to-client command dispatcher. It receives configuration (device IDs, fingerprint blobs, operational mode) from the server, stores them in globals, and kicks off the report/heartbeat system. It is not a standalone function but a CFF entry point inside `sub_1B53F8`.

**CRC verification** runs through `sub_44A714` → `sub_44A048` → various hash algorithms based on module type. Already fully neutralized by the existing bypass.h patches.

**Global bans** operate on 3 client-side layers:
1. dispatch+64 flag (binary ban/not-banned)
2. dispatch+128 status code (2005 = active ban)
3. kernel driver query via ioctl (encrypted key 409)

The ban activation path `sub_203CD4` → `sub_1B3828` → `sub_22E1FC` is currently **unpatched**. The kernel driver itself is server-side and cannot be patched, but its client-side effects can be neutralized by killing the activation function and the flag writer.

**Device fingerprints** are fully encrypted in transit and at rest. The 64-byte blob at `xmmword_54FDC8` is the primary fingerprint, assembled from hardware identifiers collected by the kernel driver. These flow into every report payload at known offsets. Spoofing would require hooking `sub_1B53F8` to replace the blob contents — but simply killing the ban activation path achieves the same effect without needing to touch the fingerprint data.
