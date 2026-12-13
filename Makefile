TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard MobilePhone cameracaptured
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Jynx17 Jynx17Camera
Jynx17_FILES = Tweak.m
Jynx17_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
Jynx17_FRAMEWORKS = UIKit Foundation AudioToolbox

Jynx17Camera_FILES = Camera.m
Jynx17Camera_CFLAGS = -fobjc-arc
Jynx17Camera_FRAMEWORKS = Foundation AudioToolbox

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += jynx17prefs jynx17helper
include $(THEOS_MAKE_PATH)/aggregate.mk
