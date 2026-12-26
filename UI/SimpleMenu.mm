#include "SimpleMenu.h"
#include "../ImGui/imgui.h"
#include "../Hacks/Hacks.h"
#include "../Game/Unity.h"
#include "../Game/Offsets.h"
#include "../Game/ESP.h"
#include "../Game/Aimbot.h"

// Globals from Tweak.xm
extern "C" {
    extern bool gKovaAnogsMapped;
    extern int  gKovaPatchesApplied;
}

namespace SimpleMenu {

static bool  s_open = true;
static int   s_tab = 0;

void Draw() {
    if (!s_open) return;

    ImGuiIO& io = ImGui::GetIO();
    ImVec2 ds = io.DisplaySize;

    // Center a ~500x360 pt window; use point coords (DisplaySize is already scaled).
    float W = 600.f, H = 420.f;
    ImGui::SetNextWindowSize(ImVec2(W, H), ImGuiCond_Once);
    ImGui::SetNextWindowPos(ImVec2((ds.x - W) * 0.5f, (ds.y - H) * 0.5f), ImGuiCond_Once);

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
    if (ImGui::Begin("KovaHax", &s_open, flags)) {

        const char* tabs[] = { "ESP", "AIM", "MISC", "BYPASS" };
        for (int i = 0; i < 4; ++i) {
            if (i > 0) ImGui::SameLine();
            bool active = (s_tab == i);
            if (active) ImGui::PushStyleColor(ImGuiCol_Button, ImVec4(0.71f, 0.07f, 0.15f, 1.0f));
            if (ImGui::Button(tabs[i], ImVec2(100, 32))) s_tab = i;
            if (active) ImGui::PopStyleColor();
        }
        ImGui::Separator();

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
                static float maxDist = 150.f;
                ImGui::SliderFloat("##maxDist", &maxDist, 10.f, 500.f, "%.0f m");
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
            case 2: { // MISC
                ImGui::Checkbox("WallHack",            &Hacks::state.wallhack);
                ImGui::Checkbox("No recoil",           &Hacks::state.recoil);
                ImGui::Checkbox("No spread",           &Hacks::state.spread);
                ImGui::Checkbox("Fast reload",         &Hacks::state.reload);
                ImGui::Checkbox("No flash",            &Hacks::state.noFlash);
                ImGui::Checkbox("Fast switch",         &Hacks::state.fastSwitch);
                ImGui::Checkbox("Speedhack",           &Hacks::state.speedhack);
                ImGui::Checkbox("Unli slide",          &Hacks::state.unliSlide);
                break;
            }
            case 3: { // BYPASS + game-bridge status
                ImGui::TextUnformatted("Anti-cheat bypass");
                ImGui::Separator();

                bool mapped = gKovaAnogsMapped;
                ImGui::TextColored(mapped ? ImVec4(0.2f, 0.9f, 0.3f, 1.f) : ImVec4(0.9f, 0.3f, 0.3f, 1.f),
                                   "anogs mapped : %s", mapped ? "YES" : "NO");
                ImGui::Text("patches applied: %d / 14", gKovaPatchesApplied);
#ifdef KOVA_SAFE_MODE
                ImGui::Text("SAFE_MODE      : %s", (KOVA_SAFE_MODE ? "ON (no writes)" : "OFF (live)"));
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
                ImGui::TextDisabled("Fill them via Il2CppDumper → Offsets.md step-by-step.");
                break;
            }
        }

        ImGui::Spacing();
        ImGui::Separator();
        ImGui::TextDisabled("Phase 1 build — simple menu. VideoReferenceUI disabled.");
    }
    ImGui::End();

    ImGui::PopStyleColor(10);
}

} // namespace SimpleMenu
