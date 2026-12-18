//
//  DouyinBottomHeight
//  抖音底部自定义 TabBar 高度调整为 6pt。
//
//  目标形态：TrollFools 注入用的独立 dylib。
//  - 不依赖 CydiaSubstrate / Substitute / PreferenceLoader
//  - 不写 /var/jb，不注入 SpringBoard，不需要越狱
//  - 只用 Objective-C runtime 的 method_exchangeImplementations
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// 单位是 pt（point），不是 px。iOS 布局坐标全部是 pt。
static CGFloat const kDYBHTargetHeight = 6.0;

static void *const kDYBHAdjustingKey = &kDYBHAdjustingKey;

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
    NSNumber *v = objc_getAssociatedObject(obj, kDYBHAdjustingKey);
    return v.boolValue;
}

static void DYBHSetAdjusting(id obj, BOOL value) {
    objc_setAssociatedObject(obj, kDYBHAdjustingKey, @(value), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 抖音的 ABTest 配置里，这个 key 直接控制底栏内容高度。
// 同时打 ABTest + 视图 frame 两条路，避免某一版客户端不吃其中一条。
static NSDictionary *DYBHPatchedABTestData(NSDictionary *data) {
    if (![data isKindOfClass:[NSDictionary class]]) return data;

    NSMutableDictionary * patched = [data mutableCopy];
    id existing = patched[@"hp_tab_bar_custom_height_config"];
    NSMutableDictionary *config = [existing isKindOfClass:[NSDictionary class]]
        ? [existing mutableCopy]
        : [NSMutableDictionary dictionary];

    config[@"enabled"] = @YES;
    config[@"content_height"] = @(kDYBHTargetHeight);
    // 抖音这个字段名原样就是 offet（拼错），跟随上游实现。
    config[@"custom_safe_area_bottom_offet"] = @0;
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

// ---------- 拦截 1：ABTest 数据源，让抖音自己按 6pt 排版 ----------
static void DYBHSetABTestData(id self, SEL _cmd, id data) {
    id patched = DYBHPatchedABTestData(data);
    if (kDYBHOrigABTestSetData) {
        ((void (*)(id, SEL, id))kDYBHOrigABTestSetData)(self, _cmd, patched);
    }
}

// ---------- 拦截 2：底栏 layoutSubviews，按 6pt 定高并贴底 ----------
static void DYBHTabBarLayoutSubviews(id self, SEL _cmd) {
    if (kDYBHOrigTabBarLayout) {
        ((void (*)(id, SEL))kDYBHOrigTabBarLayout)(self, _cmd);
    }

    UIView *bar = (UIView *)self;
    if (![bar isKindOfClass:[UIView class]] || DYBHIsAdjusting(bar)) return;

    DYBHSetAdjusting(bar, YES);
    @try {
        // 抖音自己有 desiredHeight 属性时优先走它，比直接改 frame 稳。
        SEL desiredSel = @selector(setDesiredHeight:);
        if ([bar respondsToSelector:desiredSel]) {
            ((void (*)(id, SEL, CGFloat))objc_msgSend)(bar, desiredSel, kDYBHTargetHeight);
        }

        CGRect frame = bar.frame;
        if (fabs(frame.size.height - kDYBHTargetHeight) > 0.5) {
            frame.size.height = kDYBHTargetHeight;
            UIView *superview = bar.superview;
            if (superview) {
                frame.origin.y = CGRectGetHeight(superview.bounds) - kDYBHTargetHeight;
            }
            bar.frame = frame;
        }

        // 只留 6pt 高，超出的按钮/文字裁掉，视觉上就是一条细边。
        bar.clipsToBounds = YES;
    } @finally {
        DYBHSetAdjusting(bar, NO);
    }
}

// ---------- 拦截 3：底栏 setFrame:，防止客户端后续布局把高度改回去 ----------
static void DYBHTabBarSetFrame(id self, SEL _cmd, CGRect frame) {
    UIView *bar = (UIView *)self;
    if ([bar isKindOfClass:[UIView class]] &&
        !DYBHIsAdjusting(bar) &&
        bar.superview &&
        frame.size.height > kDYBHTargetHeight + 0.5) {
        frame.size.height = kDYBHTargetHeight;
        frame.origin.y = CGRectGetHeight(bar.superview.bounds) - kDYBHTargetHeight;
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
