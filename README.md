# DouyinBottomHeight

把 iOS 抖音底部那条**自绘 TabBar** 的高度压到 **6pt**。

这不是越狱插件，是 **TrollFools 注入用独立 dylib**：

- 不依赖 CydiaSubstrate / Substitute
- 不依赖 PreferenceLoader，没有设置面板
- 不写 `/var/jb`，不注入 SpringBoard
- 只用 Objective-C runtime 做方法替换，TrollStore 环境下可用

## 为什么普通底栏插件没用

抖音主界面不是系统 `UITabBarController`，而是自己的 `AWENormalModeTabBar`。常规“降低home indicator / 底栏”的插件改的是系统视图，对抖音这套自绘底栏无效。

本 dylib 同时走两条路：

1. 给 `AWEABTestManager` 的 `abTestData` 注入 `hp_tab_bar_custom_height_config`，让抖音自己按 6pt 排版。
2. hook `AWENormalModeTabBar` 的 `layoutSubviews` / `setFrame:`，把底栏实测高度压到 6pt 并贴底，防止客户端后续布局改回去。

## 单位

**pt（point）**，不是 px。iOS 所有布局坐标都是 pt。
6pt 在 3x 屏上是 18 个物理像素。

## 使用

1. 用 TrollFools 把 `DouyinBottomHeight.dylib` 注入抖音 IPA。
2. 用 TrollStore 安装注入后的 IPA。
3. 打开抖音即可生效，没有开关。

高度写死在 `Tweak.m` 顶部：

```objc
static CGFloat const kDYBHTargetHeight = 6.0;
```

要改成别的值，改这里重新编译即可。

## 兼容性与限制

- 目标：iOS 15.0+，App Store 版抖音（arm64）。
- 依赖抖音内部类名 `AWENormalModeTabBar` / `AWEABTestManager`。抖音大版本更新后若改名，需要重新适配。
- 底栏被压到 6pt 后，按钮文字会被裁掉，这是“降到 0 再加 6pt”的预期效果。
- 触摸区域也随视图高度变小；如果想保留原来点击热区但只压缩视觉高度，需要另做一版。

## 编译

CI 会用 Theos 编译并上传 dylib。也可本地在 macOS + Theos 环境：

```bash
make clean
make
# 产物：.theos/obj/debug/DouyinBottomHeight.dylib
```

构建脚本会检查产物不含 `libsubstrate` / `libsubstituted` / `/var/jb` 等越狱依赖。
