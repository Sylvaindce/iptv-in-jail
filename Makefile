# iPad iOS 12 : tous les iPad compatibles sont en arm64.
TARGET := iphone:clang:latest:12.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = iptv-in-jail
iptv-in-jail_FILES = src/main.m src/Favorites.m src/HomeVC.m src/ChannelsVC.m src/DetailVC.m src/SourcesVC.m src/Library.m src/History.m src/Player.m src/UI.m src/M3U.m
iptv-in-jail_FRAMEWORKS = UIKit AVKit AVFoundation CoreMedia ImageIO
iptv-in-jail_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/application.mk

# Écran de lancement : sans lui, iOS affiche l'app en mode compatibilité (bandes noires). Requiert ibtool (macOS).
internal-stage::
	mkdir -p $(THEOS_STAGING_DIR)/Applications/iptv-in-jail.app
	xcrun ibtool --compile $(THEOS_STAGING_DIR)/Applications/iptv-in-jail.app/LaunchScreen.storyboardc LaunchScreen.storyboard --minimum-deployment-target 12.0 --target-device ipad --errors --warnings
