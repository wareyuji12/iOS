#import "KovaOverlay.h"
#include "KovaFonts.h"
#include "SimpleMenu.h"
#include "../ImGui/imgui.h"
#include "../ImGui/imgui_internal.h"
#include "../Hacks/Hacks.h"
#include "../Game/Unity.h"
#include "../Game/Offsets.h"
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"
#include <cmath>
#include <cstdio>

// Globals from Tweak.xm
extern "C" {
    extern bool gKovaAnogsMapped;
    extern int  gKovaPatchesApplied;
    extern int  gKovaHooksInstalled;
    extern bool gKovaBypassActive;
}

namespace SimpleMenu {

static int s_tab = 0;

// ---- Obsidian Monochrome & Coral Red Palette -------------------------------
namespace Theme {
    // Deep obsidian & monochrome graphite surfaces
    constexpr ImU32 BgDeep        = IM_COL32(20,  21,  25,  250); // #141519 parent obsidian
    constexpr ImU32 SidebarBg     = IM_COL32(17,  18,  22,  255); // #111216 left rail
    constexpr ImU32 CardBg        = IM_COL32(26,  27,  33,  252); // #1A1B21 card surface
    constexpr ImU32 CardElevated  = IM_COL32(32,  34,  42,  255); // #20222A active sidebar pill / hover
    constexpr ImU32 CardBorder    = IM_COL32(40,  43,  54,  230); // #282B36 monochrome border
    constexpr ImU32 TrackBg       = IM_COL32(16,  17,  21,  255); // #101115 inset track
    constexpr ImU32 SwitchOffBg   = IM_COL32(54,  57,  69,  255); // #363945 monochrome off track
    constexpr ImU32 SwitchOffRim  = IM_COL32(72,  76,  92,  255); // #484C5C monochrome off rim
    constexpr ImU32 Divider       = IM_COL32(36,  39,  48,  210); // #242730 hairline divider

    // Warm Coral Red accents (aligned with OwlHax #FF575A palette)
    constexpr ImU32 Coral         = IM_COL32(255, 87,  90,  255); // #FF575A primary coral
    constexpr ImU32 CoralDeep     = IM_COL32(238, 72,  80,  255); // #EE4850 rich coral
    constexpr ImU32 CoralBright   = IM_COL32(255, 118, 121, 255); // #FF7679 highlight coral
    constexpr ImU32 CoralSoft     = IM_COL32(255, 87,  90,  36);  // rgba(255, 87, 90, 0.14)
    constexpr ImU32 CoralBorder   = IM_COL32(255, 87,  90,  140); // rgba(255, 87, 90, 0.55)

    // Monochrome typography
    constexpr ImU32 TextPrimary   = IM_COL32(243, 244, 246, 255); // #F3F4F6
    constexpr ImU32 TextSecondary = IM_COL32(156, 160, 171, 255); // #9CA0AB
    constexpr ImU32 TextMuted     = IM_COL32(100, 104, 117, 255); // #646875

    // Restrained status tones (soft sage / warm amber / coral / monochrome slate)
    constexpr ImU32 SageBg          = IM_COL32(74,  180, 120, 32);
    constexpr ImU32 SageBorder      = IM_COL32(94,  200, 140, 120);
    constexpr ImU32 SageText        = IM_COL32(134, 230, 174, 255);

    constexpr ImU32 AmberBg         = IM_COL32(217, 155, 58,  32);
    constexpr ImU32 AmberBorder     = IM_COL32(235, 170, 75,  120);
    constexpr ImU32 AmberText       = IM_COL32(245, 198, 120, 255);

    constexpr ImU32 CoralPillBg     = IM_COL32(255, 94,  98,  36);
    constexpr ImU32 CoralPillBorder = IM_COL32(255, 94,  98,  140);
    constexpr ImU32 CoralPillText   = IM_COL32(255, 138, 141, 255);

