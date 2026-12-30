# 07 · 下一条还没滑进来，第一帧在哪里？

上一章里，播放器从缓存读到 384 KiB，首帧前新收 0 KiB，仍然等了 44 ms。这个时间包含了建播放项、解析媒体、准备解码与显示、等待回调等开销，不能全部归给解码。**预渲染的思路是把这些工作尽量移到切页前，并在切页后沿用已经出画的播放器。**

[观看 18 秒对照录屏](../examples/FeedPager/Results/prerender.mp4) · [打开工程](../examples/FeedPager/FeedPager.xcodeproj)，点首页左上角菜单 → 03 视频预渲染。海岸视频继续播放时，右上角会出现幼猫的第一帧。记住小窗编号，再向上划。观察同一编号怎样变成当前播放器，以及播放进度多久才开始向前走。

## 一条很像答案的错误线索

检索本地抖音 41.7.0（417015）的 `AwemeCore` 导出表，忽略大小写匹配 `PreRender`，恰好有三项。逐一去 `AWESearchFramework` 的导入表反查，三项都能匹配。它们共同的前缀是 `kAWESearchNetworkMonitorStage`。另一个词条 `AD_LAND_PAGE_PRERENDER` 指向广告落地页。拿这些名字解释推荐流的视频首帧会把三个业务混在一起。

[这次的 IPA 复核记录](../evidence/prerender-41.7.0.json)保留了两份二进制的 SHA-256、导出偏移、导入序号和字典的字节偏移。

| 在样本里能查到什么 | 能支持什么判断 | 还缺什么 |
| --- | --- | --- |
| 搜索框架引用核心库的 `AWEDPlayerFeedPlayerViewController`、`AWEDPlayerVideoConfig` 和 `IESVideoPreloader` | 搜索模块也依赖这些播放器相关类型 | 哪个页面实际发起预渲染、对象池容量 |
| 核心库弱导入 `VTDecompressionSessionDecodeFrame`、`CVMetalTextureCacheCreateTextureFromImage`、`AVSampleBufferDisplayLayer`、`AVPlayerLayer` | 包中有多个解码、纹理与显示相关接口 | 推荐流走哪条路径，哪些接口属于直播或编辑 |
| 压缩字典中的 `first_video_frame_decode_end` 位于 20582，`first_frame_render_end` 位于 20520 | 字典里分别有首帧解码和渲染字段 | 同一次播放的真实时间戳、是否命中预渲染。字典偏移的先后没有时序含义 |

[加载命令记录](../evidence/feed-41.7.0.json)显示方法名区和代码区在加密范围内。公开符号没有给出推荐页的内部调用栈。下面沿字节公开示例追踪到 SDK 边界，最后用独立实验验证机制。

## 公开代码里，一次切页要取两次对象

