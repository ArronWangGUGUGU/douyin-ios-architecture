# 03 · 从 B 滑到 C，为什么下一条视频能接着播？

观察一次正常的上滑，分清三个时刻。**C 的页面跟着手指进来，C 的画面第一次可见，C 的视频开始连续运动。** 三者可以发生在不同时间。即使第一帧已经显示，播放器也可能还没开始推进时间轴。

本文研究 iPhone 竖屏短视频推荐流。抖音团队的文章能说明他们实际遇到过的性能问题。火山引擎称[公开 iOS 示例](https://github.com/volcengine/VEVodDemo-iOS)与抖音使用同款播放内核，本文把代码固定在提交 `305daae`。示例的页面和播放器调度可供研究，无法据此确认抖音 41.7.0 使用相同的类、回调或参数。

## 一、滑动为什么跟手

### 分页容器只维护附近的页面

火山引擎的 [Objective-C 短视频示例](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L74-L112) 使用纵向分页容器。底层 [UIScrollView 开启分页和方向锁](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L297-L312)，每页按容器高度排布。重点在于[切页时如何更新子控制器](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L234-L278)。

假设视频顺序为 A、B、C、D，B 正在播放。

| 阶段 | 屏幕和相邻页 | 需要做的事 |
| --- | --- | --- |
| B 已停稳 | A、**B**、C | C 的页面已经存在。它是否有可播放的画面，取决于媒体准备进度 |
| 向上拖动 | B 和 C 各露出一部分 | 容器根据偏移量判断方向，进入显示流程的 C 尝试挂接预渲染画面，未命中时请求封面 |
| 松手，预计停在 C | B 离场，C 进场 | 在目标页满足切换条件时，提前通知 C 起播 |
| C 已停稳 | B、**C**、D | 更新当前索引，保留 B 和 C，补入 D，将离开范围的 A 移进复用缓存 |

这里有个细节。示例先把需要的页面补齐，再移除超出范围的页面，所以不能断言内存里始终只有三个控制器。更不能由此推出有三个播放器同时解码。页面复用、视频字节缓存和播放器复用各有自己的生命周期。

### 把偶发的慢操作移出拖动过程

60 Hz 下两次刷新相隔约 16.67 ms，120 Hz 下约 8.33 ms。应用要在系统的提交期限前完成本帧工作，实际能占用的时间还要扣除其他开销。滑动中一次突然的同步初始化，就可能让用户看到画面停一下再跳过去。[Apple 对列表掉帧的解释](https://developer.apple.com/videos/play/wwdc2021/10252/)

[抖音 iOS 团队复盘](https://developer.volcengine.com/articles/7599494325920170027)提过三个具体案例。下表右列是对应的评审建议。

| 拖动过程中发生的事 | 评审时怎么改 |
| --- | --- |
| 读取一个懒加载控制器的 view，意外触发完整初始化 | 判断页面状态时只取状态，避免因为查询而创建视图 |
| 拖拽期间首次读取 UserDefaults，触发配置加载 | 在进入场景时取好必要配置，拖动期间读取内存快照 |
| 在 willDisplayCell 中遍历大数组匹配字符串 | 数据到达时建立索引，显示阶段直接查找 |

这解释了一个常见现象。即使视频文件完全缓存在本地，第一次划过某类卡片时，页面仍可能顿一下。

## 二、下一条为什么能很快出画面

[抖音 Feed 团队](https://developer.volcengine.com/articles/7599221804086853673)把页面管理、列表预加载和播放控制放在共享的基础组件中。理解它们的分工，可以跟着 C 从准备到播放走一遍。

1. **先有列表。** 知道下一条是 C，才能把它的播放源交给策略模块。拉取下一批推荐条目与下载 C 的视频文件是两次不同的工作。[示例中的播放源设置](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L173-L208)
2. **提前拿到字节。** B 播放期间，网络有余量时可以预取后续视频开头的数据。命中后省去部分等待网络的时间，但这些字节还不能直接显示。[iOS 预加载策略](https://docs.volcengine.com/docs/video-on-demand/ios-player-custom-preloading?lang=zh)
3. **提前准备画面。** 预渲染在预取数据之外，还会创建播放实例、解码并渲染首帧。公开 SDK 允许预取后续多条，但该策略只对下一条做预渲染。这个差别能控制播放器实例、解码器和图像缓冲的成本。[iOS 短视频最佳实践](https://docs.volcengine.com/docs/video-on-demand/ios-player-short-video-best-practices?lang=zh)
4. **把准备好的结果接到页面上。** C 即将出现时，[播放器控制器](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L511-L536)寻找已完成预渲染的实例，命中就把它的画面挂到页面上，否则尝试展示封面。正式起播时，[引擎池](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/EnginePool/VEVideoEnginePool.m#L31-L74)在有效媒体 ID 下优先尝试取得预渲染实例，再查仍存活的同源实例，最后才新建。池里使用弱引用，不能把它理解成固定保活的播放器数组。
5. **释放旧资源。** B 离场后，示例会执行停止逻辑，[移除旧视图并异步关闭引擎](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L543-L550)。异步关闭可以减少滚动期间的同步等待，不能据此假设整个停止流程都在后台执行。

## 三、决定切换体感的时机：松手，还是停稳？

同一个公开仓库给出了两种实现。对比这两段代码，比只看预加载参数更容易理解用户感受。

| 公开实现 | 怎样选目标 | 起播时机与取舍 |
| --- | --- | --- |
| [Swift 基础示例](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VEVodPlayerAPIExample/VEVodPlayerAPIExample/BestPractice/ShortVideoSwiftViewController.swift#L69-L125) | 用可见区域的中心点查找目标行 | 有减速时等减速结束，无减速时在拖拽结束处理。目标明确，但可能把起播等待留到页面停下后 |
| [Objective-C 场景示例](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L600-L639) | 松手时读取 UIKit 给出的预计停止位置，按页高计算目标页 | 当目标不是当前页且目标正处于转场中，提前触发其显示回调。[目标页收到回调后请求播放](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L45-L91)，部分准备工作可以和剩余滚动动画重叠 |

**用假设数字算一次。** 从松手到页面停稳还有 180 ms，假设从请求播放到首个动态视频帧上屏需要 120 ms，且目标正确、画面可以正常提交。

- 等停稳才请求，视频在松手后 300 ms 开始动，停稳后还要等 120 ms。
- 松手就请求，视频在松手后 120 ms 开始动，停稳后剩余等待为 0 ms。
- 如果遇到弱网，起播需要 350 ms，即使松手就请求，停稳后仍会等 170 ms。

这里的计算是 `停稳后的等待 = max(0, 首个动态帧上屏时间 − 页面停稳时间)`。所有时间使用同一时钟。等待为零只说明页面停稳后已经有动态画面，不能说明拖动中没露黑，也不能说明后续不会卡。

提前起播也有代价。场景示例在部分转场路径中暂时禁用拖动手势，提交页面后再恢复。它简化了目标改变的处理，但可能影响连续快划。自己做时应单测快速反向和连续跳过多条的场景，确认旧回调不会覆盖新画面，旧声音不会与新声音重叠。

## 四、最值得验证的三个问题

| 用户观察 | 如何区分原因 | 优先看的指标 |
| --- | --- | --- |
| 手指拖动时内容卡一下 | 用本地视频重复滑动，对照主线程初始化、布局与渲染提交 | 滚动卡顿总时长、最慢帧，按设备刷新率分组 |
| 页面已经滑到位，画面却静止 | 分开记录封面、首个视频帧和后续不同时间戳的帧 | 停稳到连续出画的 P50 / P95，按预渲染命中与否分组 |
| 开始很快，随后转圈 | 限速对照开启和关闭预取，观察当前视频是否被抢占 | 起播后前几秒的再缓冲、未观看却下载的字节、内存峰值 |

我的取舍是先保证 B 连续播放，余量再给 C，最后才考虑更远的视频。预渲染做得越多，预测失败时浪费的资源越多。反向滑动、弱网和连续快划比顺序慢滑更能暴露策略缺陷。[火山引擎首帧优化复盘](https://developer.volcengine.com/articles/7034471690427957262)也讨论了当前缓冲、设备能力与预渲染之间的关系。

**41.7.0 的证据边界。** 本机用 [inspect_ipa.py](../inspect_ipa.py) 复核了加载命令。AwemeCore 声明依赖 TTFFmpeg、StreamCore、AVFoundation、CoreMedia 和 VideoToolbox，[公开摘要](../evidence/aweme-41.7.0.json)只列包内依赖。仅凭这些名称无法判断推荐流实际使用哪条解码路径、保留几个播放器、提前多少毫秒出画。本文没有运行抖音或示例，未采集真机帧时间。

[返回目录](../README.md) · [上一篇 · Feed 容器与交互区](feed.md) · [下一篇 · 从 IPA 查首页滑动实现](feed-ipa-41.7.0.md)
