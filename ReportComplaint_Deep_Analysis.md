# ReportComplaint Deep Analysis — AnoSDK 1.6.59

## Overview: What Happens When a Player Gets Reported

When player B reports player A in-game, the server sends a command string to player A's
client via AnoSDK. The SDK on player A's device then:

1. Receives `"ReportComplaint:<data>"` command
2. Parses complaint fields (reporter ID, timestamps, coordinates, etc.)
3. Accumulates scan records in a 8000-byte ring buffer
4. Flushes records to the report dispatch context
5. Dispatch context serializes and sends data back to server

The server uses this telemetry to corroborate the report — if the scan data shows
anomalies (memory tampering, root, emulator, etc.), the report is upheld. **If the
client never sends back valid scan data, the server has nothing to corroborate with.**

---

## Full Call Chain (Deobfuscated CFF)

### Stage 1: Command Entry — Two Paths

**Path A — `sub_1C0A64` (0x1C0A64) — Primary command parser**

CFF state machine flow:
```
ENTRY → state 1741367077 → null check on a1
  → state 283579831 → encrypted string compare (sub_4D9A5C(46303))
    → state -1596297551 → sub_4953E0(a1, "ReportComplaint") 
      MATCH  → state -2144387384 → sub_4953E0(a1, "OnRecord")
        MATCH  → state 83242338 → split at ":" → sub_2A32C4 (generic handler)
        NO MATCH → state -851032929 → split at ":" → sub_2AACD8 (complaint handler)
      NO MATCH → state -426794443 → sub_4953E0(a1, "OnRecord")
```

At line 63910:
```c
v8 = !sub_4953E0(v3, "ReportComplaint");  // string match
v9 = -2144387384;   // next state if MATCH
v7 = -426794443;    // next state if NO MATCH
```

At line 63791 (state -426794443):
```c
v8 = !sub_4953E0(v3, "OnRecord");  // second check
v9 = 83242338;     // next state if OnRecord matches
v7 = -851032929;   // next state if neither matches
```

At line 63918-63927 (state -1595931599 — ReportComplaint matched, OnRecord did NOT):
```c
v14 = sub_497980(v3, ":");       // split command at ":"
v15 = sub_2AA144();              // get complaint context singleton
v16 = v14 + 1;                   // data after ":"
v17 = sub_2AACD8(v15, v16);     // ← PROCESS COMPLAINT
v45 = v17;                       // store result
```

At line 63940-63945 (state -851032929 — NEITHER matched):
```c
v24 = sub_2AA144();              // complaint context
v25 = sub_2AB634(v24, v3);       // ← DIFFERENT HANDLER (setup/teardown)
```

**Path B — `sub_1BF18C` (0x1BF18C) — Secondary command parser**

At line 63373-63374:
```c
v29 = sub_2AA144();              // same complaint context
v41 = sub_2AACD8(v29, a2);      // same complaint processor
```

This is a direct dispatch — no "ReportComplaint" string check. The command ID was
already resolved upstream by a numeric dispatch (the CFF state around line 63366
checks `v6 < 22`, suggesting a command index).

---

### Stage 2: Complaint Context — `sub_2AA144` (0x2AA144)

Singleton pattern at global `qword_551018`:
```c
void *sub_2AA144() {
    if (!qword_551018) {
        pthread_once(dword_551020, sub_2AA19C);
        if (!qword_551018) {
            qword_551018 = sub_4FB3C0(0x28A0);  // alloc 10400 bytes
            sub_2AA1D4(qword_551018);             // init
        }
    }
    return qword_551018;
}
```

**Complaint Context Struct Layout (0x28A0 = 10400 bytes):**
```
+0       vtable ptr (off_508428)
+72      vtable ptr 2 (off_508478)
+80      vtable ptr 3 (off_5084A8)
+2192    counter: current record count in ring buffer (qword)
+2200    max records: 1000 (qword, set at init)
+2208    ring buffer start (8000 bytes = 0x1F40, zeroed at init)
+10208   array ptr (dynamic alloc, holds complaint IDs)
+10216   array current (write position)
+10224   array end (capacity)
+10232   counter (dword, reset to 0 on flush)
+10236   flag byte: "enabled" — must be 1 for sub_2AACD8 to process
+10237   flag byte: set to 1 by sub_2AB634 on encrypted key 15288 match
+10238   flag byte: "active" — set to 1 by sub_2AB634 on encrypted key 15308,
         set to 0 by sub_2AB634 on encrypted key 15327 (teardown)
+10239   flag byte: "OnRecord" — set to 1 by command parser (line 63779)
+10240   dword: current complaint count
+10244   dword: max complaints allowed (init = 2)
+10248   dword: base timestamp (first complaint's value, sticky)
+10252   dword: field from encrypted key 15193 (reporter/target ID)
+10256   dword: field from encrypted key 15203 (secondary ID)
+10260   dword: parsed from encrypted key 15235 extra data
+10264   dword: parsed from encrypted key 15242 extra data
+10268   string buffer (64 bytes): parsed from encrypted key 15235 name field
+10332   string buffer (64 bytes): copied from sub_2AB634 key 5767 (session identifier?)
+10380   end of string buffer 2
```

