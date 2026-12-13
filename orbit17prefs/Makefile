TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = Orbit17Prefs
Orbit17Prefs_FILES = O17RootListController.m
Orbit17Prefs_INSTALL_PATH = /Library/PreferenceBundles
Orbit17Prefs_FRAMEWORKS = UIKit UniformTypeIdentifiers
Orbit17Prefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
