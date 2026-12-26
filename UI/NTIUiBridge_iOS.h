#pragma once
#include "VideoReferenceUI.h"
#include "../Hacks/Hacks.h"

namespace NTIUiBridge {
    inline VideoReference::Model model;
    inline bool connected = false;

    // Map ImGui Control enum -> Hacks::State fields
    inline bool* ControlPtr(int c) {
        using namespace VideoReference;
        switch ((Control)c) {
            case Enable:          return &Hacks::state.esp;
            case Line:            return &Hacks::state.espLine;
            case Box:             return &Hacks::state.espBox;
            case Health:          return &Hacks::state.espHealth;
            case Name:            return &Hacks::state.espName;
            case Skeleton:        return &Hacks::state.espSkeleton;
            case Distance:        return &Hacks::state.espDistance;
            case Count:           return &Hacks::state.espCount;
            case Aimbot:          return &Hacks::state.aimbot;
            case BulletTrack:     return &Hacks::state.bulletTrack;
            case HideFov:         return &Hacks::state.hideFov;
            case Wallhack:        return &Hacks::state.wallhack;
            case UnlockBlueprint: return &Hacks::state.unlockBlueprint;
            case FastFirerate:    return &Hacks::state.fastFirerate;
            case NoOverheat:      return &Hacks::state.noOverheat;
            case UnliSlide:       return &Hacks::state.unliSlide;
            case Speed:           return &Hacks::state.speedhack;
            case FastSwitch:      return &Hacks::state.fastSwitch;
            case Plunge:          return &Hacks::state.plunge;
            case NoFlash:         return &Hacks::state.noFlash;
            case Kinetic:         return &Hacks::state.kinetic;
            case NoParachute:     return &Hacks::state.noParachute;
            case Recoil:          return &Hacks::state.recoil;
            case Spread:          return &Hacks::state.spread;
            case Reload:          return &Hacks::state.reload;
            case Shake:           return &Hacks::state.shake;
            case Scope:           return &Hacks::state.switchFast;
            case Switch:          return &Hacks::state.switchFast;
            case Hitbox:          return &Hacks::state.hitbox;
            default:              return nullptr;
        }
    }

    inline void Changed(VideoReference::Control c) { (void)c; Hacks::Tick(); }

    inline void Adjusted(const char* id) {
        if (!std::strcmp(id, "strength")) Hacks::state.aimStrength = model.strength;
        else if (!std::strcmp(id, "trigger")) Hacks::state.aimTrigger = model.trigger;
        else if (!std::strcmp(id, "target")) Hacks::state.aimTarget = model.target;
        else if (!std::strcmp(id, "position")) Hacks::state.aimPosition = model.position;
        else if (!std::strcmp(id, "fov")) Hacks::state.aimFov = model.fov;
        else if (!std::strcmp(id, "AIM")) Hacks::state.aim = model.aim;
        else if (!std::strcmp(id, "JUMP")) Hacks::state.jump = model.jump;
        else if (!std::strcmp(id, "BOARD")) Hacks::state.board = model.board;
        Hacks::Tick();
    }

    inline void ConfigAction(int action) {
        VideoReference::Notice(action == 0 ? "Saved" :
                               action == 1 ? "Saved as new" :
                               action == 2 ? "Deleted" :
                               action == 3 ? "Refreshed" : "Loaded");
    }
    inline void Catalog(int, const char*, int, float) {}

    inline void Connect() {
        for (int i = 0; i < VideoReference::ControlCount; ++i) {
            bool* p = ControlPtr(i);
            model.controls[i].value = p;
        }
        model.changed = Changed; model.adjusted = Adjusted;
        model.configAction = ConfigAction; model.catalog = Catalog;
        model.profileCount = 1;
        model.playTime = "00:00"; model.remaining = "Active"; model.key = "DEMO-KEY";
        connected = true;
    }

    inline void InitFonts(ImGuiIO& io) {
        ImFontConfig cfg;
        cfg.FontDataOwnedByAtlas = true;
        cfg.OversampleH = 2; cfg.OversampleV = 2;
        cfg.SizePixels = 18.0f;
        VideoReference::body = io.Fonts->AddFontDefault(&cfg);
        VideoReference::icons = VideoReference::body;  // use default font for icon fallback
        io.Fonts->Build();
    }

    inline void Render() {
        if (!connected) Connect();
        VideoReference::Render(model);
    }
}
