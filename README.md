# KovaHax CODM — iOS

ImGui menu + anogs bypass for Call of Duty Mobile 1.6.59 (iOS).

**No Mac needed.** GitHub Actions builds everything on a free macOS runner and spits out:
- `KovaHax.deb` — for jailbroken installs
- `codm-kovahax.ipa` — your IPA with the dylib pre-injected (unsigned, ready for TrollStore)

---

## Build it (no Mac)

1. **Push this folder to a GitHub repo.** Public or private, both work.
2. Open **Actions** tab → **"Build KovaHax iOS"** → **Run workflow**.
3. If you want the IPA injected automatically, paste a URL to your decrypted IPA.
   - Upload the IPA somewhere (Dropbox, Mega, transfer.sh, etc.) and paste the direct download link.
   - Or leave blank — you'll just get the .deb and can inject manually later.
4. Wait ~5 minutes. Download artifacts from the run page.

That's it. No Xcode, no Mac, no signing cert.

---

## Install

### TrollStore (best — no sign, lasts forever)
- Grab `codm-kovahax.ipa` from the Actions artifact.
- AirDrop / share to phone → open with TrollStore → install.

### Jailbroken
- Grab `KovaHax.deb` → Filza / Sileo → install → respring.

### Sideloadly (no jailbreak, no TrollStore)
- Grab `codm-kovahax.ipa` → Sideloadly → re-sign with your Apple ID → install.
- Lasts 7 days with free account.

---

## Use

- Launch CODM.
- **Three-finger tap** on screen → menu toggles on/off.
- Menu runs on a floating UIWindow above the game — doesn't touch the game's renderer.

---

## Project layout

```
KovaHax-iOS/
├── Makefile              # Theos build config
├── control               # .deb metadata
├── KovaHax.plist         # bundle filter (loads only in codm)
├── Tweak.x               # ctor: patch anogs + bring up UI
├── Bypass.h              # 14 anogs patches (runtime addresses)
├── UI/
│   ├── KovaOverlay.h/.mm       # UIWindow + Metal view host
│   ├── NTIUiBridge_iOS.h       # standalone bridge (no Android Config)
│   └── VideoReferenceUI.h      # same ImGui menu as Android
├── ImGui/
│   ├── imgui_impl_ios.h/.mm    # touch -> ImGui input
│   └── imgui_impl_metal.*      # pulled by workflow from upstream
├── KittyMemory/                # minimal iOS port
└── .github/workflows/build.yml # the GitHub Actions build
```

---

## The 14 patches

- **2** — ghost mode + global ban (OnRecvData / OnRecvSignature)
- **7** — hold reports (4× GetReportData → null, 3× DelReportData → noop)
- **2** — astral auto-crash (NOP BL _kill + BL _exit, 1 caller each)
- **1** — astral auto 10 year (NOP BL ___memcpy_chk, 1 caller)
- **1** — stack canary stub nuke → kills all 720 auto-ban sites in one patch
- **1** — cxa_guard_abort stub nuke → kills all 6 guard-abort sites

Verified against the arm64 slice of `anogs.framework/anogs` from codm 1.6.59.

---

## Next

- UI renders. Toggles work. Bypass active.
- Not yet wired: ESP draw, aimbot hooks, memory menu patches. Those are game-side.
- When we're ready, add hooks into codm's Metal renderer in a separate `.x` file.
