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

// ---- Obsidian & Crimson Palette --------------------------------------------
namespace Theme {
    constexpr ImU32 BgDeep        = IM_COL32(11, 12, 17, 248);
    constexpr ImU32 CardBg        = IM_COL32(19, 21, 29, 250);
    constexpr ImU32 CardHover     = IM_COL32(25, 28, 38, 255);
    constexpr ImU32 CardBorder    = IM_COL32(40, 44, 58, 220);
    constexpr ImU32 TrackBg       = IM_COL32(13, 14, 20, 255);
    constexpr ImU32 SwitchOffBg   = IM_COL32(38, 41, 54, 255);
    constexpr ImU32 SwitchOffRim  = IM_COL32(62, 66, 84, 255);
    constexpr ImU32 Crimson       = IM_COL32(204, 22, 46, 255);
    constexpr ImU32 CrimsonBright = IM_COL32(235, 45, 70, 255);
    constexpr ImU32 CrimsonDeep   = IM_COL32(138, 13, 30, 255);
    constexpr ImU32 CrimsonSoft   = IM_COL32(204, 22, 46, 36);
    constexpr ImU32 CrimsonBorder = IM_COL32(204, 22, 46, 155);
    constexpr ImU32 TextPrimary   = IM_COL32(242, 244, 248, 255);
    constexpr ImU32 TextSecondary = IM_COL32(150, 156, 174, 255);
    constexpr ImU32 TextMuted     = IM_COL32(102, 108, 126, 255);
    constexpr ImU32 Divider       = IM_COL32(36, 39, 52, 200);

    // Status pill tones
    constexpr ImU32 GreenBg     = IM_COL32(22, 163, 74, 44);
    constexpr ImU32 GreenBorder = IM_COL32(34, 197, 94, 145);
    constexpr ImU32 GreenText   = IM_COL32(74, 222, 128, 255);

    constexpr ImU32 AmberBg     = IM_COL32(217, 119, 6, 44);
    constexpr ImU32 AmberBorder = IM_COL32(245, 158, 11, 145);
    constexpr ImU32 AmberText   = IM_COL32(251, 191, 36, 255);

    constexpr ImU32 RedBg       = IM_COL32(220, 38, 38, 46);
    constexpr ImU32 RedBorder   = IM_COL32(239, 68, 68, 155);
    constexpr ImU32 RedText     = IM_COL32(248, 113, 113, 255);

    constexpr ImU32 CyanBg      = IM_COL32(14, 165, 233, 40);
    constexpr ImU32 CyanBorder  = IM_COL32(56, 189, 248, 135);
    constexpr ImU32 CyanText    = IM_COL32(103, 232, 249, 255);

