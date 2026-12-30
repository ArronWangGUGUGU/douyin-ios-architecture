# 06 · 视频预加载，下载的字节怎样交给下一条？

[观看 19 秒模拟器录屏](../examples/FeedPager/Results/network-preload.mp4) · [按需取数截图](../examples/FeedPager/Results/RangeCold.jpg) · [命中预载截图](../examples/FeedPager/Results/PreloadHit.jpg)

**最容易做错的地方是预下载和播放用了两套互不相认的缓存。** 下载器记着“已完成 384 KiB”，播放器拿到新 URL 却从第 0 字节再请求一次。此时预取成功率可以很高，切页仍然慢。这次把下载、命中、首帧就绪分别测量。

[打开工程](../examples/FeedPager/FeedPager.xcodeproj)后按 ⌘R，点首页左上角菜单。**01 网络分段取数**和**02 视频预加载**可以相互切换。首页原有的本地播放保留，两个实验单独通过本机 HTTP 读取同一批 MP4。无需账号、外部服务器或安装 SDK。

## 先区分三层证据

| 来源 | 能确定的内容 | 不能推出的内容 |
| --- | --- | --- |
| [抖音 41.7.0 IPA](../evidence/network-41.7.0.json) | `AwemeCore` 导出 `IESVideoPreloader`，引用 HTTP 范围响应解析、异步读和下载偏移接口。配置中分别有初次刷新、追加后预取、成组取消和码率选择相关字段 | 首页实际的预取数量、阈值、回调顺序及所有请求都走某一协议 |
| 火山引擎公开 iOS 示例和文档 | 可以核实播放列表如何交给策略引擎、如何清理、何时回报命中字节数 | SDK 内部每一个调度分支，以及抖音当次线上实验值 |
| 本仓库的两个 Demo | 能运行、逐段观察 HTTP 请求，核对播放器收到的字节和首帧就绪时间 | 抖音真机的性能和网络收益 |

## 公开代码是怎样把策略接起来的？

沿火山引擎 iOS 示例提交 `305daae` 读四处代码。

