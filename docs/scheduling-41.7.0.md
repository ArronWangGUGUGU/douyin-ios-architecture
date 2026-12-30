# 22 · 多线程调度，搜索结果要等封面到齐才显示吗？

用户点搜索，标题和封面地址已经返回，第一张图还没到。这时加一条下载线程能缓解排队，但决定标题能否先显示的，是提交布局的任务把谁列为了前置条件。

## 从 41.7.0 的调度器追到计时点

[构建 417015 的 25 个导入名](../evidence/scheduling-41.7.0.json)来自 AWESearchFramework。其中 19 个在 AwemeCore 核对了导出偏移，另 6 个是 libSystem 的 dispatch group 接口。按用途阅读这些名字，可以设计一条待验证的路径。

| 环节 | 可以核对的名字或后缀 | 还要测什么 |
| --- | --- | --- |
| 进入搜索 | `kAWEPageInPreloadTaskTouchSearchButton`、`AWESearchLaunchTaskManager` | 触摸、确认搜索和真正开始工作的间隔 |
| 网络回调 | `AckHitReceivedDataInNetworkThread`、`AckHitReceivedDataInSubthread`、`AckHitCompleteHandledDataInSubthread` | 回调之后，等待执行和实际处理各占多久 |
| 组织布局 | `CachalotLinkedTaskScheduler`、`ReloadCachalotStartCreateLayoutTaskTS`、`ReloadCachalotEndCreateLayoutTaskTS` | 创建布局任务的时长和执行布局的时长要各记一次 |
| 补充内容 | `AWESearchImagePrefetchTaskScheduler`、`CachalotMainLoopIdleTaskManager` | 图片是否阻塞首次提交，空闲任务是否有过期策略 |
| 更新 | `CompleteHandleReplaceDataInSubthread`、`CompleteHandleReplaceDataInMainthread` | 旧请求被新结果替代后，谁仍有权限更新画面 |

表中顺序是排查顺序。名称没有证明调度器的调用顺序、队列宽度、ACK 含义或首页也使用这条路径。包中同时引用了 `dispatch_group_notify` 和 `dispatch_group_wait`，单靠导入无法判定 UI 线程是否同步等待。抖音团队在[启动优化复盘](https://developer.volcengine.com/articles/7599494340179984426)介绍过显式组织任务依赖的做法，那里的 BootTask 属于启动场景。

## 只改一条依赖边

[Swift 实验](../examples/Architecture/Scheduling.swift)用三个 OperationQueue 分别承载布局、图片和串行提交。布局和图片是空任务，刻意暂停图片队列以控制执行顺序，无需模拟网络耗时。两种策略都让封面依赖图片与文字提交。只有第一种让文字也依赖图片。

```sh
swift examples/Architecture/Scheduling.swift
```

| 场景 | 实际事件顺序 |
| --- | --- |
| 等待图片后整卡提交 | 图片仍挂起 → 文字 → 封面 |
| 先提交确定的布局 | 文字 → 图片仍挂起 → 封面 |
| 第二种策略中途换搜索词 | 文字 → 图片仍挂起 → 丢弃旧封面 |

关键检查发生在图片队列恢复前。第一种策略下文字任务尚不具备执行条件，第二种已经提交。实验驱动代码可以等待任务结束，真实 UI 线程不能照搬这种等待。切换搜索词后，旧下载即使完成，提交前仍需检查请求代次。若同一结果页内还会复用卡片，应再校验作品 ID。

## 什么情况下可以拆开

若服务端给出可靠宽高比，可以先确定图片占位和下面卡片的位置。若必须从原图读取尺寸，先提交错误高度可能造成二次布局与滚动跳动。此时可以把读取尺寸单独列为依赖，再把完整解码放到后面。

要量化效果，可给同一任务记下入队、开始、完成、主线程提交四个时点。举例说，入队到开始增加而执行时长稳定，优先排查队列竞争。若提交仍被某张图挡住，先检查依赖关系。上述实验只验证事件顺序，没有测量抖音首屏耗时。
