ARCHS = arm64
TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = DouyinBottomHeight
DouyinBottomHeight_FILES = Tweak.m
DouyinBottomHeight_FRAMEWORKS = Foundation UIKit
DouyinBottomHeight_CFLAGS = -fobjc-arc -Wno-unused-parameter

include $(THEOS_MAKE_PATH)/library.mk
