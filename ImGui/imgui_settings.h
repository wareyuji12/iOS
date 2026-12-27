#pragma once
// Minimal iOS stub for the Android imgui_settings.h symbols that VideoReferenceUI.h needs.
#include "imgui.h"
namespace c {
#if defined(__cplusplus) && __cplusplus >= 201703L
    inline bool reference_widgets = false;
    namespace scrollbar { inline bool left_side = false; }
#else
    static bool reference_widgets = false;
    namespace scrollbar { static bool left_side = false; }
#endif
}