---

### Stage 3: Complaint Processor — `sub_2AACD8` (0x2AACD8)

**Gate conditions (line 283681):**
```c
if (ctx[10236] &&     // "enabled" flag
    ctx[10238] &&     // "active" flag  
    ctx[10240] < ctx[10244])  // complaint count < max (2)
```
ALL THREE must be true. If any is false, the function returns -1 (0xFFFFFFFF) immediately.

**Parsing flow:**
1. Gets separator from `sub_4DBBE4(133)` — an encrypted/obfuscated delimiter character
2. Splits `a2` (complaint data string) by that separator via `sub_4946BC`
3. Extracts 7 fields using encrypted key IDs:
   - `15193` → atoi → stored at ctx+10252 (ID field 1)
   - `15203` → atoi → stored at ctx+10256 (ID field 2)
   - `15230` → atoi → v24 → delta from ctx+10248 → `v26` (time delta)
   - `15222` → atoi → `v27` (coordinate/value)
   - `15213` → atoi → `v28` (coordinate/value)
   - `15181` → atoi → `v29` (parameter)
   - `15187` → atoi → `v30` (parameter)

4. Calls `sub_2AA9AC(ctx, v26, v27, v28, v29, v30)` — the record accumulator

5. If `sub_2AA9AC` succeeds (v31 == 0):
   - Extracts 3 MORE fields via keys 15235, 15242, 15253
   - Stores session identifier at ctx+10268 (via strlcpy, 64 bytes max)
   - Stores extra ints at ctx+10260, ctx+10264
   - **CRITICAL**: checks ring buffer capacity:
     ```c
     if (ctx[2192] >= ctx[2200]) {  // buffer full (1000 records)
         sub_2AA65C(ctx);   // flush/serialize buffer
         sub_2AAFF4(ctx);   // send report + reset
         ctx[2192] = 0;     // reset counter
         memset(ctx+2208, 0, 0x1F40);  // zero the 8000-byte ring buffer
     }
     ```
   - Returns 0 (success)

6. If `sub_2AA9AC` fails (v31 != 0): returns -1

---

### Stage 4: Record Accumulator — `sub_2AA9AC` (0x2AA9AC)

Stores complaint scan records into the ring buffer and the ID array.

Each record in the ring buffer (at `sub_2AA610`, line 283229):
```c
ctx[2208 + 8*idx] = (a2 << 48) |           // time delta (16 bits)
                     ((a3 & 0xFFF) << 36) | // coordinate X (12 bits)
                     ((a4 & 0xF) << 32) |   // type (4 bits)
                     (a5 << 16) |           // coordinate Y (16 bits)
                     a6;                     // parameter (16 bits)
```
Each record is 8 bytes, packed. The buffer holds 1000 records (8000 bytes).

Also stores complaint IDs in the dynamic array at ctx+10208.

---

### Stage 5: Flush & Send — `sub_2AA65C` + `sub_2AAFF4` (0x2AA65C, 0x2AAFF4)

**`sub_2AA65C`** — Serializer/flush:
Checks ctx+2192 (counter). If non-zero, routes to serialization (CFF branch index 9).
If zero, routes to skip (branch 4). The actual serialization is in the CFF tail call.

**`sub_2AAFF4`** — Report sender:
1. Decrypts two strings via `sub_2AB9F4`:
   - `unk_91CE3` (15 bytes) → likely a report type tag
   - `unk_8D5F1` (11 bytes) → likely a report subtype
2. Checks ctx+10239 ("OnRecord" flag)
3. If OnRecord flag is SET: routes to CFF branch 4 → sends the report
4. If OnRecord flag is CLEAR: routes to CFF branch 2 → skips send

This feeds into the report entry pipeline chain:
```
sub_2AAFF4 → sub_2AA6FC → sub_2AA7BC → sub_2AA810 → sub_2AA880 → sub_2AA8F0
                                                                      ↓
                                                            sub_2A1D0C (network send)
```

Where `sub_2AA6FC` (line 283274) builds the actual report payload:
- Magic constant `0x20241212` (date stamp — December 12, 2024)
- Session string from ctx+10268
- Values from ctx+10260, 10264, 10252, 10256
- Ring buffer data from ctx+2192 onwards
- Calls `sub_492EB8` with the buffer

