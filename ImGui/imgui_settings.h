#pragma once
// Minimal iOS stub for the Android imgui_settings.h symbols that VideoReferenceUI.h needs.
#include "imgui.h"
namespace c {
    inline bool reference_widgets = false;
    namespace scrollbar { inline bool left_side = false; }
}
