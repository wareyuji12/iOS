#pragma once
// ============================================================================
// Phase 2 — ESP
// Called once per rendered frame BEFORE ImGui::Render() (so draws use the same
// command buffer).
// ============================================================================
struct ImDrawList;

namespace ESP {
    // Draw enemy boxes (team check), optional distance + skeleton.
    // Does nothing if Offsets::EspReady() is false or master toggle is off.
    void Draw(ImDrawList* dl, float screenWpx, float screenHpx);

    // Returns last error reason (for menu diagnostics).
    const char* LastSkipReason();

    // Configurable max ESP distance (meters).
    float MaxDistance();
    void SetMaxDistance(float meters);
}
