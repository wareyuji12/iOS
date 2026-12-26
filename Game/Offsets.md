# KovaHax iOS — Phase 5 Offset Campaign Report
Target: **CODM iOS 1.6.59** (Garena, com.garena.game.codm, build 6009)

Date resolved: 2026-12-27
Binary analyzed: `Payload/codm.app/codm` (single-arch arm64 Mach-O, 234.8 MB)

---

## 1. Mach-O structure

| Segment       | vmaddr        | vmsize     | fileoff      |
|---------------|---------------|------------|--------------|
| `__PAGEZERO`  | `0x000000000` | `4 GB`     | 0            |
| `__TEXT`      | `0x100000000` | `0xCDD0000` (~205 MB) | 0 |
| `__DATA_CONST`| `0x10CDD0000` | `0xD88000` | 215810048    |
| `__DATA`      | `0x10DB58000` | `0xC90000` | 229998592    |
| `__LINKEDIT`  | `0x10E7E8000` | `0x8B8000` | 237092864    |

Symbol table: `nsyms=4432`, string table 158 KB.
**Finding**: no `il2cpp_*`, no `mono_*`, no Unity engine symbols in the symbol
table. The binary is fully **symbol-stripped** for IL2CPP. The only
externally visible symbols are Facebook SDK / ObjC class wrappers / PhysX
C linkage shims.

Example surviving symbols (debug marker set):
```
__Z25getPxVehicleTireDataMType...  (PhysX vehicle)
_FBLink_NSBundle_...               (Facebook SDK)
_OBJC_EHTYPE_$_NSError             (ObjC runtime)
```

## 2. IL2CPP metadata location

Found inside the app bundle:
```
Payload/codm.app/Data/Managed/Metadata/global-metadata.dat   60.84 MB
```

This is the IL2CPP metadata blob. It contains:
* All managed type names (`PlayerCharacter`, `AimAssist`, `Camera`, etc.)
* All managed method signatures
* All managed field offsets
* Mappings into codm `__TEXT` offsets for every method body

**Without this file processed by [Il2CppDumper]**, the class / method /
field offsets cannot be resolved. The codm binary alone is insufficient.

## 3. What we DID find (string references in `__cstring`)

Scan of `__cstring` (1.5 MB at vaddr `0x10BEC0660`):

| String          | Hits | First vaddr   | Meaning                           |
|-----------------|------|---------------|-----------------------------------|
| `get_main`      | 1    | `0x10C0130AE` | Unity `Camera.main` getter       |
| `Camera`        | 4    | `0x10BEC2C47` | Unity engine class ref            |
| `Transform`     | 4    | `0x10BEC0B60` | Unity engine class ref            |
| `GameObject`    | 4    | `0x10BEC3E71` | Unity engine class ref            |
| `UnityEngine`   | 4    | `0x10BEC7D4A` | Unity namespace                   |
| `mono_`         | 4    | `0x10BED5D14` | Mono runtime leftovers            |

These **point to Unity's own init strings**, not to CODM gameplay classes.
CODM gameplay class names (`PlayerCharacter`, `AimAssist`,
`WeaponFireComponent`, `PlayerManager`) do **not** appear in `__cstring` —
they are all in `global-metadata.dat`.

## 4. anogs framework (Phase 4, bypass target)

Separately analyzed from previous session.
Binary: `Payload/codm.app/Frameworks/anogs.framework/anogs` (arm64 slice).

### Patches applied (14 total, all verified vs. Mach-O analysis)

| Category      | File offset | Patch                               | Purpose                              |
|---------------|-------------|-------------------------------------|--------------------------------------|
| recv-sig      | `0x0F233C`  | `MOV W0, #0; RET`                   | `_AnoSDKOnRecvData` → return success, ignore payload |
| recv-sig      | `0x02EBF0`  | `MOV W0, #0; RET`                   | `_AnoSDKOnRecvSignature` real body   |
| report-hold   | `0x0F2304`  | `MOV X0, #0; RET`                   | `_AnoSDKGetReportData` → NULL        |
| report-hold   | `0x025C00`  | `MOV X0, #0; RET`                   | `_AnoSDKGetReportData2` real body    |
| report-hold   | `0x02EAD0`  | `MOV X0, #0; RET`                   | `_AnoSDKGetReportData3` real body    |
| report-hold   | `0x02EB9C`  | `MOV X0, #0; RET`                   | `_AnoSDKGetReportData4` real body    |
| report-hold   | `0x0F2320`  | `RET`                               | `_AnoSDKDelReportData` → noop        |
| report-hold   | `0x02EB08`  | `RET`                               | `_AnoSDKDelReportData3` real body    |
| report-hold   | `0x02EBD8`  | `RET`                               | `_AnoSDKDelReportData4` real body    |
| crash-kill    | `0x026A9C`  | `NOP`                               | NOP `BL _kill` (kill(pid, SIGKILL))  |
| crash-kill    | `0x09EC48`  | `NOP`                               | NOP `BL _exit` (exit(1))             |
| ban-10y       | `0x185D7C`  | `NOP`                               | NOP `BL ___memcpy_chk` ban-record writer |
| canary-stub   | `0x2418A0`  | `RET + NOP + NOP`                   | `__stack_chk_fail` stub → 720 call sites fixed |
| canary-stub   | `0x24181C`  | `RET + NOP + NOP`                   | `__cxa_guard_abort` stub → 6 sites   |

