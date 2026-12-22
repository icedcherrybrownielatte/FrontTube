export ARCHS = armv7
export TARGET = iphone:clang:10.3:8.0
include $(THEOS)/makefiles/common.mk
TOOL_NAME = fronttube-update
fronttube-update_FILES = main.m Signed.m
fronttube-update_FRAMEWORKS = Foundation Security
fronttube-update_CFLAGS = -fobjc-arc
fronttube-update_LDFLAGS = -undefined dynamic_lookup
include $(THEOS_MAKE_PATH)/tool.mk