    constexpr ImU32 NeutralBg     = IM_COL32(42, 46, 62, 175);
    constexpr ImU32 NeutralBorder = IM_COL32(74, 80, 102, 180);
    constexpr ImU32 NeutralText   = IM_COL32(210, 216, 228, 255);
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

static CardScope BeginCard(const char* title, float s, bool accent = false) {
    CardScope card{};
    card.dl = ImGui::GetWindowDrawList();
    card.width = ImMax(60.0f * s, ImGui::GetContentRegionAvail().x);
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
        float lineH = ImGui::GetTextLineHeight();
        card.dl->AddRectFilled(
            ImVec2(tp.x, tp.y + 2.0f * s),
            ImVec2(tp.x + 3.0f * s, tp.y + lineH - 2.0f * s),
            Theme::Crimson, 1.5f * s);
        card.dl->AddText(ImVec2(tp.x + 9.0f * s, tp.y), Theme::TextSecondary, title);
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
    float rounding = 11.0f * card.s;

    card.dl->ChannelsSetCurrent(0);
    card.dl->AddRectFilled(cardMin, cardMax, Theme::CardBg, rounding, ImDrawFlags_RoundCornersAll);
    if (card.accent) {
        card.dl->AddRectFilledMultiColor(
            ImVec2(cardMin.x + 1.0f, cardMin.y + 1.0f),
            ImVec2(cardMax.x - 1.0f, ImMin(cardMax.y - 1.0f, cardMin.y + 42.0f * card.s)),
            IM_COL32(204, 22, 46, 30), IM_COL32(204, 22, 46, 12),
            IM_COL32(204, 22, 46, 0),  IM_COL32(204, 22, 46, 0));
    }
    card.dl->AddRect(
        cardMin, cardMax,
        card.accent ? Theme::CrimsonBorder : Theme::CardBorder,
        rounding, ImDrawFlags_RoundCornersAll, 1.0f * card.s);
    card.dl->ChannelsMerge();
}

// ---- Segmented Pill Tabs ---------------------------------------------------
static void DrawSegmentedTabs(const char* const* labels, int count, int* activeTab, float width, float s) {
    if (count <= 0 || !activeTab) return;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float trackH = 34.0f * s;
    float pad = 3.0f * s;
    float gap = 4.0f * s;
    float trackW = ImMax(120.0f * s, width);

    ImVec2 trackMin = ImGui::GetCursorScreenPos();
    ImVec2 trackMax(trackMin.x + trackW, trackMin.y + trackH);
    dl->AddRectFilled(trackMin, trackMax, Theme::TrackBg, 10.0f * s, ImDrawFlags_RoundCornersAll);
    dl->AddRect(trackMin, trackMax, Theme::CardBorder, 10.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float segW = ImMax(24.0f * s, (trackW - (float)(count - 1) * gap) / (float)count);
    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(gap, ImGui::GetStyle().ItemSpacing.y));
    ImGui::PushID("##seg_tabs");
    for (int i = 0; i < count; ++i) {
        if (i > 0) ImGui::SameLine(0.0f, gap);
        ImGui::PushID(i);
        ImVec2 btnMin = ImGui::GetCursorScreenPos();
        if (ImGui::InvisibleButton("##tab_btn", ImVec2(segW, trackH))) {
            *activeTab = i;
        }
        bool hovered = ImGui::IsItemHovered();
        bool active = (*activeTab == i);
        ImVec2 btnMax(btnMin.x + segW, btnMin.y + trackH);

        ImVec2 pillMin(btnMin.x + (i == 0 ? pad : 0.0f), btnMin.y + pad);
        ImVec2 pillMax(btnMax.x - (i == count - 1 ? pad : 0.0f), btnMax.y - pad);
        float pillR = 7.5f * s;

        if (active) {
            dl->AddRectFilled(pillMin, pillMax, Theme::Crimson, pillR, ImDrawFlags_RoundCornersAll);
            dl->AddRect(pillMin, pillMax, Theme::CrimsonBright, pillR, ImDrawFlags_RoundCornersAll, 1.0f * s);
        } else if (hovered) {
            dl->AddRectFilled(pillMin, pillMax, Theme::CardHover, pillR, ImDrawFlags_RoundCornersAll);
        }

        ImVec2 ts = ImGui::CalcTextSize(labels[i]);
        ImVec2 textPos(
            (pillMin.x + pillMax.x - ts.x) * 0.5f,
            (pillMin.y + pillMax.y - ts.y) * 0.5f);
        dl->AddText(textPos, active ? Theme::TextPrimary : Theme::TextSecondary, labels[i]);
        ImGui::PopID();
    }
    ImGui::PopID();
    ImGui::PopStyleVar();
}

// ---- iOS-Style Pill Toggle Switch ------------------------------------------
static bool PillToggle(const char* label, bool* value, float width, float s, bool isMaster = false) {
    if (!label || !value) return false;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowH = isMaster ? 38.0f * s : 32.0f * s;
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
        dl->AddRectFilled(pMin, pMax, Theme::CrimsonSoft, 8.0f * s, ImDrawFlags_RoundCornersAll);
    } else if (hovered || held) {
        dl->AddRectFilled(pMin, pMax, IM_COL32(255, 255, 255, 10), 8.0f * s, ImDrawFlags_RoundCornersAll);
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

    float swW = 40.0f * s;
    float swH = 22.0f * s;
    float swPadR = isMaster ? 6.0f * s : 2.0f * s;
    ImVec2 swMin(pMax.x - swW - swPadR, pMin.y + (rowH - swH) * 0.5f);
    ImVec2 swMax(swMin.x + swW, swMin.y + swH);

    ImU32 trackCol = LerpColU32(Theme::SwitchOffBg, Theme::Crimson, anim);
    ImU32 rimCol   = LerpColU32(Theme::SwitchOffRim, Theme::CrimsonBright, anim);
    dl->AddRectFilled(swMin, swMax, trackCol, swH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(swMin, swMax, rimCol, swH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float knobInset = 2.5f * s;
    float knobR = (swH - knobInset * 2.0f) * 0.5f;
    float knobX = swMin.x + knobInset + knobR + anim * (swW - (knobInset + knobR) * 2.0f);
    float knobY = (swMin.y + swMax.y) * 0.5f;
    dl->AddCircleFilled(ImVec2(knobX, knobY + 1.0f * s), knobR, IM_COL32(0, 0, 0, 80), 20);
    dl->AddCircleFilled(ImVec2(knobX, knobY), knobR, LerpColU32(IM_COL32(185, 190, 205, 255), Theme::TextPrimary, anim), 20);

    // Label on left (clipped before switch)
    float textPadL = isMaster ? 8.0f * s : 2.0f * s;
    float textH = ImGui::GetTextLineHeight();
    ImVec2 textPos(pMin.x + textPadL, pMin.y + (rowH - textH) * 0.5f);
    ImU32 textCol = (*value || isMaster) ? Theme::TextPrimary : Theme::TextSecondary;
    ImVec2 clipMax(swMin.x - 8.0f * s, pMax.y);
    if (clipMax.x > textPos.x) {
        dl->PushClipRect(pMin, clipMax, true);
        dl->AddText(textPos, textCol, label);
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
    float labelH = ImGui::GetTextLineHeight();
    float headerH = labelH + 4.0f * s;
    float touchH = 26.0f * s;

    // Header row: label left, value pill right
    dl->AddText(ImVec2(pMin.x, pMin.y + 1.0f * s), Theme::TextSecondary, label);
    char valBuf[48];
    std::snprintf(valBuf, sizeof(valBuf), fmt, *value);
    ImVec2 vSize = ImGui::CalcTextSize(valBuf);
    float badgePadX = 8.0f * s;
    float badgeH = labelH + 2.0f * s;
    float badgeW = vSize.x + badgePadX * 2.0f;
    ImVec2 badgeMin(pMin.x + rowW - badgeW, pMin.y);
    ImVec2 badgeMax(pMin.x + rowW, pMin.y + badgeH);
    dl->AddRectFilled(badgeMin, badgeMax, Theme::TrackBg, badgeH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(badgeMin, badgeMax, Theme::CardBorder, badgeH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
    dl->AddText(ImVec2(badgeMin.x + badgePadX, badgeMin.y + (badgeH - vSize.y) * 0.5f), Theme::TextPrimary, valBuf);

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
    dl->AddRectFilled(trackMin, ImVec2(thumbX, trackMax.y), Theme::Crimson, trackH * 0.5f, ImDrawFlags_RoundCornersAll);

    // Thumb halo + ring + center
    if (active || hovered) {
        dl->AddCircleFilled(ImVec2(thumbX, trackCenterY), thumbR + 4.0f * s, IM_COL32(204, 22, 46, active ? 80 : 40), 24);
    }
    dl->AddCircleFilled(ImVec2(thumbX, trackCenterY), thumbR, Theme::CrimsonBright, 24);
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
    ImVec2 lp = ImGui::GetCursorScreenPos();
    float labelH = ImGui::GetTextLineHeight();
    dl->AddText(lp, Theme::TextSecondary, label);
    ImGui::Dummy(ImVec2(rowW, ImMax(1.0f, labelH - 4.0f * s)));

    float trackH = 30.0f * s;
    float pad = 3.0f * s;
    float gap = 3.0f * s;
    ImVec2 trackMin = ImGui::GetCursorScreenPos();
    ImVec2 trackMax(trackMin.x + rowW, trackMin.y + trackH);
    dl->AddRectFilled(trackMin, trackMax, Theme::TrackBg, 9.0f * s, ImDrawFlags_RoundCornersAll);
    dl->AddRect(trackMin, trackMax, Theme::CardBorder, 9.0f * s, ImDrawFlags_RoundCornersAll, 1.0f * s);

    float segW = ImMax(16.0f * s, (rowW - (float)(count - 1) * gap) / (float)count);
    bool changed = false;

    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(gap, ImGui::GetStyle().ItemSpacing.y));
    for (int i = 0; i < count; ++i) {
        if (i > 0) ImGui::SameLine(0.0f, gap);
        ImGui::PushID(i);
        ImVec2 bMin = ImGui::GetCursorScreenPos();
        if (ImGui::InvisibleButton("##opt", ImVec2(segW, trackH))) {
            if (*value != i) {
                *value = i;
                changed = true;
            }
        }
        bool hovered = ImGui::IsItemHovered();
        bool selected = (*value == i);
        ImVec2 bMax(bMin.x + segW, bMin.y + trackH);
        ImVec2 pillMin(bMin.x + (i == 0 ? pad : 0.0f), bMin.y + pad);
        ImVec2 pillMax(bMax.x - (i == count - 1 ? pad : 0.0f), bMax.y - pad);
        float pillR = 6.5f * s;

        if (selected) {
            dl->AddRectFilled(pillMin, pillMax, Theme::Crimson, pillR, ImDrawFlags_RoundCornersAll);
            dl->AddRect(pillMin, pillMax, Theme::CrimsonBright, pillR, ImDrawFlags_RoundCornersAll, 1.0f * s);
        } else if (hovered) {
            dl->AddRectFilled(pillMin, pillMax, Theme::CardHover, pillR, ImDrawFlags_RoundCornersAll);
        }

        const char* opt = options[i] ? options[i] : "";
        ImVec2 ts = ImGui::CalcTextSize(opt);
        dl->AddText(
            ImVec2((pillMin.x + pillMax.x - ts.x) * 0.5f, (pillMin.y + pillMax.y - ts.y) * 0.5f),
            selected ? Theme::TextPrimary : Theme::TextSecondary,
            opt);
        ImGui::PopID();
    }
    ImGui::PopStyleVar();
    ImGui::PopID();
    return changed;
}

// ---- Colored Status Pill Row (BYPASS tab) ----------------------------------
static void StatusPillRow(const char* label, const char* pillText,
                          ImU32 bgCol, ImU32 borderCol, ImU32 textCol,
                          float width, float s) {
    if (!label || !pillText) return;
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowW = ImMax(100.0f * s, width);
    float rowH = 26.0f * s;
    ImVec2 pMin = ImGui::GetCursorScreenPos();

    ImVec2 ts = ImGui::CalcTextSize(pillText);
    float pillPadX = 10.0f * s;
    float pillH = 21.0f * s;
    float pillW = ts.x + pillPadX * 2.0f;
    ImVec2 pillMin(pMin.x + rowW - pillW, pMin.y + (rowH - pillH) * 0.5f);
    ImVec2 pillMax(pMin.x + rowW, pillMin.y + pillH);

    float lineH = ImGui::GetTextLineHeight();
    float labelClipX = ImMax(pMin.x + 20.0f * s, pillMin.x - 8.0f * s);
    dl->PushClipRect(pMin, ImVec2(labelClipX, pMin.y + rowH), true);
    dl->AddText(ImVec2(pMin.x, pMin.y + (rowH - lineH) * 0.5f), Theme::TextSecondary, label);
    dl->PopClipRect();

    dl->AddRectFilled(pillMin, pillMax, bgCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll);
    dl->AddRect(pillMin, pillMax, borderCol, pillH * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
    dl->AddText(ImVec2(pillMin.x + pillPadX, pillMin.y + (pillH - ts.y) * 0.5f), textCol, pillText);

    ImGui::Dummy(ImVec2(rowW, rowH));
}

static void DiagnosticRow(const char* label, const char* reason, float width, float s) {
    if (!label) return;
    const char* safeReason = reason ? reason : "idle";
    ImDrawList* dl = ImGui::GetWindowDrawList();
    float rowW = ImMax(100.0f * s, width);
    float rowH = 22.0f * s;
    ImVec2 pMin = ImGui::GetCursorScreenPos();
    float lineH = ImGui::GetTextLineHeight();

    char buf[128];
    std::snprintf(buf, sizeof(buf), "%s: %s", label, safeReason);
    dl->PushClipRect(pMin, ImVec2(pMin.x + rowW, pMin.y + rowH), true);
    dl->AddText(ImVec2(pMin.x, pMin.y + (rowH - lineH) * 0.5f), Theme::TextMuted, buf);
    dl->PopClipRect();

    ImGui::Dummy(ImVec2(rowW, rowH));
}

// ---- Main Menu Entry -------------------------------------------------------
void Draw() {
    ImGuiIO& io = ImGui::GetIO();
    ImVec2 ds = io.DisplaySize;
    if (ds.x <= 0.0f || ds.y <= 0.0f) return;

    // DisplaySize and FontSize are in framebuffer pixels; derive logical pt->px scale.
    const float s = ImMax(1.0f, ImGui::GetFontSize() / 14.0f);
    float W = ImMin(500.f * s, ds.x * 0.92f);
    float H = ImMin(360.f * s, ds.y * 0.86f);

    static ImVec2 s_lastDs(0.f, 0.f);
    bool dsChanged = (s_lastDs.x != ds.x || s_lastDs.y != ds.y);
    s_lastDs = ds;
    ImGuiCond cond = dsChanged ? ImGuiCond_Always : ImGuiCond_Once;

    ImGui::SetNextWindowSize(ImVec2(W, H), cond);
    ImGui::SetNextWindowPos(ImVec2((ds.x - W) * 0.5f, (ds.y - H) * 0.5f), cond);

    ImGui::PushStyleColor(ImGuiCol_WindowBg,        ImVec4(0.043f, 0.047f, 0.067f, 0.97f));
    ImGui::PushStyleColor(ImGuiCol_Border,          ImVec4(0.24f,  0.14f,  0.18f,  0.88f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarBg,     ImVec4(0.0f,   0.0f,   0.0f,   0.0f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrab,   ImVec4(0.24f,  0.26f,  0.34f,  0.70f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrabHovered, ImVec4(0.80f, 0.09f, 0.18f, 0.85f));
    ImGui::PushStyleColor(ImGuiCol_ScrollbarGrabActive,  ImVec4(0.92f, 0.14f, 0.24f, 1.0f));

    ImGui::PushStyleVar(ImGuiStyleVar_WindowRounding,   14.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding,    ImVec2(14.0f * s, 12.0f * s));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowBorderSize, 1.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing,      ImVec2(8.0f * s, 8.0f * s));
    ImGui::PushStyleVar(ImGuiStyleVar_ScrollbarSize,  5.0f * s);
    ImGui::PushStyleVar(ImGuiStyleVar_ScrollbarRounding, 2.5f * s);

    ImGuiWindowFlags flags = ImGuiWindowFlags_NoTitleBar |
                             ImGuiWindowFlags_NoCollapse |
                             ImGuiWindowFlags_NoResize |
                             ImGuiWindowFlags_NoSavedSettings;

    if (ImGui::Begin("KovaHax", nullptr, flags)) {
        ImDrawList* winDl = ImGui::GetWindowDrawList();
        ImVec2 winPos = ImGui::GetWindowPos();
        ImVec2 winSize = ImGui::GetWindowSize();

        // Top crimson aura wash + subtle accent line
        winDl->AddRectFilledMultiColor(
            ImVec2(winPos.x + 1.0f, winPos.y + 1.0f),
            ImVec2(winPos.x + winSize.x - 1.0f, ImMin(winPos.y + winSize.y - 1.0f, winPos.y + 54.0f * s)),
            IM_COL32(204, 22, 46, 38), IM_COL32(204, 22, 46, 10),
            IM_COL32(204, 22, 46, 0),  IM_COL32(204, 22, 46, 0));

        float availW = ImMax(120.0f * s, ImGui::GetContentRegionAvail().x);

        // Header bar (draggable empty area to reposition menu)
        {
            ImVec2 hp = ImGui::GetCursorScreenPos();
            float headerH = 26.0f * s;
            float lineH = ImGui::GetTextLineHeight();

            // Crimson orb emblem
            winDl->AddCircleFilled(ImVec2(hp.x + 6.0f * s, hp.y + headerH * 0.5f), 6.0f * s, IM_COL32(204, 22, 46, 55), 16);
            winDl->AddCircleFilled(ImVec2(hp.x + 6.0f * s, hp.y + headerH * 0.5f), 3.5f * s, Theme::CrimsonBright, 16);

            // Title + v4 badge
            const char* brand = "KovaHax";
            ImVec2 brandSize = ImGui::CalcTextSize(brand);
            winDl->AddText(ImVec2(hp.x + 17.0f * s, hp.y + (headerH - lineH) * 0.5f), Theme::TextPrimary, brand);

            const char* verBadge = "v4";
            ImVec2 vs = ImGui::CalcTextSize(verBadge);
            float vx = hp.x + 17.0f * s + brandSize.x + 8.0f * s;
            float vh = 18.0f * s;
            float vw = vs.x + 12.0f * s;
            ImVec2 vMin(vx, hp.y + (headerH - vh) * 0.5f);
            ImVec2 vMax(vx + vw, vMin.y + vh);
            winDl->AddRectFilled(vMin, vMax, Theme::CrimsonSoft, vh * 0.5f, ImDrawFlags_RoundCornersAll);
            winDl->AddRect(vMin, vMax, Theme::CrimsonBorder, vh * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
            winDl->AddText(ImVec2(vMin.x + 6.0f * s, vMin.y + (vh - vs.y) * 0.5f), Theme::CrimsonBright, verBadge);

            // Right status pill (LIVE vs BYPASS status)
            const char* modeText = gKovaBypassActive ? "BYPASS ACTIVE" : "STANDBY";
            ImVec2 ms = ImGui::CalcTextSize(modeText);
            float mw = ms.x + 16.0f * s;
            ImVec2 mMin(hp.x + availW - mw, hp.y + (headerH - vh) * 0.5f);
            ImVec2 mMax(hp.x + availW, mMin.y + vh);
            winDl->AddRectFilled(mMin, mMax, gKovaBypassActive ? Theme::GreenBg : Theme::AmberBg, vh * 0.5f, ImDrawFlags_RoundCornersAll);
            winDl->AddRect(mMin, mMax, gKovaBypassActive ? Theme::GreenBorder : Theme::AmberBorder, vh * 0.5f, ImDrawFlags_RoundCornersAll, 1.0f * s);
            winDl->AddText(ImVec2(mMin.x + 8.0f * s, mMin.y + (vh - ms.y) * 0.5f),
                           gKovaBypassActive ? Theme::GreenText : Theme::AmberText, modeText);

            ImGui::Dummy(ImVec2(availW, headerH));
        }

        // Segmented pill tab bar
        const char* tabs[] = { "ESP", "AIM", "BYPASS" };
        DrawSegmentedTabs(tabs, 3, &s_tab, availW, s);

        float footerH = ImGui::GetTextLineHeight() + 10.0f * s;
        float bodyH = ImMax(40.0f * s, ImGui::GetContentRegionAvail().y - footerH);

        if (ImGui::BeginChild("##menu_body", ImVec2(0.0f, bodyH), ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground)) {
            float bodyW = ImMax(80.0f * s, ImGui::GetContentRegionAvail().x);
            float cardInnerW = ImMax(40.0f * s, bodyW - 24.0f * s);

            switch (s_tab) {
                case 0: { // ESP
                    {
                        CardScope card = BeginCard("ESP MASTER & RANGE", s, Hacks::state.esp);
                        PillToggle("Enable ESP (master)", &Hacks::state.esp, cardInnerW, s, true);
                        float maxDist = ESP::MaxDistance();
                        if (PillSliderFloat("Max distance", &maxDist, 10.f, 500.f, "%.0f m", cardInnerW, s)) {
                            ESP::SetMaxDistance(maxDist);
                        }
                        EndCard(card);
                    }
                    {
                        CardScope card = BeginCard("VISUAL ELEMENTS", s, false);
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
                        bool twoCol = (cardInnerW >= 260.0f * s);
                        float colGap = 12.0f * s;
                        float colW = twoCol ? (cardInnerW - colGap) * 0.5f : cardInnerW;
                        for (int i = 0; i < optCount; ++i) {
                            if (twoCol && (i % 2 == 1)) {
                                ImGui::SameLine(0.0f, colGap);
                            }
                            PillToggle(opts[i].name, opts[i].ptr, colW, s, false);
                        }
                        EndCard(card);
                    }
                    break;
                }
                case 1: { // AIM
                    {
                        CardScope card = BeginCard("AIMBOT CONTROLS", s, Hacks::state.aimbot);
                        PillToggle("Enable Aimbot (master)", &Hacks::state.aimbot, cardInnerW, s, true);
                        bool twoCol = (cardInnerW >= 280.0f * s);
                        float colGap = 12.0f * s;
                        float colW = twoCol ? (cardInnerW - colGap) * 0.5f : cardInnerW;
                        PillToggle("Bullet Track", &Hacks::state.bulletTrack, colW, s, false);
                        if (twoCol) ImGui::SameLine(0.0f, colGap);
                        PillToggle("Hide FOV circle", &Hacks::state.hideFov, colW, s, false);
                        EndCard(card);
                    }
                    {
                        CardScope card = BeginCard("TARGETING & TRIGGER", s, false);
                        const char* triggers[]  = { "None", "Shoot", "Scope" };
                        const char* targets[]   = { "Head", "Chest", "Body" };
                        const char* strengths[] = { "0", "1", "2", "3", "4" };

                        bool twoCol = (cardInnerW >= 320.0f * s);
                        float colGap = 12.0f * s;
                        float colW = twoCol ? (cardInnerW - colGap) * 0.5f : cardInnerW;

                        ImGui::BeginGroup();
                        SegmentedSelector("Trigger", &Hacks::state.aimTrigger, triggers, 3, colW, s);
                        ImGui::EndGroup();
                        if (twoCol) ImGui::SameLine(0.0f, colGap);
                        ImGui::BeginGroup();
                        SegmentedSelector("Target bone", &Hacks::state.aimTarget, targets, 3, colW, s);
                        ImGui::EndGroup();

                        SegmentedSelector("Strength", &Hacks::state.aimStrength, strengths, 5, cardInnerW, s);
                        EndCard(card);
                    }
                    {
                        CardScope card = BeginCard("PRECISION & FOV", s, false);
                        PillSliderFloat("FOV",    &Hacks::state.aimFov, 10.f, 500.f, "%.0f px", cardInnerW, s);
                        PillSliderFloat("Smooth", &Hacks::state.aim,    0.f,  100.f, "%.0f %%", cardInnerW, s);
                        EndCard(card);
                    }
                    break;
                }
                case 2: { // BYPASS + game-bridge status
                    {
                        CardScope card = BeginCard("ANTI-CHEAT BYPASS", s, gKovaBypassActive);
                        bool mapped = gKovaAnogsMapped;
                        StatusPillRow("anogs mapped",
                                      mapped ? "YES" : "NO",
                                      mapped ? Theme::GreenBg : Theme::RedBg,
                                      mapped ? Theme::GreenBorder : Theme::RedBorder,
                                      mapped ? Theme::GreenText : Theme::RedText,
                                      cardInnerW, s);

                        StatusPillRow("bypass",
                                      gKovaBypassActive ? "ACTIVE" : "DEGRADED",
                                      gKovaBypassActive ? Theme::GreenBg : Theme::AmberBg,
                                      gKovaBypassActive ? Theme::GreenBorder : Theme::AmberBorder,
                                      gKovaBypassActive ? Theme::GreenText : Theme::AmberText,
                                      cardInnerW, s);

                        char hooksBuf[32];
                        std::snprintf(hooksBuf, sizeof(hooksBuf), "%d / 9", gKovaHooksInstalled);
                        ImU32 hBg     = gKovaHooksInstalled >= 9 ? Theme::GreenBg     : (gKovaHooksInstalled > 0 ? Theme::AmberBg     : Theme::RedBg);
                        ImU32 hBorder = gKovaHooksInstalled >= 9 ? Theme::GreenBorder : (gKovaHooksInstalled > 0 ? Theme::AmberBorder : Theme::RedBorder);
                        ImU32 hText   = gKovaHooksInstalled >= 9 ? Theme::GreenText   : (gKovaHooksInstalled > 0 ? Theme::AmberText   : Theme::RedText);
                        StatusPillRow("hooks landed", hooksBuf, hBg, hBorder, hText, cardInnerW, s);

                        char swapsBuf[32];
                        std::snprintf(swapsBuf, sizeof(swapsBuf), "%d", gKovaPatchesApplied);
                        StatusPillRow("total swaps", swapsBuf, Theme::NeutralBg, Theme::NeutralBorder, Theme::NeutralText, cardInnerW, s);

                        StatusPillRow("mode", "__DATA direct write (no mprotect)",
                                      Theme::CyanBg, Theme::CyanBorder, Theme::CyanText, cardInnerW, s);

#ifdef KOVA_SAFE_MODE
                        bool safeOn = (KOVA_SAFE_MODE != 0);
                        StatusPillRow("SAFE_MODE",
                                      safeOn ? "ON (skipped)" : "OFF (live)",
                                      safeOn ? Theme::AmberBg : Theme::GreenBg,
                                      safeOn ? Theme::AmberBorder : Theme::GreenBorder,
                                      safeOn ? Theme::AmberText : Theme::GreenText,
                                      cardInnerW, s);
#endif
                        EndCard(card);
                    }
                    {
                        CardScope card = BeginCard("GAME BRIDGE", s, Unity::Ready());
                        bool uready = Unity::Ready();
                        StatusPillRow("Unity ready",
                                      uready ? "YES" : "NO",
                                      uready ? Theme::GreenBg : Theme::RedBg,
                                      uready ? Theme::GreenBorder : Theme::RedBorder,
                                      uready ? Theme::GreenText : Theme::RedText,
                                      cardInnerW, s);

                        bool espReady = Offsets::EspReady();
                        StatusPillRow("ESP offsets",
                                      espReady ? "RESOLVED" : "UNRESOLVED (feature idle)",
                                      espReady ? Theme::GreenBg : Theme::AmberBg,
                                      espReady ? Theme::GreenBorder : Theme::AmberBorder,
                                      espReady ? Theme::GreenText : Theme::AmberText,
                                      cardInnerW, s);

                        bool aimReady = Offsets::AimReady();
                        StatusPillRow("Aim offsets",
                                      aimReady ? "RESOLVED" : "UNRESOLVED (feature idle)",
                                      aimReady ? Theme::GreenBg : Theme::AmberBg,
                                      aimReady ? Theme::GreenBorder : Theme::AmberBorder,
                                      aimReady ? Theme::GreenText : Theme::AmberText,
                                      cardInnerW, s);

                        DiagnosticRow("ESP",    ESP::LastSkipReason(),    cardInnerW, s);
                        DiagnosticRow("Aimbot", Aimbot::LastSkipReason(), cardInnerW, s);

                        ImGui::PushStyleColor(ImGuiCol_Text, ImGui::ColorConvertU32ToFloat4(Theme::TextMuted));
                        ImGui::PushTextWrapPos(ImGui::GetCursorPos().x + cardInnerW);
                        ImGui::TextUnformatted("Offsets.h ships with zero values. Fill them via Il2CppDumper -> Offsets.md step-by-step.");
                        ImGui::PopTextWrapPos();
                        ImGui::PopStyleColor();
                        EndCard(card);
                    }
                    break;
                }
            }
        }
        ImGui::EndChild();

        // Footer bar
        {
            ImVec2 fp = ImGui::GetCursorScreenPos();
            winDl->AddLine(fp, ImVec2(fp.x + availW, fp.y), Theme::Divider, 1.0f * s);
            ImGui::Dummy(ImVec2(availW, 2.0f * s));
            ImVec2 tp = ImGui::GetCursorScreenPos();
            winDl->AddText(tp, Theme::TextMuted, "Tap KOVA button to hide/show");
            ImGui::Dummy(ImVec2(availW, ImGui::GetTextLineHeight()));
        }
    }
    ImGui::End();

    ImGui::PopStyleVar(6);
    ImGui::PopStyleColor(6);
}

} // namespace SimpleMenu