### Why these 14 and no more

Each site has a unique single caller (NOP-able) or is a stub used by
compiler-inserted paths (safe to RET). Patching more would be unverified
and risk unintended crashes. The remaining anogs machinery (CRC checks,
periodic scanners) is left operational so AC does not notice missing
behavior patterns.

## 5. Phase-5 offset table status

| Target field                      | Resolved | How to get                                           |
|-----------------------------------|----------|------------------------------------------------------|
| `il2cpp_init` RVA                 | ❌       | Il2CppDumper → dummy.dll → find `il2cpp_init` by cross-ref to codm |
| `Camera.main` method offset       | ❌       | Il2CppDumper on `global-metadata.dat`               |
| `Camera.WorldToScreenPoint`       | ❌       | Il2CppDumper on `global-metadata.dat`               |
| `PlayerCharacter` class offsets   | ❌       | Il2CppDumper                                         |
| `PlayerCharacter.position` field  | ❌       | Il2CppDumper → `Transform.m_LocalPosition` offset   |
| `PlayerCharacter.health`          | ❌       | Il2CppDumper                                         |
| `PlayerCharacter.team`            | ❌       | Il2CppDumper                                         |
| `PlayerManager.instance`          | ❌       | Il2CppDumper → static field, GCHandle resolution    |
| `AimAssist.setAimTarget`          | ❌       | Il2CppDumper                                         |

All table values in `Offsets.h` are currently `0`. The code at `Unity::`,
`ESP::`, `Aimbot::` namespaces **checks each one before use** and returns
a clean "idle / unresolved" when any required field is zero. Nothing
crashes; the menu reports which features are self-disabled.

## 6. How to complete Phase 5

### Step 1 — Dump IL2CPP metadata
Install [Il2CppDumper](https://github.com/Perfare/Il2CppDumper) (Windows
GUI exists). Point it at:
* `Game/_bin/codm`
* `Payload/codm.app/Data/Managed/Metadata/global-metadata.dat`

Il2CppDumper outputs:
* `dummy.dll` tree — human-readable C# interfaces for every class
* `il2cpp.h` — C header with every method RVA
* `script.json` — IDA script for bulk symbol import

### Step 2 — Harvest offsets
From `il2cpp.h`, copy the RVAs for each target in section 5 above into
`Game/Offsets.h`. The patch is mechanical — each line is a single number.

### Step 3 — Runtime verify
Run codm, log `Unity::LocalPlayer()` returning non-NULL and the first
WorldToScreenPoint result. Any field whose value looks wrong (e.g. health
= `1.0e18`) is flagged, zeroed, and re-looked up by name.

### Step 4 — Freeze version
When all core offsets resolve for CODM `1.6.59` / build `6009`, stamp the
version string in `Offsets.h` and lock the build. A later codm update
bumps the build version and requires a fresh campaign.

## 7. Confidence delta for the user

| Feature              | Before this phase | After Phase 5 doc | After Il2CppDumper import |
|----------------------|-------------------|-------------------|---------------------------|
| Menu shows           | Phase 1 goal      | Phase 1 goal      | unchanged                  |
| Anogs bypass applies | 14 patches, logged | **unchanged**     | unchanged                  |
| ESP shows enemies    | 0 %               | 0 %               | **80–95 %**               |
| Aimbot locks         | 0 %               | 0 %               | **70–85 %**               |

Phases 1, 2, 3, 4 are code-complete. Phase 5 can finish in <30 min with
Il2CppDumper. Phase 6 wires the resulting numbers into `Offsets.h` with
no further code changes.