1. **把候选视频交给引擎。** [短视频列表控制器](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L145-L208)把模型转换为播放源。首次刷新走 `setStrategyVideoSources`，追加数据走 `addStrategyVideoSources`。这里交的是候选集合，调用返回不能说明字节已到达。
2. **分别开启预加载和预渲染。** 同一个控制器为两者各设开关。[策略包装层](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController+Strategy.m#L31-L45)把调用转交给 `TTVideoEngine`。公开示例到这里结束，无法再从包装层读出内部带宽算法。
3. **确认实际命中。** [播放器代理](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L841-L896)分别收到准备完毕、可显示、可播放等通知。带 `mdlKey` 的 `hitCacheSze` 回调另行把命中大小转给业务。这也是下面实验单独统计播放器读取量的原因。
4. **离开时清理。** [关闭页面的路径](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L62-L73)清除引擎策略。[自定义预加载说明](https://docs.volcengine.com/docs/video-on-demand/ios-player-custom-preloading?lang=zh)也提醒，视频切换时应避免旧的预取任务继续争抢带宽。终止在途传输和丢弃已经下载的有效数据是两件事。

[火山引擎 iOS 短视频最佳实践](https://docs.volcengine.com/docs/video-on-demand/ios-player-short-video-best-practices?lang=zh)中，自定义配置示例给出了以下参数。默认策略可自行调整，这些值仅用于理解配置接口。

| 参数 | SDK 示例 | 本实验 |
| --- | ---: | ---: |
| 向后预取条数 | 3 | 1 |
| 每条上限 | 800 KB | 384 KiB，3 段 |
| 开始预取 | 当前缓冲 ≥ 15 秒 | 可播 ≥ 1.8 秒，或当前文件已收齐 |
| 停止预取 | 当前缓冲 < 5 秒 | 可播 < 0.7 秒且当前文件未收齐，或播放中断 |

两个阈值之间保留先前的状态。假设可播时长依次是 1.7、1.9、1.2、0.6 秒，预取会经历等待、开始、继续、暂停。只用一个阈值时，缓冲在阈值附近来回波动会频繁创建和取消请求。内置视频只有约 2.8 至 9 秒，实验参数相应缩短，便于在一条视频内观察决策。

## Demo 01 · 网络分段取数

打开 01，观察下方的 `206` 和字节范围。点“下一条”进入第 2 条幼猫视频，记下首帧就绪用时和首帧前新收字节。切换时上方图片是本地封面，封面出现不计入视频首帧。

1. [RangeOrigin](../examples/FeedPager/App/RangeOrigin.swift) 只在 `127.0.0.1` 的系统分配端口上监听，只接受指定样片的单段 GET。每段响应额外等待 160 ms，点延迟按钮可切为 600 ms。走真实 TCP 和 HTTP，延迟由实验注入，不模拟真实蜂窝网络的丢包或拥塞控制。
2. [RangePlayback](../examples/FeedPager/App/RangePlayback.swift) 给播放器传入自定义 URL，通过 `AVAssetResourceLoaderDelegate` 接收媒体读取请求。已知长度来自内置文件元数据，媒体字节走 HTTP。把偏移量除以 131072 得到块号，取余得到块内起点。只有缺失的块才发起请求。
3. 以第 0 块为例，客户端请求 `Range: bytes=0-131071`。只有状态码为 206、`Content-Range` 匹配所求区间及总长、响应体长度也正确时才入缓存。尾块按文件大小截短。播放器可能探测文件不同位置，因此请求顺序不保证单调。
4. 缓存命中时，从块内取出播放器要求的子区间交给 `respond(with:)`。一个下载块可服务多次读取。播放器重复读取相同区间时，命中统计用 `IndexSet` 去重。

## Demo 02 · 预载下一条

回到第 1 条海岸视频，切到 02。等提示“下一条已就绪”，确认下一条达到 384 KiB，再上划视频或点“下一条”。观察同一条幼猫视频的“首帧前”一行。再点“冷启动”重播它，比较清空本实验缓存后的数据。这里的冷启动只清应用层分段缓存，不重启进程、不清系统文件缓存。

```text
播放 A，取 A 的数据
    ↓ A 已连续播放，有足够缓冲
趁下载通道空出，取 B 的第 0、1、2 块
    ├─ A 缓冲不足 → 撤销 B 的在途请求，保留已完成块，先补 A
    ├─ 切到 B    → 保留 B 前缀，新播放器从同一缓存读取，按缺口续取
    └─ 换到别处  → 取消旧传输，移除无关缓存，迟到回调不得写入新页面
```

每次只允许一个 HTTP 请求在途，当前播放与预取共享它。调度器每 100 ms 读取包含当前播放位置的已加载时间段，以该段末端减当前时间估算连续可播秒数。达到高阈值后允许候选占用下一个下载机会。低于低阈值时，在途预取也会被取消。暂停期间不再分配新预取。已完成的块和传输中的半段分开处理，只有完整通过校验的块才会被继承。

这里有两个容易忽略的实现细节。

- **切页后为何不会串数据？** 播放资源和 HTTP 传输各有一个递增编号。切页使旧资源请求失效，低缓冲取消时只作废对应传输。旧回调即使晚到也不能覆盖新任务。
- **为什么没提前创建 B 的播放器？** 实验只隔离字节预加载的效果。B 被选中以后才创建播放项和新图层。若连解码、渲染都提前做，就无法区分收益来自下载还是预渲染。

[PlaybackLab](../examples/FeedPager/App/PlaybackLab.swift) 从建立本次播放请求开始计时，到新的 [AVPlayerLayer.isReadyForDisplay](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay) 第一次为真时记录。此时冻结预载读出和新收字节数，后续下载不回填这个快照。它反映图层首帧就绪，未测屏幕实际扫描显示时间。

## 模拟器记录

2026-12-30，iPhone 18 Pro 模拟器、iOS 27.2。以下为第一轮 [UI 测试](../examples/FeedPager/UITests/PagerTests.swift)中第 2 条视频的记录，每个场景只取一次。KiB 均以 1024 字节为单位，界面显示整数值。

| 操作 | 额外延迟 / 段 | 首帧前读出预载 | 首帧前新收 | 首帧就绪 |
| --- | ---: | ---: | ---: | ---: |
| [01 按需进入](../examples/FeedPager/Results/RangeCold.jpg) | 160 ms | 0 KiB | 128 KiB | 207 ms |
| [02 命中预载](../examples/FeedPager/Results/PreloadHit.jpg) | 160 ms | 384 KiB | 0 KiB | 44 ms |
| [02 清缓存重播](../examples/FeedPager/Results/ColdRestart.jpg) | 160 ms | 0 KiB | 128 KiB | 186 ms |
| [增加延迟，快切后回到第 2 条](../examples/FeedPager/Results/SlowReturn.jpg) | 600 ms | 0 KiB | 128 KiB | 685 ms |

录屏来自第二轮完整回归。约第 4 秒按需进入幼猫视频，首帧就绪 200 ms。约第 9 秒预载命中，首帧就绪 57 ms。约第 12 秒清缓存重播，首帧就绪 196 ms。三次的字节数与上表对应场景一致。

先看[停留在第 1 条时的截图](../examples/FeedPager/Results/PreloadReady.jpg)，此时下一条已收齐 384 KiB。接着看第 2 条的首帧快照，播放器确实收到了这些预载字节，首帧就绪前没有等到新的完整网络块。第 2 条旧版实验截图下方还能看到下载继续进行，那是**截至截图时刻**的累计数，可能包含首帧之后的响应。后面的“下一条”也已经指向第 3 条。

两个结果值得区分。第一，207 和 44 ms 的差值约等于本实验刻意加入的一次 160 ms 等待，不能外推到抖音线上。第二，冷读只收一块就能出首帧，所以命中 384 KiB 也不能证明起播必需三块。多取的部分可能改善后续连续播放，也可能在快速跳过时白白消耗。

### 复核入口

在工程根目录按 ⌘U 可运行整组测试。单独复核这两个 Demo 时，从仓库根目录执行下列命令，按本机已安装的模拟器替换设备名。

```sh
xcodebuild test -project examples/FeedPager/FeedPager.xcodeproj \
  -scheme FeedPager -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:PagerTests/PagerTests/testRangeAndPreload \
  -parallel-testing-enabled NO
```

在 Xcode 调试控制台看 `LAB` 开头的逐段日志，在测试输出看 `LABTRACE`。想单独看取消逻辑，在 `RangePlayback.cancelDownload()` 打断点，切换到每段额外 600 ms，连续点下一条和上一条。测量时关闭断点。

**适用范围。** 教学版只支持随包提供的单码率 MP4，按固定块请求，一次只有一个请求在途。服务端每次关闭连接，未演示连接池、HTTP/2、CDN 选择、跨清晰度复用或持久缓存。自动化覆盖了切页取消与重新起播，未单独注入损坏分段，也没有在真机蜂窝网络验证。

[上一章 · 网络与视频起播](network-41.7.0.md) · [下一章 · 视频预渲染](prerender-41.7.0.md) · [首页工程](../examples/FeedPager/README.md) · [返回目录](../README.md)
