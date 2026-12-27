include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = JBTweakTemplatePreferences
JBTweakTemplatePreferences_FILES = JBTweakTemplatePreferenceController.m
JBTweakTemplatePreferences_INSTALL_PATH = $(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceBundles
JBTweakTemplatePreferences_FRAMEWORKS = UIKit
JBTweakTemplatePreferences_PRIVATE_FRAMEWORKS = Preferences
JBTweakTemplatePreferences_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp entry.plist $(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/PreferenceLoader/Preferences/JBTweakTemplate.plist$(ECHO_END)