[火山引擎 iOS 文档](https://docs.volcengine.com/docs/video-on-demand/ios-player-short-video-best-practices?lang=zh)描述的策略是按当前播放源定位列表索引，只预渲染 `index + 1` 这一条。预加载和预渲染共用源列表，开关独立。即使预加载配置了三条，也不代表同时维护三个候选解码器。

以下链接固定在公开示例 `305daae`。播放器内核如何选择解码线程、提交多少帧、何时回收缓冲区，封装在 SDK 内部。

### 1. 给引擎提供上下文

[列表控制器](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L178-L208)将业务模型转为播放源，刷新时替换整表，翻页加载时追加。预渲染代理 [willPreRenderSource](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L55-L84) 用 `source.uniqueId` 查字幕配置。这个时点很重要。如果希望从第 5 秒续播，候选按第 0 秒准备，就可能先露出错误画面再跳转。官方文档因此要求在预渲染前配置指定起播时间。

### 2. 页面露出时，只解决现在画什么

[短视频 Cell](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L37-L61) 在 `reloadData` 和 `viewWillAppear` 都尝试加载封面。[封面入口](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L127-L142) 创建的是播放器控制器，随后才按播放源查找可显示的视图。

[封面分支](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L511-L538) 调用 `getPreRenderFinishedVideoEngineWithVideoSource:`。若找到已完成的实例，就隐藏海报、配置缩放、把它的 `playerView` 放到海报上方。没找到则走图片加载。此时手指仍可能回滑，显示一帧和获得播放权是两个决定。

### 3. 页面确认时，再决定谁继续播

这个版本的 [Cell 在 viewDidAppear 调用 playerStart](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L50-L91)，随后进入 [playWithMediaSource](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L617-L645)。当控制器还没有引擎时，[引擎池](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/EnginePool/VEVideoEnginePool.m#L40-L77) 对有有效 ID 的源按下面顺序查找。

```text
允许预渲染 → getPreRenderVideoEngineWithVideoSource: 命中 → 登记到池中
                       ↓ 未命中或策略关闭
             按 uniqueId 查普通引擎缓存 → 命中就复用
                       ↓ 未命中
                  新建 TTVideoEngine
```

[接回实例的代码](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L259-L284)只给新建引擎设置播放源。复用分支读取现有播放和加载状态。若每次命中后仍重新设置播放源，就有可能重做此前的准备工作。

两次查询之间，候选可能变化。[重新布局](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/VEVideoPlayerController.m#L492-L508) 会移除同类但与最终播放视图不同的旧视图，再把实际播放视图铺到海报上方。**有声音、画面却停在上一张首帧**时，除了检查解码，还值得检查顶层到底盖着哪个视图。退出场景时，[控制器清空策略](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L62-L73)。

这里使用了示例版本中的两个方法名。新接入时应核对[当前 iOS API 列表](https://docs.volcengine.com/docs/video-on-demand/ios-player-api-overview?lang=zh)，其中也列出了直接获取预渲染视图的 `getPreRenderFinishedPlayerViewWithVideoSource:`。

## 在本地把预下载和预渲染拆开测

三个模式使用同一批静音 MP4、同一个本机 HTTP 服务和相同的每段延迟。03 在 02 的基础上增加一个候选播放器。小窗是便于观察的教学界面，公开示例使用下一页封面位置。

1. [准备字节](../examples/FeedPager/App/RangePlayback.swift#L40-L63)。沿用上一章的缓冲门槛，下一条前缀收齐后，由候选加载器持有这批完整块。候选可以读缓存，[遇到缺口](../examples/FeedPager/App/RangePlayback.swift#L162-L175)就挂起，切页前无权下载更多数据。这样可以排除“03 只是多下了一些数据”的解释。
2. [准备首帧](../examples/FeedPager/App/PlaybackLab.swift#L18-L63)。候选有自己的 AVPlayer、播放项与 AVPlayerLayer，保持静音、速率为零，首次出画前不调用 play。小窗直接挂载候选图层，未使用抽帧图片。通过 [isReadyForDisplay](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay) 记录首帧就绪时刻和读到的预载字节。
3. [接管或放弃](../examples/FeedPager/App/PlaybackLab.swift#L228-L291)。切页核对目标 ID、图层就绪状态、播放项状态、速率和读取量。命中时保留候选播放器、播放项、图层与加载器，关闭旧加载器，关闭图层隐式动画，将小窗铺满，再放开缺失块下载。后退、冷启动、切换模式或尚未就绪时，丢弃候选。向前切且已有部分缓存时仍可沿用字节。
4. **观察真正的播放进度。** 切页时给播放器注册 1/30 秒的时间边界回调。首帧已准备好时显示提前量，正常起播时显示等待量。播放头跨过该时间点的回调是另一项测量，包含调度延迟，无法测出物理屏幕上第二帧的显示时刻。

## 录屏里能看到什么

[观看 18 秒切页录屏](../examples/FeedPager/Results/prerender.mp4)。iPhone 18 Pro 模拟器，iOS 27.2。两次进入同一条幼猫视频，HTTP 每段额外等待 160 ms。下表来自这一次录屏，同一实验可多次复跑。

| 时刻 | 当前和候选 | 首帧前读出预载 / 新收 | 首帧相对切页 | 播放头越过 1/30 秒的回调 |
| --- | --- | --- | --- | ---: |
| [约第 4 秒](../examples/FeedPager/Results/RenderReady.jpg) | 海岸 #1 播放，幼猫 #2 就绪 | 下一条已备 384 KiB | 尚未切页 | — |
| [约第 6 秒](../examples/FeedPager/Results/RenderHit.jpg) | 03 接管幼猫 #2，雨夜 #3 成为新候选 | 384 KiB / 0 KiB | 切页前 888 ms | 76 ms |
| [约第 10 秒](../examples/FeedPager/Results/RenderBack.jpg) | 退回海岸，丢弃雨夜 #3 | 0 KiB / 128 KiB | 切页后 202 ms | 1,998 ms |
| [约第 17 秒](../examples/FeedPager/Results/RenderBytesOnly.jpg) | 02 只预载，再进幼猫 | 384 KiB / 0 KiB | 切页后 29 ms | 1,145 ms |

**两次进入幼猫时的网络计数完全相同。差异在于切页那一刻手里有什么。** 02 已经有字节，这次仍需等图层就绪。03 的候选图层在切页前就能显示，小窗与切换后的主图沿用同一对象。界面编号由实验分配，标记一次播放准备过程，接管时保留编号。它不代表系统内存地址。

提前 888 ms 是首帧准备好后等用户切换的时间。用户停得越久，数字可以越大，不能用它计算节省了多少毫秒。录屏中有两次播放时间回调超过 1 秒，模拟器调度、播放器启动、回调排队都可能影响结果。单次样本无法分离这些因素，不据此计算提速百分比。

### 有了首帧，画面真的开始动了吗？

用同一份构建又跑了两次，没有开启录屏。三轮中两种模式在首帧前都从缓存读出 384 KiB，新收到 0 KiB。下表单位均为 ms，时间回调从确认切页时算起。

| 轮次 | 03 首帧提前量 | 03 时间回调 | 02 首帧等待 | 02 时间回调 |
| --- | ---: | ---: | ---: | ---: |
| 录屏 | 888 | 76 | 29 | 1145 |
| 单独复跑 | 679 | 74 | 25 | 1158 |
| 整组复跑 | 1297 | 75 | 26 | 1149 |

三轮都出现相似的间隔。若只收集图层就绪数据，会漏掉首帧之后的等待。

再看录屏本身。在 600 像素宽、30 fps 的录屏中，取主视频左侧一块 360 × 400 的区域，避开右上角小窗与统计文字。计算相邻帧亮度差的均值（YDIF）。两次从海岸切到幼猫时，亮度差均超过 60。切换后，取第一次亮度差超过 5 并且后续多帧仍有明显变化的位置，作为这条样片开始明显运动的粗略标记。

| 模式 | 大画面变为幼猫 | 幼猫明显运动 | 间隔 |
| --- | ---: | ---: | ---: |
| 03 已有候选首帧 | 4.73 s | 4.80 s | 约 2 帧，67 ms |
| 02 只有字节缓存 | 15.20 s | 16.33 s | 约 34 帧，1,133 ms |

画面和时间回调的结果方向一致。录屏从画面变化起算，代码从选择视频起算，两者起点不同。这个方法依赖样片本身有动作，静态镜头会误判。它也无法区分播放器等待缓冲、解码调度或显示延迟。要找出等待的具体原因，还需对齐播放状态、等待原因、分段返回和实际输出帧的时间戳。

从仓库根目录可用 FFmpeg 复查。对照每行的 `pts_time` 与下一行的 `YDIF`。

```sh
ffmpeg -loglevel error -i examples/FeedPager/Results/prerender.mp4 \
  -vf 'crop=360:400:44:340,signalstats,metadata=print:key=lavfi.signalstats.YDIF:file=-' \
  -an -f null -
```

### 这项优化值得开到什么程度？

优先观察**用户确认下一条之前就绪且最终被接管的比例**。可同时统计两个分母。以所有切页为分母，能看到快滑时有多少次没赶上。以所有候选为分母，能看到回滑、离开页面和列表刷新浪费多少准备工作。只看创建成功次数会漏掉后者。

再看当前视频的卡顿、掉帧、内存峰值和功耗。增加一个候选意味着额外的播放器状态和解码缓冲，即便没有增加下载量也有代价。本实验只保留一个候选，素材列表固定、单码率、ID 唯一。若同一 ID 可以换清晰度、换片源或改变起播时间，匹配条件也应覆盖这些差异。若首帧所需数据超出 384 KiB，候选可能一直等到切页，此时按字节缓存起播。未实测该缺口场景、真机内存压力或抖音线上策略。

## 怎样复核

在同构建解包后的 `Payload/Aweme.app` 目录下，可以先排除搜索场景的同名符号，再复查解码与显示接口。

```sh
xcrun dyld_info -exports Frameworks/AwemeCore.framework/AwemeCore | grep -i PreRender
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework | grep -i PreRender
xcrun dyld_info -imports Frameworks/AwemeCore.framework/AwemeCore | grep -E 'VTDecompressionSessionDecodeFrame|AVPlayerLayer|AVSampleBufferDisplayLayer|CVMetalTextureCacheCreateTextureFromImage'
```

单独运行 [testPreRenderHandoff](../examples/FeedPager/UITests/PagerTests.swift)，在 Xcode 测试日志中搜索 `RENDERTRACE`。调试时可在 `activatePreview` 处检查播放器、图层和读取游标，并对照切页前后的下载请求。

[上一章 · 字节预加载](preload-41.7.0.md) · [下一章 · 搜索与跨模块复用](search-41.7.0.md) · [返回目录](../README.md)
