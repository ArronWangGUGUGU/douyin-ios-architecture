# 10 · 搜索卡片进详情，究竟交接了什么？

[第 08 章](search-41.7.0.md)确认搜索框架引用了核心库的播放器相关类型。现在把问题缩到一个动作。搜索结果正在播放，点进详情后进度继续走。光凭这个现象，能认定同一个播放器被搬过去了吗？

## 先把三种复用拆开

把 41.7.0 的搜索导入名逐一反查到核心库的导出偏移，得到[符号对照表](../evidence/handoff-41.7.0.json)。这里有三组容易混淆的证据。

| 边界 | 搜索框架实际引用 | 能排除的误读 |
| --- | --- | --- |
| 卡片视图与过渡 | `AWESearchElementReusePool`、`AWETransitionManager`、`awe_transition_snapshot_opt` | 复用池名没说存的是播放器。即便过渡使用快照，照片也可以暂时盖住下方正在创建的视图 |
| 业务状态与资源 | `AWEAwemeModelSetDCSearchBehaviorContext` 与对应读取名、`AWESearchFeedVideoPlayAddrUriRecorder` | 有上下文和播放地址记录相关接口，地址相同不能说明播放项相同 |
| 播放场景与观测 | `AWEDPlayerSearchSceneManager`、`AWEDPlayerFeedPlayerViewController`、`AWEPlayVideoStatusChecker` | 场景管理、承载视图、状态检查分别有符号，未见这些实例的创建或释放时点 |

另有两个很有用的统计名，分别以 `ScrollPlay` 和 `ClickTransitionCost` 结尾。评估时应分开量滚动预览和点击转场。若点击动画很顺，动画结束后卡片的最后一帧仍停了半秒，单看转场时间会漏掉等待。包内没有这两个指标的起止定义。

## 用两个真的 AVPlayer 构造反例

从仓库根目录执行 [SearchHandoff.swift](../examples/Architecture/SearchHandoff.swift)。它使用 macOS 的 AVFoundation 和随包海岸样片，静音运行，无需模拟器。

```sh
swift examples/Architecture/SearchHandoff.swift
```

先把预览播过 0.8 秒，暂停并保留检查点。第一组直接把原对象交给详情。第二组对同一文件创建新播放器，使用[精确定位接口](https://developer.apple.com/documentation/avfoundation/avplayer/seek%28to%3Atolerancebefore%3Atoleranceafter%3Acompletionhandler%3A%29)回到检查点。每组都要从检查点再向前走过 150 ms 才算完成。

| 本机一次实测 | 同一 AVPlayer | 同一 AVPlayerItem | 定位误差，整毫秒 |
| --- | --- | --- | ---: |
| 直接传对象 | 是 | 是 | 0 |
| 新建后定位 | 否 | 否 | 0 |

误差取绝对值后向下取整。脚本断言误差小于 40 ms，并用 `===` 分别检查两层对象。实验说明进度连续的两种实现都成立。它没有渲染界面，也不对比解码性能。另有一种组合值得检查，原播放器可以[替换播放项](https://developer.apple.com/documentation/AVFoundation/AVPlayer/replaceCurrentItem%28with%3A%29)。所以只记录播放器地址也会漏掉一次重新准备。

## 转场取消和列表变化怎么处理？

假设用户从第 0 行的海浪视频进入详情。转场过程中，列表顶部插入了一张咖啡卡片。此时回退应查找海浪的稳定 ID。脚本验证它移动到了第 1 行，并检查删除后查找会失败。教学设计中，可以按下面的规则分配播放权。

| 事件 | 卡片与详情的操作 | 要防止的问题 |
| --- | --- | --- |
| 进入详情 | 保存作品 ID、资源版本、时间与本次交接编号，卡片保留占位画面 | 位置被复用后借错对象 |
| 动画确认 | 详情接手播放与声音，旧页面解除监听 | 两个页面同时推进、重复计播放量 |
| 交互式返回取消 | 保持详情持有播放权，作废本次返回的异步结果 | 取消后两边都暂停 |
| 返回完成 | 在最新列表查 ID，资源版本变化时重新准备，已删除时释放 | 旧回调写进新卡片 |

这张表是可验证的设计方案。要确认抖音采用哪一支，需要同一次转场前后的作品 ID、实例标识、播放项标识、图层宿主、媒体读请求和画面时间。即使三层对象相同，也不能由此断言硬解会话完全没有重建。

复核包内名称时，在 `Payload/Aweme.app` 内运行下面两条命令，对照完整符号名。

```sh
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework | grep -E 'SearchSceneManager|PlayAddrUriRecorder|ElementReusePool|ClickTransitionCost|ScrollPlay'
xcrun dyld_info -exports Frameworks/AwemeCore.framework/AwemeCore | grep -E 'SearchSceneManager|PlayAddrUriRecorder|ElementReusePool|ClickTransitionCost|ScrollPlay'
```

[回到目录](../README.md) · [对照预渲染的图层接管](prerender-41.7.0.md)
