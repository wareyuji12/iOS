#pragma once
// Phase 1.4 — SimpleMenu
// A bare-bones ImGui menu used by default (KOVA_USE_REFERENCE_UI=0).
// Tabs: ESP, AIM, MISC, BYPASS (status only).
// Depends on Hacks::state for feature toggles and on globals from Tweak.xm for bypass status.

namespace SimpleMenu {
    // Draws the menu window inside the current ImGui frame (between NewFrame and Render).
    void Draw();
}
