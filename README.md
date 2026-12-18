# DouyinBottomHeight

把 iOS 抖音底部那条**自绘 TabBar 下面的黑色安全区**压到 **10pt**，同时保留底栏图标和文字。

这不是越狱插件，是 **TrollFools 注入用独立 dylib**：

- 不依赖 CydiaSubstrate / Substitute
- 不依赖 PreferenceLoader，没有设置面板
- 不写 `/var/jb`，不注入 SpringBoard
- 只用 Objective-C runtime 做方法替换

## 效果

- 底栏图标 / 文字保持正常 49pt 高度，不被裁掉
- 底栏下方原本 34pt 的黑色安全区变成 10pt
- 整条底栏总高度 = 49pt + 10pt = **59pt**

第一版曾把整条 TabBar 压到 6pt，导致图标文字全部被裁掉；现在改成只压安全区。

## 单位

**pt（point）**，不是 px。iOS 所有布局坐标都是 pt。
10pt 在 3x 屏上是 30 个物理像素。

## 原理

抖音底栏不是系统 `UITabBarController`，而是自己的 `AWENormalModeTabBar`。常规改系统 home indicator / 底栏的插件对它无效。

本 dylib 同时走两条路：

1. 给 `AWEABTestManager` 的 `abTestData` 注入 `hp_tab_bar_custom_height_config`：
   - `content_height` 保留 49pt（图标文字区）
   - `custom_safe_area_bottom_offet` 设为 10pt（黑条高度）
2. hook `AWENormalModeTabBar` 的 `layoutSubviews` / `setFrame:`，把超过 59pt 的部分裁掉，防止客户端后续布局把安全区改回去。

## 使用

1. 用 TrollFools 把 `DouyinBottomHeight.dylib` 注入抖音 IPA。
2. 用 TrollStore 安装注入后的 IPA。
3. 打开抖音即可生效，没有开关。

两个高度都在 `Tweak.m` 顶部，可自行修改后重新编译：

```objc
static CGFloat const kDYBHBottomSafeArea = 6.0;   // 底部黑条
static CGFloat const kDYBHTabContentHeight = 49.0; // 图标文字区
```

## 兼容性与限制

- 目标：iOS 15.0+，App Store 版抖音（arm64）。
- 依赖抖音内部类名 `AWENormalModeTabBar` / `AWEABTestManager`。抖音大版本更新后若改名，需要重新适配。
- 若底栏变矮后首页 feed 底部仍留旧的白/黑空间，那是内容视图还在按 34pt 安全区留位，需要再补 `AWEFeedTableView` / `AWEStoryContainerCollectionView` 的 frame 修正。
