# 04 实验 · 首页短视频滑动列表

打开 [FeedPager.xcodeproj](FeedPager.xcodeproj)，选择 FeedPager 和 iPhone 模拟器，按 ⌘R。首页默认播放第一条视频。[看模拟器录屏](home-preview.mp4) · [查看首页截图](home.png)

- **启动实验**　在 Xcode 的 Run → Arguments 添加 `-startup-trace`，首页会短暂显示首条视频的时间线。再加 `-startup-late` 可延后创建播放项。[启动实验与原始数据](../../docs/startup-41.7.0.md) · [批量复跑脚本](measure_startup.py)。
- **网络实验**　点左上角菜单进入“01 网络分段取数”或“02 视频预加载”。[观看 19 秒录屏](Results/network-preload.mp4) · [查看分段流程、策略参数与实测对照](../../docs/preload-41.7.0.md)。
- **预渲染实验**　点菜单中的“03 视频预渲染”，等右上角小窗就绪再上划，对比切换前后的播放器编号。[观看 18 秒录屏](Results/prerender.mp4) · [查看候选播放器如何接管播放](../../docs/prerender-41.7.0.md)。
- 上下划翻页，单击暂停或继续，双击点赞。顶部可以切换内容分类、关注和推荐，点首页回到推荐第一条。
- 点作者头像下方的加号关注，点星标收藏。“我”里能查看收藏、点赞和本地作品。“＋”通过系统文件选择器添加本地视频。
- [八段内置素材](MEDIA.md)均为静音短片。作者、计数与初始评论是示例数据，新增互动和导入内容只保留在本次运行中。没有连接抖音账号、推荐服务或发布接口。

## 滑动与播放如何配合

[HomeChrome](App/HomeChrome.swift) 把频道和底栏固定在容器上，底栏上方的可用高度才是一页。视频、作者、说明和右侧按钮属于 [VideoPage](App/VideoPage.swift)，滑动时一起移动。切换分类时清空旧窗口，再绑定新列表。每条 [FeedVideo](App/FeedVideo.swift) 自己保存互动状态，因此收藏跟随内容，控制器复用不会把收藏带到下一条。

