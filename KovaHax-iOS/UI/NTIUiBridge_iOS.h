#pragma once
// iOS-specific bridge. Reuses the existing VideoReferenceUI model.
// On iOS, the "game config" is empty — the menu drives its own state.
// Game-side hooks (ESP draw, aimbot) are added later; this bridge just
// renders the UI and keeps the bypass active.

#include "VideoReferenceUI.h"

namespace NTIUiBridge {
    inline VideoReference::Model model;
    inline bool connected = false;

    // Standalone config state (no CODM Config struct on iOS yet)
    inline bool controls[VideoReference::ControlCount] = {};
    inline int strength = 0, trigger = 0, target = 0, position = 0;
    inline float fov = 150.f;

    inline void Changed(VideoReference::Control c) { (void)c; }
    inline void Adjusted(const char* id) { (void)id; }
    inline void ConfigAction(int action) {
        VideoReference::Notice(action == 0 ? "Saved" :
                               action == 1 ? "Saved as new" :
                               action == 2 ? "Deleted" :
                               action == 3 ? "Refreshed" : "Loaded");
    }
    inline void Catalog(int, const char*, int, float) {}

    inline void Connect() {
        for (int i = 0; i < VideoReference::ControlCount; ++i)
            model.controls[i].value = &controls[i];
        model.strength = strength; model.trigger = trigger;
        model.target = target; model.position = position; model.fov = fov;
        model.changed = Changed; model.adjusted = Adjusted;
        model.configAction = ConfigAction; model.catalog = Catalog;
        model.profileCount = 1;
        model.playTime = "00:00"; model.remaining = "Active"; model.key = "DEMO-KEY";
        connected = true;
    }

    inline void InitFonts(ImGuiIO& io) {
        ImFontConfig cfg; cfg.FontDataOwnedByAtlas = true; cfg.OversampleH = 2; cfg.OversampleV = 2;
        VideoReference::body = io.Fonts->AddFontDefault(&cfg);
        io.Fonts->Build();
    }

    inline void Render() {
        if (!connected) Connect();
        VideoReference::Render(model);
    }
}
