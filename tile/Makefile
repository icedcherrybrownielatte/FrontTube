export ARCHS = armv7
export TARGET = iphone:clang:10.3:8.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = FrontTubeTile
FrontTubeTile_FILES = Tile.m
FrontTubeTile_FRAMEWORKS = Foundation UIKit QuartzCore
FrontTubeTile_LIBRARIES = substrate
FrontTubeTile_CFLAGS = -fno-objc-arc
FrontTubeTile_LDFLAGS = -undefined dynamic_lookup
include $(THEOS_MAKE_PATH)/tweak.mk
