# 43 · 播放器实例池，上一页还握着播放器怎么办？

[打开 PlayerPool 独立工程](../examples/PlayerPool/README.md) · [看模拟器录屏](../examples/PlayerPool/Results/demo.mp4)

A 正在播放，B 在准备。用户快速划到 C，应用把 B 的播放器交给 C。片刻后 B 的页面退出，照常调用 pause 和清空播放项。若 B 保存的只是一个播放器指针，指针依然有效，被清空的却是 C。

## 先分清三种“复用”

[41.7.0 构建 417015 的记录](../evidence/player-pool-41.7.0.json)包含两个方向的依赖。搜索框架从 AwemeCore 引入场景配置、场景管理器、播放控制器、视频配置和预加载器。AwemeCore 又引用 AVPlayer、AVPlayerItem、AVPlayerLayer、队列播放器、循环器与 NSMapTable。包内 optimize_re_create_player_code 的值是 0。压缩字典能定位 player_created_t 和 simplify_player_init，但没有交代对象数和保留时长。

| 要验证的事情 | 最小观测 | 容易误判的例子 |
| --- | --- | --- |
| 页面复用 | 控制器或视图身份 | 同一控制器可以在绑定新作品时重新建播放器 |
| 引擎复用 | 播放器实例身份 | 同一个 AVPlayer 更换 currentItem 后仍需重新准备 |
| 播放项交接 | 播放器、播放项、源版本同时连续 | 即便三者相同，显示层重新挂载后也可能暂时没有可见画面 |

这组包内引用没有把 NSMapTable 与某个播放器工厂直接连接起来。要查具体的缓存策略，可以进一步读公开代码，再用独立实验验证设计取舍。

## 逐行看火山引擎示例的池

固定到 VEVodDemo-iOS 的提交 `305daae`，以下行号均指该示例。它使用 TTVideoEngine，不能直接当成抖音源码。

1. [第 20 至 37 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/EnginePool/VEVideoEnginePool.m#L20-L37)创建单例，初始化锁和弱键弱值映射。单例长寿命不意味着引擎也长寿命。按 [NSMapTable 的弱引用语义](https://developer.apple.com/documentation/foundation/nsmaptable/weaktoweakobjects%28%29)，最后一个强持有者离开后，不能指望这张表留下可播放的实例。
2. [第 40 至 74 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/EnginePool/VEVideoEnginePool.m#L40-L74)中，有效 uniqueId 的分支先根据开关取预渲染引擎，未命中再查普通映射，最后创建。锁覆盖查找和登记，回调宏的调用位置也在解锁之前。正文没有证明回调必然重入，若移植时回调会同步归还引擎，应把外部调用移出临界区。
3. [第 77 至 83 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VEPlayerKit/Classes/PlayerCore/EnginePool/VEVideoEnginePool.m#L77-L83)按标识移除条目。移除索引不能代替停止时间观察、取消循环和断开显示层，相关回收过程见[第 23 章](memory-41.7.0.md)。

## 让旧回调真的晚到一次

[Swift 实验](../examples/Architecture/PlayerPool.swift)先保留键、释放临时 AVPlayer，确认弱映射取不到旧值。接着故意采用容量为二的强持有池，以便验证一条更严格的约束。每次取得槽位都生成新的「槽号、序号」，外部归还时同时检查两者。所有切换在主线程串行执行。

```sh
swift examples/Architecture/PlayerPool.swift
```

| 操作 | 槽 0 | 槽 1 | 结果 |
| --- | --- | --- | --- |
| A 占前台，B 占候选 | A#1 | B#1 | 两个独立播放器 |
| 请求 C 并误用前台图层 | A#1 | B#1 | 拒绝覆盖另一槽的图层 |
| C 取得候选位 | A#1 | C#2 | 保留 B 的播放器，换掉播放项 |
| B#1 迟到归还 | A#1 | C#2 | 序号不符，拒绝 |
| A 尚未退场，C 尝试上前台 | A#1 | C#2 | 拒绝第二个前台所有者 |
| A 归还，C 转正 | 空闲 | C#3 | 保留同一个播放器和同一个播放项，只换显示层 |
| C#2 迟到归还 | 空闲 | C#3 | 即使作品相同，旧候选也无权停止前台 |
| C#3 连续归还两次 | 空闲 | 空闲 | 只第一次生效 |

本机用三段仓库视频实际绑定 3 次播放项。两次过期归还和一次重复归还均被拒绝。最关键的是 C#2 到 C#3，若只用作品 ID 检查，第二个迟到回调仍会误伤前台。

## 哪些指标需要分开记录

候选转正时可同时记录源版本、槽号、序号、播放项身份、解码就绪和首次显示时间。只统计拿到旧播放器的次数，会把换源和完整交接合并成一个命中率。实验仅验证引用和所有权，未请求出声、未等待首帧。两槽是便于复现抢占的教学参数，不能据此推算抖音池容量。
