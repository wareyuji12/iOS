#include "SimpleMenu.h"
#include "../ImGui/imgui.h"
#include "../ImGui/imgui_internal.h"
#include "../Hacks/Hacks.h"
#include "../Game/Unity.h"
#include "../Game/Offsets.h"
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"

// Globals from Tweak.xm
extern "C" {
    extern bool gKovaAnogsMapped;
    extern int  gKovaPatchesApplied;
    extern int  gKovaHooksInstalled;
    extern bool gKovaBypassActive;
}

namespace SimpleMenu {

static int s_tab = 0;

void Draw() {
    ImGuiIO& io = ImGui::GetIO();
    ImVec2 ds = io.DisplaySize;
    if (ds.x <= 0.0f || ds.y <= 0.0f) return;

    // DisplaySize and FontSize are in framebuffer pixels; derive logical pt->px scale.
    const float s = ImMax(1.0f, ImGui::GetFontSize() / 14.0f);
    float W = ImMin(480.f * s, ds.x * 0.90f);
    float H = ImMin(330.f * s, ds.y * 0.86f);

    static ImVec2 s_lastDs(0.f, 0.f);
    bool dsChanged = (s_lastDs.x != ds.x || s_lastDs.y != ds.y);
    s_lastDs = ds;
    ImGuiCond cond = dsChanged ? ImGuiCond_Always : ImGuiCond_Once;

    ImGui::SetNextWindowSize(ImVec2(W, H), cond);
    ImGui::SetNextWindowPos(ImVec2((ds.x - W) * 0.5f, (ds.y - H) * 0.5f), cond);

    ImGui::PushStyleColor(ImGuiCol_WindowBg,  ImVec4(0.08f, 0.08f, 0.09f, 0.96f));
    ImGui::PushStyleColor(ImGuiCol_TitleBg,   ImVec4(0.71f, 0.07f, 0.15f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_TitleBgActive, ImVec4(0.71f, 0.07f, 0.15f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_Button,    ImVec4(0.18f, 0.18f, 0.20f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_ButtonHovered, ImVec4(0.71f, 0.07f, 0.15f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_ButtonActive,  ImVec4(0.90f, 0.10f, 0.18f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_FrameBg,   ImVec4(0.12f, 0.12f, 0.13f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_CheckMark, ImVec4(0.90f, 0.10f, 0.18f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_SliderGrab, ImVec4(0.90f, 0.10f, 0.18f, 1.0f));
    ImGui::PushStyleColor(ImGuiCol_SliderGrabActive, ImVec4(1.0f, 0.15f, 0.22f, 1.0f));

    ImGuiWindowFlags flags = ImGuiWindowFlags_NoCollapse | ImGuiWindowFlags_NoSavedSettings;
    if (ImGui::Begin("KovaHax", nullptr, flags)) {

        const char* tabs[] = { "ESP", "AIM", "BYPASS" };
        float availW = ImGui::GetContentRegionAvail().x;
        float gap = ImGui::GetStyle().ItemSpacing.x;
        float btnW = ImMin(120.f * s, ImMax(64.f * s, (availW - gap * 2.f) / 3.f));
        float btnH = 32.f * s;

        for (int i = 0; i < 3; ++i) {
            if (i > 0) ImGui::SameLine();
            bool active = (s_tab == i);
            if (active) ImGui::PushStyleColor(ImGuiCol_Button, ImVec4(0.71f, 0.07f, 0.15f, 1.0f));
            if (ImGui::Button(tabs[i], ImVec2(btnW, btnH))) s_tab = i;
            if (active) ImGui::PopStyleColor();
        }
        ImGui::Separator();

        float footerH = ImGui::GetTextLineHeightWithSpacing() + 12.f * s;
        float bodyH = ImMax(1.0f, ImGui::GetContentRegionAvail().y - footerH);
        if (ImGui::BeginChild("##menu_body", ImVec2(0.0f, bodyH), ImGuiChildFlags_None, ImGuiWindowFlags_NoBackground)) {
            switch (s_tab) {
                case 0: { // ESP
                    ImGui::Checkbox("Enable ESP (master)", &Hacks::state.esp);
                    ImGui::Checkbox("Box",      &Hacks::state.espBox);
                    ImGui::Checkbox("Health",   &Hacks::state.espHealth);
                    ImGui::Checkbox("Name",     &Hacks::state.espName);
                    ImGui::Checkbox("Distance", &Hacks::state.espDistance);
                    ImGui::Checkbox("Skeleton", &Hacks::state.espSkeleton);
                    ImGui::Checkbox("Count",    &Hacks::state.espCount);
                    ImGui::Checkbox("Line",     &Hacks::state.espLine);
                    ImGui::Spacing();
                    ImGui::TextDisabled("Max distance (meters)");
                    float maxDist = ESP::MaxDistance();
                    if (ImGui::SliderFloat("##maxDist", &maxDist, 10.f, 500.f, "%.0f m")) {
                        ESP::SetMaxDistance(maxDist);
                    }
                    break;
                }
                case 1: { // AIM
                    ImGui::Checkbox("Enable Aimbot (master)", &Hacks::state.aimbot);
                    ImGui::Checkbox("Bullet Track",           &Hacks::state.bulletTrack);
                    ImGui::Checkbox("Hide FOV circle",        &Hacks::state.hideFov);
                    ImGui::SliderInt("Strength",   &Hacks::state.aimStrength, 0, 4);
                    ImGui::SliderInt("Trigger",    &Hacks::state.aimTrigger, 0, 2);
                    ImGui::SliderInt("Target bone",&Hacks::state.aimTarget, 0, 2);
                    ImGui::SliderFloat("FOV",      &Hacks::state.aimFov, 10.f, 500.f, "%.0f px");
                    ImGui::SliderFloat("Smooth",   &Hacks::state.aim, 0.f, 100.f, "%.0f %%");
                    break;
                }
                case 2: { // BYPASS + game-bridge status
                    ImGui::TextUnformatted("Anti-cheat bypass");
                    ImGui::Separator();

                    bool mapped = gKovaAnogsMapped;
                    ImGui::TextColored(mapped ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.3f, 0.3f, 1.f),
                                       "anogs mapped : %s", mapped ? "YES" : "NO");
                    ImGui::TextColored(gKovaBypassActive ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.6f, 0.2f, 1.f),
                                       "bypass       : %s", gKovaBypassActive ? "ACTIVE" : "DEGRADED");
                    ImGui::Text("hooks landed : %d / 9", gKovaHooksInstalled);
                    ImGui::Text("total swaps  : %d", gKovaPatchesApplied);
                    ImGui::TextColored(ImVec4(0.4f, 0.8f, 1.f, 1.f), "mode: __DATA direct write (no mprotect)");
#ifdef KOVA_SAFE_MODE
                    ImGui::Text("SAFE_MODE    : %s", (KOVA_SAFE_MODE ? "ON (skipped)" : "OFF (live)"));
#endif

                    ImGui::Spacing();
                    ImGui::TextUnformatted("Game bridge");
                    ImGui::Separator();
                    bool uready = Unity::Ready();
                    ImGui::TextColored(uready ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.3f, 0.3f, 1.f),
                                       "Unity ready    : %s", uready ? "YES" : "NO");
                    bool esp = Offsets::EspReady();
                    bool aim = Offsets::AimReady();
                    ImGui::TextColored(esp ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.6f, 0.2f, 1.f),
                                       "ESP offsets    : %s", esp ? "RESOLVED" : "UNRESOLVED (feature idle)");
                    ImGui::TextColored(aim ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.6f, 0.2f, 1.f),
                                       "Aim offsets    : %s", aim ? "RESOLVED" : "UNRESOLVED (feature idle)");

                    ImGui::TextDisabled("ESP: %s",    ESP::LastSkipReason());
                    ImGui::TextDisabled("Aimbot: %s", Aimbot::LastSkipReason());

                    ImGui::Spacing();
                    ImGui::TextDisabled("Offsets.h ships with zero values.");
                    ImGui::TextDisabled("Fill them via Il2CppDumper -> Offsets.md step-by-step.");
                    break;
                }
            }
        }
        ImGui::EndChild();

        ImGui::Separator();
        ImGui::TextDisabled("Tap KOVA button to hide/show");
    }
    ImGui::End();

    ImGui::PopStyleColor(10);
}

} // namespace SimpleMenu
