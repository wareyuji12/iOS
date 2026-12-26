#pragma once
// ============================================================================
// Phase 3 — Aimbot (minimal, single aim-apply path)
// Called once per rendered frame BEFORE ImGui::Render() (so FOV circle is drawn
// into the same command buffer).
// ============================================================================
struct ImDrawList;

namespace Aimbot {
    void Tick(ImDrawList* fovDraw, float screenWpx, float screenHpx);
    const char* LastSkipReason();
}
