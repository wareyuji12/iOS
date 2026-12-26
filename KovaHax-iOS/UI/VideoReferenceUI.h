#pragma once
#ifndef IMGUI_DEFINE_MATH_OPERATORS
#define IMGUI_DEFINE_MATH_OPERATORS
#endif
#include "../../ImGui/imgui.h"
#include "../../ImGui/imgui_internal.h"
#include "../../ImGui/imgui_settings.h"
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#ifdef __ANDROID__
#include <sys/sysinfo.h>
#include <unistd.h>
#endif

namespace VideoReference {

enum Control {
    Enable, Line, Box, Health, Name, Skeleton, Distance, Count,
    Aimbot, BulletTrack, HideFov, Wallhack, UnlockBlueprint, FastFirerate,
    NoOverheat, UnliSlide, Speed, FastSwitch, Plunge, NoFlash, Kinetic,
    NoParachute, Recoil, Spread, Reload, Shake, Scope, Switch, Hitbox,
    ControlCount
};

struct Binding { bool* value = nullptr; };

struct Model {
    std::array<Binding, ControlCount> controls{};
    float fov = 0, aim = 0, jump = 0, board = 0;
    int strength = 0, trigger = 0, target = 0, position = 0;
    int profile = 0, profileCount = 1;
    const char* profiles[32] = {"CODM"};
    const char* key = "";
    const char* remaining = "";
    const char* playTime = "00:00";
    void (*changed)(Control) = nullptr;
    void (*adjusted)(const char*) = nullptr;
    void (*configAction)(int) = nullptr;
    void (*catalog)(int, const char*, int, float) = nullptr;
};

struct State {
    bool visible = true, espEnabled = true;
    int tab = 0;
    float indicator = 0, slide = 0;
    double transitionStart = -100, lastFps = -1;
    float smoothFps = 0;
    int fps = 0;
    char search[160] = {}, appliedSearch[160] = {}, notice[192] = {};
    double noticeUntil = 0;
    std::array<float, ControlCount> toggleAnim{};
    std::array<bool, ControlCount> toggleInitialized{};
    ImVec2 origin{}, size{};
    float scale = 1;
    float sidebarIndicatorY = 0;
    float bgPulse = 0;
    int skinTab = 0;
    int rarity = 0;
    // ESP Corner live settings
    int cornerStyle = 1;        // 0 Rounded, 1 Slightly Rounded, 2 Sharp
    float cornerThickness = 2.0f;
    float cornerLength = 0.35f;
    float boxOpacity = 1.0f;
    float espColor[3] = {0.71f, 0.07f, 0.15f};
    // Diagnostics
    double lastDiagTime = -10;
    long memUsedKB = 0, memTotalKB = 0;
    float cpuPct = 0;
    double lastCpuTime = 0;
    long lastCpuTicks = 0;
};

inline State state;
inline ImFont* body = nullptr;
inline ImFont* icons = nullptr;
inline ImTextureID logo = nullptr;
inline ImTextureID bgArt = nullptr;

namespace Pal {
    constexpr ImU32 PitchBlack    = IM_COL32(8, 8, 8, 255);
    constexpr ImU32 Graphite      = IM_COL32(17, 17, 17, 255);
    constexpr ImU32 Charcoal      = IM_COL32(25, 25, 25, 255);
    constexpr ImU32 Surface       = IM_COL32(34, 34, 34, 255);
    constexpr ImU32 Crimson       = IM_COL32(181, 18, 39, 255);
    constexpr ImU32 BloodRed      = IM_COL32(101, 13, 26, 255);
    constexpr ImU32 BrightCrimson = IM_COL32(210, 31, 56, 255);
    constexpr ImU32 SoftRed       = IM_COL32(168, 15, 37, 255);
    constexpr ImU32 TextPrimary   = IM_COL32(238, 238, 238, 255);
    constexpr ImU32 TextSecondary = IM_COL32(166, 166, 166, 255);
    constexpr ImU32 TextMuted     = IM_COL32(102, 102, 102, 255);
    constexpr ImU32 Panel         = IM_COL32(17, 17, 17, 235);
    constexpr ImU32 PanelSoft     = IM_COL32(22, 22, 24, 220);
    constexpr ImU32 Rail          = IM_COL32(14, 14, 14, 180);
    constexpr ImU32 LineSep       = IM_COL32(60, 60, 62, 120);
    constexpr ImU32 CrimsonDim    = IM_COL32(181, 18, 39, 40);
    constexpr ImU32 CrimsonFade   = IM_COL32(181, 18, 39, 18);
}

inline float S(float x) { return x * state.scale; }
inline ImVec2 V(float x, float y) { return ImVec2(S(x), S(y)); }

inline ImU32 Color(ImU32 c) {
    return (c & ~IM_COL32_A_MASK) | ((ImU32)(((c >> IM_COL32_A_SHIFT) & 255) * ImGui::GetStyle().Alpha) << IM_COL32_A_SHIFT);
}

inline void Notice(const char* message) {
    std::snprintf(state.notice, sizeof(state.notice), "%s", message);
    state.noticeUntil = ImGui::GetTime() + 4.0;
}

inline void Text(ImDrawList* d, ImVec2 p, float pixels, const char* text, ImU32 color = Pal::TextPrimary, ImFont* f = nullptr) {
    d->AddText(f ? f : (body ? body : ImGui::GetFont()), S(pixels), p, Color(color), text);
}

inline void Center(ImDrawList* d, ImVec2 p, ImVec2 size, float pixels, const char* text, ImU32 color = Pal::TextPrimary, ImFont* f = nullptr) {
    f = f ? f : (body ? body : ImGui::GetFont());
    const ImVec2 ts = f->CalcTextSizeA(S(pixels), FLT_MAX, 0, text);
    d->AddText(f, S(pixels), p + (size - ts) * .5f, Color(color), text);
}

inline void Rect(ImDrawList* d, ImVec2 p, ImVec2 size, ImU32 c, float radius = 0) {
    d->AddRectFilled(p, p + size, Color(c), S(radius));
}

inline bool Press(const char* id, ImVec2 p, ImVec2 size) {
    ImGui::SetCursorScreenPos(p);
    return ImGui::InvisibleButton(id, size) && !ImGui::IsMouseDragPastThreshold(0, S(6));
}

inline void Fps() {
    const float dt = ImGui::GetIO().DeltaTime;
    if (!std::isfinite(dt) || dt <= 0) return;
    const float raw = ImGui::GetIO().Framerate;
    if (std::isfinite(raw) && raw > 0) {
        if (state.smoothFps <= 0) state.smoothFps = raw;
        state.smoothFps += (raw - state.smoothFps) * (1 - std::exp(-dt * 8));
    }
    if (ImGui::GetTime() - state.lastFps >= .25) {
        state.lastFps = ImGui::GetTime();
        state.fps = (int)ImClamp(state.smoothFps + .5f, 0.f, 9999.f);
    }
}

inline void RefreshDiagnostics() {
    const double now = ImGui::GetTime();
    if (now - state.lastDiagTime < 1.0) return;
    state.lastDiagTime = now;
#ifdef __ANDROID__
    struct sysinfo si;
    if (sysinfo(&si) == 0) {
        state.memTotalKB = (long)(si.totalram / 1024);
        state.memUsedKB = (long)((si.totalram - si.freeram) / 1024);
    }
    FILE* f = std::fopen("/proc/self/stat", "r");
    if (f) {
        char buf[1024]; size_t n = std::fread(buf, 1, sizeof(buf) - 1, f); std::fclose(f);
        buf[n] = 0;
        char* close = std::strrchr(buf, ')');
        if (close) {
            long utime = 0, stime = 0;
            int idx = 0; char* tok = std::strtok(close + 2, " ");
            while (tok) {
                if (idx == 11) utime = std::atol(tok);
                else if (idx == 12) { stime = std::atol(tok); break; }
                ++idx; tok = std::strtok(nullptr, " ");
            }
            long ticks = utime + stime;
            long hz = sysconf(_SC_CLK_TCK);
            if (hz <= 0) hz = 100;
            double elapsed = now - state.lastCpuTime;
            if (state.lastCpuTicks > 0 && elapsed > 0.01) {
                double cpu = ((ticks - state.lastCpuTicks) * 100.0) / (elapsed * hz);
                state.cpuPct = state.cpuPct * 0.5f + (float)cpu * 0.5f;
            }
            state.lastCpuTicks = ticks; state.lastCpuTime = now;
        }
    }
#endif
}

inline void SelectTab(int tab) {
    tab = ImClamp(tab, 0, 4);
    if (tab == state.tab) return;
    state.tab = tab;
    state.transitionStart = ImGui::GetTime();
}

inline void DrawReaperSword(ImDrawList* d, ImVec2 center, float sz) {
    const ImU32 blade = Color(IM_COL32(220, 222, 228, 240));
    const ImU32 edge = Color(Pal::Crimson);
    const ImU32 guard = Color(IM_COL32(95, 95, 102, 230));
    const ImU32 pommel = Color(IM_COL32(60, 60, 68, 240));
    float bh = sz * 1.5f, bw = sz * 0.12f;
    d->AddRectFilled(ImVec2(center.x - bw, center.y - bh * 0.55f), ImVec2(center.x + bw, center.y + bh * 0.40f), blade, bw * 0.4f);
    d->AddLine(ImVec2(center.x, center.y - bh * 0.55f), ImVec2(center.x, center.y + bh * 0.40f), edge, 1.2f);
    d->AddTriangleFilled(ImVec2(center.x, center.y - bh * 0.55f - sz * 0.18f),
                         ImVec2(center.x - bw, center.y - bh * 0.55f),
                         ImVec2(center.x + bw, center.y - bh * 0.55f), blade);
    float gw = sz * 0.5f, gh = sz * 0.10f;
    ImVec2 gp(center.x, center.y + bh * 0.40f);
    d->AddRectFilled(ImVec2(gp.x - gw, gp.y - gh * 0.5f), ImVec2(gp.x + gw, gp.y + gh * 0.5f), guard, gh * 0.4f);
    d->AddRectFilled(ImVec2(center.x - sz * 0.06f, gp.y + gh * 0.5f),
                     ImVec2(center.x + sz * 0.06f, gp.y + gh * 0.5f + sz * 0.20f), pommel, sz * 0.03f);
    for (int i = 2; i >= 0; --i) {
        ImU32 ring = IM_COL32(181, 18, 39, 24 + 16 * i);
        d->AddCircle(center, sz * (0.07f + i * 0.055f), Color(ring), 24, 1.1f);
    }
}

inline void Style() {
    ImGuiStyle& s = ImGui::GetStyle();
    s.WindowPadding = V(0, 0); s.ChildBorderSize = 0; s.WindowBorderSize = 0;
    s.FrameBorderSize = 0; s.PopupBorderSize = S(1); s.WindowRounding = S(14);
    s.ChildRounding = S(10); s.FrameRounding = S(4); s.PopupRounding = S(6);
    s.ScrollbarSize = S(10); s.ScrollbarRounding = S(5); s.GrabMinSize = S(20);
    s.FramePadding = V(6, 4); s.ItemSpacing = V(0, 0); s.ItemInnerSpacing = V(4, 2);
    s.TouchExtraPadding = V(0, 0); s.WindowMinSize = V(1, 1);
    auto& c = s.Colors;
    c[ImGuiCol_Text] = ImVec4(.93f, .93f, .93f, 1);
    c[ImGuiCol_TextDisabled] = ImVec4(.4f, .4f, .4f, 1);
    c[ImGuiCol_WindowBg] = ImVec4(0, 0, 0, 0);
    c[ImGuiCol_ChildBg] = ImVec4(0, 0, 0, 0);
    c[ImGuiCol_PopupBg] = ImVec4(.06f, .06f, .07f, .98f);
    c[ImGuiCol_Border] = ImVec4(.18f, .18f, .20f, 1);
    c[ImGuiCol_FrameBg] = ImVec4(.08f, .08f, .09f, 1);
    c[ImGuiCol_FrameBgHovered] = ImVec4(.14f, .03f, .05f, 1);
    c[ImGuiCol_FrameBgActive] = ImVec4(.20f, .04f, .06f, 1);
    c[ImGuiCol_Button] = ImVec4(.08f, .08f, .09f, 1);
    c[ImGuiCol_ButtonHovered] = ImVec4(.14f, .03f, .05f, 1);
    c[ImGuiCol_ButtonActive] = ImVec4(.28f, .04f, .06f, 1);
    c[ImGuiCol_Header] = ImVec4(.08f, .08f, .09f, 1);
    c[ImGuiCol_HeaderHovered] = ImVec4(.20f, .04f, .05f, 1);
    c[ImGuiCol_HeaderActive] = ImVec4(.71f, .07f, .15f, 1);
    c[ImGuiCol_ScrollbarBg] = ImVec4(0, 0, 0, 0);
    c[ImGuiCol_ScrollbarGrab] = ImVec4(.3f, .3f, .32f, 1);
    c[ImGuiCol_ScrollbarGrabHovered] = ImVec4(.5f, .08f, .12f, 1);
    c[ImGuiCol_ScrollbarGrabActive] = ImVec4(.71f, .07f, .15f, 1);
    c[ImGuiCol_CheckMark] = ImVec4(.71f, .07f, .15f, 1);
    c[ImGuiCol_SliderGrab] = c[ImGuiCol_SliderGrabActive] = ImVec4(.71f, .07f, .15f, 1);
    c[ImGuiCol_Separator] = ImVec4(.22f, .22f, .24f, 1);
}

inline void SectionHeader(ImDrawList* d, ImVec2 p, float w, const char* title) {
    Text(d, p, 13, title, Pal::TextPrimary);
    d->AddRectFilled(p + V(0, 18), p + V(22, 20), Color(Pal::Crimson), S(1));
    d->AddLine(p + V(28, 20), p + V(w, 20), Color(Pal::LineSep), S(1));
}

inline bool Toggle(Model& m, Control c, const char* label) {
    if (!m.controls[c].value) return false;
    bool& value = *m.controls[c].value;
    ImGui::PushID((int)c);
    const ImVec2 p = ImGui::GetCursorScreenPos();
    const float width = ImGui::GetContentRegionAvail().x;
    const bool clicked = Press(label, p, ImVec2(width, S(28)));
    if (clicked) { value = !value; if (m.changed) m.changed(c); }
    if (!state.toggleInitialized[c]) { state.toggleAnim[c] = value ? 1.f : 0.f; state.toggleInitialized[c] = true; }
    float& t = state.toggleAnim[c]; t += (float(value) - t) * (1 - std::exp(-ImGui::GetIO().DeltaTime * 22));
    auto* d = ImGui::GetWindowDrawList();
    ImU32 offCol = IM_COL32(42, 42, 46, 255);
    ImU32 onCol = Pal::Crimson;
    ImU32 fill = ImGui::ColorConvertFloat4ToU32(
        ImLerp(ImGui::ColorConvertU32ToFloat4(offCol), ImGui::ColorConvertU32ToFloat4(onCol), t));
    if (ImGui::IsItemHovered())
        d->AddRectFilled(p + V(-4, 0), p + ImVec2(width, S(28)) + V(4, 0), Color(IM_COL32(181, 18, 39, 10)), S(4));
    float trackW = S(32), trackH = S(14);
    ImVec2 trackP(p.x + width - trackW - S(2), p.y + S(7));
    Rect(d, trackP, ImVec2(trackW, trackH), fill, 7);
    float knobX = trackP.x + S(3) + (trackW - S(16)) * t;
    d->AddCircleFilled(ImVec2(knobX + S(5), trackP.y + trackH * 0.5f), S(6), Color(IM_COL32(240, 240, 240, 255)), 16);
    Text(d, p + V(0, 7), 13, label, value ? Pal::TextPrimary : Pal::TextSecondary);
    ImGui::PopID();
    ImGui::SetCursorScreenPos(p + V(0, 32));
    ImGui::Dummy(ImVec2(width, 1));
    return clicked;
}

inline bool Combo(const char* label, int& value, const char* const* items, int count) {
    ImGui::PushID(label);
    const ImVec2 p = ImGui::GetCursorScreenPos();
    const float width = ImGui::GetContentRegionAvail().x;
    auto* d = ImGui::GetWindowDrawList();
    if (label && *label) Text(d, p + V(0, 8), 13, label, Pal::TextSecondary);
    const float fieldW = S(130);
    const ImVec2 field(p.x + width - fieldW - S(2), p.y + S(2));
    const ImVec2 size(fieldW, S(26));
    value = ImClamp(value, 0, count - 1);
    if (Press("##open", field, size)) ImGui::OpenPopup("##choices");
    Rect(d, field, size, IM_COL32(28, 28, 30, 240), 4);
    d->AddRect(field, field + size, Color(IM_COL32(60, 60, 62, 200)), S(4), 0, S(1));
    Text(d, field + V(8, 6), 13, items[value]);
    ImVec2 arrow(field.x + size.x - S(14), field.y + size.y * 0.5f);
    d->AddTriangleFilled(arrow + V(-3, -2), arrow + V(3, -2), arrow + V(0, 2), Color(Pal::Crimson));
    bool changed = false;
    ImGui::SetNextWindowPos(field + ImVec2(0, size.y + S(2)));
    ImGui::SetNextWindowSize(ImVec2(size.x, 0));
    if (ImGui::BeginPopup("##choices")) {
        ImGui::SetWindowFontScale(S(13) / (body ? body->FontSize : 22));
        for (int i = 0; i < count; ++i) {
            ImVec2 ip = ImGui::GetCursorScreenPos();
            bool hit = Press(items[i], ip, ImVec2(size.x, S(22)));
            if (ImGui::IsItemHovered())
                ImGui::GetWindowDrawList()->AddRectFilled(ip, ip + ImVec2(size.x, S(22)), Color(Pal::CrimsonDim), 0);
            Text(ImGui::GetWindowDrawList(), ip + V(6, 4), 13, items[i], i == value ? Pal::Crimson : Pal::TextPrimary);
            if (hit) { value = i; changed = true; ImGui::CloseCurrentPopup(); }
            ImGui::SetCursorScreenPos(ip + ImVec2(0, S(22))); ImGui::Dummy(ImVec2(size.x, 1));
        }
        ImGui::EndPopup();
    }
    ImGui::SetCursorScreenPos(p + V(0, 32)); ImGui::Dummy(ImVec2(width, 1));
    ImGui::PopID();
    return changed;
}

inline bool Slider(const char* label, float& value, float minV, float maxV, const char* fmt = "%.0f") {
    ImGui::PushID(label);
    const ImVec2 p = ImGui::GetCursorScreenPos();
    const float width = ImGui::GetContentRegionAvail().x;
    auto* d = ImGui::GetWindowDrawList();
    char buf[32]; std::snprintf(buf, sizeof(buf), fmt, value);
    Text(d, p, 12, label, Pal::TextSecondary);
    ImFont* f = body ? body : ImGui::GetFont();
    ImVec2 vs = f->CalcTextSizeA(S(12), FLT_MAX, 0, buf);
    Text(d, ImVec2(p.x + width - vs.x, p.y), 12, buf, Pal::Crimson);
    const ImVec2 sp(p.x, p.y + S(18));
    const ImVec2 ss(width, S(6));
    const float previous = value;
    ImGui::SetCursorScreenPos(sp); ImGui::InvisibleButton("##sld", ss);
    if (ImGui::IsItemActive() && ImGui::GetIO().MouseDown[0]) {
        float ratio = (ImGui::GetIO().MousePos.x - sp.x) / ss.x;
        value = minV + ImClamp(ratio, 0.f, 1.f) * (maxV - minV);
    }
    if (!std::isfinite(value)) value = minV;
    Rect(d, sp, ss, IM_COL32(28, 28, 30, 255), 3);
    float t = (value - minV) / ImMax(0.0001f, maxV - minV);
    t = ImClamp(t, 0.f, 1.f);
    d->AddRectFilled(sp, ImVec2(sp.x + ImMax(S(2), ss.x * t), sp.y + ss.y), Color(Pal::Crimson), S(3));
    d->AddCircleFilled(ImVec2(sp.x + ss.x * t, sp.y + ss.y * 0.5f), S(5), Color(IM_COL32(240, 240, 240, 255)), 16);
    ImGui::SetCursorScreenPos(p + V(0, 30)); ImGui::Dummy(ImVec2(width, 1));
    ImGui::PopID();
    return previous != value;
}

inline bool Button(const char* label, ImVec2 p, ImVec2 size, bool primary = false, float radius = 4) {
    const bool clicked = Press(label, p, size);
    ImDrawList* d = ImGui::GetWindowDrawList();
    ImU32 color = primary ? Pal::Crimson : IM_COL32(28, 28, 30, 240);
    if (ImGui::IsItemActive()) color = primary ? Pal::BrightCrimson : IM_COL32(40, 40, 42, 255);
    else if (ImGui::IsItemHovered()) color = primary ? Pal::BrightCrimson : IM_COL32(36, 36, 38, 250);
    Rect(d, p, size, color, radius);
    if (!primary) d->AddRect(p, p + size, Color(IM_COL32(60, 60, 62, 180)), S(radius), 0, S(1));
    const char* end = std::strstr(label, "##");
    char caption[96];
    const size_t n = ImMin((int)(end ? end - label : std::strlen(label)), 95);
    std::memcpy(caption, label, n); caption[n] = 0;
    Center(d, p, size, 12, caption, primary ? Pal::TextPrimary : Pal::TextSecondary);
    return clicked;
}

inline bool Panel(const char* id, float w, float h, const char* title = nullptr) {
    ImVec2 p = ImGui::GetCursorScreenPos();
    auto* d = ImGui::GetWindowDrawList();
    Rect(d, p, V(w, h), Pal::PanelSoft, 8);
    d->AddRect(p, p + V(w, h), Color(IM_COL32(50, 50, 52, 120)), S(8), 0, S(1));
    if (title) {
        SectionHeader(d, p + V(12, 10), S(w - 24), title);
        ImGui::SetCursorScreenPos(p + V(12, 38));
        bool ok = ImGui::BeginChild(id, V(w - 24, h - 48), false, ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoBackground);
        if (ok) ImGui::SetWindowFontScale(S(13) / (body ? body->FontSize : 22));
        return ok;
    }
    ImGui::SetCursorScreenPos(p + V(12, 10));
    bool ok = ImGui::BeginChild(id, V(w - 24, h - 20), false, ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoBackground);
    if (ok) ImGui::SetWindowFontScale(S(13) / (body ? body->FontSize : 22));
    return ok;
}

inline void EndPanel() { ImGui::EndChild(); }

inline void InfoRow(ImDrawList* d, ImVec2 p, float w, const char* label, const char* value, ImU32 valColor = Pal::TextPrimary) {
    Text(d, p, 12, label, Pal::TextMuted);
    ImFont* f = body ? body : ImGui::GetFont();
    ImVec2 vs = f->CalcTextSizeA(S(13), FLT_MAX, 0, value);
    Text(d, ImVec2(p.x + S(w) - vs.x, p.y - 1), 13, value, valColor);
}

inline void EspCornerPreview(ImDrawList* d, ImVec2 p, ImVec2 sz) {
    d->AddRectFilled(p, p + sz, Color(IM_COL32(6, 6, 8, 255)), S(6));
    d->AddRect(p, p + sz, Color(IM_COL32(50, 50, 52, 140)), S(6), 0, S(1));
    float grid = S(16);
    for (float gx = p.x + grid; gx < p.x + sz.x; gx += grid)
        d->AddLine(ImVec2(gx, p.y + S(1)), ImVec2(gx, p.y + sz.y - S(1)), IM_COL32(24, 24, 26, 160));
    for (float gy = p.y + grid; gy < p.y + sz.y; gy += grid)
        d->AddLine(ImVec2(p.x + S(1), gy), ImVec2(p.x + sz.x - S(1), gy), IM_COL32(24, 24, 26, 160));

    float bw = sz.x * 0.28f, bh = sz.y * 0.58f;
    ImVec2 c(p.x + sz.x * 0.5f, p.y + sz.y * 0.5f);
    ImVec2 boxMin(c.x - bw * 0.5f, c.y - bh * 0.5f);
    ImVec2 boxMax(c.x + bw * 0.5f, c.y + bh * 0.5f);

    int alpha = (int)(255 * ImClamp(state.boxOpacity, 0.f, 1.f));
    ImU32 col = IM_COL32((int)(state.espColor[0] * 255), (int)(state.espColor[1] * 255), (int)(state.espColor[2] * 255), alpha);
    float thk = ImMax(0.5f, state.cornerThickness);
    float len = ImClamp(state.cornerLength, 0.05f, 0.5f);
    float cLenX = bw * len, cLenY = bh * len;
    float rnd = state.cornerStyle == 0 ? S(5) : (state.cornerStyle == 1 ? S(2) : 0.f);

    auto corner = [&](ImVec2 anchor, float dx, float dy) {
        d->AddLine(anchor, ImVec2(anchor.x + dx * cLenX, anchor.y), Color(col), S(thk));
        d->AddLine(anchor, ImVec2(anchor.x, anchor.y + dy * cLenY), Color(col), S(thk));
        if (rnd > 0) d->AddCircleFilled(anchor, rnd * 0.4f, Color(col), 12);
    };
    corner(boxMin, 1, 1);
    corner(ImVec2(boxMax.x, boxMin.y), -1, 1);
    corner(ImVec2(boxMin.x, boxMax.y), 1, -1);
    corner(boxMax, -1, -1);

    ImFont* f = body ? body : ImGui::GetFont();
    const char* name = "Player_01";
    ImVec2 ns = f->CalcTextSizeA(S(11), FLT_MAX, 0, name);
    d->AddText(f, S(11), ImVec2(c.x - ns.x * 0.5f, boxMin.y - S(14)), Color(col), name);
    const char* dist = "42m";
    ImVec2 ds = f->CalcTextSizeA(S(10), FLT_MAX, 0, dist);
    d->AddText(f, S(10), ImVec2(c.x - ds.x * 0.5f, boxMax.y + S(3)), Color(Pal::TextSecondary), dist);
    float hbW = S(3), hbH = bh * 0.9f;
    ImVec2 hp(boxMin.x - S(6), boxMin.y + (bh - hbH) * 0.5f);
    d->AddRectFilled(hp, hp + ImVec2(hbW, hbH), Color(IM_COL32(25, 25, 27, 220)), S(1));
    d->AddRectFilled(hp + ImVec2(0, hbH * 0.35f), hp + ImVec2(hbW, hbH), Color(col), S(1));

    d->AddText(f, S(9), p + V(6, 4), Color(Pal::TextMuted), "ESP CORNER PREVIEW");
}

inline void TabOverview(const Model& m, float w, float h) {
    auto* d = ImGui::GetWindowDrawList();
    ImVec2 origin = ImGui::GetCursorScreenPos();
    float colW = (w - S(12)) * 0.5f;
    float colWin = colW / state.scale;

    if (Panel("##ov_session", colWin, 170, "SESSION")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* dd = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        float pulse = (float)(0.6 + 0.4 * std::sin(ImGui::GetTime() * 3.2));
        dd->AddCircleFilled(p + V(4, 8), S(3 + pulse * 2), Color(IM_COL32(181, 18, 39, (int)(80 + 60 * pulse))), 16);
        dd->AddCircleFilled(p + V(4, 8), S(3), Color(Pal::Crimson), 16);
        Text(dd, p + V(14, 3), 13, "ACTIVE", Pal::Crimson);
        p.y += S(26);
        InfoRow(dd, p, ww, "PLAY TIME", m.playTime ? m.playTime : "00:00"); p.y += S(22);
        InfoRow(dd, p, ww, "EXPIRES", m.remaining && *m.remaining ? m.remaining : "N/A"); p.y += S(22);
        InfoRow(dd, p, ww, "LICENSE", m.key && *m.key ? m.key : "N/A", Pal::TextPrimary); p.y += S(22);
        char fps[16]; std::snprintf(fps, sizeof(fps), "%d", state.fps);
        InfoRow(dd, p, ww, "FPS", fps, state.fps >= 50 ? Pal::TextPrimary : Pal::BrightCrimson);
        EndPanel();
    }
    (void)d;

    ImGui::SetCursorScreenPos(origin + V(colWin + 12, 0));
    if (Panel("##ov_bypass", colWin, 170, "BYPASS")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* dd = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        dd->AddCircleFilled(p + V(4, 8), S(3), Color(Pal::Crimson), 16);
        Text(dd, p + V(14, 3), 13, "INJECTED", Pal::Crimson);
        p.y += S(26);
        InfoRow(dd, p, ww, "PATCHES", "51 ACTIVE"); p.y += S(22);
        InfoRow(dd, p, ww, "TARGET", "ANOSDK 1.6.59"); p.y += S(22);
        InfoRow(dd, p, ww, "MODE", "GHOST"); p.y += S(22);
        InfoRow(dd, p, ww, "LAYERS", "L1 - L10 OK", Pal::TextPrimary);
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(0, 182));
    if (Panel("##ov_notice", w / state.scale, h / state.scale - 182, "NOTICE")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* dd = ImGui::GetWindowDrawList();
        const char* lines[] = {
            "Play safe. CODM bans go 1 day, 3 day, 7 day, then permanent.",
            "Don't stack every feature at once.",
            "Keep Aimbot strength modest in ranked play.",
            "If you see a 1 day ban, pause for 24 hours.",
            "",
            "Report bugs through the support channel.  -  KovaHax"
        };
        for (int i = 0; i < 6; ++i) {
            ImU32 col = (i == 5) ? Pal::Crimson : (lines[i][0] == 0 ? Pal::TextMuted : Pal::TextSecondary);
            Text(dd, p, 13, lines[i], col);
            p.y += S(20);
        }
        EndPanel();
    }
}

inline void TabVisuals(Model& m, float w, float h) {
    ImVec2 origin = ImGui::GetCursorScreenPos();
    float leftW = (w - S(12)) * 0.5f;
    float rightW = (w - S(12)) * 0.5f;
    float leftWin = leftW / state.scale, rightWin = rightW / state.scale;

    if (Panel("##v_esp", leftWin, 212, "ESP")) {
        const Control ids[] = {Enable, Line, Box, Health, Name, Skeleton, Distance, Count};
        const char* names[] = {"Enable", "Line", "Box", "Health", "Name", "Skeleton", "Distance", "Count"};
        for (int i = 0; i < 8; ++i) Toggle(m, ids[i], names[i]);
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(0, 224));
    if (Panel("##v_aim", leftWin, h / state.scale - 224, "AIMBOT")) {
        Toggle(m, Aimbot, "Aimbot 360");
        Toggle(m, BulletTrack, "Bullet Track");
        Toggle(m, HideFov, "Hide FOV");
        ImGui::Dummy(V(0, 6));
        const char* strengths[] = {"OFF", "LEVEL 1", "LEVEL 2", "LEVEL 3", "MAX"};
        const char* triggers[] = {"NONE", "SHOOT", "SCOPE"};
        const char* targets[] = {"DISTANCE", "FOV"};
        const char* positions[] = {"HEAD", "CHEST", "BODY"};
        if (Combo("Strength", m.strength, strengths, 5) && m.adjusted) m.adjusted("strength");
        if (Combo("Trigger", m.trigger, triggers, 3) && m.adjusted) m.adjusted("trigger");
        if (Combo("Target", m.target, targets, 2) && m.adjusted) m.adjusted("target");
        if (Combo("Position", m.position, positions, 3) && m.adjusted) m.adjusted("position");
        if (Slider("FOV", m.fov, 0, 500, "%.0f px") && m.adjusted) m.adjusted("fov");
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(leftWin + 12, 0));
    if (Panel("##v_corner", rightWin, 212, "ESP CORNER")) {
        const char* styles[] = {"ROUNDED", "SLIGHTLY ROUNDED", "SHARP"};
        Combo("Style", state.cornerStyle, styles, 3);
        Slider("Thickness", state.cornerThickness, 0.5f, 6.0f, "%.1f px");
        float lenPct = state.cornerLength * 100.f;
        if (Slider("Length", lenPct, 10, 50, "%.0f %%")) state.cornerLength = lenPct / 100.f;
        float opcPct = state.boxOpacity * 100.f;
        if (Slider("Opacity", opcPct, 10, 100, "%.0f %%")) state.boxOpacity = opcPct / 100.f;
        ImGui::Dummy(V(0, 4));
        Text(ImGui::GetWindowDrawList(), ImGui::GetCursorScreenPos(), 12, "BOX COLOR", Pal::TextSecondary);
        ImGui::SetCursorScreenPos(ImGui::GetCursorScreenPos() + V(0, 16));
        ImGui::PushItemWidth(ImGui::GetContentRegionAvail().x);
        ImGui::ColorEdit3("##espcol", state.espColor, ImGuiColorEditFlags_NoLabel | ImGuiColorEditFlags_NoInputs);
        ImGui::PopItemWidth();
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(leftWin + 12, 224));
    if (Panel("##v_prev", rightWin, h / state.scale - 224, "LIVE PREVIEW")) {
        ImVec2 pp = ImGui::GetCursorScreenPos();
        ImVec2 ps(ImGui::GetContentRegionAvail().x, ImGui::GetContentRegionAvail().y);
        EspCornerPreview(ImGui::GetWindowDrawList(), pp, ps);
        EndPanel();
    }
}

inline void TabMemory(float w, float h) {
    RefreshDiagnostics();
    ImVec2 origin = ImGui::GetCursorScreenPos();
    float colW = (w - S(12)) * 0.5f;
    float colWin = colW / state.scale;

    if (Panel("##m_app", colWin, 212, "APPLICATION METRICS")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        char buf[64];
        std::snprintf(buf, sizeof(buf), "%d FPS", state.fps);
        InfoRow(d, p, ww, "FRAME RATE", buf, state.fps >= 50 ? Pal::TextPrimary : Pal::BrightCrimson); p.y += S(22);
        std::snprintf(buf, sizeof(buf), "%.2f ms", state.fps > 0 ? 1000.f / state.fps : 0.f);
        InfoRow(d, p, ww, "FRAME TIME", buf); p.y += S(22);
        std::snprintf(buf, sizeof(buf), "%.1f %%", state.cpuPct);
        InfoRow(d, p, ww, "CPU (SELF)", buf, state.cpuPct > 50 ? Pal::BrightCrimson : Pal::TextPrimary); p.y += S(22);
        long usedMB = state.memUsedKB / 1024, totalMB = state.memTotalKB / 1024;
        std::snprintf(buf, sizeof(buf), "%ld / %ld MB", usedMB, totalMB);
        InfoRow(d, p, ww, "SYSTEM MEM", buf); p.y += S(26);
        int pctMem = totalMB > 0 ? (int)(100 * usedMB / totalMB) : 0;
        d->AddRectFilled(p, p + V(ww, 6), Color(IM_COL32(28, 28, 30, 255)), S(3));
        d->AddRectFilled(p, p + ImVec2(S(ww) * pctMem / 100.f, S(6)), Color(Pal::Crimson), S(3));
        p.y += S(10);
        std::snprintf(buf, sizeof(buf), "%d %% USED", pctMem);
        Text(d, p, 11, buf, Pal::TextMuted);
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(colWin + 12, 0));
    if (Panel("##m_render", colWin, 212, "RENDER PIPELINE")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        char buf[64];
        ImDrawData* dd = ImGui::GetDrawData();
        int verts = dd ? dd->TotalVtxCount : 0;
        int idxs = dd ? dd->TotalIdxCount : 0;
        std::snprintf(buf, sizeof(buf), "%d", verts);
        InfoRow(d, p, ww, "VERTICES", buf); p.y += S(22);
        std::snprintf(buf, sizeof(buf), "%d", idxs);
        InfoRow(d, p, ww, "INDICES", buf); p.y += S(22);
        std::snprintf(buf, sizeof(buf), "%d", dd ? dd->CmdListsCount : 0);
        InfoRow(d, p, ww, "DRAW LISTS", buf); p.y += S(22);
        ImGuiIO& io = ImGui::GetIO();
        std::snprintf(buf, sizeof(buf), "%.0f x %.0f", io.DisplaySize.x, io.DisplaySize.y);
        InfoRow(d, p, ww, "DISPLAY", buf); p.y += S(22);
        std::snprintf(buf, sizeof(buf), "%.2f x", state.scale);
        InfoRow(d, p, ww, "UI SCALE", buf);
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(0, 224));
    if (Panel("##m_status", w / state.scale, h / state.scale - 224, "APPLICATION STATUS")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        struct Row { const char* label; const char* value; };
        Row rows[] = {
            {"ANOSDK 1.6.59 BYPASS", "PATCHED (51/51)"},
            {"L1 CODE INTEGRITY", "OK"},
            {"L2 MODULE / MAPS", "OK"},
            {"L3 RAW SYSCALLS", "OK"},
            {"L4 REPORT PIPELINE", "OK (GHOST)"},
            {"L6 GLOBAL BAN", "OK"},
            {"L8 PERIODIC SCANNERS", "OK"},
        };
        for (auto& r : rows) {
            d->AddCircleFilled(p + V(4, 8), S(3), Color(Pal::Crimson), 16);
            Text(d, p + V(14, 3), 13, r.label, Pal::TextSecondary);
            ImFont* f = body ? body : ImGui::GetFont();
            ImVec2 vs = f->CalcTextSizeA(S(13), FLT_MAX, 0, r.value);
            Text(d, ImVec2(p.x + S(ww) - vs.x, p.y + S(3)), 13, r.value, Pal::TextPrimary);
            p.y += S(22);
        }
        EndPanel();
    }
}

inline void TabConfig(Model& m, float w, float h) {
    ImVec2 origin = ImGui::GetCursorScreenPos();
    float colW = (w - S(12)) * 0.5f;
    float colWin = colW / state.scale;

    if (Panel("##cfg_profiles", colWin, h / state.scale, "CONFIGURATIONS")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x;
        Text(d, p, 12, "ACTIVE PROFILE", Pal::TextMuted);
        ImGui::SetCursorScreenPos(p + V(0, 16));
        if (Combo("", m.profile, m.profiles, ImClamp(m.profileCount, 1, 32)) && m.configAction) m.configAction(4);
        ImGui::Dummy(V(0, 4));
        ImVec2 lp = ImGui::GetCursorScreenPos();
        d->AddLine(lp, lp + ImVec2(ww, 0), Color(Pal::LineSep), S(1));
        ImGui::Dummy(V(0, 10));
        const char* labels[] = {"SAVE CURRENT", "SAVE AS NEW", "DELETE PROFILE", "REFRESH LIST"};
        for (int i = 0; i < 4; ++i) {
            ImVec2 bp = ImGui::GetCursorScreenPos();
            if (Button(labels[i], bp, ImVec2(ww, S(30)), i == 0) && m.configAction) m.configAction(i);
            ImGui::Dummy(V(0, 8));
        }
        EndPanel();
    }

    ImGui::SetCursorScreenPos(origin + V(colWin + 12, 0));
    if (Panel("##cfg_key", colWin, h / state.scale, "LICENSE & NOTICE")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x / state.scale;
        InfoRow(d, p, ww, "KEY", m.key && *m.key ? m.key : "N/A"); p.y += S(22);
        InfoRow(d, p, ww, "PLAY TIME", m.playTime ? m.playTime : "00:00"); p.y += S(22);
        InfoRow(d, p, ww, "REMAINING", m.remaining && *m.remaining ? m.remaining : "N/A"); p.y += S(22);
        InfoRow(d, p, ww, "OWNER", "KovaHax"); p.y += S(26);
        d->AddLine(p, p + V(ww, 0), Color(Pal::LineSep), S(1)); p.y += S(10);
        const char* tips[] = {
            "Play safely to avoid a ban.",
            "Configs persist in /data/data/.../files.",
            "Save a fresh profile before major edits.",
            "Notice banners appear in the footer."
        };
        for (auto t : tips) { Text(d, p, 12, t, Pal::TextSecondary); p.y += S(18); }
        EndPanel();
    }
}

inline void TabSettings(Model& m, float w, float h) {
    if (Panel("##s_skins", w / state.scale, h / state.scale, "WEAPON & CHARACTER SKINS")) {
        ImVec2 p = ImGui::GetCursorScreenPos();
        auto* d = ImGui::GetWindowDrawList();
        float ww = ImGui::GetContentRegionAvail().x;

        Rect(d, p, ImVec2(ww, S(26)), IM_COL32(16, 16, 18, 240), 4);
        d->AddRect(p, p + ImVec2(ww, S(26)), Color(IM_COL32(60, 60, 62, 180)), S(4), 0, S(1));
        ImGui::SetCursorScreenPos(p + V(6, 2));
        ImGui::PushStyleColor(ImGuiCol_FrameBg, IM_COL32_BLACK_TRANS);
        ImGui::PushItemWidth(ww - S(12));
        ImGui::InputText("##search", state.search, sizeof(state.search));
        ImGui::PopItemWidth();
        ImGui::PopStyleColor();

        const char* tabs[] = {"WEAPONS", "CHARACTERS"};
        float tabW = S(110);
        for (int i = 0; i < 2; ++i) {
            ImVec2 bp = p + V(i * 115.f, 34);
            if (Press(tabs[i], bp, ImVec2(tabW, S(26)))) state.skinTab = i;
            bool active = (i == state.skinTab);
            Rect(d, bp, ImVec2(tabW, S(26)), active ? Pal::Crimson : IM_COL32(28, 28, 30, 220), 4);
            Center(d, bp, ImVec2(tabW, S(26)), 12, tabs[i], active ? Pal::TextPrimary : Pal::TextSecondary);
        }
        const char* rarities[] = {"ALL", "MYTHIC", "LEGENDARY"};
        for (int i = 0; i < 3; ++i) {
            ImVec2 rp = p + V(260 + i * 90.f, 34);
            if (Press(rarities[i], rp, V(80, 26))) state.rarity = i;
            Rect(d, rp, V(80, 26), state.rarity == i ? Pal::BloodRed : IM_COL32(28, 28, 30, 220), 4);
            Center(d, rp, V(80, 26), 11, rarities[i], state.rarity == i ? Pal::TextPrimary : Pal::TextSecondary);
        }

        ImGui::SetCursorScreenPos(p + V(0, 70));
        if (m.catalog) m.catalog(state.skinTab, state.appliedSearch[0] ? state.appliedSearch : state.search, state.rarity, state.scale);
        EndPanel();
    }
}

inline bool Touches(const ImVec2& pos) {
    const float s = ImMax(.05f, ImMin(ImGui::GetIO().DisplaySize.x / 1920.f, ImGui::GetIO().DisplaySize.y / 864.f));
    if (!state.visible) {
        const ImVec2 p((ImGui::GetIO().DisplaySize.x - 140 * s) * .5f, 0);
        return ImRect(p, p + ImVec2(140 * s, 40 * s)).Contains(pos);
    }
    return ImRect(state.origin, state.origin + state.size).Contains(pos);
}

inline void Render(Model& model) {
    auto& io = ImGui::GetIO();
    if (io.DisplaySize.x <= 0 || io.DisplaySize.y <= 0) return;
    state.scale = ImMax(.05f, ImMin(io.DisplaySize.x / 1920.f, io.DisplaySize.y / 864.f));
    state.size = V(900, 560);
    state.origin = (io.DisplaySize - state.size) * .5f;
    Fps();

    float dt = io.DeltaTime;
    state.bgPulse += dt;

    const ImGuiStyle savedStyle = ImGui::GetStyle();
    Style();
    const bool savedWidgets = c::reference_widgets; c::reference_widgets = true;
    const bool savedScrollSide = c::scrollbar::left_side; c::scrollbar::left_side = false;
    if (body) ImGui::PushFont(body);

    const auto flags = ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoResize | ImGuiWindowFlags_NoMove |
                       ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse |
                       ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoBackground;

    if (!state.visible) {
        ImGui::SetNextWindowPos(ImVec2((io.DisplaySize.x - S(140)) * .5f, 0));
        ImGui::SetNextWindowSize(V(140, 40));
        ImGui::Begin("##kova_restore", nullptr, flags);
        if (ImGui::InvisibleButton("##restore", V(140, 40))) state.visible = true;
        auto* d = ImGui::GetWindowDrawList();
        Rect(d, ImGui::GetWindowPos(), V(140, 40), Pal::Panel, 0);
        d->AddRect(ImGui::GetWindowPos(), ImGui::GetWindowPos() + V(140, 40), Color(Pal::Crimson), 0, 0, S(1));
        Center(d, ImGui::GetWindowPos(), V(140, 40), 13, "KOVAHAX", Pal::Crimson);
        ImGui::End();
    } else {
        ImGui::SetNextWindowPos(state.origin);
        ImGui::SetNextWindowSize(state.size);
        ImGui::Begin("##kova_menu", nullptr, flags);
        ImGui::SetWindowFontScale(S(14) / (body ? body->FontSize : 22));
        auto* d = ImGui::GetWindowDrawList();
        const ImVec2 p = state.origin;

        // outer shadow
        for (int i = 4; i >= 1; --i)
            d->AddRect(p - ImVec2(i, i), p + state.size + ImVec2(i, i),
                       IM_COL32(0, 0, 0, 36), S(14 + i), 0, S(1));

        // base pitch-black shell
        Rect(d, p, state.size, Pal::PitchBlack, 14);

        // --- ANIME BG on the left, large, cropped, low opacity, with right-side fade ---
        if (bgArt) {
            d->PushClipRect(p, p + state.size, true);
            float artW = state.size.x * 0.55f;
            float artH = state.size.y;
            float breathe = 0.8f + 0.08f * std::sin(state.bgPulse * 0.5f);
            int alpha = (int)(78 * breathe);
            ImU32 tint = IM_COL32(220, 220, 225, alpha);
            // show left ~60% of the source image, scaled to fill left portion
            d->AddImageRounded(bgArt, p, p + ImVec2(artW, artH),
                               ImVec2(0.0f, 0.0f), ImVec2(0.65f, 1.0f),
                               tint, S(14), ImDrawFlags_RoundCornersLeft);
            // crimson wash
            d->AddRectFilled(p, p + ImVec2(artW, artH), IM_COL32(45, 6, 10, 20), S(14), ImDrawFlags_RoundCornersLeft);
            // gradient fade to black on the right of art
            float fadeStart = artW * 0.55f;
            float fadeW = artW - fadeStart;
            for (int i = 0; i < (int)fadeW; i += 2) {
                float t = i / fadeW;
                int a = (int)(235 * t * t);
                d->AddRectFilled(ImVec2(p.x + fadeStart + i, p.y),
                                 ImVec2(p.x + fadeStart + i + 2, p.y + state.size.y),
                                 IM_COL32(8, 8, 8, a));
            }
            d->PopClipRect();
        }

        // top crimson bloom line (subtle)
        for (int i = 0; i < 24; ++i) {
            int a = (int)(14 * (1 - i / 24.f));
            d->AddLine(p + ImVec2(S(14), S(i)), p + ImVec2(state.size.x - S(14), S(i)),
                       IM_COL32(181, 18, 39, a), 1.0f);
        }

        // --- RAIL ---
        float railW = S(52);
        ImVec2 railP = p + V(8, 8);
        ImVec2 railSz = ImVec2(railW, state.size.y - S(16));
        Rect(d, railP, railSz, Pal::Rail, 10);
        d->AddRect(railP, railP + railSz, Color(IM_COL32(60, 60, 62, 100)), S(10), 0, S(1));

        DrawReaperSword(d, railP + ImVec2(railW * 0.5f, S(26)), S(14));

        const char* tabIcons[] = {"\xef\x80\x95", "\xef\x81\xae", "\xef\x83\x90", "\xef\x82\x85", "\xef\x80\x93"};
        float navStart = S(64);
        float btnH = S(44);
        float btnGap = S(4);
        for (int i = 0; i < 5; ++i) {
            char id[32]; std::snprintf(id, sizeof(id), "##rail_%d", i);
            ImVec2 bp = railP + ImVec2(0, navStart + (btnH + btnGap) * i);
            if (Press(id, bp, ImVec2(railW, btnH))) SelectTab(i);
            if (ImGui::IsItemHovered() && state.tab != i)
                Rect(d, bp + V(4, 2), ImVec2(railW - S(8), btnH - S(4)), Pal::CrimsonFade, 6);
            if (state.tab == i)
                Rect(d, bp + V(4, 2), ImVec2(railW - S(8), btnH - S(4)), Pal::CrimsonDim, 6);
            if (icons)
                Center(d, bp, ImVec2(railW, btnH), 16, tabIcons[i],
                       state.tab == i ? Pal::Crimson : Pal::TextSecondary, icons);
        }

        // sidebar indicator
        float targetY = railP.y + navStart + (btnH + btnGap) * state.tab;
        state.sidebarIndicatorY += (targetY - state.sidebarIndicatorY) * (1 - std::exp(-dt * 14));
        for (int layer = 3; layer >= 1; --layer)
            d->AddRectFilled(railP + ImVec2(-layer, state.sidebarIndicatorY - railP.y),
                             railP + ImVec2(S(2) + layer, state.sidebarIndicatorY - railP.y + btnH),
                             Color(IM_COL32(181, 18, 39, 14 * layer)), S(1));
        d->AddRectFilled(railP + ImVec2(0, state.sidebarIndicatorY - railP.y),
                         railP + ImVec2(S(2), state.sidebarIndicatorY - railP.y + btnH),
                         Color(Pal::Crimson), S(1));

        float sPulse = (float)(0.6 + 0.4 * std::sin(ImGui::GetTime() * 3.0));
        ImVec2 sPos(railP.x + railW * 0.5f, railP.y + railSz.y - S(20));
        d->AddCircleFilled(sPos, S(3 + sPulse * 2), Color(IM_COL32(181, 18, 39, (int)(80 + 60 * sPulse))), 16);
        d->AddCircleFilled(sPos, S(3), Color(Pal::Crimson), 16);
        Center(d, ImVec2(railP.x, railP.y + railSz.y - S(10)), ImVec2(railW, S(10)), 8, "ONLINE", Pal::Crimson);

        // --- TOP BAR ---
        float topY = p.y + S(12);
        float topH = S(44);
        float headX = p.x + railW + S(24);
        ImVec2 brandP(headX, topY);
        ImFont* f = body ? body : ImGui::GetFont();
        float brandSize = S(22);
        ImVec2 ks = f->CalcTextSizeA(brandSize, FLT_MAX, 0, "Kova");
        for (int g = 2; g >= 1; --g)
            d->AddText(f, brandSize, brandP + ImVec2(-g, -g), IM_COL32(181, 18, 39, 18 * g), "Kova");
        d->AddText(f, brandSize, brandP, Color(Pal::Crimson), "Kova");
        d->AddText(f, brandSize, brandP + ImVec2(ks.x + S(2), 0), Color(Pal::TextPrimary), "Hax");
        ImVec2 hs = f->CalcTextSizeA(brandSize, FLT_MAX, 0, "Hax");
        float pillX = brandP.x + ks.x + hs.x + S(10);
        d->AddRectFilled(ImVec2(pillX, topY + S(6)), ImVec2(pillX + S(42), topY + S(22)),
                         Color(IM_COL32(181, 18, 39, 50)), S(8));
        d->AddRect(ImVec2(pillX, topY + S(6)), ImVec2(pillX + S(42), topY + S(22)),
                   Color(Pal::Crimson), S(8), 0, S(1));
        Center(d, ImVec2(pillX, topY + S(6)), ImVec2(S(42), S(16)), 10, "v1.0", Pal::Crimson);

        const char* titles[] = {"OVERVIEW", "VISUALS", "MEMORY DIAGNOSTICS", "CONFIGURATION", "SETTINGS"};
        const char* subs[]   = {"Dashboard", "ESP & Aimbot", "Live metrics", "Profiles & key", "Catalog"};
        float titleX = headX + S(220);
        Text(d, ImVec2(titleX, topY + S(2)), 15, titles[state.tab], Pal::TextPrimary);
        Text(d, ImVec2(titleX, topY + S(22)), 10, subs[state.tab], Pal::TextMuted);

        float closeX = p.x + state.size.x - S(32);
        if (Press("##close", ImVec2(closeX, topY + S(8)), V(24, 24))) state.visible = false;
        if (ImGui::IsItemHovered())
            d->AddRectFilled(ImVec2(closeX, topY + S(8)), ImVec2(closeX + S(24), topY + S(32)),
                             Color(Pal::CrimsonDim), S(4));
        d->AddLine(ImVec2(closeX + S(8), topY + S(14)), ImVec2(closeX + S(16), topY + S(26)), Color(Pal::Crimson), S(1.5f));
        d->AddLine(ImVec2(closeX + S(16), topY + S(14)), ImVec2(closeX + S(8), topY + S(26)), Color(Pal::Crimson), S(1.5f));

        char fps[16]; std::snprintf(fps, sizeof(fps), "%d FPS", state.fps);
        ImVec2 fsz = f->CalcTextSizeA(S(11), FLT_MAX, 0, fps);
        Text(d, ImVec2(closeX - fsz.x - S(10), topY + S(16)), 11, fps,
             state.fps >= 50 ? Pal::Crimson : Pal::BrightCrimson);

        d->AddLine(ImVec2(p.x + railW + S(16), topY + topH),
                   ImVec2(p.x + state.size.x - S(14), topY + topH), Color(Pal::LineSep), S(1));

        // --- CONTENT ---
        float contentX = p.x + railW + S(18);
        float contentY = p.y + topH + S(22);
        float contentW = state.size.x - railW - S(32);
        float contentH = state.size.y - topH - S(50);

        const double elapsed = ImGui::GetTime() - state.transitionStart;
        state.slide = elapsed < 0.6 ? 180.f * std::exp(-7.f * (float)elapsed) : 0;

        ImGui::SetCursorScreenPos(ImVec2(contentX, contentY));
        ImGui::BeginChild("##content", ImVec2(contentW, contentH), false, flags);
        ImGui::SetCursorScreenPos(ImGui::GetWindowPos() + ImVec2(0, state.slide));
        ImGui::PushID(state.tab);
        switch (state.tab) {
            case 0: TabOverview(model, contentW, contentH); break;
            case 1: TabVisuals(model, contentW, contentH); break;
            case 2: TabMemory(contentW, contentH); break;
            case 3: TabConfig(model, contentW, contentH); break;
            case 4: TabSettings(model, contentW, contentH); break;
        }
        ImGui::PopID();
        ImGui::EndChild();

        // --- FOOTER ---
        float footY = p.y + state.size.y - S(22);
        d->AddLine(ImVec2(p.x + S(14), footY), ImVec2(p.x + state.size.x - S(14), footY),
                   Color(Pal::LineSep), S(1));
        Text(d, ImVec2(p.x + railW + S(16), footY + S(5)), 10,
             "KovaHax v1.0  \xc2\xb7  Call of Duty Mobile", Pal::TextMuted);
        if (state.noticeUntil > ImGui::GetTime()) {
            ImFont* nf = body ? body : ImGui::GetFont();
            ImVec2 ns = nf->CalcTextSizeA(S(10), FLT_MAX, 0, state.notice);
            Text(d, ImVec2(p.x + state.size.x - ns.x - S(16), footY + S(5)), 10, state.notice, Pal::Crimson);
        }

        ImGui::End();
    }

    if (body) ImGui::PopFont();
    ImGui::GetStyle() = savedStyle;
    c::reference_widgets = savedWidgets;
    c::scrollbar::left_side = savedScrollSide;
}

} // namespace VideoReference
