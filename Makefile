TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard MobilePhone
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Jynx17
Jynx17_FILES = Tweak.m
Jynx17_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
Jynx17_FRAMEWORKS = UIKit Foundation AudioToolbox

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += jynx17prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
