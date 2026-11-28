TARGET := iphone:clang:16.5:14.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME = roothide

THEOS ?= $(abspath $(CURDIR)/../../TransLyric/tools/theos)
PREFERENCES_FRAMEWORK_DIR ?= $(abspath $(CURDIR)/../../TransLyric/tools/frameworks)

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AMCrossfadePref

AMCrossfadePref_FILES = AMCrossfadeRootController.m ../Shared/AMCFConstants.m ../Shared/AMCFCrossfadeEngine.m
AMCrossfadePref_CFLAGS = -fobjc-arc -Wall -I$(CURDIR)/../Shared
AMCrossfadePref_FRAMEWORKS = UIKit Foundation CoreGraphics CoreMedia
AMCrossfadePref_PRIVATE_FRAMEWORKS = Preferences
AMCrossfadePref_INSTALL_PATH = /Library/PreferenceBundles
AMCrossfadePref_LDFLAGS = -lroothide -F$(PREFERENCES_FRAMEWORK_DIR)

include $(THEOS_MAKE_PATH)/bundle.mk
