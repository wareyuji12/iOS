#pragma once
// Font atlas registry and helpers for KovaHax iOS UI.
// Bundles Manrope (Regular/Medium/SemiBold/Bold/ExtraBold), Auto Techno brand
// display face, and FontAwesome 5 Solid icons scaled cleanly for Retina displays.

#include "../ImGui/imgui.h"
#include "Fonts/Icon.h"

namespace KovaFonts {

inline ImFont* Regular  = nullptr; // Manrope-Regular (body copy, controls)
inline ImFont* Medium   = nullptr; // Manrope-Medium (subtitles, chips, diagnostics)
inline ImFont* SemiBold = nullptr; // Manrope-SemiBold (card headers, labels, tabs)
inline ImFont* Bold     = nullptr; // Manrope-Bold (section titles)
inline ImFont* Hero     = nullptr; // Manrope-ExtraBold (hero numbers/banners)
inline ImFont* Brand    = nullptr; // Auto Techno (top wordmark)
inline ImFont* Icons    = nullptr; // FontAwesome 5 Solid (vector UI icons)
inline bool    Loaded   = false;

// Builds all project fonts into io.Fonts at physical pixel scale.
// Guarantees io.Fonts stays non-empty and built even on font decode failure.
bool BuildAtlas(ImGuiIO& io, float scale);

inline ImFont* Fallback() {
    ImFont* current = ImGui::GetFont();
    return current ? current : Regular;
}

inline ImFont* SafeRegular()  { return Regular  ? Regular  : Fallback(); }
inline ImFont* SafeMedium()   { return Medium   ? Medium   : SafeRegular(); }
inline ImFont* SafeSemiBold() { return SemiBold ? SemiBold : SafeRegular(); }
inline ImFont* SafeBold()     { return Bold     ? Bold     : SafeSemiBold(); }
inline ImFont* SafeHero()     { return Hero     ? Hero     : SafeBold(); }
inline ImFont* SafeBrand()    { return Brand    ? Brand    : SafeBold(); }
inline ImFont* SafeIcons()    { return Icons    ? Icons    : SafeSemiBold(); }

inline ImVec2 MeasureText(ImFont* font, const char* text) {
    ImFont* f = font ? font : SafeRegular();
    if (!f || !text) return ImVec2(0.0f, 0.0f);
    return f->CalcTextSizeA(f->FontSize, FLT_MAX, 0.0f, text);
}

inline void DrawText(ImDrawList* dl, ImFont* font, ImVec2 pos, ImU32 col, const char* text) {
    if (!dl || !text) return;
    ImFont* f = font ? font : SafeRegular();
    if (!f) {
        dl->AddText(pos, col, text);
        return;
    }
    dl->AddText(f, f->FontSize, pos, col, text);
}

} // namespace KovaFonts
