TARGET = iphone:clang:latest:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = AdSkipperTester

AdSkipperTester_FILES = main.m \
                        ASAppDelegate.m \
                        ASSplashViewController.m \
                        ASHomeViewController.m
AdSkipperTester_FRAMEWORKS = UIKit Foundation CoreMotion QuartzCore
AdSkipperTester_CFLAGS = -fobjc-arc -Wall -Wno-error
AdSkipperTester_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "killall -9 AdSkipperTester || true"
