# ===== 开关美化（双层素材动态 UISwitch 主题）Theos 工程 =====
TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GSBeautify
GSBeautify_FILES = Tweak.xm
GSBeautify_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations
GSBeautify_FRAMEWORKS = UIKit Foundation QuartzCore ImageIO
GSBeautify_LDFLAGS = -F$(THEOS_VENDOR_LIBRARY_PATH) -framework CydiaSubstrate

# 设置页 bundle：bundle.mk 通过 BUNDLE_NAME 注册实例
BUNDLE_NAME = GSBeautifyPrefs
GSBeautifyPrefs_FILES = GSBeautifyPrefs/GSBeautifyRootListController.mm
GSBeautifyPrefs_INSTALL_PATH = /Library/PreferenceBundles
GSBeautifyPrefs_FRAMEWORKS = UIKit Foundation Preferences
GSBeautifyPrefs_CFLAGS = -fobjc-arc -Wno-error=deprecated-declarations
GSBeautifyPrefs_INFOPLIST_FILE = GSBeautifyPrefs/Info.plist

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

after-stage::
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/"
	@cp GSBeautify.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/GSBeautify.plist"
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/"
	@cp GSBeautifyEntry.plist "$(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/GSBeautifyPrefs.plist"
	# 设置页 bundle 资源（theos 不会自动拷 Info.plist / Root.plist）
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/GSBeautifyPrefs.bundle/"
	@cp GSBeautifyPrefs/Info.plist "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/GSBeautifyPrefs.bundle/Info.plist"
	@cp GSBeautifyPrefs/Root.plist "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/GSBeautifyPrefs.bundle/Root.plist"
	@cp GSBeautifyPrefs/icon@2x.png "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/GSBeautifyPrefs.bundle/icon@2x.png"
