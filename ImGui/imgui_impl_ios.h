#pragma once
#import <UIKit/UIKit.h>
#include "imgui.h"

IMGUI_IMPL_API bool ImGui_ImplIOS_Init(UIView* view);
IMGUI_IMPL_API void ImGui_ImplIOS_Shutdown();
IMGUI_IMPL_API void ImGui_ImplIOS_NewFrame();
IMGUI_IMPL_API void ImGui_ImplIOS_ResetTouches();
