TARGET := iphone:clang:latest:14.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = codm

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KovaHax
KovaHax_INSTALL_PATH = /
# Cloak as APMDeviceInfoSupport_dylib (CODM loads this framework natively, no
# LC_LOAD_DYLIB patching needed). Rename the built binary to match on install.
KovaHax_LDFLAGS = -Wl,-install_name,@rpath/APMDeviceInfoSupport_dylib.framework/APMDeviceInfoSupport_dylib

KovaHax_FILES = Tweak.xm \
	ScanNeutralizer.mm \
	KovaCrashLog.mm \
	KovaMachHandler.mm \
	KittyMemory/KittyMemory.mm \
	KittyMemory/MemoryPatch.mm \
	KittyMemory/KittyUtils.mm \
	Hacks/Hacks.mm \
	Game/Unity.mm \
	Game/Offsets.mm \
	Game/KovaGameMemory.mm \
	Game/ESP.mm \
	Game/Aimbot.mm \
	UI/KovaOverlay.mm \
	UI/KovaMenu.mm \
	UI/KovaESPView.mm \
	UI/KovaSecureContainer.mm \
	Hook/hook.c \
	Hook/fishhook.c \
	Hook/mach_excServer.c

KovaHax_CFLAGS  = -fobjc-arc -fno-modules -Wno-deprecated-declarations \
                  -Wno-unused-const-variable -Wno-unused-variable -Wno-unused-function \
                  -I. -IUI -IGame -IHook -DKOVA_SAFE_MODE=0
KovaHax_CCFLAGS = -std=c++17 -fobjc-arc -fno-modules -Wno-deprecated-declarations \
                  -Wno-unused-const-variable -Wno-unused-variable -Wno-unused-function \
                  -I. -IUI -IGame -IHook -DKOVA_SAFE_MODE=0
KovaHax_OBJCFLAGS  = $(KovaHax_CFLAGS)
KovaHax_OBJCCFLAGS = $(KovaHax_CCFLAGS)
KovaHax_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics CoreText

include $(THEOS_MAKE_PATH)/tweak.mk
