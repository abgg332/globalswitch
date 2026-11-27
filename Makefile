# ===== 全局开关按钮 Theos 工程（从本项目验证过的配置精简而来）=====
TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GlobalSwitch
GlobalSwitch_FILES = Tweak.xm
GlobalSwitch_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations
GlobalSwitch_FRAMEWORKS = UIKit Foundation QuartzCore
GlobalSwitch_LDFLAGS = -F$(THEOS_VENDOR_LIBRARY_PATH) -framework CydiaSubstrate

include $(THEOS_MAKE_PATH)/tweak.mk

# 注入过滤器：只注入 SpringBoard（悬浮 UI 所在进程）
after-stage::
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/"
	@cp GlobalSwitch.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/GlobalSwitch.plist"
