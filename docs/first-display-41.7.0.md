# 51 · 播放器预热后，首帧能直接上屏吗？

[打开 VideoPreload 独立工程](../examples/VideoPreload/README.md) · [看模拟器录屏](../examples/VideoPreload/Results/demo.mp4)

[第 7 篇的模拟器录屏](../examples/FeedPager/Results/prerender.mp4)里，候选小窗能变成全屏视频。把录屏停在切换那一刻，画面很难告诉你它是封面、提前取出的像素，还是继续工作的播放器图层。这次把三者拆开，专门检查“现在可以撤封面了吗”。

## 抖音有哪些可能的画面来源

在 [41.7.0 的引用表](../evidence/first-display-41.7.0.json)里，AWESearchFramework 从 AwemeCore 导入 IESVideoPreloader、AWEDPlayerFeedPlayerViewController 和 AWEDPlayerVideoConfig。沿着依赖继续查 AwemeCore，可以找到几条能力不同的路径。

* AVAssetImageGenerator 可以单独生成静态图。哪怕第一眼看到的图与视频一致，播放器仍可能在准备。
* AVPlayerItem 与 AVPlayerLayer 可以让同一播放项继续为图层供图。保留图层时，切换页面可以只改视图归属。
* AVPlayerItemVideoOutput 可以取像素。包里也有 CADisplayLink 和 AVSampleBufferDisplayLayer，但这些符号无法证明首页把它们串成了自绘链路。

压缩字典里的 duration_first_video_package、duration_first_video_decode、first_frame_render_end 分别是查找首包、解码、渲染指标的线索。字典没有起止点定义，三个数不能直接相加。配置 feed_play_cost_cut 的包内值为 0，线上分组和实际代码分支均未知。

## 从播放项到第一张图，逐层验收

[Swift 实验](../examples/Architecture/FirstDisplay.swift)在 Mac 上创建静音 AVPlayer 和一个 360 × 640 的离屏 AVPlayerLayer。先让预览父层持有它，随后迁到详情父层。整个过程没有窗口。运行 `swift examples/Architecture/FirstDisplay.swift`。

| 检查点 | 程序具体检查什么 | 这个信号还缺什么 |
| --- | --- | --- |
| 播放项可用 | item 与 player 均为 readyToPlay | 层是否有图，能否取像素 |
| 预热完成 | [preroll](https://developer.apple.com/documentation/avfoundation/avplayer/preroll%28atrate%3Acompletionhandler%3A%29) 成功返回，速率仍为 0 | 当前页面是否还要播放这个 item |
| 像素到达 | 从 [VideoOutput](https://developer.apple.com/documentation/avfoundation/avplayeritemvideooutput) 复制缓冲，核对 PTS 和宽高 | 播放器图层是否已经准备好 |
| 图层就绪 | [isReadyForDisplay](https://developer.apple.com/documentation/avfoundation/avplayerlayer/isreadyfordisplay) 为真 | 是否在窗口内、是否被封面挡住、屏幕何时刷新 |
| 开始推进 | 调用 play 后媒体时间越过 80 ms | 屏幕究竟显示了哪张图 |

程序同时装两个观察出口，方便比较同一项的状态。若产品只用系统图层，可以直接观察图层。为了撤封面额外复制 BGRA 像素会增加成本，720 × 1280 按每像素 4 字节计算，紧密排列一张约 3.52 MiB。

## 五轮里，readyToPlay 到底意味着什么？

每轮两次创建预览，其中第二次交接后还会换一个新播放项。五轮合计 10 个初始项、5 个替换项。程序约每 5 ms 轮询一次，在观察到播放项可用后立即记录图层和新像素状态，随后才请求预热。

| 图层可显示 | 时间 0 有新像素 | 初始项次数 | 替换项次数 |
| --- | --- | ---: | ---: |
| 否 | 否 | 6 | 1 |
| 否 | 是 | 1 | 1 |
| 是 | 是 | 3 | 3 |
| 是 | 否 | 0 | 0 |

同一文件也会出现三种组合。两次属性读取之间系统仍在运行，表格只是采样结果，无法推出固定的回调顺序。预热成功后这 15 次都观察到图层就绪和新像素，实际复制出 720 × 1280、PTS 为 0 的画面。这组观测没有测量预热能节约多少时间，先前就已就绪的样本也包含在内。

这里还有个容易误判的细节。复制后立即查询同一输出的同一时刻，15 次 hasNewPixelBuffer 都变回 false，图层仍为 true。它回答的是这个输出还有没有新图可取。拿它持续控制封面显隐，消费掉第一帧后就可能把封面重新盖回去。

## 同一图层搬到详情，旧图还能用吗？

第一组只迁移图层。程序验证图层父节点变了，player 与原 item 的对象身份仍然相同，接受旧像素。第二组仍保留 player 和 layer，但以同一 URL 重建 item。即使像素尺寸、时间戳和文件都相同，旧项也未通过身份检查。两组各 5 次都推进到 80 ms 以后。

真实列表还会在同一个 item 上 seek，或把同一条视频重新绑定给另一个页面。此时要把[第 43 篇的租约](player-pool-41.7.0.md)和目标时间也纳入检查。页面接管时先核验归属，再检查新目标是否已有可用画面，未满足就继续留封面。旧预热回调晚到时只释放自己的资源。

最后还差一次可见性验证。给测试视频烧入帧号，让封面带独立标识，同步记录接管、撤封面、图层就绪与屏幕录制中第一个无遮挡帧，才能区分首帧已经准备好、残留上一条画面和真正无黑帧切换。本篇未测真机合成，也没有证据断言抖音采用了其中某条具体路径。
