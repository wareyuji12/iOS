#pragma once
// ============================================================================
// Aimbot — picks a target and (Phase 6) applies aim via Offsets::setAimTarget.
// Separately, exposes FOV radius so KovaESPView can draw the circle itself.
// ============================================================================

namespace Aimbot {
    // Called each ESP frame. Picks the closest-to-crosshair enemy in FOV.
    void Tick(float screenWpt, float screenHpt);

    // For the view: current FOV radius in points (0 = don't draw).
    float FovRadius();
    // Returns true if aimbot is active and the FOV circle should be visible.
    bool FovVisible();

    const char* LastSkipReason();
}
