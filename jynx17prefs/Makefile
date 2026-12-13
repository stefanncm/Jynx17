TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = Jynx17Prefs
Jynx17Prefs_FILES = J17RootListController.m
Jynx17Prefs_INSTALL_PATH = /Library/PreferenceBundles
Jynx17Prefs_FRAMEWORKS = UIKit UniformTypeIdentifiers
Jynx17Prefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
