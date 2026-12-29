# 抖音 iOS 41.7.0 架构学习笔记

**先看一个容易误判的地方。** [抖音团队的复盘](https://developer.volcengine.com/articles/7599494325920170027)提到如何管理大量组件，但这份 iPhone 包中只有 21 个嵌入框架，且一个 `AwemeCore` 就占主 App 解压体积的 **75.90%**。两者并不矛盾。团队可以在源码和编译阶段拆分模块，再把多个模块链接到同一个交付文件里。IPA 能告诉我们交付边界，无法给出精确的源代码模块数。

## 这份样本能说明什么

2026-12-29 通过已授权账号用 ipatool 2.8.3 从 [App Store](https://apps.apple.com/cn/app/id1142110895) 下载 iPhone 版。主包 `com.ss.iphone.ugc.Aweme`，版本 41.7.0，构建号 417015，最低 iOS 15.0。6,191 个 ZIP 条目全部通过 CRC 检查。只读取文件和 Mach-O 加载命令，未安装、运行或解密，未另做签名信任链验证。

[包内实测摘要](../evidence/aweme-41.7.0.json)包含 30 个 arm64 二进制的依赖和大小。主程序、21 个框架、8 个扩展的 `cryptid` 均为 1。独立扫描主包内文件头也发现了这 30 个 Mach-O 文件。下文只讨论包内框架之间及程序到框架的依赖，省略系统库。

### 1. 为什么能看到搜索框架，却找不到主程序到搜索的链接？

下图选取部分直接链接关系，箭头从引用方指向依赖方。上方三条指向核心库的箭头尤其重要。

```mermaid
flowchart LR
    App["Aweme · 主程序"] --> Core["AwemeCore · 1007.71 MiB"]
    Search["AWESearchFramework · 搜索"] --> Core
    Effect["EffectSDKFramework · 特效"] --> Core
    Core --> RTC["RTCLive"]
    Core --> Audio["byteaudio"]
    Core --> FF["TTFFmpeg"]
    Core --> Load["AAAWELoadManager"]
    Search --> RTC
    Effect --> FF
    RTC --> Audio
    RTC --> FF
    Audio --> FF
    Ext["6 个系统扩展"] --> Kit["AWEExtensionsFramework"]
    Kit --> SSL["boringssl"]
    Cast["AwemeBroadcastExtension"] --> Cap["RTCLiveScreenCapturer"]
    Cap --> FF
    FF --> SSL
```

- **入口很小，核心很集中。** 主程序只有 258,928 字节，直接链接的包内框架只有 `AwemeCore`。后者直接链接 17 个框架。沿主程序的加载命令递归追踪，可以到达 21 个框架中的 18 个。
- **搜索和特效都依赖核心。** 从主程序沿这些边走不到搜索、特效和扩展共享框架。搜索与特效两份二进制合计约 55.61 MiB。这个方向允许团队把功能的加载时机与启动分开。[抖音技术团队活动介绍](https://www.bagevent.com/event/8765552)提到过动态库懒加载实践。当前样本没有提供首次加载时间，也不能证明首屏一定省下 55.61 MiB 内存。
- **共享媒体能力有明确的依赖方向。** 9 个二进制直接链接 `TTFFmpeg`。例如直播与广播扩展都依赖它。复用可减少各业务分别集成媒体库的需要，也让升级影响多个入口。评审一次媒体库升级时，至少要覆盖播放、直播、录屏广播与搜索相关场景，具体哪些路径实际调用仍需测试。

**我的评估**　入口、核心和部分可选能力分开交付，有利于控制启动依赖。核心库过大带来的首要问题是难以从发布包定位体积增长的责任模块。若能拿到构建产物，我会先用 Link Map 把核心库按目标文件归因，再结合首屏实际访问的代码页决定哪些值得拆。单看体积无法判定启动慢或架构差。

### 2. 扩展为什么值得单独分析？

| 入口 | 包内直接依赖 | 可以学到的设计 |
| --- | --- | --- |
| 分享、通知服务、通知内容、WidgetKit、Widget Intents | 这 5 个扩展都只链接 AWEExtensionsFramework | 共用的扩展能力可以单独打包 |
| AWEVideoWidget | AWEExtensionsFramework、boringssl | 第 6 个复用共享扩展框架的入口 |
| 录屏广播 | RTCLiveScreenCapturer、StreamCore、TTFFmpeg、boringssl | 可以直接组合媒体能力 |
| Siri | 未见包内动态框架依赖 | 仍可能使用系统框架或静态链接代码 |

共享扩展框架只有 3.24 MiB，直接依赖的包内框架只有 `boringssl`。从这 8 个扩展中的任何一个出发，沿声明的动态链接关系都走不到 `AwemeCore`。如果自己给大型 App 做分享扩展，可以把轻量数据模型和扩展所需服务单独维护，并在构建时检查扩展是否意外引入主业务库。实际峰值内存仍要在扩展进程里测量。

### 3. 资源拆分和代码拆分一样吗？

搜索同时有 `AWESearch.bundle` 和 `AWESearchFramework.framework`。Feed 有 `AWEFeed.bundle`，却没有同名的独立框架。仅凭资源包无法定位 Feed 的代码，更无法从框架名推导它采用哪一种页面设计模式。

主 App 顶层有 254 个资源包。再计入扩展下的 13 个和框架下的 5 个，共 272 个最外层资源包。最大的 `StaticBuiltIn.bundle` 占 67.14 MiB，内有 93 个 zstd 文件，文件名与 Gecko 内置清单的 93 个键完全匹配。45 个文件名含 `lynx`，其中能看到收银台、支付和本地生活等命名线索。`OnDemandResources.plist` 另有 969 个资源包声明和 969 个标签。这支持随包内置与按需资源声明并存的判断。实际页面渲染方式、线上更新策略和命中率未知。

### 4. 体积要按同一口径比较

| 主 App 内的位置 | 解压大小 | 占主 App |
| --- | ---: | ---: |
| Frameworks 整个目录，含框架二进制及附属文件 | 1,135.17 MiB | 85.50% |
| 顶层资源包 | 169.87 MiB | 12.79% |
| PlugIns，含扩展资源 | 10.39 MiB | 0.78% |
| 主程序 | 0.25 MiB | 0.02% |
| 其他 | 11.97 MiB | 0.90% |
| 总计 | 1,327.64 MiB | 100% |

占比分别四舍五入。`AwemeCore` 已含在 Frameworks 中。主 App 内 5,447 个文件的未压缩大小之和是 1,392,129,684 字节。整份 IPA 文件大小为 1,211,582,778 字节。[Apple 查询记录](../evidence/apple-cn.json)的 `fileSizeBytes` 为 1,418,821,632。这三个数字口径不同，均无法单独代表某台设备最终的安装占用。

[返回目录](../README.md) · [下一篇 · Feed 容器与交互区](feed.md)
