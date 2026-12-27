#include "ESP.h"
#include "Unity.h"
#include "Offsets.h"
#include "../ImGui/imgui.h"
#include "../Hacks/Hacks.h"
#include <cmath>
#include <cstdio>
#include <algorithm>

namespace ESP {

static const char* s_skipReason = "idle";
static float s_maxDist = 150.f;

float MaxDistance() { return s_maxDist; }
void SetMaxDistance(float meters) { s_maxDist = std::max(10.f, std::min(500.f, meters)); }

static inline float Dist2(float ax, float ay, float az, float bx, float by, float bz) {
    float dx = ax - bx, dy = ay - by, dz = az - bz;
    return dx*dx + dy*dy + dz*dz;
}

void Draw(ImDrawList* dl, float screenWpx, float screenHpx) {
    if (!dl) { s_skipReason = "no drawlist"; return; }
    if (screenWpx <= 0.f || screenHpx <= 0.f) { s_skipReason = "invalid viewport"; return; }
    if (!Hacks::state.esp) { s_skipReason = "master toggle off"; return; }
    if (!Unity::Ready()) { s_skipReason = "unity not ready"; return; }
    if (!Offsets::EspReady()) { s_skipReason = "offsets unresolved"; return; }

    void* local = Unity::LocalPlayer();
    if (!local) { s_skipReason = "local player null"; return; }
    int localTeam = Unity::PlayerTeam(local);
    Unity::Vector3 localPos = Unity::PlayerPosition(local);

    void* list[64] = {};
    int n = Unity::EnumerateOtherPlayers(list, 64);
    if (n <= 0) { s_skipReason = "no players"; return; }

    const float maxDist = s_maxDist;
    const float maxDist2 = maxDist * maxDist;
    int drawn = 0;

    for (int i = 0; i < n; ++i) {
        void* p = list[i];
        if (!p) continue;
        if (Unity::PlayerIsLocal(p)) continue;
        if (Unity::PlayerIsDead(p))  continue;
        int team = Unity::PlayerTeam(p);
        if (team == localTeam) continue;  // friendly

        Unity::Vector3 pw = Unity::PlayerPosition(p);
        float d2 = Dist2(localPos.x, localPos.y, localPos.z, pw.x, pw.y, pw.z);
        if (d2 > maxDist2) continue;

        Unity::Vector3 feet = Unity::WorldToScreen(pw);
        if (feet.z <= 0 || !std::isfinite(feet.x) || !std::isfinite(feet.y)) continue;  // behind camera

        Unity::Vector3 head = Unity::WorldToScreen({pw.x, pw.y + 1.8f, pw.z});
        if (head.z <= 0 || !std::isfinite(head.x) || !std::isfinite(head.y)) continue;

        const float boxH = fabsf(head.y - feet.y);
        if (boxH < 2.0f) continue;
        const float boxW = boxH * 0.35f;
        const float cx = (head.x + feet.x) * 0.5f;
        const float cy = head.y;

        ImU32 col = IM_COL32(230, 30, 30, 220);

        if (Hacks::state.espBox) {
            dl->AddRect(ImVec2(cx - boxW * 0.5f, cy),
                        ImVec2(cx + boxW * 0.5f, cy + boxH),
                        col, 0, 0, 2.0f);
        }

        if (Hacks::state.espHealth) {
            float hp = std::max(0.f, std::min(1.f, Unity::PlayerHealth(p) / 100.f));
            dl->AddRectFilled(ImVec2(cx - boxW * 0.5f - 6, cy),
                              ImVec2(cx - boxW * 0.5f - 2, cy + boxH),
                              IM_COL32(0, 0, 0, 180));
            dl->AddRectFilled(ImVec2(cx - boxW * 0.5f - 6, cy + boxH * (1.f - hp)),
                              ImVec2(cx - boxW * 0.5f - 2, cy + boxH),
                              IM_COL32((int)(230 * (1.f - hp)), (int)(220 * hp), 20, 220));
        }

        if (Hacks::state.espDistance) {
            char buf[32]; std::snprintf(buf, sizeof(buf), "%.0fm", std::sqrt(d2));
            ImVec2 ts = ImGui::CalcTextSize(buf);
            dl->AddText(ImVec2(cx - ts.x * 0.5f, cy + boxH + 2), col, buf);
        }

        if (Hacks::state.espLine) {
            dl->AddLine(ImVec2(screenWpx * 0.5f, screenHpx * 0.9f),
                        ImVec2(cx, cy + boxH * 0.5f), col, 1.5f);
        }

        drawn++;
    }

    s_skipReason = drawn > 0 ? "ok" : "no visible enemies";
}

const char* LastSkipReason() { return s_skipReason; }

} // namespace ESP
