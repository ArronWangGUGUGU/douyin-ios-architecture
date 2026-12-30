# 09 · 冷启动到第一条视频动起来，中间还要等什么？

[启动录屏](../examples/FeedPager/Results/startup.mp4) · [16 次启动原始数据](../examples/FeedPager/Results/startup.json) · [41.7.0 包内证据](../evidence/startup-41.7.0.json)

上一章的搜索框架也引用了 `_HTSBootRunFeedReady`。看到这个名字，最想知道的是它在什么时候执行。首批推荐返回时？首页挂好视频时？用户已经看到视频动起来时？这三个时点可以相差很远。

[抖音团队的启动优化原理篇](https://developer.volcengine.com/articles/7599493504490405915)把首页首条视频出帧作为内容加载的关键节点。我们把终点再往后看一步。首页可以先显示一张封面，播放器也可能准备好首帧却还在等后续数据。只有把首页出现、视频帧就绪和持续播放分开记，才能判断用户在等什么。

## 1. 从主程序走到核心库

用 41.7.0（417015）原版 IPA 复查。下面的箭头表示符号引用方向，表格中的序号和偏移可以在 [JSON 记录](../evidence/startup-41.7.0.json)里逐一对照。

| 引用方 → 提供方 | 引用的符号 | 核对结果 |
| --- | --- | --- |
| Aweme → AwemeCore | `_awemeMain` | 主程序的导入序号 0x0075，核心库导出偏移 0x2101E5C8 |
| AwemeCore → UIKit | `_UIApplicationMain` | 核心库弱导入，序号 0x16A1 |
| AwemeCore → AAAWELoadManager | `AAAWELoadManager` 类 | 核心库导入序号 0x29C0，提供方导出偏移 0x90E0 |
| AWESearchFramework → AwemeCore | `_HTSBootRunFeedReady`、`AWEStartUpManager`、`AWELaunchMetric` | 搜索框架导入序号分别为 0x03BD、0x0946、0x0B33，三项都有同名导出 |

主程序的 `LC_MAIN.entryoff` 是 31,948，落在加密区间 [16,384, 131,072) 内。现在可以确认启动相关符号跨了哪些二进制边界，无法靠导入表判断入口的第一条调用，更无法把上表直接画成执行时序。主包还声明了 `Launch Screen` 启动故事板和 `SceneDelegate`，与 [UIKit 场景连接模型](https://developer.apple.com/documentation/uikit/about-the-app-launch-sequence)相符。故事板出现也不代表推荐数据已经到达。

### 1,047 个启动符号意味着多少任务？

只看 `AwemeCore` 中以 `_AWESwiftStartup.` 开头的导出名，一共有 1,047 个。把以 `$body` 结尾的名字与基础名配对后得到 **523 对和 1 个未配对项**。未配对项是 `SwiftInfraSetup`。524 个基础名里有 411 个以 `CaCABTestRegister` 结尾，另有 `AWEFeedKMPModule` 等名称。

这组数字能说明为什么不能用导出名数量估算冷启动负担。一个基础名可能有两个符号，注册一项能力也未必会立刻创建服务。要验证某项工作是否拖慢首屏，至少还需要执行次数、线程、等待关系和首屏是否依赖它。

[抖音团队的实战篇](https://developer.volcengine.com/articles/7599494340179984426)披露过一套做法。业务实现 `BootTask`，集中配置执行顺序和线程，调度器负责并发、依赖与延后执行。这给出了理解启动任务的背景。41.7.0 的导出表没有给出每项任务的调度配置。

## 2. 首条视频为什么不能直接套用下一条的预渲染？

刷到 B 之前，用户看 A 的几秒可以用来准备 B。刚打开 App 时没有这段时间。最关键的分支是**什么时候知道第一条是谁，以及本地已经有什么**。

下面是按数据依赖推演的两条路径。它们用于推导该测哪些事件，抖音线上选择策略仍未知。

```text
场景连接 ──→ 创建首页容器 ──→ 可挂载视频的视图 ──────────────┐
                                                       │
有可用的首条记录 → 确认资源版本与起播位置 ─┐                 │
                                       ├→ 查可解码数据 ──→ 准备播放项
没有可用记录 ───→ 请求首批推荐 → 选定首条 ─┘      │          │
                                             缺块时取数   ↓
                                             首帧可显示 → 后续帧推进
```

- **只命中列表缓存。** 能提前知道播放源和封面，仍可能要等媒体字节。看见封面就停止计时，会漏掉这段空白。
- **只命中媒体缓存。** 即便有完整文件，也要先确认首页选择了同一条内容、清晰度和起播位置。用错对象可能先显示旧内容再跳转。
- **两者均命中。** 可以把播放项准备与页面布局重叠。如果这两件事争用主线程，提前创建反而可能让首页更晚出现。
- **请求返回时用户已划走。** 需要按这一次选中的内容核对异步结果。第 07 章检查候选 ID 的理由同样适用。

本包的 `AWEPerformanceReversal.json` 中，`is_feed_load_cache_v3`、`feed_play_cost_cut`、`feed_play_optimize_type` 都为 0。文件名和数值无法判定当前用户的最终开关。统计字典里还分别存在 `cold_launch_duration`、`is_first_video_in_feed`、`duration_first_video_package`、`duration_first_video_decode` 与 `first_frame_render_end`。这些是词条，没有携带事件定义、线程信息或实测时长。

## 3. 拿首页本身做一次对照

**问题**　同一条本地视频，在布局阶段就准备播放项，比等到首页已经出现再准备，能省下多少时间？

实验沿用真实的 FeedPager 首页，播放同一段海岸视频。两组都在绑定时设置封面和播放器图层，邻页策略相同。只改变首条 `AVPlayerItem` 和 `AVPlayerLooper` 的创建时机。两组都要等页面出现且 App 处于活跃状态才请求播放。

| 时点 | 记录位置 | 表示什么 |
| --- | --- | --- |
| 计时起点、场景连接 | [App.init 和 Scene](../examples/FeedPager/App/App.swift#L4-L34) | 从应用代理初始化开始，未包括进程创建和 dyld 加载 |
| 首条绑定、准备视频 | [VideoPage](../examples/FeedPager/App/VideoPage.swift#L139-L176) | 布局组在绑定时创建播放项，延后组在首次需要播放时创建 |
| 首页出现、请求播放 | [PagerViewController](../examples/FeedPager/App/PagerViewController.swift#L58-L82) | 控制器外观回调与发起 play 的时点，均不等于屏幕开始显示视频 |
| 首帧就绪、播放进度 | [StartupTrace](../examples/FeedPager/App/App.swift#L37-L98) | [图层可显示首帧](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay)的通知在主队列处理，以及播放时间越过 1/30 秒的回调 |

2026-12-30，iPhone 18 Pro 模拟器，iOS 27.2，Debug 构建。以“布局、延后、延后、布局”的顺序重复四轮，每次重启进程。下表取每组 8 次的中位数，单位为毫秒。样片随包提供，未发起推荐请求，未清空系统文件缓存。[Apple 对启动与预热的说明](https://developer.apple.com/documentation/uikit/about-the-app-launch-sequence)也解释了为什么进程重启与设备冷启动需要分开看。

| 从 App.init 起算 | 布局时准备 | 出现后准备 |
| --- | ---: | ---: |
| 连接场景 | 21.5 | 22.0 |
| 开始准备首条 | 99.0 | 158.0 |
| 首页出现 | 164.5 | 155.5 |
| 请求播放 | 165.5 | 158.5 |
| 首帧就绪 | 203.5 | 206.0 |
| 播放时间越过 1/30 秒 | 267.0 | 270.0 |
| 每次分别计算“越过 1/30 秒 − 首页出现”后取中位数 | 109.5 | 113.5 |

**准备提前了 59 ms，播放进度回调中位数仅提前 3 ms。** 布局组该回调范围为 263–311 ms，延后组为 266–278 ms。两组重叠，且布局组首页出现的中位数晚了 9 ms。样本不足以判断这种调整稳定获益。更早进入准备函数也不代表解码器提前工作了同样长的时间。

这和[第 07 章](prerender-41.7.0.md)的实验有个关键区别。那次在切页前已经确认候选首帧就绪，这次只提前创建了播放项。16 次启动中，图层就绪回调都晚于首页出现。若要继续缩短实机等待，下一步更有价值的是先分别测首条身份确定、可解码数据到达、解码开始和显示提交，找出哪项仍然阻挡首帧。

### 用录屏检查画面有没有动

[布局组截图](../examples/FeedPager/Results/StartupLayout.jpg) · [延后组截图](../examples/FeedPager/Results/StartupLate.jpg) · [布局组录屏](../examples/FeedPager/Results/startup.mp4)

截图和录屏来自另两次启动，未计入中位数。延后组截图中场景连接就已经用去 296 ms，首条绑定时已到 800 ms。只拿这两张截图相减，会把准备播放之前就存在的差异误算给播放器。

启动画面有淡入，直接做相邻帧亮度差会把淡入也算作运动。这里取 600 × 1304 录屏中左上角为 (220, 500)、大小 220 × 200 的海浪区域，与同样缩放裁剪的[原视频](../examples/FeedPager/App/Media/9701049.mp4)对照。将每块缩至 44 × 40 灰度图，减去均值并归一化，寻找相关性最高的原视频帧。

| 录屏帧号（60 fps，从 0 开始） | 匹配到的原视频帧号（25 fps） |
| --- | --- |
| 6–12 | 0 |
| 13–14 | 1 |
| 15–16 | 2 |
| 17–19 | 3 |
| 20–21 | 4 |

从首次匹配到第 0 帧画面，到匹配到第 1 帧，间隔约 117 ms。第 0 帧可能也来自封面，后续连续匹配到不同帧才支持画面在运动。录屏经过裁切且与应用时钟没有同步，不能据此还原点击图标到出画的总耗时。

## 4. 怎样复查

在 [Xcode 工程](../examples/FeedPager/FeedPager.xcodeproj)的 Run → Arguments 加入 `-startup-trace` 可显示首条时间线。再加 `-startup-late` 切换到延后组。结果在测量完成后显示 8 秒。默认首页不显示面板。批量对照时先把同一构建安装在已启动的模拟器，再从仓库根目录运行下列命令。[脚本](../examples/FeedPager/measure_startup.py)只重启该模拟器中的 FeedPager，逐次匹配 PID 和启动模式，缺少结果时报错。

```sh
xcrun simctl list devices booted
python3 examples/FeedPager/measure_startup.py "替换为模拟器的 UDID"
```

复核 IPA 时，在同一构建的 `Payload/Aweme.app` 下执行。名称匹配只用于确定依赖方向。

```sh
core=Frameworks/AwemeCore.framework/AwemeCore
xcrun otool -l Aweme | grep -A5 -E 'LC_MAIN|LC_ENCRYPTION_INFO_64'
xcrun dyld_info -imports Aweme | grep _awemeMain
xcrun dyld_info -exports "$core" | grep -E '_awemeMain|HTSBootRunFeedReady|AWEStartUpManager|AWELaunchMetric'
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework | grep -E 'HTSBootRunFeedReady|AWEStartUpManager|AWELaunchMetric'
xcrun dyld_info -exports "$core" | awk '$2 ~ /^_AWESwiftStartup\./ {print $2}' | sed 's/\$body$//' | sort | uniq -c | awk '{counts[$1]++} END {for (n in counts) print n, counts[n]}'
```

[上一章 · 搜索与跨模块复用](search-41.7.0.md) · [返回目录](../README.md)
