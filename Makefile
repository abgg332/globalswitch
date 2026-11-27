# ===== 全局开关（写轮眼 UISwitch 主题）Theos 工程 =====
TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GlobalSwitch
GlobalSwitch_FILES = Tweak.xm
GlobalSwitch_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations
GlobalSwitch_FRAMEWORKS = UIKit Foundation QuartzCore
GlobalSwitch_LDFLAGS = -F$(THEOS_VENDOR_LIBRARY_PATH) -framework CydiaSubstrate

include $(THEOS_MAKE_PATH)/tweak.mk

# 注入过滤器（com.apple.UIKit，所有 UIKit 进程）
after-stage::
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/"
	@cp GlobalSwitch.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/GlobalSwitch.plist"
	# 设置页入口（静态 PreferenceLoader plist，免编译 bundle）
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/"
	@cp GlobalSwitchEntry.plist "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/GlobalSwitchEntry.plist"
