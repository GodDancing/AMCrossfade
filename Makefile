TARGET := iphone:clang:16.5:14.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= roothide
export THEOS_PACKAGE_SCHEME

THEOS ?= $(abspath $(CURDIR)/../TransLyric/tools/theos)
PREFERENCES_FRAMEWORK_DIR ?= $(abspath $(CURDIR)/../TransLyric/tools/frameworks)
export THEOS
export PREFERENCES_FRAMEWORK_DIR

INSTALL_TARGET_PROCESSES = Music

TARGET_CODESIGN = ldid
TARGET_CODESIGN_FLAGS = -S

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AMCrossfade

AMCrossfade_FILES = Tweak.xm Shared/AMCFConstants.m Shared/AMCFCrossfadeEngine.m
AMCrossfade_CFLAGS = -fobjc-arc -Wall -Wno-unused-function -I$(CURDIR)/Shared
AMCrossfade_FRAMEWORKS = Foundation UIKit QuartzCore CoreMedia AVFoundation MediaPlayer AudioToolbox
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
AMCrossfade_CFLAGS += -DAMCF_USE_ROOTHIDE=1
AMCrossfade_LDFLAGS = -lroothide
else
AMCrossfade_CFLAGS += -DAMCF_USE_ROOTHIDE=0 -DAMCF_ROOTLESS=1
endif

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AMCrossfadePref
include $(THEOS_MAKE_PATH)/aggregate.mk
