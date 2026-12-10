export TARGET = iphone:clang:latest:14.0
export ARCHS = arm64 arm64e

export ADDITIONAL_OBJCFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations -Wno-incompatible-function-pointer-types -Wno-error
export ADDITIONAL_CFLAGS = -Wno-deprecated-declarations -Wno-incompatible-function-pointer-types -Wno-error

SUBPROJECTS += Prefs

include $(THEOS)/makefiles/common.mk

# 用 library.mk 而不是 tweak.mk：tweak.mk 会自动链接 libsubstrate.dylib，
# 那样产出物在免越狱环境里会因为找不到 substrate 而启动即崩。
# 本项目 hook 全部走 Objective-C runtime，不需要 substrate。
LIBRARY_NAME = AdSkipper
AdSkipper_FILES = ASHooks.m ASCore.m ASAdSDK.m
AdSkipper_CFLAGS = -fobjc-arc
AdSkipper_FRAMEWORKS = UIKit Foundation CoreMotion QuartzCore CoreGraphics StoreKit
AdSkipper_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
AdSkipper_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/library.mk

after-install::
	install.exec "killall -9 SpringBoard || true"
