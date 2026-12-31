# 抖音 iOS 架构学习笔记

为什么一个只有 253 KiB 的主程序，会直接依赖一个接近 1 GiB 的核心框架？这个非官方学习项目从抖音 iPhone 版的安装包入手，对照团队公开的技术复盘，研究大型客户端如何拆分代码、共享能力和组织资源。

> [!IMPORTANT]
> **禁止使用 Claude Code 处理本项目内容。** 这是[自定义许可证](LICENSE)的强制条件，适用于代码、笔记、图表和数据汇编，也涵盖通过插件、代理或 CI 间接调用 Claude Code。许可基于 MIT 修改，不能按标准 MIT 条款使用。具体以英文许可全文为准。

## 阅读路线

想直接动手，可以先看[八个独立 iOS 实验](#独立-ios-实验)。用 Xcode 打开对应目录的同名工程，选择 iPhone 模拟器，按 ⌘R 运行，按 ⌘U 复验。

| 章节 | 从一个问题开始 | 依据 |
| --- | --- | --- |
| [01 · 安装包里能看到什么](docs/ipa-41.7.0.md) | 搜索框架依赖核心库，为什么从主程序沿链接关系却走不到搜索框架？ | 41.7.0 构建 417015 的 Mach-O 加载命令、资源清单与体积统计 |
| [02 · 上滑一次为什么会跳过两条视频](docs/feed.md) | 当滑动和列表删除同时发生，哪个组件应该决定接下来播放什么？ | 抖音团队公开复盘与教学推演 |
| [03 · 滑动与播放](docs/scroll-and-playback.md) | 松手就播和停稳再播，差别在哪里？ | iOS 公开示例源码、团队复盘与时序推演 |
| [04 · 从 IPA 查首页滑动实现](docs/feed-ipa-41.7.0.md) | 哪个类负责滚动，当前索引和预加载有哪些优化项？ | [41.7.0 父类绑定、搜索模块引用、配置与字典偏移](evidence/feed-41.7.0.json) |
| [04 对照 · 公开示例的滑动容器](docs/scroll-container.md) | 用 UICollectionView 也能整屏翻页，为什么还要自己管理页面？ | 两套 iOS 示例、UIKit 文档与 Swift 复用实验 |
| [04 实验 · 首页短视频滑动列表](examples/FeedPager/README.md) | 上下滑动时怎样衔接视频、复用页面并保留点赞状态？ | [模拟器录屏](examples/FeedPager/home-preview.mp4)、[Xcode 工程](examples/FeedPager/FeedPager.xcodeproj)与 UI 测试 |
| [05 · 网络与视频起播](docs/network-41.7.0.md) | 下一条怎样提前取数，又不抢走当前视频的带宽？ | [41.7.0 网络配置与符号双向核对](evidence/network-41.7.0.json)、公开技术复盘与带宽算例 |
| [06 · 视频预加载策略与两个 Demo](docs/preload-41.7.0.md) | 怎样证明下一条真的读到了提前下载的字节？ | [按需分段](examples/FeedPager/Results/RangeCold.jpg)与[预载命中](examples/FeedPager/Results/PreloadHit.jpg)的模拟器对照 |
| [07 · 视频预渲染与播放器复用](docs/prerender-41.7.0.md) | 候选首帧怎样变成下一页正在播放的画面？ | [预渲染相关符号与反例](evidence/prerender-41.7.0.json)、公开引擎池代码与小窗实验 |
| [08 · 从搜索看跨模块复用](docs/search-41.7.0.md) | 声明链接了 11 个包内框架，为什么导入表只指向其中一个？ | [2,897 个导入名的比对统计与典型引用](evidence/search-41.7.0.json) |
| [09 · 冷启动到首条视频出画](docs/startup-41.7.0.md) | 提前创建播放项，首页视频就能更早动起来吗？ | [IPA 启动入口和符号](evidence/startup-41.7.0.json)、[16 次进程重启](examples/FeedPager/Results/startup.json)与[启动录屏](examples/FeedPager/Results/startup.mp4) |
| [10 · 搜索卡片到详情的播放交接](docs/handoff-41.7.0.md) | 进度一样就能证明复用了播放器吗？ | [转场符号](evidence/handoff-41.7.0.json)与 [AVPlayer 交接实验](examples/Architecture/SearchHandoff.swift) |
| [11 · 首刷列表缓存与首帧数据](docs/first-feed-41.7.0.md) | 只有视频字节时，为什么还要等首刷？ | [首刷线索](evidence/first-feed-41.7.0.json)与 [7 个缓存用例](examples/Architecture/FirstFeed.py) |
| [12 · 评论、点赞和消息同步](docs/interaction-41.7.0.md) | 迟到的回包会让已删除评论复活吗？ | [通知与扩展引用](evidence/interaction-41.7.0.json)及 [SQLite 乱序回放](examples/Architecture/InteractionSync.py) |
| [13 · Lynx 模板与 Gecko 资源选择](docs/lynx-41.7.0.md) | 两个包的渠道名完全相同，能否互换？ | [清单盘点](evidence/gecko-41.7.0.json)、[归档对比](evidence/lynx-41.7.0.json)与[扫描脚本](examples/Architecture/GeckoInventory.py) |
| [14 · 拍摄、特效、剪辑与发布](docs/studio-41.7.0.md) | 导出成功、上传完成和作品发布有什么区别？ | [创作接口](evidence/studio-41.7.0.json)、[时间线实验](examples/Architecture/Studio.py)与[成片](examples/Architecture/studio-demo.mp4) |
| [15 · 直播、连麦和屏幕广播](docs/live-41.7.0.md) | 进房为何要等关键帧，声音和画面由谁接管？ | [四个二进制的引用矩阵](evidence/live-41.7.0.json)与 [UDP 音视频回环](examples/Architecture/LiveJoin.py) |
| [16 · 业务组件化与核心库边界](docs/components-41.7.0.md) | 三个模块都依赖 AwemeCore，导入名有多少重合？ | [包内证据](evidence/components-41.7.0.json)与[30 个二进制的扫描脚本](examples/Architecture/Components.py) |
| [17 · 路由与依赖注入](docs/routing-41.7.0.md) | 登录结束后，怎样避免旧请求覆盖新跳转？ | [包内证据](evidence/routing-41.7.0.json)与[Swift 路由实验](examples/Architecture/Routing.swift) |
| [18 · 数据库与本地持久化](docs/persistence-41.7.0.md) | 没有重复写入，翻页时为什么又看见旧记录？ | [包内证据](evidence/persistence-41.7.0.json)与[双连接 SQLite 实验](examples/Architecture/Persistence.py) |
| [19 · AB 实验注册与曝光](docs/experiments-41.7.0.md) | 从搜索引用能反查到哪些注册入口？ | [包内证据](evidence/experiments-41.7.0.json)与[符号复核和决策回放](examples/Architecture/Experiments.py) |
| [20 · APM 性能监控与启动指标](docs/apm-41.7.0.md) | 为什么页面出现后少等了，全程却更慢？ | [包内证据](evidence/apm-41.7.0.json)与[四轮启动重算](examples/Architecture/StartupMetrics.py) |
| [21 · 包体积治理与重复文件](docs/size-41.7.0.md) | 跨扩展合并所有相同文件，最多能省多少？ | [包内证据](evidence/size-41.7.0.json)与[按三种范围去重的扫描脚本](examples/Architecture/PackageSize.py) |
| [22 · 多线程调度与任务编排](docs/scheduling-41.7.0.md) | 封面还在下载，标题能先显示吗？ | [包内证据](evidence/scheduling-41.7.0.json)与[Swift 队列实验](examples/Architecture/Scheduling.swift) |
| [23 · 内存治理与播放器复用](docs/memory-41.7.0.md) | 播放队列已经空了，谁还留着旧播放项？ | [包内证据](evidence/memory-41.7.0.json)与[AVQueuePlayer 释放实验](examples/Architecture/Memory.swift) |
| [24 · 图片加载、解码与缓存](docs/images-41.7.0.md) | 48 点的头像为什么需要把最长边设到 256 像素？ | [包内证据](evidence/images-41.7.0.json)与[ImageIO 测量](examples/Architecture/ImageCost.swift) |
| [25 · 弱网优化与请求调度](docs/weak-network-41.7.0.md) | 只收到 16 KiB，重连后怎样防止拼错版本？ | [包内证据](evidence/weak-network-41.7.0.json)与[五种回环断流场景](examples/Architecture/WeakNetwork.py) |
| [26 · 崩溃监控与符号化](docs/stability-41.7.0.md) | 同名的 dSYM 为什么不能混用？ | [包内证据](evidence/stability-41.7.0.json)与[本地双构建验证](examples/Architecture/Symbolicate.py) |
| [27 · 编译优化与二进制组件管理](docs/build-41.7.0.md) | 修改私有实现或公共头文件，哪些模块要重新编译？ | [包内证据](evidence/build-41.7.0.json)与[Clang 增量构建实验](examples/Architecture/IncrementalBuild.py) |
| [28 · 推荐流数据模型与增量更新](docs/feed-updates-41.7.0.md) | 隐藏作品后，迟到的分页还能把它插回来吗？ | [包内证据](evidence/feed-updates-41.7.0.json)与[Swift 列表回放](examples/Architecture/FeedUpdates.swift) |
| [29 · 播放器内核与音视频同步](docs/av-sync-41.7.0.md) | 解码顺序和显示顺序不同，播放器该等还是丢帧？ | [包内证据](evidence/av-sync-41.7.0.json)与[FFmpeg 时间戳实验](examples/Architecture/AVSync.py) |
| [30 · 清晰度自适应与码率切换](docs/adaptive-41.7.0.md) | 第四段卡不卡，为什么第二段的选择就能改变结果？ | [包内证据](evidence/adaptive-41.7.0.json)与[三档实片切换与带宽模拟](examples/Architecture/Adaptive.py) |
| [31 · 广告插入与普通 Feed 混排](docs/ad-mix-41.7.0.md) | 素材相同，怎样区分展示位置、复用回调和曝光？ | [包内证据](evidence/ad-mix-41.7.0.json)与[混排与可见性回放](examples/Architecture/AdMix.py) |
| [32 · 个人主页与嵌套滚动](docs/profile-41.7.0.md) | 头部刚好吸顶，剩下的滚动距离给谁？ | [包内证据](evidence/profile-41.7.0.json)与[810 组位移对照](examples/Architecture/ProfileScroll.py) |
| [33 · 电商与本地生活的跨业务复用](docs/commerce-41.7.0.md) | 商品标识相同，门店和直播卡片能共享哪些数据？ | [包内证据](evidence/commerce-41.7.0.json)与[模型核对与门店切换回放](examples/Architecture/Commerce.py) |
| [34 · Pitaya 特征采集与时间窗口](docs/pitaya-features-41.7.0.md) | 为什么同一秒的观看时长会算出 300 和 600 毫秒？ | [包内证据](evidence/pitaya-features-41.7.0.json)与[迟到事件回放](examples/Architecture/FeatureWindow.py) |
| [35 · 端侧推理与模型输入校验](docs/inference-41.7.0.md) | 包里有 Pitaya 和 Core ML，怎样判断实际用了哪个模型？ | [包内证据](evidence/inference-41.7.0.json)与[本机训练、编译与推理](examples/Architecture/LocalScore.swift) |
| [36 · 端上重排与预加载交接](docs/rerank-41.7.0.md) | 模拟重排怎样避免换走当前视频或误收旧回调？ | [包内证据](evidence/rerank-41.7.0.json)与[156 种排列与任务回放](examples/Architecture/Rerank.py) |
| [37 · 视频超分辨率的双分支计算图](docs/super-resolution-41.7.0.md) | 放大两倍时，为什么中间特征比权重更占空间？ | [包内证据](evidence/super-resolution-41.7.0.json)与[八层形状与存活区间分析](examples/Architecture/SuperResolution.py) |
| [38 · Metal 纹理与缓冲池回收](docs/texture-queue-41.7.0.md) | GPU 完成并刷新缓存后，第四帧为什么仍拿不到缓冲？ | [包内证据](evidence/texture-queue-41.7.0.json)与[真实 GPU 读写与回收实验](examples/Architecture/TextureQueue.swift) |
| [39 · 离线资源的三层去重统计](docs/package-reuse-41.7.0.md) | 拆开 116 份内置资源包后，多少内容真的相同？ | [包内证据](evidence/package-reuse-41.7.0.json)与[嵌套归档扫描](examples/Architecture/PackageReuse.py) |
| [40 · 增量组装、原子切换与回滚](docs/resource-switch-41.7.0.md) | 安装中断后旧页面和新页面各读到哪一版？ | [包内证据](evidence/resource-switch-41.7.0.json)与[五组子进程故障回放](examples/Architecture/SwitchPackage.py) |
| [41 · KMP 与 Compose 资源变体](docs/compose-41.7.0.md) | 同名、同主题、同密度的图标也可能取错吗？ | [包内证据](evidence/compose-41.7.0.json)与[资源扫描与变体选择](examples/Architecture/ComposeInventory.py) |
| [42 · KMP 启动入口与 iOS 宿主通知](docs/kmp-bridge-41.7.0.md) | 任务事件重复、延迟或错过订阅时，宿主应怎样处理？ | [包内证据](evidence/kmp-bridge-41.7.0.json)与[Objective-C 与 Swift 编译实验](examples/Architecture/HostEvents.sh) |
| [43 · 播放器实例池与生命周期](docs/player-pool-41.7.0.md) | B 的回调晚到，会不会停掉接管播放器的 C？ | [包内证据](evidence/player-pool-41.7.0.json)与[双播放器交接实验](examples/Architecture/PlayerPool.swift) |
| [44 · MP4 首帧索引与字节定位](docs/mp4-index-41.7.0.md) | 同一批 H.264 样本，64 KiB 前缀里为什么会缺索引？ | [包内证据](evidence/mp4-index-41.7.0.json)与[逐包偏移验证](examples/Architecture/MP4Index.py) |
| [45 · 分段读取与磁盘缓存淘汰](docs/range-cache-41.7.0.md) | 缓存从一块加到两块，为什么仍要读九次？ | [包内证据](evidence/range-cache-41.7.0.json)与[磁盘块缓存回放](examples/Architecture/RangeCache.py) |
| [46 · 解封装与 Packet 环形队列](docs/packet-queue-41.7.0.md) | 为什么文件已经读完，画面还少了两帧？ | [包内证据](evidence/packet-queue-41.7.0.json)与[libavformat 与 libavcodec 实验](examples/Architecture/PacketQueue.c) |
| [47 · VideoToolbox 硬解与控制标记](docs/vt-decode-41.7.0.md) | 第一份样本没有视频字节，怎样确认硬解真的工作？ | [包内证据](evidence/vt-decode-41.7.0.json)与[225 帧硬件解码实验](examples/Architecture/VTDecode.swift) |
| [48 · 音频缓冲与主时钟](docs/audio-master-41.7.0.md) | 同样的 100 毫秒静音，视频应该继续走吗？ | [包内证据](evidence/audio-master-41.7.0.json)与[六轮离线音频渲染](examples/Architecture/AudioMaster.swift) |
| [49 · 视频帧调度与追帧策略](docs/frame-pacing-41.7.0.md) | 断供 200 ms 后该显示第 10 帧还是第 15 帧？ | [包内证据](evidence/frame-pacing-41.7.0.json)与[时间戳回放](examples/Architecture/FramePacing.py) |
| [50 · 多播放器并发与解码资源竞争](docs/decoder-budget-41.7.0.md) | 三个硬解会话同时存在，如何让当前视频先拿到画面？ | [包内证据](evidence/decoder-budget-41.7.0.json)与[多路硬解对照](examples/Architecture/DecoderBudget.swift) |
| [51 · 播放器预热与首帧交接](docs/first-display-41.7.0.md) | 播放项已经 ready，为什么还不能撤掉封面？ | [包内证据](evidence/first-display-41.7.0.json)与[图层与像素交接实验](examples/Architecture/FirstDisplay.swift) |
| [52 · 弱网卡顿恢复与无缝切换](docs/stall-recovery-41.7.0.md) | 分片下载一半断了，换清晰度怎样避免漏掉一秒？ | [包内证据](evidence/stall-recovery-41.7.0.json)与[HTTP 断流与切档实验](examples/Architecture/StallRecovery.py) |

本项目区分包内实测、团队历史复盘、公开示例和教学推演。公开示例中的页面调度不一定与当前版本相同，尚未测量真机运行时性能。

## 从首页继续研究整个客户端

第 10 至 15 章沿用户操作追踪跨模块依赖。第 16 至 21 章继续追查组件、路由、存储、实验、监控和体积成本。第 22 至 27 章通过本地实验研究调度、内存、图片、弱网、崩溃定位和增量编译。第 28 至 33 章回到推荐流与播放，延伸到广告、主页和商品卡片。第 34 至 42 章沿特征、推理、重排、画质、资源和跨端边界继续细分。第 43 至 52 章把一次播放拆到文件偏移、解码会话、时钟和图层。下表最后一列列出仍需运行时记录或真机验证的问题。

| 场景 | 专题 | 接下来要验证的问题 |
| --- | --- | --- |
| 冷启动 → 首屏 | [首刷列表缓存与首帧数据](docs/first-feed-41.7.0.md) | 如何量化真实推荐返回慢和媒体缺块各占多少？ |
| 搜索结果 → 视频详情 → 回退 | [搜索卡片到详情的播放交接](docs/handoff-41.7.0.md) | 怎样在授权的运行时记录中区分图层、播放项和解码器的复用？ |
| 评论、点赞与消息 | [评论、点赞和消息同步](docs/interaction-41.7.0.md) | 线上如何分配动作版本，跨设备如何处理撤回和缺口？ |
| 模板卡片与本地生活 | [Lynx 模板与 Gecko 资源选择](docs/lynx-41.7.0.md) | 线上版本回退与模板渲染失败分别走哪条路径？ |
| 拍摄 → 特效 → 剪辑 → 发布 | [拍摄、特效、剪辑与发布](docs/studio-41.7.0.md) | 真机预览掉帧和服务端发布确认如何观测？ |
| 直播、连麦和屏幕广播 | [直播、连麦和屏幕广播](docs/live-41.7.0.md) | 真机上下麦时怎样交接音频输出并控制首帧等待？ |
| 分享、通知和桌面组件 | [扩展与共享库](docs/ipa-41.7.0.md) | 主程序未启动时，扩展怎样传递数据和恢复上下文？ |

## 不下载 IPA 也能做的练习

打开[实测摘要](evidence/aweme-41.7.0.json)，找到 `imagesExcludingSwiftDylibs` 下的 `Aweme`，顺着 `directNonSystemExcludingSwift` 中的路径逐层查找。再从 `AWESearchFramework` 反向对照。思考哪些箭头能说明依赖方向，哪些还需要启动时的加载记录才能解释。

也可以直接运行下面四个离线实验。路由实验需要 Swift，另外三个只用 Python 3 标准库。最后一项重算仓库内的模拟器记录。

```sh
swift examples/Architecture/Routing.swift
python3 examples/Architecture/Persistence.py
python3 examples/Architecture/Experiments.py
python3 examples/Architecture/StartupMetrics.py
```

第 22 至 27 章也能离线运行。在安装了 Xcode 命令行工具的 macOS 上，从仓库根目录执行。播放器和图片实验使用现有示例媒体，断流实验只连接本机，最后两项在临时目录编译测试程序。

```sh
swift examples/Architecture/Scheduling.swift
swift examples/Architecture/Memory.swift
swift examples/Architecture/ImageCost.swift
python3 examples/Architecture/WeakNetwork.py
python3 examples/Architecture/Symbolicate.py
python3 examples/Architecture/IncrementalBuild.py
```

第 28 至 33 章的实验也可在仓库根目录运行。音视频同步和码率切换需要带 libx264 的 FFmpeg 与 ffprobe。两项都会使用仓库里的海浪视频，临时编码文件在运行后清理。包内证据、编码实测与模拟网络结果分别见对应章节。

```sh
swift examples/Architecture/FeedUpdates.swift
python3 examples/Architecture/AVSync.py
python3 examples/Architecture/Adaptive.py
python3 examples/Architecture/AdMix.py
python3 examples/Architecture/ProfileScroll.py
python3 examples/Architecture/Commerce.py
```

## 第 34 至 42 章的四组实验

| 从哪里切入 | 连着看什么 | 可直接观察的现象 |
| --- | --- | --- |
| [34 特征窗口](docs/pitaya-features-41.7.0.md) | [35 本地推理](docs/inference-41.7.0.md) → [36 重排](docs/rerank-41.7.0.md) | 迟到事件改变特征，模型有分数也可能无法提交 |
| [37 超分计算图](docs/super-resolution-41.7.0.md) | [38 Metal 纹理](docs/texture-queue-41.7.0.md) | 两条分支的内存峰值不同，GPU 完成后仍有应用引用 |
| [39 离线包](docs/package-reuse-41.7.0.md) | [40 版本切换](docs/resource-switch-41.7.0.md) | 按内容复用相同文件，安装中断后验证两个读者 |
| [41 Compose 资源](docs/compose-41.7.0.md) | [42 iOS 宿主](docs/kmp-bridge-41.7.0.md) | 模块同名资源冲突，页面重新挂载后处理旧通知 |

下面八项可以不持有原包运行。Swift 和 Objective-C 实验在 macOS 上需要 Xcode，纹理实验还需要可用的 Metal 设备。本地推理只训练合成样本。第 39 章需要本机 IPA 和 zstd，详见该章。

```sh
python3 examples/Architecture/FeatureWindow.py
swift examples/Architecture/LocalScore.swift
python3 examples/Architecture/Rerank.py
python3 examples/Architecture/SuperResolution.py
swift examples/Architecture/TextureQueue.swift
python3 examples/Architecture/SwitchPackage.py
python3 examples/Architecture/ComposeInventory.py
sh examples/Architecture/HostEvents.sh
```

## 独立 iOS 实验

每个目录都有可独立运行的 Xcode 工程、操作步骤、UI 测试和模拟器录屏。请保留仓库目录结构。前七个工程按相对路径引用 [FeedPager 的静音样片](examples/FeedPager/MEDIA.md)，AdaptivePlayback 内置同一片源的两种编码。各实验使用教学实现，包内证据与推断见对应章节。

| 章节 | 工程 | 动手验证 | 预览 |
| --- | --- | --- | --- |
| 43 | [PlayerPool](examples/PlayerPool/README.md) | 旧页面能否误停新视频？ | [录屏](examples/PlayerPool/Results/demo.mp4) |
| 44 | [MP4Explorer](examples/MP4Explorer/README.md) | 首帧字节已到，为什么还得读索引？ | [录屏](examples/MP4Explorer/Results/demo.mp4) |
| 45 | [MediaCache](examples/MediaCache/README.md) | 两块缓存为什么会连续未命中？ | [录屏](examples/MediaCache/Results/demo.mp4) |
| 46、47 | [VideoDecoder](examples/VideoDecoder/README.md) | 225 个回调为何只取出 223 帧？ | [录屏](examples/VideoDecoder/Results/demo.mp4) |
| 48、49 | [AVSync](examples/AVSync/README.md) | 画面断供后补画还是追帧？ | [录屏](examples/AVSync/Results/demo.mp4) |
| 50 | [DecodeConcurrency](examples/DecodeConcurrency/README.md) | 优先解前台，其他两路要等多久？ | [录屏](examples/DecodeConcurrency/Results/demo.mp4) |
| 51 | [VideoPreload](examples/VideoPreload/README.md) | 只预载文件和提前出画差在哪？ | [录屏](examples/VideoPreload/Results/demo.mp4) |
| 52 | [AdaptivePlayback](examples/AdaptivePlayback/README.md) | 断流后换画质，下一帧能接上吗？ | [录屏](examples/AdaptivePlayback/Results/demo.mp4) |

## 第 43 至 52 章，沿一次播放定位瓶颈

| 观察到的现象 | 阅读顺序 | 实验里要对照的量 |
| --- | --- | --- |
| 详情接管后突然停播，或者短暂显示旧图 | [43 实例归属](docs/player-pool-41.7.0.md) → [51 首帧交接](docs/first-display-41.7.0.md) | 租约、播放项身份、首帧 PTS、图层就绪状态 |
| 已经下载开头，仍然要回源 | [44 MP4 索引](docs/mp4-index-41.7.0.md) → [45 分段缓存](docs/range-cache-41.7.0.md) | 索引位置、样本字节范围、哪些块被逐出 |
| 文件读完了，输出帧还没齐 | [46 Packet 队列](docs/packet-queue-41.7.0.md) → [47 硬解回调](docs/vt-decode-41.7.0.md) | 未消费的输入、排空之前和之后的输出帧数 |
| 声音还在走，画面停了一下 | [48 主时钟](docs/audio-master-41.7.0.md) → [49 追帧](docs/frame-pacing-41.7.0.md) | 声音的实际渲染位置、目标媒体时间和选中帧 PTS |
| 下一条提前准备，当前条却卡住 | [50 解码竞争](docs/decoder-budget-41.7.0.md) → [52 弱网恢复](docs/stall-recovery-41.7.0.md) | 前台解码耗时、网络恢复耗时和剩余可播放时间 |

每篇都附有独立实验和对应版本的证据表。从仓库根目录运行，实验无需 IPA。Swift 实验使用 macOS 的 Apple 媒体框架，硬解两篇要求设备支持样本的硬件解码。C 实验需要 FFmpeg 开发库，涉及媒体探测或转码的 Python 实验需要 ffprobe 或 ffmpeg，具体命令见各篇。

## 用自己的样本复核

在安装了 Xcode 命令行工具的 macOS 上，准备 Python 3 和自己有权使用的抖音 iPhone 版 IPA。从仓库根目录运行以下命令。

```sh
mkdir -p .local
python3 inspect_ipa.py "/path/to/Douyin.ipa" > .local/ipa-report.json
```

[解析脚本](inspect_ipa.py)使用 Python 标准库、`lipo` 和 `otool`，只读取包内清单和二进制加载信息。它不运行 App、不解密、不验证签名来源。先核对报告中 `bundles` 的版本和构建号，再查看 `images` 中的依赖。完整报告包含系统库，仓库里的摘要另做了筛选和汇总。

## 补充学习资料

欢迎提交技术文章链接、可复核的统计和带版本号的勘误。请区分包内实测、公开资料和个人推断。原始 IPA、解包文件、购买记录、账号信息和完整日志请留在本地。

本项目与抖音、字节跳动和 Apple 无隶属关系。第三方软件、商标和引用文章的权利归各自权利人所有。
