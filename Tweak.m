//
//  DouyinBottomHeight
//  抖音底部自定义 TabBar：保留图标文字高度，只把底部黑色安全区压到 10pt。
//
//  目标形态：TrollFools 注入用的独立 dylib。
//  - 不依赖 CydiaSubstrate / Substitute / PreferenceLoader
//  - 不写 /var/jb，不注入 SpringBoard，不需要越狱
//  - 只用 Objective-C runtime 做方法替换
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// 单位是 pt（point），不是 px。
// 保留底栏本身的 49pt 内容高度（图标/文字），只把下面那条黑的安全区
// 从系统默认的 34pt 压到 10pt。整条底栏总高度 = 49 + 10 = 59pt。
static CGFloat const kDYBHBottomSafeArea = 10.0;
static CGFloat const kDYBHTabContentHeight = 49.0;
static CGFloat const kDYBHTotalBarHeight = 59.0;  // kDYBHTabContentHeight + kDYBHBottomSafeArea

static char kDYBHAdjustingKey;

static IMP kDYBHOrigTabBarLayout = NULL;
static IMP kDYBHOrigTabBarSetFrame = NULL;
static IMP kDYBHOrigABTestSetData = NULL;

static void DYBHSwizzle(Class cls, SEL sel, IMP replacement, IMP *originalOut) {
    if (!cls || !sel || !replacement) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    IMP original = method_getImplementation(m);
    if (originalOut) *originalOut = original;
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
}

static BOOL DYBHIsAdjusting(id obj) {
    NSNumber *v = objc_getAssociatedObject(obj, &kDYBHAdjustingKey);
    return v.boolValue;
}

static void DYBHSetAdjusting(id obj, BOOL value) {
    objc_setAssociatedObject(obj, &kDYBHAdjustingKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 抖音 ABTest 里的底栏配置：
//   content_height                  = 底栏内容高度（图标文字所在区域，正常 49pt）
//   custom_safe_area_bottom_offet   = 底部安全区高度（0 表示完全去掉黑条；这里要 10pt）
// 注意字段名 offet 是抖音/上游自己拼错的，照抄。
static NSDictionary *DYBHPatchedABTestData(NSDictionary *data) {
    if (![data isKindOfClass:[NSDictionary class]]) return data;

    NSMutableDictionary *patched = [data mutableCopy];
    id existing = patched[@"hp_tab_bar_custom_height_config"];
    NSMutableDictionary *config = [existing isKindOfClass:[NSDictionary class]]
        ? [existing mutableCopy]
        : [NSMutableDictionary dictionary];

    // 保留客户端已有的 content_height；没有或明显异常时回落到 49pt。
    id contentHeight = config[@"content_height"];
    CGFloat parsedContent = [contentHeight respondsToSelector:@selector(doubleValue)]
        ? [contentHeight doubleValue] : 0.0;
    if (!(parsedContent >= 40.0 && parsedContent <= 70.0)) {
        config[@"content_height"] = @(kDYBHTabContentHeight);
    }

    config[@"enabled"] = @YES;
    config[@"custom_safe_area_bottom_offet"] = @(kDYBHBottomSafeArea);
    config[@"custom_safe_area_bottom_offset_black_set"] = @[];
    config[@"custom_tab_bar_height_black_set"] = @[];
    if (!config[@"overlap_height"]) config[@"overlap_height"] = @14;

    patched[@"hp_tab_bar_custom_height_config"] = config;
    return [patched copy];
}

static void DYBHApplyABTestIfPossible(void) {
    Class managerClass = objc_getClass("AWEABTestManager");
    if (!managerClass) return;

    id manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, @selector(sharedManager));
    if (!manager) return;

    SEL dataSel = @selector(abTestData);
    SEL setSel = @selector(setAbTestData:);
    if (![manager respondsToSelector:dataSel] || ![manager respondsToSelector:setSel]) return;

    id data = ((id (*)(id, SEL))objc_msgSend)(manager, dataSel);
    if (![data isKindOfClass:[NSDictionary class]]) return;

    NSDictionary *patched = DYBHPatchedABTestData(data);
    if ([patched isEqualToDictionary:data]) return;

    ((void (*)(id, SEL, id))objc_msgSend)(manager, setSel, patched);
}

// ---------- 拦截 1：ABTest 数据，把安全区从 34pt 改成 10pt ----------
static void DYBHSetABTestData(id self, SEL _cmd, id data) {
    id patched = DYBHPatchedABTestData(data);
    if (kDYBHOrigABTestSetData) {
        ((void (*)(id, SEL, id))kDYBHOrigABTestSetData)(self, _cmd, patched);
    }
}

// ---------- 拦截 2：视图兜底，裁掉多余的底部黑条，不动图标 ----------
static void DYBHTabBarLayoutSubviews(id self, SEL _cmd) {
    if (kDYBHOrigTabBarLayout) {
        ((void (*)(id, SEL))kDYBHOrigTabBarLayout)(self, _cmd);
    }

    UIView *bar = (UIView *)self;
    if (![bar isKindOfClass:[UIView class]] || DYBHIsAdjusting(bar)) return;

    DYBHSetAdjusting(bar, YES);
    @try {
        CGRect frame = bar.frame;
        // 只把超过 49+6 的那段（系统安全区）裁掉；49pt 图标区原样保留。
        if (bar.superview && frame.size.height > kDYBHTotalBarHeight + 0.5) {
            frame.size.height = kDYBHTotalBarHeight;
            frame.origin.y = CGRectGetHeight(bar.superview.bounds) - kDYBHTotalBarHeight;
            bar.frame = frame;
        }
    } @finally {
        DYBHSetAdjusting(bar, NO);
    }
}

static void DYBHTabBarSetFrame(id self, SEL _cmd, CGRect frame) {
    UIView *bar = (UIView *)self;
    if ([bar isKindOfClass:[UIView class]] &&
        !DYBHIsAdjusting(bar) &&
        bar.superview &&
        frame.size.height > kDYBHTotalBarHeight + 0.5) {
        frame.size.height = kDYBHTotalBarHeight;
        frame.origin.y = CGRectGetHeight(bar.superview.bounds) - kDYBHTotalBarHeight;
    }

    if (kDYBHOrigTabBarSetFrame) {
        ((void (*)(id, SEL, CGRect))kDYBHOrigTabBarSetFrame)(self, _cmd, frame);
    }
}

static void DYBHInitialize(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 抖音主界面自定义底栏（不是系统 UITabBar）。
        Class tabBarClass = objc_getClass("AWENormalModeTabBar");
        if (tabBarClass) {
            DYBHSwizzle(tabBarClass, @selector(layoutSubviews),
                        (IMP)DYBHTabBarLayoutSubviews, &kDYBHOrigTabBarLayout);
            DYBHSwizzle(tabBarClass, @selector(setFrame:),
                        (IMP)DYBHTabBarSetFrame, &kDYBHOrigTabBarSetFrame);
        }

        DYBHSwizzle(objc_getClass("AWEABTestManager"), @selector(setAbTestData:),
                    (IMP)DYBHSetABTestData, &kDYBHOrigABTestSetData);

        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
                        DYBHApplyABTestIfPossible();
                    }];

        DYBHApplyABTestIfPossible();
    });
}

__attribute__((constructor))
static void DYBHConstructor(void) {
    @autoreleasepool {
        DYBHInitialize();
    }
}