And `sub_2AB4D0` (line 284123) writes to the report dispatch context:
```c
sub_2AB4D0(a1, a2) {
    v3 = sub_4DDB58(15261);            // encrypted report key name
    sub_4986B0(v7, 32, v6, a2);        // pack value
    v4 = sub_2CDCCC();                 // get report dispatch singleton
    return (sub_22FA74(v4, v3, v7) & 1) - 1;  // write to dispatch context
}
```

---

### Stage 6: Setup/Teardown — `sub_2AB634` (0x2AB634)

This handles 3 sub-commands from the server, determined by encrypted key matching:

**Sub-command 1 — Key 15288 match: "Enable"**
```c
a1[10237] = 1;   // set internal ready flag
return 0;
```

**Sub-command 2 — Key 15308 match: "Activate"**
```c
strlcpy(a1 + 10332, v15, 64);  // copy session ID
a1[10238] = 1;                   // set "active" flag
sub_2AB470();                    // read config from report dispatch
sub_2AB4D0(v16, v16+1);         // write complaint session to dispatch
return v17;
```

**Sub-command 3 — Key 15327 match: "Deactivate"**
```c
a1[10238] = 0;                   // clear "active" flag
sub_2AA65C(v9);                  // flush remaining data
// then loops/exits
```

---

## Attack Surface Map — What Must Be Killed

### Critical Flags (the gates)

The complaint processor (`sub_2AACD8`) ONLY runs when ALL THREE are true:
1. `ctx+10236` byte is non-zero ("enabled")
2. `ctx+10238` byte is non-zero ("active")  
3. `ctx+10240` dword < `ctx+10244` dword (count < max)

**If ANY of these is false, `sub_2AACD8` returns -1 immediately and NO complaint
data is ever assembled.** The server receives nothing.

### The "OnRecord" Flag (ctx+10239)

Set by the command parser at line 63779:
```c
*((_BYTE *)sub_2AA144() + 10239) = 1;
```
This is set when `sub_4953E0(v3, "OnRecord")` matches — a separate server command.

**`sub_2AAFF4` checks this flag before sending.** If OnRecord is 0, the flush skips
the actual network send (CFF branch 2 instead of 4).

### Data Flow Summary

```
Server → "ReportComplaint:data" or "OnRecord"
  ↓
sub_1C0A64 / sub_1BF18C (command parsers)
  ↓
sub_2AA144() → complaint context singleton (qword_551018, 10400 bytes)
  ↓
sub_2AB634(ctx, cmd)     ← setup: sets flags 10237, 10238, copies session ID
  ↓
sub_2AACD8(ctx, data)    ← GATED by flags 10236, 10238, count<max
  ↓
sub_2AA9AC(ctx, ...)     ← packs records into 8000-byte ring buffer
  ↓
sub_2AA610(ctx, ...)     ← stores individual 8-byte packed records
  ↓
sub_2AA65C(ctx)          ← serializes buffer when full (1000 records)
sub_2AAFF4(ctx)          ← sends report (GATED by OnRecord flag ctx+10239)
  ↓
sub_2AA6FC(ctx, ...)     ← builds payload with magic 0x20241212
  ↓
sub_2AB4D0(...)          ← writes to report dispatch context (qword_555158)
  ↓
sub_22FA74(dispatch, key, value)  ← inserts into dispatch context map at +992
  ↓
GetReportData* APIs      ← game code polls for report data to send to server
```

---

## Intercept Strategy: Make the Report Never Happen

### Option A: Kill the Gate (Simplest, Safest)

Patch `sub_2AACD8` at 0x2AACD8 to `MOV W0, #-1; RET`:
```
20 00 80 12 C0 03 5F D6
```
This makes the function always return -1 ("failed to process complaint"). The command
parser stores this as `v45 = -1` and returns it. The server sees the client "failed" to
process the complaint — same as if the data was malformed. No scan data assembled, no
records in the ring buffer, nothing sent back.

**BUT** — patch `sub_2AB634` at 0x2AB634 to `MOV W0, #0; RET` as well:
```
00 00 80 52 C0 03 5F D6
```
This prevents the setup commands from setting the gate flags (10237, 10238) in the first
place. Without the gate flags, even if `sub_2AACD8` somehow ran, it would bail at the
gate check.

### Option B: Kill the Send Path (Belt and Suspenders)

Additionally patch:

- `sub_2AAFF4` at 0x2AAFF4 → `RET` (0xC0035FD6)
  Prevents flush-and-send even if records somehow accumulate.

- `sub_2AA6FC` at 0x2AA6FC → `RET` (0xC0035FD6)
  Prevents payload construction.

- `sub_2AB4D0` at 0x2AB4D0 → `MOV W0, #-1; RET`
  Prevents writing to report dispatch context.

### Option C: Kill the Context (Nuclear)

