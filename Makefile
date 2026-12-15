TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard MobilePhone cameracaptured
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Orbit17 Orbit17Camera
Orbit17_FILES = Tweak.m
Orbit17_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
Orbit17_FRAMEWORKS = UIKit Foundation AudioToolbox

Orbit17Camera_FILES = Camera.m
Orbit17Camera_CFLAGS = -fobjc-arc
Orbit17Camera_FRAMEWORKS = Foundation AudioToolbox

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += orbit17prefs orbit17helper
include $(THEOS_MAKE_PATH)/aggregate.mk
