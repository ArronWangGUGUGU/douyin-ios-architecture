# 23 · 内存治理，页面进了复用池，视频还在吗？

一个页面划出屏幕后，控制器可能留在池里，播放器可以继续复用，上一条视频的播放项却应该有明确的释放条件。要定位内存上涨，至少要分别数页面、播放项和帧缓冲。

## 41.7.0 里能看到哪些回收信号

[构建 417015 的导入对照](../evidence/memory-41.7.0.json)把搜索侧的对象和 AwemeCore 的系统依赖分开列出。

| 位置 | 直接证据 | 能继续追问什么 |
| --- | --- | --- |
| 搜索 → AwemeCore | `AWESearchElementReusePool`、`YYMemoryCache`、Swift 的 `prepareForReuse` | 同一个元素再次绑定前，旧任务、图片和订阅谁来清理 |
| 搜索 → AwemeCore | `MemoryBalanceRealTimeDangerLevelSecondaryNotification` 与 `...TopNotification` | 可区分两个通知名，阈值、触发顺序和订阅方未知 |
| 搜索和核心库 → UIKit | `UIApplicationDidReceiveMemoryWarningNotification` | 系统告警与业务信号是否走相同清理路径 |
| AwemeCore → libSystem、CoreVideo | 可用内存查询、内存压力源、`CVPixelBufferPoolCreate` 和 `CVPixelBufferPoolFlush` | 什么时候停止准备新帧，谁还持有已分配的帧 |

搜索还引用了播放器控制器和预加载器。并没有看到元素复用池保存播放器的证据，也不知道哪些视频路径使用了上述像素缓冲池。下面用仓库自己的播放器做验证。

## 先数页面，再看对象

[FeedPager 的 moveWindow](../examples/FeedPager/App/PagerViewController.swift#L90-L132)先补齐目标页与相邻页，再卸载旧页。假设都在列表内部，每次移动期间同时挂载的页数等于新旧窗口的并集大小。

| 中心变化 | 新窗口 | 回收前峰值 | 回收后挂载 |
| --- | --- | ---: | ---: |
| 首次到 1 | 0、1、2 | 3 | 3 |
| 1 → 2 | 1、2、3 | 4 | 3 |
| 2 → 4 | 3、4、5 | 5 | 3 |
| 4 → 1 | 0、1、2 | 6 | 3 |

这是按源码顺序重放的集合模型。一次跨三页才会出现最后一行，连续逐页滚动不能按六页估算。先挂后卸保证新视图提前就位，同时抬高切换峰值。若盲目颠倒顺序，还要检查过渡中是否出现空白。

[VideoPage.recycle](../examples/FeedPager/App/VideoPage.swift#L187-L199)会停止播放、移除时间观察者、停掉循环器、断开显示层，再清空播放队列。之后控制器才进入复用池。只调用 pause 不能代替这些操作。

## 让一个回调多活一会儿

```sh
swift examples/Architecture/Memory.swift
```

[实验](../examples/Architecture/Memory.swift)在 macOS 用同一个 AVQueuePlayer 两次加载仓库中的海浪视频，等播放项真实进入 readyToPlay。两次都暂停、断开 AVPlayerLayer、清空播放队列，并通过弱引用观察旧播放项。特意保留了一个等待后续调用的闭包。

* 第一次闭包强引用播放项。队列已经为空，旧项仍存活。清掉回调后，弱引用才变空。
* 第二次闭包弱引用播放项。回调还保存着，旧项已释放。两轮播放器身份相同。

这能复现“池大小没变，旧内容却被回调留住”。它没有证明 [AVFoundation](https://developer.apple.com/documentation/avfoundation/avplayer) 或系统缓冲随对象同步归还物理内存。要进一步确认，在连续滑动、停留、收到压力信号三个位置同时记录活跃播放项、候选解码任务、图片像素成本和进程内存曲线。若对象数已回落而内存仍高，可按 [Apple 内存分析课程](https://developer.apple.com/videos/play/wwdc2018/416/)的思路继续分解图片与其他分配。
