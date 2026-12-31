# VideoPreload · 只预载文件和提前出画差在哪？

[第 51 篇](../../docs/first-display-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [VideoPreload.xcodeproj](VideoPreload.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 什么时候看得见海岸？

每轮先点「准备候选」，观察图层和播放项，再点「接管播放」。切换策略自动重置，三个实验共用同一份原片。

| 策略 | 准备后有什么 | 接管要补哪些操作 |
| --- | --- | --- |
| 按需 | 只有播放器外壳 | 复制、建项、等待图层 |
| 仅预载文件 | 沙盒中的本地副本 | 建项、等待图层 |
| 预渲染 | 副本、播放项、已能显示的图层 | 核对对象身份，开始推进 |

## 如何读数

[Handoff.prepare](App/Engine.swift) 把文件复制完成当作预载完成，预渲染再等播放器就绪、preroll 返回和图层能显示。接管时直接比较新旧 AVPlayerItem 的对象身份。[画面容器](App/VideoPreloadApp.swift)保留同一个 AVPlayerLayer，改变可见宽度。占位图按照图层状态撤下。

计时从接管操作开始，截止到代码观察到播放项和图层就绪，轮询粒度约 10 ms。界面还会等媒体时间越过 80 ms 才宣布播放推进，这段等待不计入图层指标。若图层早已就绪，读数可能接近零。

复制的是实际播放的本地文件。系统文件缓存、模拟器负载与窗口合成都会影响体验。这里没有测网络、内存峰值或用户看到的第一张屏幕图。

## 复验

按 ⌘U 运行 [UI 测试](UITests/VideoPreloadTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
