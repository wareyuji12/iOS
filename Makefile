TARGET := iphone:clang:latest:14.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = codm

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KovaHax
KovaHax_INSTALL_PATH = /
KovaHax_LDFLAGS = -Wl,-install_name,@executable_path/KovaHax.dylib

KovaHax_FILES = Tweak.xm \
	KovaCrashLog.mm \
	KittyMemory/KittyMemory.mm \
	KittyMemory/MemoryPatch.mm \
	KittyMemory/KittyUtils.mm \
	Hacks/Hacks.mm \
	Game/Unity.mm \
	Game/ESP.mm \
	Game/Aimbot.mm \
	UI/KovaOverlay.mm \
	UI/KovaFonts.mm \
	UI/SimpleMenu.mm \
	ImGui/imgui.cpp \
	ImGui/imgui_draw.cpp \
	ImGui/imgui_tables.cpp \
	ImGui/imgui_widgets.cpp \
	ImGui/imgui_impl_metal.mm \
	ImGui/imgui_impl_ios.mm

KovaHax_CFLAGS = -fobjc-arc -fno-modules -Wno-deprecated-declarations -Wno-unused-const-variable -Wno-unused-variable -Wno-unused-function -I. -IImGui -IUI -IGame -DIMGUI_DEFINE_MATH_OPERATORS -DKOVA_SAFE_MODE=0
KovaHax_CCFLAGS = -std=c++17 -fobjc-arc -fno-modules -Wno-deprecated-declarations -Wno-unused-const-variable -Wno-unused-variable -Wno-unused-function -I. -IImGui -IUI -IGame -DIMGUI_DEFINE_MATH_OPERATORS -DKOVA_SAFE_MODE=0
KovaHax_OBJCFLAGS = $(KovaHax_CFLAGS)
KovaHax_OBJCCFLAGS = $(KovaHax_CCFLAGS)
KovaHax_FRAMEWORKS = UIKit Foundation QuartzCore Metal MetalKit CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
