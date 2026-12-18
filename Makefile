# iPad iOS 12 : tous les iPad compatibles sont en arm64.
TARGET := iphone:clang:latest:12.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = IPTVPad
IPTVPad_FILES = main.m ChannelsVC.m SourcesVC.m M3U.m
IPTVPad_FRAMEWORKS = UIKit AVKit AVFoundation
IPTVPad_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/application.mk

# Écran de lancement : sans lui, iOS affiche l'app en mode compatibilité (bandes noires). Requiert ibtool (macOS).
internal-stage::
	mkdir -p $(THEOS_STAGING_DIR)/Applications/IPTVPad.app
	xcrun ibtool --compile $(THEOS_STAGING_DIR)/Applications/IPTVPad.app/LaunchScreen.storyboardc LaunchScreen.storyboard --minimum-deployment-target 12.0 --target-device ipad --errors --warnings