1. **装入**　[bind](App/VideoPage.swift#L139-L167) 把首帧封面放在播放器图层下面，给附近页面提前装入本地视频，用 AVPlayerLooper 循环播放。
2. **拖动**　C 只露出一点时，B 仍然播放。松手预测只记录目标，回弹时保持 B 的进度和暂停状态。
3. **停稳**　[finish](App/PagerViewController.swift#L185-L197) 根据实际落点决定是否离开 B。切页才复位旧页、播放新页。App 失去活跃状态时暂停，重新活跃后仍尊重手动暂停。
4. **回收**　[recycle](App/VideoPage.swift#L187-L199) 停止播放，移除进度观察、循环队列和图层绑定，随后容器把控制器放回复用池。

## 打断点看一次上划

在 Xcode 的 Edit Scheme → Run → Arguments 里添加 `-pager-debug` 可以打开调试信息，用 A 到 H 标记八条视频。平常不用添加这一参数。[调试截图](reuse-at-d.png)和下文的数值来自同一次视频列表测试。计算时以 `scroll.bounds.height` 为准。

同一台模拟器，同样从 B 开始，两次都没有拖过半屏。**慢拖了 164 pt，松手后留在 B。快划只走了 160 pt，松手却翻到了 C。** 我们从这两次操作进入代码。

这里运行的是自己编写的 Swift / UIKit 工程。参考对象是火山引擎公开的 [VEPageViewController.m](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L104-L120)，固定在提交 `305daae`。抖音 41.7.0 的 [IPA 检查](../../docs/ipa-41.7.0.md)没有提供推荐页的私有源码或运行时视图树。本文把能对照的源码、教学改写和实测结果分开说明。

### 观察步骤

1. 从 A 上划到 B。看顶部的 `A#1  B#2  C#3`。字母标识内容，编号标识具体的控制器对象。
2. 向上慢拖约五分之一屏，停一下再松手。观察“露出”和“预计”是否相同。接着从 B 快划到 C。
3. 再翻到 D，留意 E 后面的编号。按 ⌘U 可以让 [XCUITest](UITests/PagerTests.swift) 重做手势并检查结果。

调试区记录最近四次事件。每行左侧是**事件发生时的实际偏移**，单位为 pt。顶部“峰值”取自最近一次窗口更新期间的 `children.count`，不代表内存峰值。

## 断点一 · 手指还没动，C 在哪里？

先在 [PagerViewController.moveWindow(to:)](App/PagerViewController.swift#L90-L133) 里 `let peak = children.count` 处打断点。启动时会停一次，滑到 B 后再停一次。第二次停下时，在 LLDB 里查看这三个值。

```text
po scroll.bounds
po mounted.mapValues { $0.number }
po children.count
```

这次模拟器的可视区域是 402 × 791 pt，第一页从 0 开始。B 的起点是 791，C 的起点是 1,582。停在 B 时，C 已经有了父控制器、视图和坐标，只是它的上沿刚好贴在视口下沿。继续拖动时，移动视口就能看见 C。

顺着 [viewDidLayoutSubviews](App/PagerViewController.swift#L42-L56) 看初始布局。它先确定滚动区域总高度 `8 × 791`，然后只挂载当前和相邻位置的子控制器。初始化和旋转期间设置尺寸、偏移都可能触发滚动回调，`adjusting` 让这个过程不会被误当成用户手势。尺寸变化时以最后确认页重新对齐。

[VideoPage.bind](App/VideoPage.swift#L139-L167) 每次重新填写内容，`number` 只在对象初始化时赋值。若在 `bind` 里也重新生成编号，观察者就无法靠编号区分“同一对象换了内容”和“新建对象”。

## 断点二 · C 露出时，B 为什么还是当前页？

在 [scrollViewDidScroll](App/PagerViewController.swift#L152-L166) 的 `neighbor = next` 处停下。这里已经经过了去重判断，只有露出的相邻页变化才会停。逐帧断在回调入口会不断打断手势。测距离和速度时请关闭暂停断点，直接读日志。

```swift
let delta = y - CGFloat(anchor) * height
let other = anchor + (delta > 0 ? 1 : -1)
let next = delta != 0 && ids.indices.contains(other) ? other : nil
guard next != neighbor else { return }
neighbor = next
```

取 B 为窗口中心，`anchor = 1`。当 `y = 955`，差值为 164，C 露出约 20.7%。此时若手指反向，`y` 减到 867，差值仍为 76。**现在还是 C 在屏幕下方。** 直到偏移回到 791，C 才完全退出。继续往回拉到 777，露出来的才是 A。首尾回弹产生的无效索引会被 `indices.contains` 挡掉。

这里需要区分四个变量。把它们都塞进一个 `currentIndex`，回弹和快速接管就难以处理。

| 变量 | 表达的事实 | 何时变化 |
| --- | --- | --- |
| `anchor` | 当前挂载窗口以谁为中心 | 越过一整页时或停稳时更新，防止连续滑动露出空页 |
| `neighbor` | 相对窗口中心，哪一侧的相邻页露了出来 | 偏移跨过中心或对齐时 |
| `predicted` | 松手时系统预计停在哪一页 | 松手时写入，新拖动或收尾时清空 |
| `selected` | 最近一次已确认的页 | 只在 `finish()` 按实际位置确认 |

这四个变量是本实验的拆法。公开实现把多项工作放在 `currentIndex`、`currentDirection` 和页面转场标志中。两套代码的关键差异见后文。

## 断点三 · 两次松手，只看当前位置会判错一次

[scrollViewWillEndDragging](App/PagerViewController.swift#L168-L176) 同时能读到两个坐标。`scroll.contentOffset.y` 是此刻的位置，[`target.pointee.y`](https://developer.apple.com/documentation/uikit/uiscrollviewdelegate/scrollviewwillenddragging%28_%3Awithvelocity%3Atargetcontentoffset%3A%29) 是系统给出的预计落点。实验只读取目标，不改写它。

下面摘自同一轮 UI 测试的 `TRACE`。事件发生时的偏移按 pt 取整。松手一栏给出代码从预计落点解析出的页名，最后一栏来自结束回调。

| 手势 | 起点 | 首次记录 C 露出 | 松手时实际位置 | 预计页 | 停稳 |
| --- | ---: | ---: | ---: | --- | --- |
| 慢拖后按住 0.4 秒再松手 | 791 | 794 | 955 | B | 791，仍为 B |
| 调用 `swipeUp()` | 791 | 809 | 951 | C | 1,582，切到 C |

把两次松手坐标都代进 `round(y / 791)`，结果都是 1。若播放器依据这个结果选择内容，第二次就会继续播放 B，而画面很快滑到 C。只据距离还推不出 UIKit 内部的速度阈值，这里也没有测量那个阈值。

预测阶段沿用[公开示例的取整方式](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L600-L620)，正数除以页高后直接截断。停稳阶段按实际位置取最近页。两种公式仅在目标对齐时天然一致。举个纯算术例子，若目标是 1,581.9 而非 1,582，截断会得 1，四舍五入会得 2。实测没有观察到这个小数误差。它说明为什么还要有最终确认。

`可预备` 只表示目标就是露出的相邻页，且已经挂载。本地播放器在挂载时已经准备好，预测时不重复创建。容器在 [finish()](App/PagerViewController.swift#L178-L197) 里用实际结果判断是否切换播放。松手后没有减速、减速结束、程序滚动动画完成都走同一个函数。若新手势打断减速，`scrollViewWillBeginDragging` 会先丢弃旧预测。

## 断点四 · 为什么 E 会拿到 A 的控制器？

在 [moveWindow](App/PagerViewController.swift#L90-L133) 中分别停在 `page = pool.removeFirst()` 和 `pool.append(page)`。从 B 切到 C 时，先命中的会是后者。等切到 D 才会第一次命中前者。

| 停稳 | 先补进来的页面 | 补完时子控制器数 | 再移出 | 最终挂载 |
| --- | --- | ---: | --- | --- |
| A | A、B | 2 | 无 | A#1、B#2 |
| B | C | 3 | 无 | A#1、B#2、C#3 |
| C | D，此时缓存为空 | 4 | A#1 | B#2、C#3、D#4 |
| D | E，复用 #1 | 4 | B#2 | C#3、D#4、E#1 |
| 回到 C | B，复用 #2 | 4 | E#1 | B#2、C#3、D#4 |

这个顺序对应 [公开实现的窗口更新](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L234-L278)。B 切到 C 时，只要 B 和 C 的对象还在 `mounted`，就跳过绑定和视图创建。D 首次进来仍然要走一次完整的创建路径。把 A 的视图移出滚动区也不等于释放它，`pool` 会继续持有 #1。

下面是需要放在一起看的两组调用。左侧完成父子关系，右侧把同一对象从原层级完整移出。只调用 `removeFromSuperview()` 会让旧子控制器仍留在父控制器的 `children` 里。

| 挂载 | 回收 |
| --- | --- |
| `addChild(page)` | `page.setVisible(false)`，如有需要先结束显示 |
| `page.bind(...)`，按内容索引设置 frame | `page.willMove(toParent: nil)` |
| `scroll.addSubview(page.view)` | `page.view.removeFromSuperview()` |
| `page.didMove(toParent: self)` | `page.removeFromParent()`，然后入池 |

**试着推演一个错图问题。** A 发起封面请求，#1 离屏入池，随后绑定给 E。此时 A 的请求才返回。如果闭包只捕获了 `weak self`，#1 仍然活着，旧封面就可能覆盖 E。真实图片加载应在回收时取消旧请求，回调写入前核对内容 ID 和绑定代次。当前封面取自本地资源，未模拟网络。

## 回到 Objective-C 源码，哪些地方做了不同的选择？

最值得逐行对照的是一次**露出 C 又回到 B**的手势。沿下面的顺序跳读，同一个 C 会先收到进入事件，后来却没有成为最终页。

1. [第 535–579 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L535-L579)按相对偏移的符号选相邻页。向 C 侧拖时，若还未转场，B 和 C 分别开始离开与进入的外观转场，`veTransitioning` 标记已经开始。方向不变时可以绕开重复启动。
2. [第 580–597 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L580-L597)把进度限制到 1 再通知代理。内部仍用原始进度判断，恰好等于 1 只置位 `shouldChangeToNextPage`，超过 1 则可以立即推进。注意这里的 `progress` 来自绝对值除以正页高，后面的 `progress < 0` 分支在正常尺寸下走不到。不能指望它处理手指反向。
3. [第 600–620 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L600-L620)查找预计目标。预计仍在 B 时，目标与当前页相同，跳过提前通知。若预计到 C 且 C 正在转场，示例会手动触发 C 的 `viewDidAppear` 并暂时关闭平移手势。跟进 [VEShortVideoCellController](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L45-L84)，可以看到这个通知如何进入 `playerStart`。
4. [第 630–651 行](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L630-L651)分流结束事件。若进度始终低于 1 且没有残留跨页标志，回到 B 的减速结束不会走跨页分支。方向仍有值时会进入 [\_finishScroll](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L491-L527) 对齐 B。若确实完成跨页，则继续看 [\_shouldChangeToNextPage](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L453-L489) 如何更新索引并恢复手势。

实验有意把“露出、候选、确认”分开。子控制器只在视口相交状态改变时，通过 [VideoPage.setVisible](App/VideoPage.swift#L35-L40) 成对转发外观事件。它不手动调用 `viewDidAppear`，也不锁住手势。这遵循 [Apple 对自定义容器的外观转场要求](https://developer.apple.com/documentation/uikit/uiviewcontroller/beginappearancetransition%28_%3Aanimated%3A%29)。它让我们能单独检验滚动逻辑，也意味着实验无法验证公开示例的提前起播收益。

## 怎么验证

在仓库根目录运行下列命令。设备名可以换成本机安装的 iPhone 模拟器。工程已包含共享 Scheme，App 最低部署版本为 iOS 15，UI 测试目标为 iOS 17。

```sh
xcodebuild test -project examples/FeedPager/FeedPager.xcodeproj \
  -scheme FeedPager -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -parallel-testing-enabled NO
```

2026-12-30，Xcode 27.2、iOS 27.2、iPhone 18 Pro 模拟器，最终整组 5 个 UI 测试通过。首轮翻页测试首次上滑后仍停在 A，后续页码断言连带失败。未修改代码或断言，同一构建单独复跑和整组复跑都通过，首次手势未生效的原因尚未确定。日志中的 `TRACE` 来自界面状态，具体偏移会随设备和手势变化。

- `testHomeVideoFeed` 使用默认首页，检查播放进度变化、暂停和继续、双击点赞、收藏、关注、回滑复用与频道切换。
- `testPagingAndReuse` 检查 A → B、C 部分露出后回弹、B → C → D → C，以及每次的对象编号与挂载峰值。
- `testEdgesAndSizeChange` 检查首尾越界回弹、连续翻至 H、旋转后宽度大于高度且 H 仍可见，再回到 G。
- `testRangeAndPreload` 检查 HTTP 206 分段、预载命中的实际读取量、清缓存后重新取数、增加延迟后快速切页取消请求及退出实验。
- `testPreRenderHandoff` 检查候选首帧、播放器编号交接、播放时间推进、回滑丢弃与仅预载对照。

本轮没有覆盖减速中再次触摸、边拖边删数据、导入文件、系统分享、评论发送或真机帧耗时。这里的索引只在固定列表下代表同一条内容。若要支持插入和删除，需要按稳定 ID 恢复所选内容，见[列表修改与选页](../../docs/feed.md)。

[回到滑动容器分析](../../docs/scroll-container.md) · [回到目录](../../README.md)
