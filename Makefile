TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = JBTweakTemplate
JBTweakTemplate_FILES = Tweak.xm AdBlockManager.m AdSuppressor.m JBAdLandingGuard.m JBLogger.m JBFeedFilter.m
JBTweakTemplate_CFLAGS = -fobjc-arc
JBTweakTemplate_FRAMEWORKS = WebKit

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Preferences
include $(THEOS_MAKE_PATH)/aggregate.mk