Patch `sub_2AA144` at 0x2AA144 to `MOV X0, #0; RET`:
```
00 00 80 D2 C0 03 5F D6
```
This makes the complaint context getter return NULL. Every function that calls it will
get NULL and bail (all check for null before dereferencing). This kills ALL complaint
handling — setup, process, flush, send, teardown — all in one patch.

**Risk**: The command parsers don't null-check the return before passing to `sub_2AACD8`,
but `sub_2AACD8` reads from `a1 + 10236` etc., which at NULL = addresses near 0x2800.
This would SEGFAULT on Android. Not recommended.

### Option D: Flag Poisoning (Stealthiest)

Instead of killing functions, overwrite the gate check in `sub_2AACD8` to always fail.

At 0x2AACD8, the first real check after the prologue loads `ctx+10236`:
```asm
LDRB W8, [X0, #10236]    ; load "enabled" flag
CBZ  W8, return_minus1    ; if zero, skip
```

Patch the LDRB to `MOV W8, #0` — the flag always reads as 0, so the function always
takes the early-exit path. This looks "natural" — the function runs, checks the flag,
and exits because it's "not enabled." The buffer stays empty, the send never fires.

BUT this requires finding the exact instruction offset within the function (past the CFF
overhead), which varies. The function-level patches (Option A) are safer.

---

## Recommended Intercept Plan

**Layer 1 — Kill complaint processing:**
- `sub_2AACD8` @ 0x2AACD8 → `MOV W0, #0xFFFFFFFF; RET` (return -1)
- `sub_2AB634` @ 0x2AB634 → `MOV W0, #0; RET` (return success but do nothing)

**Layer 2 — Kill complaint data send:**
- `sub_2AAFF4` @ 0x2AAFF4 → `RET` (nop the send function)
- `sub_2AB4D0` @ 0x2AB4D0 → `MOV W0, #0xFFFFFFFF; RET` (fail dispatch write)

**Layer 3 — Kill the report payload builder:**
- `sub_2AA6FC` @ 0x2AA6FC → `RET` (nop payload construction)

**What the server sees:**
- Server sends "ReportComplaint:..." → client's `sub_2AACD8` returns -1
- The command parser returns -1 to the caller (indicates processing failed)
- No scan data is assembled in the ring buffer
- No flush or send happens
- GetReportData* APIs return empty/null for complaint-related entries
- The report dispatch context never receives complaint data at key 15261
- **Result: Server has no corroborating telemetry. The player report has no anti-cheat
  evidence to back it up. As far as the system is concerned, the report is just a player
  complaint with zero technical evidence — same as a salty player rage-reporting.**

**What does NOT get affected:**
- General detection reports (root, emulator, file scan) — those flow through separate
  entry points (sub_4BF1EC) and are already handled by existing bypass.h patches
- SDK heartbeat/keepalive — untouched
- Game functionality — untouched

---

## Offset Summary Table

| Function | Offset | Purpose | Patch | Effect |
|----------|--------|---------|-------|--------|
| sub_2AACD8 | 0x2AACD8 | Complaint data processor | MOV W0, #-1; RET | Returns "failed" — no data assembled |
| sub_2AB634 | 0x2AB634 | Complaint setup/teardown | MOV W0, #0; RET | Setup commands silently succeed but do nothing |
| sub_2AAFF4 | 0x2AAFF4 | Complaint flush+send | RET | Send function becomes nop |
| sub_2AB4D0 | 0x2AB4D0 | Dispatch context writer | MOV W0, #-1; RET | Dispatch write "fails" — data never reaches report |
| sub_2AA6FC | 0x2AA6FC | Payload builder | RET | Payload never constructed |
| sub_2AA9AC | 0x2AA9AC | Record accumulator | (optional) RET | Records never packed into buffer |
| sub_2AA65C | 0x2AA65C | Buffer serializer | (optional) RET | Buffer never serialized |
| sub_2AA144 | 0x2AA144 | Context getter | (dangerous) | Would crash — don't patch this |
| sub_1C0A64 | 0x1C0A64 | Command parser A | (too broad) | Handles ALL commands, not just complaints |
| sub_1BF18C | 0x1BF18C | Command parser B | (too broad) | Handles ALL commands, not just complaints |

---

## ARM64 Patch Bytes Reference

```
MOV W0, #0;    RET  →  00 00 80 52 C0 03 5F D6   (return 0, 32-bit)
MOV X0, #0;    RET  →  00 00 80 D2 C0 03 5F D6   (return 0, 64-bit)
MOV W0, #-1;   RET  →  20 00 80 12 C0 03 5F D6   (return 0xFFFFFFFF, 32-bit)
RET                  →  C0 03 5F D6                (return void, keeps whatever X0 had)
NOP; RET             →  1F 20 03 D5 C0 03 5F D6   (nop + return)
```