    constexpr ImU32 NeutralBg       = IM_COL32(34,  37,  46,  195);
    constexpr ImU32 NeutralBorder   = IM_COL32(62,  66,  80,  190);
    constexpr ImU32 NeutralText     = IM_COL32(216, 220, 228, 255);
}

static inline ImU32 LerpColU32(ImU32 a, ImU32 b, float t) {
    t = ImClamp(t, 0.0f, 1.0f);
    ImVec4 ca = ImGui::ColorConvertU32ToFloat4(a);
    ImVec4 cb = ImGui::ColorConvertU32ToFloat4(b);
    return ImGui::ColorConvertFloat4ToU32(ImVec4(
        ca.x + (cb.x - ca.x) * t,
        ca.y + (cb.y - ca.y) * t,
        ca.z + (cb.z - ca.z) * t,
        ca.w + (cb.w - ca.w) * t));
}

// ---- Vector / FontAwesome Tab & Telemetry Icons ----------------------------
static void DrawTabIcon(ImDrawList* dl, int tabIdx, ImVec2 c, float r, ImU32 col, float s, float iconScale = 1.0f) {
    if (KovaFonts::Loaded && KovaFonts::Icons) {
        static const char* kGlyphs[4] = {
            ICON_FA_EYE,
            ICON_FA_CROSSHAIRS,
            ICON_FA_SHIELD_ALT,
            ICON_FA_MICROCHIP
        };
        int idx = (tabIdx >= 0 && tabIdx < 4) ? tabIdx : 3;
        ImFont* f = KovaFonts::SafeIcons();
        float drawSize = ImMax(8.0f, f->FontSize * iconScale);
        ImVec2 gs = f->CalcTextSizeA(drawSize, FLT_MAX, 0.0f, kGlyphs[idx]);
        dl->AddText(f, drawSize, ImVec2(c.x - gs.x * 0.5f, c.y - gs.y * 0.5f), col, kGlyphs[idx]);
        return;
    }

    float lw = ImMax(1.25f, 1.5f * s);
    if (tabIdx == 0) {
        // Eye icon (ESP)
        ImVec2 topPts[5] = {
            ImVec2(c.x - r, c.y),
            ImVec2(c.x - r * 0.45f, c.y - r * 0.56f),
            ImVec2(c.x, c.y - r * 0.68f),
            ImVec2(c.x + r * 0.45f, c.y - r * 0.56f),
            ImVec2(c.x + r, c.y)
        };
        ImVec2 botPts[5] = {
            ImVec2(c.x - r, c.y),
            ImVec2(c.x - r * 0.45f, c.y + r * 0.56f),
            ImVec2(c.x, c.y + r * 0.68f),
            ImVec2(c.x + r * 0.45f, c.y + r * 0.56f),
            ImVec2(c.x + r, c.y)
        };
        dl->AddPolyline(topPts, 5, col, ImDrawFlags_None, lw);
        dl->AddPolyline(botPts, 5, col, ImDrawFlags_None, lw);
        dl->AddCircle(c, r * 0.34f, col, 16, lw);
        dl->AddCircleFilled(c, ImMax(1.4f, r * 0.14f), col, 12);
    } else if (tabIdx == 1) {
        // Crosshair icon (AIM)
        dl->AddCircle(c, r * 0.68f, col, 20, lw);
        float inR = r * 0.40f;
        float outR = r * 1.00f;
        dl->AddLine(ImVec2(c.x - outR, c.y), ImVec2(c.x - inR, c.y), col, lw);
        dl->AddLine(ImVec2(c.x + inR, c.y), ImVec2(c.x + outR, c.y), col, lw);
        dl->AddLine(ImVec2(c.x, c.y - outR), ImVec2(c.x, c.y - inR), col, lw);
        dl->AddLine(ImVec2(c.x, c.y + inR), ImVec2(c.x, c.y + outR), col, lw);
        dl->AddCircleFilled(c, ImMax(1.4f, r * 0.16f), col, 12);
    } else {
        // Shield icon (BYPASS)
        ImVec2 shield[6] = {
            ImVec2(c.x, c.y - r * 0.92f),
            ImVec2(c.x + r * 0.78f, c.y - r * 0.58f),
            ImVec2(c.x + r * 0.72f, c.y + r * 0.12f),
            ImVec2(c.x, c.y + r * 0.92f),
            ImVec2(c.x - r * 0.72f, c.y + r * 0.12f),
            ImVec2(c.x - r * 0.78f, c.y - r * 0.58f)
        };
        dl->AddPolyline(shield, 6, col, ImDrawFlags_Closed, lw);
        ImVec2 chk[3] = {
            ImVec2(c.x - r * 0.30f, c.y + r * 0.02f),
            ImVec2(c.x - r * 0.06f, c.y + r * 0.28f),
            ImVec2(c.x + r * 0.36f, c.y - r * 0.24f)
        };
        dl->AddPolyline(chk, 3, col, ImDrawFlags_None, lw);
    }
}

// ---- Card container (uses DrawList channels; never nest cards) --------------
struct CardScope {
    ImDrawList* dl;
    ImVec2 start;
    float width;
    float padX;
    float padBot;
    float s;
    bool accent;
};

static CardScope BeginCard(const char* title, float s, bool accent, float explicitWidth) {
    CardScope card{};
    card.dl = ImGui::GetWindowDrawList();
    card.width = ImMax(80.0f * s, explicitWidth > 0.0f ? explicitWidth : ImGui::GetContentRegionAvail().x);
    card.padX = 12.0f * s;
    card.padBot = 10.0f * s;
    card.s = s;
    card.accent = accent;

    float padTop = 10.0f * s;
    card.start = ImGui::GetCursorScreenPos();
    card.dl->ChannelsSplit(2);
    card.dl->ChannelsSetCurrent(1);

    ImGui::BeginGroup();
    ImGui::Dummy(ImVec2(card.width, padTop));
    ImGui::Indent(card.padX);

    if (title && title[0] != '\0') {
        float innerW = ImMax(20.0f * s, card.width - card.padX * 2.0f);
        ImVec2 tp = ImGui::GetCursorScreenPos();
        ImFont* titleFont = KovaFonts::SafeSemiBold();
        ImVec2 ts = KovaFonts::MeasureText(titleFont, title);
        float lineH = ts.y;
        card.dl->AddRectFilled(
            ImVec2(tp.x, tp.y + 2.0f * s),
            ImVec2(tp.x + 3.0f * s, tp.y + lineH - 2.0f * s),
            accent ? Theme::Coral : Theme::TextMuted, 1.5f * s);
        KovaFonts::DrawText(card.dl, titleFont, ImVec2(tp.x + 9.0f * s, tp.y), Theme::TextSecondary, title);
        ImGui::Dummy(ImVec2(innerW, lineH + 2.0f * s));

        ImVec2 sepP = ImGui::GetCursorScreenPos();
        card.dl->AddLine(
            ImVec2(sepP.x, sepP.y),
            ImVec2(sepP.x + innerW, sepP.y),
            Theme::Divider, 1.0f * s);
        ImGui::Dummy(ImVec2(innerW, 4.0f * s));
    }
    return card;
}

static void EndCard(const CardScope& card) {
    ImGui::Unindent(card.padX);
    ImGui::Dummy(ImVec2(card.width, card.padBot));
    ImGui::EndGroup();

    ImVec2 itemMax = ImGui::GetItemRectMax();
    ImVec2 cardMin = card.start;
    ImVec2 cardMax(card.start.x + card.width, ImMax(card.start.y + 12.0f * card.s, itemMax.y));
    float rounding = 14.0f * card.s;

    card.dl->ChannelsSetCurrent(0);
    card.dl->AddRectFilled(cardMin, cardMax, Theme::CardBg, rounding, ImDrawFlags_RoundCornersAll);
    if (card.accent) {
        card.dl->AddRectFilledMultiColor(
            ImVec2(cardMin.x + 1.0f, cardMin.y + 1.0f),
            ImVec2(cardMax.x - 1.0f, ImMin(cardMax.y - 1.0f, cardMin.y + 40.0f * card.s)),
            IM_COL32(255, 94, 98, 22), IM_COL32(255, 94, 98, 8),
            IM_COL32(255, 94, 98, 0),  IM_COL32(255, 94, 98, 0));
    }
    card.dl->AddRect(
        cardMin, cardMax,
        card.accent ? Theme::CoralBorder : Theme::CardBorder,
        rounding, ImDrawFlags_RoundCornersAll, 1.0f * card.s);
    card.dl->ChannelsMerge();
}

// ---- Top Summary Mini-Card -------------------------------------------------
static void DrawSummaryMiniCard(const char* title, const char* value, const char* sub,
                                ImU32 valueCol, ImU32 chipBg, int iconIdx,
                                float width, float height, float s) {
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float w = ImMax(60.0f * s, width);
    float h = ImMax(44.0f * s, height);
    ImVec2 pMin = ImGui::GetCursorScreenPos();
    ImVec2 pMax(pMin.x + w, pMin.y + h);

    dl->AddRectFilled(pMin, pMax, Theme::CardBg, 13.0f * s, ImDrawFlags_RoundCornersAll);
    dl->AddRect(pMin, pMax, Theme::CardBorder, 13.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float pad = 8.0f * s;
    float chipR = 8.5f * s;
    ImVec2 chipCenter(pMin.x + pad + chipR, pMin.y + pad + chipR);
    dl->AddCircleFilled(chipCenter, chipR, chipBg, 18);
    if (iconIdx >= 0 && iconIdx <= 3) {
        DrawTabIcon(dl, iconIdx, chipCenter, 4.5f * s, valueCol, s, 0.72f);
    } else {
        dl->AddCircleFilled(chipCenter, 3.0f * s, valueCol, 12);
    }

    ImFont* medFont = KovaFonts::SafeMedium();
    ImFont* valFont = KovaFonts::SafeSemiBold();
    float titleH = medFont->FontSize;
    float valH = valFont->FontSize;
    float textLeft = pMin.x + pad;
    float clipRight = pMax.x - pad;
    if (clipRight > textLeft) {
        dl->PushClipRect(ImVec2(textLeft, pMin.y), ImVec2(clipRight, pMax.y), true);
        float titleX = chipCenter.x + chipR + 6.0f * s;
        if (titleX < clipRight) {
            KovaFonts::DrawText(dl, medFont, ImVec2(titleX, chipCenter.y - titleH * 0.5f), Theme::TextSecondary, title);
        }
        float valY = pMin.y + pad + chipR * 2.0f + 4.0f * s;
        KovaFonts::DrawText(dl, valFont, ImVec2(textLeft, valY), valueCol, value);
        float subY = valY + valH + 1.0f * s;
        if (sub && sub[0] != '\0' && subY + titleH <= pMax.y - 2.0f * s) {
            KovaFonts::DrawText(dl, medFont, ImVec2(textLeft, subY), Theme::TextMuted, sub);
        }
        dl->PopClipRect();
    }

    ImGui::Dummy(ImVec2(w, h));
}

// ---- Left Vertical Sidebar Rail --------------------------------------------
static void DrawLeftSidebar(const char* const* labels, int count, int* activeTab,
                            float width, float height, float s) {
    if (!labels || count <= 0 || !activeTab) return;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float railW = ImMax(52.0f * s, width);
    float railH = ImMax(80.0f * s, height);

    ImVec2 railMin = ImGui::GetCursorScreenPos();
    ImVec2 railMax(railMin.x + railW, railMin.y + railH);
    dl->AddRectFilled(railMin, railMax, Theme::SidebarBg, 14.0f * s, ImDrawFlags_RoundCornersAll);
    dl->AddRect(railMin, railMax, Theme::CardBorder, 14.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float padX = 6.0f * s;
    float padY = 8.0f * s;
    float gap = 6.0f * s;
    float btnW = ImMax(36.0f * s, railW - padX * 2.0f);
    float btnH = ImMin(60.0f * s, ImMax(42.0f * s, (railH - padY * 2.0f - gap * (float)(count - 1)) / (float)count));

    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(0.0f, gap));
    ImGui::PushID("##sidebar_tabs");
    for (int i = 0; i < count; ++i) {
        ImGui::SetCursorScreenPos(ImVec2(railMin.x + padX, railMin.y + padY + (float)i * (btnH + gap)));
        ImGui::PushID(i);
        ImVec2 bMin = ImGui::GetCursorScreenPos();
        if (ImGui::InvisibleButton("##stab", ImVec2(btnW, btnH))) {
            *activeTab = i;
        }
        bool hovered = ImGui::IsItemHovered();
        bool active = (*activeTab == i);
        ImVec2 bMax(bMin.x + btnW, bMin.y + btnH);

        if (active) {
            dl->AddRectFilled(bMin, bMax, Theme::CardElevated, 11.0f * s, ImDrawFlags_RoundCornersAll);
            dl->AddRect(bMin, bMax, IM_COL32(54, 58, 72, 220),
                        11.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);
            // Coral-red vertical accent bar on the right edge of the active tab
            float barW = 3.0f * s;
            float barPadY = 9.0f * s;
            dl->AddRectFilled(
                ImVec2(bMax.x - barW - 1.5f * s, bMin.y + barPadY),
                ImVec2(bMax.x - 1.5f * s, bMax.y - barPadY),
                Theme::Coral, barW * 0.5f, ImDrawFlags_RoundCornersAll);
        } else if (hovered) {
            dl->AddRectFilled(bMin, bMax, IM_COL32(255, 255, 255, 10), 11.0f * s, ImDrawFlags_RoundCornersAll);
        }

        float iconR = 7.5f * s;
        ImVec2 iconCenter(bMin.x + btnW * 0.5f, bMin.y + btnH * 0.35f);
        ImU32 iconCol = active ? Theme::TextPrimary : Theme::TextSecondary;
        DrawTabIcon(dl, i, iconCenter, iconR, iconCol, s, 1.05f);

        const char* lbl = labels[i] ? labels[i] : "";
        ImFont* lblFont = active ? KovaFonts::SafeSemiBold() : KovaFonts::SafeMedium();
        ImVec2 ts = KovaFonts::MeasureText(lblFont, lbl);
        ImVec2 textPos(
            bMin.x + (btnW - ts.x) * 0.5f,
            bMin.y + btnH * 0.58f);
        KovaFonts::DrawText(dl, lblFont, textPos, active ? Theme::TextPrimary : Theme::TextMuted, lbl);

        ImGui::PopID();
    }
    ImGui::PopID();
    ImGui::PopStyleVar();
}

// ---- iOS-Style Pill Toggle Switch ------------------------------------------
static bool PillToggle(const char* label, bool* value, float width, float s, bool isMaster = false) {
    if (!label || !value) return false;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowH = isMaster ? 36.0f * s : 30.0f * s;
    float rowW = ImMax(90.0f * s, width);

    ImGui::PushID(label);
    ImVec2 pMin = ImGui::GetCursorScreenPos();
    bool clicked = ImGui::InvisibleButton("##toggle", ImVec2(rowW, rowH));
    if (clicked) {
        *value = !(*value);
    }
    bool hovered = ImGui::IsItemHovered();
    bool held = ImGui::IsItemActive();

    ImVec2 pMax(pMin.x + rowW, pMin.y + rowH);
    if (isMaster && *value) {
        dl->AddRectFilled(pMin, pMax, Theme::CoralSoft, 10.0f * s, ImDrawFlags_RoundCornersAll);
    } else if (hovered || held) {
        dl->AddRectFilled(pMin, pMax, IM_COL32(255, 255, 255, 10), 10.0f * s, ImDrawFlags_RoundCornersAll);
    }

    // Animated switch position in ImGui storage
    ImGuiStorage* storage = ImGui::GetStateStorage();
    ImGuiID animId = ImGui::GetID("##anim");
    float target = *value ? 1.0f : 0.0f;
    float anim = storage->GetFloat(animId, target);
    float dt = ImClamp(ImGui::GetIO().DeltaTime, 0.0f, 0.05f);
    anim += (target - anim) * ImMin(1.0f, dt * 16.0f);
    if (fabsf(target - anim) < 0.005f) anim = target;
    storage->SetFloat(animId, anim);

    float swW = 38.0f * s;
    float swH = 20.0f * s;
    float swPadR = isMaster ? 6.0f * s : 2.0f * s;
    ImVec2 swMin(pMax.x - swW - swPadR, pMin.y + (rowH - swH) * 0.5f);
    ImVec2 swMax(swMin.x + swW, swMin.y + swH);

    ImU32 trackCol = LerpColU32(Theme::SwitchOffBg, Theme::Coral, anim);
    ImU32 rimCol   = LerpColU32(Theme::SwitchOffRim, Theme::CoralBright, anim);
    dl->AddRectFilled(swMin, swMax, trackCol, swH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(swMin, swMax, rimCol, swH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float knobInset = 2.5f * s;
    float knobR = (swH - knobInset * 2.0f) * 0.5f;
    float knobX = swMin.x + knobInset + knobR + anim * (swW - (knobInset + knobR) * 2.0f);
    float knobY = (swMin.y + swMax.y) * 0.5f;
    dl->AddCircleFilled(ImVec2(knobX, knobY + 1.0f * s), knobR, IM_COL32(0, 0, 0, 80), 20);
    dl->AddCircleFilled(ImVec2(knobX, knobY), knobR, LerpColU32(IM_COL32(190, 194, 204, 255), Theme::TextPrimary, anim), 20);

    // Label on left (clipped before switch)
    ImFont* labelFont = isMaster ? KovaFonts::SafeSemiBold() : KovaFonts::SafeRegular();
    float textPadL = isMaster ? 8.0f * s : 2.0f * s;
    float textH = labelFont->FontSize;
    ImVec2 textPos(pMin.x + textPadL, pMin.y + (rowH - textH) * 0.5f);
    ImU32 textCol = (*value || isMaster) ? Theme::TextPrimary : Theme::TextSecondary;
    ImVec2 clipMax(swMin.x - 8.0f * s, pMax.y);
    if (clipMax.x > textPos.x) {
        dl->PushClipRect(pMin, clipMax, true);
        KovaFonts::DrawText(dl, labelFont, textPos, textCol, label);
        dl->PopClipRect();
    }

    ImGui::PopID();
    return clicked;
}

// ---- Custom Filled-Track Pill Slider ---------------------------------------
static bool PillSliderFloat(const char* label, float* value, float minVal, float maxVal, const char* fmt, float width, float s) {
    if (!label || !value || !fmt) return false;
    float range = maxVal - minVal;
    if (range <= 0.0f) return false;

    ImDrawList* dl = ImGui::GetWindowDrawList();
    ImGuiIO& io = ImGui::GetIO();
    float rowW = ImMax(100.0f * s, width);

    ImGui::PushID(label);
    ImVec2 pMin = ImGui::GetCursorScreenPos();
    ImFont* lblFont = KovaFonts::SafeRegular();
    ImFont* badgeFont = KovaFonts::SafeMedium();
    float labelH = lblFont->FontSize;
    float headerH = labelH + 4.0f * s;
    float touchH = 26.0f * s;

    // Header row: label left, value pill right
    KovaFonts::DrawText(dl, lblFont, ImVec2(pMin.x, pMin.y + 1.0f * s), Theme::TextSecondary, label);
    char valBuf[48];
    std::snprintf(valBuf, sizeof(valBuf), fmt, *value);
    ImVec2 vSize = KovaFonts::MeasureText(badgeFont, valBuf);
    float badgePadX = 8.0f * s;
    float badgeH = ImMax(badgeFont->FontSize + 4.0f * s, labelH + 2.0f * s);
    float badgeW = vSize.x + badgePadX * 2.0f;
    ImVec2 badgeMin(pMin.x + rowW - badgeW, pMin.y);
    ImVec2 badgeMax(pMin.x + rowW, pMin.y + badgeH);
    dl->AddRectFilled(badgeMin, badgeMax, Theme::TrackBg, badgeH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(badgeMin, badgeMax, Theme::CardBorder, badgeH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
    KovaFonts::DrawText(dl, badgeFont, ImVec2(badgeMin.x + badgePadX, badgeMin.y + (badgeH - vSize.y) * 0.5f), Theme::TextPrimary, valBuf);

    // Interactive track hit area
    ImGui::Dummy(ImVec2(rowW, ImMax(1.0f, headerH - ImGui::GetStyle().ItemSpacing.y)));
    ImVec2 hitMin = ImGui::GetCursorScreenPos();
    ImGui::InvisibleButton("##slider", ImVec2(rowW, touchH));
    bool active = ImGui::IsItemActive();
    bool hovered = ImGui::IsItemHovered();

    float thumbR = 8.0f * s;
    float trackH = 8.0f * s;
    float trackCenterY = hitMin.y + touchH * 0.5f;
    ImVec2 trackMin(hitMin.x, trackCenterY - trackH * 0.5f);
    ImVec2 trackMax(hitMin.x + rowW, trackCenterY + trackH * 0.5f);
    float usableW = ImMax(1.0f, rowW - thumbR * 2.0f);

    bool changed = false;
    if (active && ImGui::IsMousePosValid(&io.MousePos)) {
        float newFrac = ImClamp((io.MousePos.x - (hitMin.x + thumbR)) / usableW, 0.0f, 1.0f);
        float newVal = minVal + newFrac * range;
        if (fabsf(newVal - *value) > 1e-4f) {
            *value = newVal;
            changed = true;
        }
    }

    float frac = ImClamp((*value - minVal) / range, 0.0f, 1.0f);
    float thumbX = hitMin.x + thumbR + frac * usableW;

    // Track background
    dl->AddRectFilled(trackMin, trackMax, Theme::SwitchOffBg, trackH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(trackMin, trackMax, Theme::CardBorder, trackH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);

    // Filled track (thumbX - trackMin.x >= thumbR == trackH, so pill rounding is always well-formed)
    dl->AddRectFilled(trackMin, ImVec2(thumbX, trackMax.y), Theme::Coral, trackH * 0.5f, ImDrawFlags_RoundCornersAll);

    // Thumb halo + ring + center
    if (active || hovered) {
        dl->AddCircleFilled(ImVec2(thumbX, trackCenterY), thumbR + 4.0f * s, IM_COL32(255, 94, 98, active ? 76 : 38), 24);
    }
    dl->AddCircleFilled(ImVec2(thumbX, trackCenterY), thumbR, Theme::CoralBright, 24);
    dl->AddCircleFilled(ImVec2(thumbX, trackCenterY), ImMax(2.0f * s, thumbR - 2.5f * s), Theme::TextPrimary, 24);

    ImGui::PopID();
    return changed;
}

// ---- Segmented Pill Selector for Discrete Int Options ----------------------
static bool SegmentedSelector(const char* label, int* value, const char* const* options, int count, float width, float s) {
    if (!label || !value || !options || count <= 0) return false;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowW = ImMax(100.0f * s, width);

    ImGui::PushID(label);
    ImFont* lblFont = KovaFonts::SafeRegular();
    ImVec2 lp = ImGui::GetCursorScreenPos();
    float labelH = lblFont->FontSize;
    KovaFonts::DrawText(dl, lblFont, lp, Theme::TextSecondary, label);
    ImGui::Dummy(ImVec2(rowW, ImMax(1.0f, labelH - 4.0f * s)));

    float trackH = 30.0f * s;
    float pad = 3.0f * s;
    float gap = 3.0f * s;
    ImVec2 trackMin = ImGui::GetCursorScreenPos();
    ImVec2 trackMax(trackMin.x + rowW, trackMin.y + trackH);
    dl->AddRectFilled(trackMin, trackMax, Theme::TrackBg, 11.0f * s, ImDrawFlags_RoundCornersAll);
    dl->AddRect(trackMin, trackMax, Theme::CardBorder, 11.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float innerW = rowW - pad * 2.0f;
    float pillW = ImMax(16.0f * s, (innerW - (float)(count - 1) * gap) / (float)count);
    bool changed = false;

    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(gap, ImGui::GetStyle().ItemSpacing.y));
    for (int i = 0; i < count; ++i) {
        if (i > 0) ImGui::SameLine(0.0f, gap);
        ImGui::PushID(i);
        float padL = (i == 0) ? pad : 0.0f;
        float padR = (i == count - 1) ? pad : 0.0f;
        float btnW = pillW + padL + padR;
        ImVec2 bMin = ImGui::GetCursorScreenPos();
        if (ImGui::InvisibleButton("##opt", ImVec2(btnW, trackH))) {
            if (*value != i) {
                *value = i;
                changed = true;
            }
        }
        bool hovered = ImGui::IsItemHovered();
        bool selected = (*value == i);
        ImVec2 pillMin(bMin.x + padL, bMin.y + pad);
        ImVec2 pillMax(bMin.x + padL + pillW, bMin.y + trackH - pad);
        float pillR = 8.0f * s;

        if (selected) {
            dl->AddRectFilled(pillMin, pillMax, Theme::CoralDeep, pillR, ImDrawFlags_RoundCornersAll);
            dl->AddRect(pillMin, pillMax, Theme::CoralBright, pillR, ImDrawFlags_RoundCornersAll, 1.0f * s);
        } else if (hovered) {
            dl->AddRectFilled(pillMin, pillMax, Theme::CardElevated, pillR, ImDrawFlags_RoundCornersAll);
        }

        const char* opt = options[i] ? options[i] : "";
        ImFont* optFont = selected ? KovaFonts::SafeSemiBold() : KovaFonts::SafeMedium();
        ImVec2 ts = KovaFonts::MeasureText(optFont, opt);
        KovaFonts::DrawText(
            dl, optFont,
            ImVec2((pillMin.x + pillMax.x - ts.x) * 0.5f, (pillMin.y + pillMax.y - ts.y) * 0.5f),
            selected ? Theme::TextPrimary : Theme::TextSecondary,
            opt);
        ImGui::PopID();
    }
    ImGui::PopStyleVar();
    ImGui::PopID();
    return changed;
}

// ---- Status Pill Row (BYPASS / RUNTIME cards) ------------------------------
static void StatusPillRow(const char* label, const char* pillText,
                          ImU32 bgCol, ImU32 borderCol, ImU32 textCol,
                          float width, float s) {
    if (!label || !pillText) return;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowW = ImMax(100.0f * s, width);
    float rowH = 25.0f * s;
    ImVec2 pMin = ImGui::GetCursorScreenPos();

    ImFont* lblFont = KovaFonts::SafeRegular();
    ImFont* pillFont = KovaFonts::SafeMedium();
    ImVec2 ts = KovaFonts::MeasureText(pillFont, pillText);
    float pillPadX = 9.0f * s;
    float pillH = 20.0f * s;
    float pillW = ts.x + pillPadX * 2.0f;
    ImVec2 pillMin(pMin.x + rowW - pillW, pMin.y + (rowH - pillH) * 0.5f);
    ImVec2 pillMax(pMin.x + rowW, pillMin.y + pillH);

    float lineH = lblFont->FontSize;
    float labelClipX = ImMax(pMin.x + 20.0f * s, pillMin.x - 8.0f * s);
    dl->PushClipRect(pMin, ImVec2(labelClipX, pMin.y + rowH), true);
    KovaFonts::DrawText(dl, lblFont, ImVec2(pMin.x, pMin.y + (rowH - lineH) * 0.5f), Theme::TextSecondary, label);
    dl->PopClipRect();

    dl->AddRectFilled(pillMin, pillMax, bgCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(pillMin, pillMax, borderCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
    KovaFonts::DrawText(dl, pillFont, ImVec2(pillMin.x + pillPadX, pillMin.y + (pillH - ts.y) * 0.5f), textCol, pillText);

    ImGui::Dummy(ImVec2(rowW, rowH));
}

static void DiagnosticRow(const char* label, const char* reason, float width, float s) {
    if (!label) return;
    const char* safeReason = reason ? reason : "idle";
    ImDrawList* dl = ImGui::GetWindowDrawList();
    ImFont* diagFont = KovaFonts::SafeMedium();
    float rowW = ImMax(100.0f * s, width);
    float rowH = 22.0f * s;
    ImVec2 pMin = ImGui::GetCursorScreenPos();
    float lineH = diagFont->FontSize;

    char buf[128];
    std::snprintf(buf, sizeof(buf), "%s: %s", label, safeReason);
    dl->PushClipRect(pMin, ImVec2(pMin.x + rowW, pMin.y + rowH), true);
    KovaFonts::DrawText(dl, diagFont, ImVec2(pMin.x, pMin.y + (rowH - lineH) * 0.5f), Theme::TextMuted, buf);
    dl->PopClipRect();

    ImGui::Dummy(ImVec2(rowW, rowH));
}

// ---- Top Header Telemetry Pill Helper --------------------------------------
static float MeasureHeaderPill(const char* text, float s) {
    ImVec2 ts = KovaFonts::MeasureText(KovaFonts::SafeMedium(), text);
    return 18.0f * s + ts.x + 10.0f * s;
}

static void DrawHeaderPill(ImDrawList* dl, ImVec2 pMin, float pillW, float pillH,
                           const char* text, ImU32 dotCol, ImU32 bgCol, ImU32 borderCol, ImU32 textCol, float s) {
    ImFont* pillFont = KovaFonts::SafeMedium();
    ImVec2 pMax(pMin.x + pillW, pMin.y + pillH);
    dl->AddRectFilled(pMin, pMax, bgCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(pMin, pMax, borderCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
    dl->AddCircleFilled(ImVec2(pMin.x + 10.0f * s, (pMin.y + pMax.y) * 0.5f), 3.0f * s, dotCol, 12);
    ImVec2 ts = KovaFonts::MeasureText(pillFont, text);
    KovaFonts::DrawText(dl, pillFont, ImVec2(pMin.x + 17.0f * s, pMin.y + (pillH - ts.y) * 0.5f), textCol, text);
}

// ---- Main Menu Entry -------------------------------------------------------
void Draw() {
    ImGuiIO& io = ImGui::GetIO();
    ImVec2 ds = io.DisplaySize;
    if (ds.x <= 0.0f || ds.y <= 0.0f) return;

    // DisplaySize and FontSize are in framebuffer pixels; derive logical pt->px scale.
    const float s = ImMax(1.0f, ImGui::GetFontSize() / 14.0f);
    float W = ImMin(640.f * s, ds.x * 0.90f);
    float H = ImMin(380.f * s, ds.y * 0.86f);

    static ImVec2 s_lastDs(0.f, 0.f);
    bool dsChanged = (s_lastDs.x != ds.x || s_lastDs.y != ds.y);
    s_lastDs = ds;
    ImGuiCond cond = dsChanged ? ImGuiCond_Always : ImGuiCond_Once;

    ImGui::SetNextWindowSize(ImVec2(W, H), cond);
    ImGui::SetNextWindowPos(ImVec2((ds.x - W) * 0.5f, (ds.y - H) * 0.5f), cond);

    ImGui::PushStyleColor(ImGuiCol_WindowBg,             ImVec4(0.078f, 0.082f, 0.098f, 0.98f)); // #141519
    ImGui::PushStyleColor(ImGuiCol_Border,               ImVec4(0.153f, 0.161f, 0.196f, 0.94f)); // #272932
    ImGui::PushStyleColor(ImGuiCol_ScrollbarBg,          ImVec4(0.0f,   0.0f,   0.0f,   0.0f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrab,        ImVec4(0.24f,  0.25f,  0.30f,  0.72f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrabHovered, ImVec4(1.0f,   0.369f, 0.384f, 0.85f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrabActive,  ImVec4(1.0f,   0.478f, 0.494f, 1.0f));

    ImGui::PushStyleVar(ImGuiStyleVar_WindowRounding,    18.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding,     ImVec2(14.0f * s, 12.0f * s));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowBorderSize,  1.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing,       ImVec2(8.0f * s, 8.0f * s));
    ImGui::PushStyleVar(ImGuiStyleVar_ScrollbarSize,   5.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_ScrollbarRounding, 2.5f * s);

    ImGuiWindowFlags flags = ImGuiWindowFlags_NoTitleBar |
                             ImGuiWindowFlags_NoCollapse |
                             ImGuiWindowFlags_NoResize |
                             ImGuiWindowFlags_NoSavedSettings;

    if (ImGui::Begin("KovaHax", nullptr, flags)) {
        ImDrawList* winDl = ImGui::GetWindowDrawList();
        ImVec2 winPos = ImGui::GetWindowPos();
        ImVec2 winSize = ImGui::GetWindowSize();

        // Subtle monochrome top glass sheen
        winDl->AddRectFilledMultiColor(
            ImVec2(winPos.x + 1.0f, winPos.y + 1.0f),
            ImVec2(winPos.x + winSize.x - 1.0f, ImMin(winPos.y + winSize.y - 1.0f, winPos.y + 44.0f * s)),
            IM_COL32(255, 255, 255, 8), IM_COL32(255, 255, 255, 3),
            IM_COL32(255, 255, 255, 0), IM_COL32(255, 255, 255, 0));

        float availW = ImMax(160.0f * s, ImGui::GetContentRegionAvail().x);

        // ---- Top Header Bar ------------------------------------------------
        {
            ImVec2 hp = ImGui::GetCursorScreenPos();
            float headerH = 30.0f * s;

            // Coral orb + Auto Techno Wordmark + v4 badge
            winDl->AddCircleFilled(ImVec2(hp.x + 6.0f * s, hp.y + headerH * 0.5f), 6.0f * s, IM_COL32(255, 87, 90, 52), 16);
            winDl->AddCircleFilled(ImVec2(hp.x + 6.0f * s, hp.y + headerH * 0.5f), 3.5f * s, Theme::CoralBright, 16);

            ImFont* brandFont = KovaFonts::SafeBrand();
            const char* brand = "KOVAHAX";
            ImVec2 brandSize = KovaFonts::MeasureText(brandFont, brand);
            KovaFonts::DrawText(winDl, brandFont,
                                ImVec2(hp.x + 17.0f * s, hp.y + (headerH - brandSize.y) * 0.5f),
                                Theme::TextPrimary, brand);

            ImFont* verFont = KovaFonts::SafeMedium();
            const char* verBadge = "v4";
            ImVec2 vs = KovaFonts::MeasureText(verFont, verBadge);
            float vx = hp.x + 17.0f * s + brandSize.x + 8.0f * s;
            float vh = 18.0f * s;
            float vw = vs.x + 12.0f * s;
            ImVec2 vMin(vx, hp.y + (headerH - vh) * 0.5f);
            ImVec2 vMax(vx + vw, vMin.y + vh);
            winDl->AddRectFilled(vMin, vMax, Theme::CoralSoft, vh * 0.5f, ImDrawFlags_RoundCornersAll);
            winDl->AddRect(vMin, vMax, Theme::CoralBorder, vh * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
            KovaFonts::DrawText(winDl, verFont,
                                ImVec2(vMin.x + 6.0f * s, vMin.y + (vh - vs.y) * 0.5f),
                                Theme::CoralBright, verBadge);

            // Far-right circular dark close chevron button
            float closeSize = 26.0f * s;
            ImVec2 closeMin(hp.x + availW - closeSize, hp.y + (headerH - closeSize) * 0.5f);
            ImGui::SetCursorScreenPos(closeMin);
            if (ImGui::InvisibleButton("##close_menu", ImVec2(closeSize, closeSize))) {
                [[KovaOverlay shared] hide];
            }
            bool closeHov = ImGui::IsItemHovered();
            ImVec2 closeCenter(closeMin.x + closeSize * 0.5f, closeMin.y + closeSize * 0.5f);
            winDl->AddCircleFilled(closeCenter, closeSize * 0.5f,
                                   closeHov ? Theme::CardElevated : Theme::CardBg, 24);
            winDl->AddCircle(closeCenter, closeSize * 0.5f,
                             closeHov ? Theme::CoralBorder : Theme::CardBorder, 24, 1.0f * s);
            if (KovaFonts::Loaded && KovaFonts::Icons) {
                ImFont* iconFont = KovaFonts::SafeIcons();
                float sz = ImMax(8.0f, iconFont->FontSize * 0.85f);
                ImVec2 gs = iconFont->CalcTextSizeA(sz, FLT_MAX, 0.0f, ICON_FA_CHEVRON_LEFT);
                winDl->AddText(iconFont, sz,
                               ImVec2(closeCenter.x - gs.x * 0.55f, closeCenter.y - gs.y * 0.5f),
                               closeHov ? Theme::CoralBright : Theme::TextPrimary,
                               ICON_FA_CHEVRON_LEFT);
            } else {
                float cr = 4.2f * s;
                ImVec2 chev[3] = {
                    ImVec2(closeCenter.x + cr * 0.55f, closeCenter.y - cr),
                    ImVec2(closeCenter.x - cr * 0.55f, closeCenter.y),
                    ImVec2(closeCenter.x + cr * 0.55f, closeCenter.y + cr)
                };
                winDl->AddPolyline(chev, 3, closeHov ? Theme::CoralBright : Theme::TextPrimary, ImDrawFlags_None, 1.6f * s);
            }

            // Telemetry pills packed cleanly to the left of the close button
            float rightCursor = closeMin.x - 8.0f * s;
            float leftLimit = vMax.x + 10.0f * s;
            float pillH = 22.0f * s;
            float pillY = hp.y + (headerH - pillH) * 0.5f;
            float pillGap = 6.0f * s;

            // Pill 3 (rightmost before close): Unity status
            bool uReady = Unity::Ready();
            const char* unityText = uReady ? "UNITY" : "IDLE";
            float unityW = MeasureHeaderPill(unityText, s);
            if (rightCursor - unityW > leftLimit) {
                rightCursor -= unityW;
                DrawHeaderPill(winDl, ImVec2(rightCursor, pillY), unityW, pillH, unityText,
                               uReady ? Theme::CoralBright : Theme::TextMuted,
                               uReady ? Theme::CoralSoft : Theme::NeutralBg,
                               uReady ? Theme::CoralBorder : Theme::NeutralBorder,
                               uReady ? Theme::CoralPillText : Theme::TextSecondary, s);
                rightCursor -= pillGap;
            }

            // Pill 2: Bypass status
            const char* bypText = gKovaBypassActive ? "BYPASS" : "STANDBY";
            float bypW = MeasureHeaderPill(bypText, s);
            if (rightCursor - bypW > leftLimit) {
                rightCursor -= bypW;
                DrawHeaderPill(winDl, ImVec2(rightCursor, pillY), bypW, pillH, bypText,
                               gKovaBypassActive ? Theme::SageText : Theme::AmberText,
                               gKovaBypassActive ? Theme::SageBg : Theme::AmberBg,
                               gKovaBypassActive ? Theme::SageBorder : Theme::AmberBorder,
                               gKovaBypassActive ? Theme::SageText : Theme::AmberText, s);
                rightCursor -= pillGap;
            }

            // Pill 1: Real FPS
            char fpsBuf[24];
            std::snprintf(fpsBuf, sizeof(fpsBuf), "%.0f FPS", io.Framerate > 0.5f ? io.Framerate : 0.0f);
            float fpsW = MeasureHeaderPill(fpsBuf, s);
            if (rightCursor - fpsW > leftLimit) {
                rightCursor -= fpsW;
                DrawHeaderPill(winDl, ImVec2(rightCursor, pillY), fpsW, pillH, fpsBuf,
                               Theme::SageText, Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, s);
            }

            // Restore cursor to below header bar cleanly
            ImGui::SetCursorScreenPos(ImVec2(hp.x, hp.y));
            ImGui::Dummy(ImVec2(availW, headerH));
        }

        // Subtle divider below top bar
        {
            ImVec2 dp = ImGui::GetCursorScreenPos();
            winDl->AddLine(dp, ImVec2(dp.x + availW, dp.y), Theme::Divider, 1.0f * s);
            ImGui::Dummy(ImVec2(availW, 2.0f * s));
        }

        // ---- Body: Left Vertical Sidebar + Right Main Dashboard Pane -------
        float bodyH = ImMax(80.0f * s, ImGui::GetContentRegionAvail().y);
        float sidebarW = 68.0f * s;
        float splitGap = 10.0f * s;

        if (ImGui::BeginChild("##sidebar", ImVec2(sidebarW, bodyH), ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground)) {
            const char* tabs[] = { "ESP", "AIM", "BYPASS" };
            DrawLeftSidebar(tabs, 3, &s_tab, sidebarW, bodyH, s);
        }
        ImGui::EndChild();

        ImGui::SameLine(0.0f, splitGap);

        if (ImGui::BeginChild("##menu_body", ImVec2(0.0f, bodyH), ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground)) {
            float paneW = ImMax(120.0f * s, ImGui::GetContentRegionAvail().x);
            float sbReserve = ImGui::GetStyle().ScrollbarSize + 4.0f * s;
            float contentW = ImMax(100.0f * s, paneW - sbReserve);

            // Section Title + Uppercase Muted Subtitle
            {
                const char* secTitles[] = { "ESP", "AIM", "BYPASS" };
                const char* secSubs[]   = {
                    "VISUAL OVERLAY & DISTANCE CONTROLS",
                    "TARGETING, TRIGGER & PRECISION",
                    "HOOK TELEMETRY & GAME BRIDGE"
                };
                int idx = ImClamp(s_tab, 0, 2);
                ImDrawList* dl = ImGui::GetWindowDrawList();
                ImFont* titleFont = KovaFonts::SafeBold();
                ImFont* subFont = KovaFonts::SafeMedium();
                ImVec2 sp = ImGui::GetCursorScreenPos();
                KovaFonts::DrawText(dl, titleFont, sp, Theme::TextPrimary, secTitles[idx]);
                KovaFonts::DrawText(dl, subFont, ImVec2(sp.x, sp.y + titleFont->FontSize + 1.0f * s), Theme::TextMuted, secSubs[idx]);
                ImGui::Dummy(ImVec2(contentW, titleFont->FontSize + subFont->FontSize + 5.0f * s));
            }

            // Top Summary Mini-Card Row (4 live telemetry cards; 4-across or 2x2)
            {
                bool fourAcross = (contentW >= 360.0f * s);
                float miniGap = 8.0f * s;
                float miniW = fourAcross
                    ? (contentW - miniGap * 3.0f) * 0.25f
                    : (contentW - miniGap) * 0.5f;
                float miniH = 66.0f * s;

                char espSub[24];
                std::snprintf(espSub, sizeof(espSub), "Max %.0f m", ESP::MaxDistance());
                char aimSub[24];
                std::snprintf(aimSub, sizeof(aimSub), "FOV %.0f px", Hacks::state.aimFov);
                char bypSub[24];
                std::snprintf(bypSub, sizeof(bypSub), "%d / 9 hooks", gKovaHooksInstalled);
                const char* uniSub = (Offsets::EspReady() || Offsets::AimReady()) ? "Offsets OK" : "Offsets idle";

                DrawSummaryMiniCard("ESP",
                                    Hacks::state.esp ? "Active" : "Standby",
                                    espSub,
                                    Hacks::state.esp ? Theme::CoralBright : Theme::TextSecondary,
                                    Hacks::state.esp ? Theme::CoralSoft : Theme::NeutralBg,
                                    0, miniW, miniH, s);
                ImGui::SameLine(0.0f, miniGap);
                DrawSummaryMiniCard("Aimbot",
                                    Hacks::state.aimbot ? "Active" : "Standby",
                                    aimSub,
                                    Hacks::state.aimbot ? Theme::CoralBright : Theme::TextSecondary,
                                    Hacks::state.aimbot ? Theme::CoralSoft : Theme::NeutralBg,
                                    1, miniW, miniH, s);
                if (fourAcross) ImGui::SameLine(0.0f, miniGap);
                DrawSummaryMiniCard("Bypass",
                                    gKovaBypassActive ? "Active" : "Standby",
                                    bypSub,
                                    gKovaBypassActive ? Theme::SageText : Theme::AmberText,
                                    gKovaBypassActive ? Theme::SageBg : Theme::AmberBg,
                                    2, miniW, miniH, s);
                ImGui::SameLine(0.0f, miniGap);
                DrawSummaryMiniCard("Unity",
                                    Unity::Ready() ? "Ready" : "Waiting",
                                    uniSub,
                                    Unity::Ready() ? Theme::SageText : Theme::TextSecondary,
                                    Unity::Ready() ? Theme::SageBg : Theme::NeutralBg,
                                    3, miniW, miniH, s);
            }

            // Two-column dashboard cards (collapse to 1 column when narrow)
            bool twoCols = (contentW >= 340.0f * s);
            float colGap = 10.0f * s;
            float colW = twoCols ? (contentW - colGap) * 0.5f : contentW;
            float cardInnerW = ImMax(40.0f * s, colW - 24.0f * s);

            switch (s_tab) {
                case 0: { // ESP
                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("ESP MASTER & RANGE", s, Hacks::state.esp, colW);
                        PillToggle("Enable ESP (master)", &Hacks::state.esp, cardInnerW, s, true);
                        float maxDist = ESP::MaxDistance();
                        if (PillSliderFloat("Max distance", &maxDist, 10.f, 500.f, "%.0f m", cardInnerW, s)) {
                            ESP::SetMaxDistance(maxDist);
                        }
                        DiagnosticRow("State", ESP::LastSkipReason(), cardInnerW, s);
                        EndCard(card);
                    }
                    ImGui::EndGroup();

                    if (twoCols) ImGui::SameLine(0.0f, colGap);

                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("VISUAL ELEMENTS", s, false, colW);
                        struct EspOption { const char* name; bool* ptr; };
                        EspOption opts[] = {
                            { "Box",      &Hacks::state.espBox },
                            { "Health",   &Hacks::state.espHealth },
                            { "Name",     &Hacks::state.espName },
                            { "Distance", &Hacks::state.espDistance },
                            { "Skeleton", &Hacks::state.espSkeleton },
                            { "Count",    &Hacks::state.espCount },
                            { "Line",     &Hacks::state.espLine },
                        };
                        const int optCount = (int)(sizeof(opts) / sizeof(opts[0]));
                        for (int i = 0; i < optCount; ++i) {
                            PillToggle(opts[i].name, opts[i].ptr, cardInnerW, s, false);
                        }
                        EndCard(card);
                    }
                    ImGui::EndGroup();
                    break;
                }
                case 1: { // AIM
                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("AIMBOT CONTROLS", s, Hacks::state.aimbot, colW);
                        PillToggle("Enable Aimbot (master)", &Hacks::state.aimbot, cardInnerW, s, true);
                        PillToggle("Bullet Track", &Hacks::state.bulletTrack, cardInnerW, s, false);
                        PillToggle("Hide FOV circle", &Hacks::state.hideFov, cardInnerW, s, false);
                        DiagnosticRow("State", Aimbot::LastSkipReason(), cardInnerW, s);
                        EndCard(card);
                    }
                    ImGui::EndGroup();

                    if (twoCols) ImGui::SameLine(0.0f, colGap);

                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("TARGETING & PRECISION", s, false, colW);
                        const char* triggers[]  = { "None", "Shoot", "Scope" };
                        const char* targets[]   = { "Head", "Chest", "Body" };
                        const char* strengths[] = { "0", "1", "2", "3", "4" };

                        SegmentedSelector("Trigger", &Hacks::state.aimTrigger, triggers, 3, cardInnerW, s);
                        SegmentedSelector("Target bone", &Hacks::state.aimTarget, targets, 3, cardInnerW, s);
                        SegmentedSelector("Strength", &Hacks::state.aimStrength, strengths, 5, cardInnerW, s);
                        PillSliderFloat("FOV",    &Hacks::state.aimFov, 10.f, 500.f, "%.0f px", cardInnerW, s);
                        PillSliderFloat("Smooth", &Hacks::state.aim,    0.f,  100.f, "%.0f %%", cardInnerW, s);
                        EndCard(card);
                    }
                    ImGui::EndGroup();
                    break;
                }
                case 2: { // BYPASS + game-bridge + runtime info
                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("ANTI-CHEAT BYPASS", s, gKovaBypassActive, colW);
                        bool mapped = gKovaAnogsMapped;
                        StatusPillRow("anogs mapped",
                                      mapped ? "YES" : "NO",
                                      mapped ? Theme::SageBg : Theme::CoralPillBg,
                                      mapped ? Theme::SageBorder : Theme::CoralPillBorder,
                                      mapped ? Theme::SageText : Theme::CoralPillText,
                                      cardInnerW, s);

                        StatusPillRow("bypass",
                                      gKovaBypassActive ? "ACTIVE" : "DEGRADED",
                                      gKovaBypassActive ? Theme::SageBg : Theme::AmberBg,
                                      gKovaBypassActive ? Theme::SageBorder : Theme::AmberBorder,
                                      gKovaBypassActive ? Theme::SageText : Theme::AmberText,
                                      cardInnerW, s);

                        char hooksBuf[32];
                        std::snprintf(hooksBuf, sizeof(hooksBuf), "%d / 9", gKovaHooksInstalled);
                        ImU32 hBg     = gKovaHooksInstalled >= 9 ? Theme::SageBg     : (gKovaHooksInstalled > 0 ? Theme::AmberBg     : Theme::CoralPillBg);
                        ImU32 hBorder = gKovaHooksInstalled >= 9 ? Theme::SageBorder : (gKovaHooksInstalled > 0 ? Theme::AmberBorder : Theme::CoralPillBorder);
                        ImU32 hText   = gKovaHooksInstalled >= 9 ? Theme::SageText   : (gKovaHooksInstalled > 0 ? Theme::AmberText   : Theme::CoralPillText);
                        StatusPillRow("hooks landed", hooksBuf, hBg, hBorder, hText, cardInnerW, s);

                        char swapsBuf[32];
                        std::snprintf(swapsBuf, sizeof(swapsBuf), "%d", gKovaPatchesApplied);
                        StatusPillRow("total swaps", swapsBuf, Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, cardInnerW, s);

                        StatusPillRow("mode", "__DATA direct",
                                      Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, cardInnerW, s);

#ifdef KOVA_SAFE_MODE
                        bool safeOn = (KOVA_SAFE_MODE != 0);
                        StatusPillRow("SAFE_MODE",
                                      safeOn ? "ON (skipped)" : "OFF (live)",
                                      safeOn ? Theme::AmberBg : Theme::SageBg,
                                      safeOn ? Theme::AmberBorder : Theme::SageBorder,
                                      safeOn ? Theme::AmberText : Theme::SageText,
                                      cardInnerW, s);
#endif
                        EndCard(card);
                    }
                    ImGui::EndGroup();

                    if (twoCols) ImGui::SameLine(0.0f, colGap);

                    ImGui::BeginGroup();
                    {
                        CardScope card = BeginCard("GAME BRIDGE", s, Unity::Ready(), colW);
                        bool uready = Unity::Ready();
                        StatusPillRow("Unity ready",
                                      uready ? "YES" : "NO",
                                      uready ? Theme::SageBg : Theme::CoralPillBg,
                                      uready ? Theme::SageBorder : Theme::CoralPillBorder,
                                      uready ? Theme::SageText : Theme::CoralPillText,
                                      cardInnerW, s);

                        bool espReady = Offsets::EspReady();
                        StatusPillRow("ESP offsets",
                                      espReady ? "RESOLVED" : "UNRESOLVED",
                                      espReady ? Theme::SageBg : Theme::AmberBg,
                                      espReady ? Theme::SageBorder : Theme::AmberBorder,
                                      espReady ? Theme::SageText : Theme::AmberText,
                                      cardInnerW, s);

                        bool aimReady = Offsets::AimReady();
                        StatusPillRow("Aim offsets",
                                      aimReady ? "RESOLVED" : "UNRESOLVED",
                                      aimReady ? Theme::SageBg : Theme::AmberBg,
                                      aimReady ? Theme::SageBorder : Theme::AmberBorder,
                                      aimReady ? Theme::SageText : Theme::AmberText,
                                      cardInnerW, s);

                        DiagnosticRow("ESP",    ESP::LastSkipReason(),    cardInnerW, s);
                        DiagnosticRow("Aimbot", Aimbot::LastSkipReason(), cardInnerW, s);
                        EndCard(card);
                    }
                    {
                        CardScope card = BeginCard("RUNTIME INFO", s, false, colW);
                        char fpsVal[24];
                        std::snprintf(fpsVal, sizeof(fpsVal), "%.0f", io.Framerate > 0.5f ? io.Framerate : 0.0f);
                        StatusPillRow("FPS", fpsVal, Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, cardInnerW, s);

                        char dispVal[32];
                        std::snprintf(dispVal, sizeof(dispVal), "%.0fx%.0f", ds.x, ds.y);
                        StatusPillRow("Display", dispVal, Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, cardInnerW, s);

                        ImFont* noteFont = KovaFonts::SafeMedium();
                        ImGui::PushFont(noteFont);
                        ImGui::PushStyleColor(ImGuiCol_Text, ImGui::ColorConvertU32ToFloat4(Theme::TextMuted));
                        ImGui::PushTextWrapPos(ImGui::GetCursorPos().x + cardInnerW);
                        ImGui::TextUnformatted("Offsets.h ships with zero values. Fill them via Il2CppDumper -> Offsets.md step-by-step.");
                        ImGui::PopTextWrapPos();
                        ImGui::PopStyleColor();
                        ImGui::PopFont();
                        EndCard(card);
                    }
                    ImGui::EndGroup();
                    break;
                }
            }
        }
        ImGui::EndChild();
    }
    ImGui::End();

    ImGui::PopStyleVar(6);
    ImGui::PopStyleColor(6);
}

} // namespace SimpleMenu
