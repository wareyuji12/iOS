# KovaHax iOS — Quality Checklist

This document is the measurable, phase-gated acceptance criteria for the build.
Every item is a yes/no or a numeric measurement. No vague prose.
Device-side evidence beats compile-side claims.

---

## Phase 0 — Tooling, entry, load proof

| # | Criterion | Measurement | Status |
|---|-----------|-------------|--------|
| 0.1 | Build produces a Mach-O arm64 dylib | `file packages/*/KovaHax.dylib` reports `Mach-O 64-bit dynamically linked shared library arm64` | AUTO-CHECKED post build |
| 0.2 | Dylib install_name is `@executable_path/KovaHax.dylib` | `strings dylib \| grep executable_path` | AUTO-CHECKED post build |
| 0.3 | Constructor exported | `__attribute__((constructor))` present in Tweak.xm (grep) | ✅ |
| 0.4 | ImGui core files present | Workflow fetches tarball; file count after fetch >= 10 core .h/.cpp | ✅ workflow step |
| 0.5 | On-device load log | Console shows `[KovaHax] dylib loaded bundle=com.garena.game.codm` | USER VERIFIES |
| 0.6 | Linked frameworks | `otool -L` shows UIKit, Metal, MetalKit, QuartzCore, Foundation | AUTO-CHECKED post build |

**Phase 0 passes only when 0.5 is confirmed by the user on-device.**

---

## Phase 1 — UI (must see menu)

| # | Criterion | Measurement | Status |
|---|-----------|-------------|--------|
| 1.1 | UIKit red banner "KovaHax ACTIVE" shows top-left | User sees it within 2s of launch | USER VERIFIES |
| 1.2 | Corner label "KovaHax v4 running" shows bottom-left | User sees it, persists through session | USER VERIFIES |
| 1.3 | Round "KOVA" floating button shows top-right | User sees it, tappable | USER VERIFIES |
| 1.4 | ImGui "KovaHax LOADED" red box shows mid-screen for ~1s | User sees it; proves Metal renders at least one frame | USER VERIFIES |
| 1.5 | Tap KOVA button → ImGui menu opens | Menu window appears centered | USER VERIFIES |
| 1.6 | Menu has 4 tabs: ESP, AIM, MISC, BYPASS | User sees tab strip | USER VERIFIES |
| 1.7 | Toggles in menu respond to touch | Checkbox state flips on tap | USER VERIFIES |
| 1.8 | Game remains playable with menu closed | Menu closed → touches reach game | USER VERIFIES |
| 1.9 | Menu does not crash app for 2 minutes | Watchdog: app still running | USER VERIFIES |
| 1.10 | VideoReferenceUI disabled by default | `KOVA_USE_REFERENCE_UI == 0` in Makefile/defines | ✅ |

**Phase 1 passes only when 1.1–1.9 are confirmed by the user on-device.**

---

## Symptom matrix (what each failure means)

| What you see | What's broken | Where to look |
|---|---|---|
| No `[KovaHax] dylib loaded` log | Dylib never ran constructor | ESign injection step; install_name; arch (arm64 vs arm64e) |
| Log present, no banner, no button | UIWindow never attached | Scene resolution; main thread; UIApplication readiness |
| Banner shows, no KOVA button | VC view not accepting touches | Window hitTest; button layer |
| Banner + button show, no red LOADED box | Metal view not drawing | MTKView delegate; command queue; drawable availability |
| Red LOADED box shows, no menu on tap | Menu Draw() never called | `SimpleMenu::Draw()` branch; `visible` flag |
| Menu opens then crashes | ImGui draw bug | Check NSLog for assert messages; frame count on crash |

---

## Confidence rationale (what we are sure of)

| Claim | Basis |
|---|---|
| Dylib compiles clean | V3/V4 artifact 753 KB; GitHub Actions success |
| install_name is correct | Grep verified pre-ship; ESign loads this path |
| ImGui context created before Metal draws | Explicit boot order; MTKView starts paused |
| UIKit banner is independent of Metal/ImGui | Uses only UILabel + UIColor; no renderer dependency |
| SAFE_MODE is default on | `#define KOVA_SAFE_MODE 1` in Tweak.xm, no `#if` reordering |

## Confidence gaps (what we are NOT sure of yet)

| Gap | How to close |
|---|---|
| UIWindow actually shows above codm's Metal layer | User observes banner on-device |
| Metal view actually renders | User observes red LOADED box |
| Touches actually reach ImGui | User toggles checkboxes and sees them stick |

---

## Ready-for-test contract

A build is "ready to ship to user" only when ALL of these are true:

- [ ] GitHub Actions workflow finished with `success` conclusion
- [ ] Artifact size > 400 KB (not a stub)
- [ ] `strings dylib` shows `@executable_path/KovaHax.dylib`
- [ ] `strings dylib` shows `[KovaHax] dylib loaded`
- [ ] `strings dylib` shows `KovaHax ACTIVE` (banner text)
- [ ] `strings dylib` shows at least one menu tab name (ESP/AIM/MISC/BYPASS)
- [ ] Mach-O magic is `0xFEEDFACF` (arm64) when read from file

The ship script performs these as automated grep checks and refuses to send
the dylib to the user if any fail.

---

## What me does NOT promise

1. That patches work (SAFE_MODE is ON — no patches run).
2. That ESP/aimbot do anything (no codm game offsets wired — Phase 5+).
3. That the game won't detect the dylib (anti-tamper is its own topic).
4. That bans are impossible (bypass exists but is unverified live).

Phase 1 success = menu visible + stable. Everything else comes after.
