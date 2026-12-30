# 04 对照 · 火山引擎公开示例如何管理滑动页面

本文分析的是公开示例。抖音 41.7.0 的类继承关系、模块引用和优化配置见[从 IPA 查首页滑动实现](feed-ipa-41.7.0.md)。

打开[配套工程 · 首页短视频滑动列表](../examples/FeedPager/README.md)就能上下滑动视频。要观察页面编号、预计落点和实际回收顺序，可在 Xcode 的启动参数中加入 `-pager-debug`。

从 B 往上拖，C 已经露出半屏。手指往回拉，最后仍停在 B。这一趟里，C 需要有画面，需要跟着手指走，但用户可能从没打算看它。**谁决定 C 什么时候创建、什么时候有资格播放、什么时候可以被复用？** 这三个决策，才是选容器时值得比较的地方。

先核对标题里的前提。**目前没有证据证明抖音 iOS 41.7.0 的推荐流排除了 `UICollectionView`，也没有找到团队给出的弃用理由。** [这份 IPA 的静态检查](ipa-41.7.0.md)能看见框架依赖，无法看见首页运行时的视图树。[抖音团队的推荐 Feed 复盘](https://developer.volcengine.com/articles/7599221804086853673)在讲历史上的卡片接入和监控时，提到了 `tableView` 的代理方法和 `FeedTableVC`。这说明特定时期的工程背景，不能据此指定今天的底层控件。

能逐行读的是火山引擎 [VEVodDemo-iOS](https://github.com/volcengine/VEVodDemo-iOS/tree/305daae8346f0a2d7d9a66d82549df8e6aa47506)。同一个提交里就有两种短视频列表。

| 公开示例 | 谁负责页面复用 | 谁决定从 B 切到 C |
| --- | --- | --- |
| [Swift 版](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VEVodPlayerAPIExample/VEVodPlayerAPIExample/BestPractice/ShortVideoSwiftViewController.swift#L19-L32) | `UITableView` 复用整屏高的 cell | [停止拖动且无减速，或减速结束](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VEVodPlayerAPIExample/VEVodPlayerAPIExample/BestPractice/ShortVideoSwiftViewController.swift#L94-L125)后，业务层查当前页并播放 |
| [Objective-C 版](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L74-L112) | `VEPageViewController` 在 `UIScrollView` 上自行复用子控制器 | 容器跟踪转场，在满足条件时提前通知目标页，另行更新当前索引 |

下文沿第二条路径读代码。可以从中分析自建容器的收益和代价，不能把示例的实现归给抖音线上版本。

## 一、整屏吸附这件事，UIKit 已经做了

[UICollectionView](https://developer.apple.com/documentation/uikit/uicollectionview) 继承自 `UIScrollView`。打开 [isPagingEnabled](https://developer.apple.com/documentation/uikit/uiscrollview/ispagingenabled) 后，系统按滚动视图自身的尺寸分页。火山示例[创建滚动视图](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L297-L312)时也打开了这个开关，同时启用方向锁、关闭自动内边距调整。手指跟随、惯性减速和按屏吸附都沿用系统能力。

用 `UICollectionView` 做同样的分页，可以从下面的配置开始。假设单组纵向列表，没有头尾视图，外层决定可视区域，内部不额外留边。

```swift
import UIKit

@MainActor
func configurePages(_ list: UICollectionView, layout: UICollectionViewFlowLayout) {
    list.contentInsetAdjustmentBehavior = .never
    list.contentInset = .zero
    list.isPagingEnabled = true
    list.isDirectionalLockEnabled = true
    layout.scrollDirection = .vertical
    layout.sectionInset = .zero
    layout.minimumLineSpacing = 0
    layout.minimumInteritemSpacing = 0
    layout.estimatedItemSize = .zero
    if !list.bounds.isEmpty, layout.itemSize != list.bounds.size {
        layout.itemSize = list.bounds.size
    }
}
```

传入列表实际使用的布局，等容器完成布局后调用。尺寸改变时，按内容 ID 找回原页，再用新高度对齐。这里最容易踩坑的是**页间距**。假设可视高度为 844 pt，单元格也高 844 pt，却留了 10 pt 行距。系统第一站停在 844，第二个单元格从 854 开始。越往后偏差越大。先让相邻页起点的距离等于可视高度，再考虑手势调参。

## 二、自建容器接管的是哪部分工作

示例把一条视频当作一个子控制器。`VEShortVideoViewController` 提供数据和页面工厂，`VEPageViewController` 管理坐标、挂载和回收，`VEShortVideoCellController` 绑定一条视频。名字里有 Cell，实际加入的是父子控制器层级。

### 一条长滚动区域，只挂载附近几页

[内容高度](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L371-L395)等于条数乘页高。[挂载页面](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L171-L198)时先按索引找已有控制器，没找到才向数据源要。接着建立父子关系，把视图放到 `y = index × H`，加入滚动视图，完成挂载。

以五条视频、页高 844 pt 为例，整个内容区域高 4,220 pt。下图每列代表一个固定位置。

```text
内容        A       B       C       D       E
起点 y      0      844     1688    2532    3376
停在 B     #1      #2      #3       ·       ·
停在 C      ·      #2      #3      #4       ·
停在 D      ·       ·      #3      #4      #1
```

`#1` 到 `#4` 是为方便追踪而编的控制器编号，点表示该位置目前没有挂载页面。B 滑到 C，C 的起点始终是 1,688。滚动区域没有被重置回中间一格。变化的是哪些位置拥有真实视图。

### 为什么只有三个相邻位置，却出现了第四个控制器？

看 [setCurrentIndex 的执行顺序](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L234-L278)。假设只有一种复用类型，起初缓存为空。

1. **B → C**。容器先要 C、B、D。C 和 B 原地保留，D 此时还拿不到 A，于是新建 #4。短暂同时挂着 A、B、C、D。
2. **回收 A**。新窗口凑齐后才[移除旧页面](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L201-L216)。A 的视图离开层级，#1 按复用标识放进缓存，依然占用内存。
3. **C → D**。需要 E 时，[数据源](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L79-L88)从[缓存取出](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L334-L343) #1，有 `prepareForReuse` 就先调用，再把 E 的数据绑定给它。

在列表中段翻一页，两个页面可以沿用，通常只需补一个。代价是第一次补页仍可能在切页时创建新控制器。**停稳后挂载几页、总共创建过几个控制器、缓存里留了几个、几个播放器正在工作，要分别统计。** 同样假设缓存为空，若从一组三页直接跳到完全不相交的另一组三页，先补后收会让六页短暂共存。

### 用 Swift 验证一次复用顺序

这个独立模型只模拟同一种复用标识、数据顺序固定时的窗口更新。把代码存成 `Window.swift`，运行 `swift Window.swift`。整数代表对象身份，输出按内容索引排序。

```swift
struct Window {
    var mounted: [Int: Int] = [:]
    var spare: [Int] = []
    var created = 0

    mutating func move(to page: Int, count: Int) {
        precondition((0..<count).contains(page))
        let wanted = [page, page - 1, page + 1].filter { (0..<count).contains($0) }
        for index in wanted where mounted[index] == nil {
            if spare.isEmpty {
                created += 1
                mounted[index] = created
            } else {
                mounted[index] = spare.removeFirst()
            }
        }
        let peak = mounted.count
        for index in mounted.keys.sorted() where !wanted.contains(index) {
            if let id = mounted.removeValue(forKey: index) { spare.append(id) }
        }
        print(mounted.keys.sorted().compactMap { mounted[$0] }, peak, spare)
    }
}

var window = Window()
for page in [0, 1, 2, 3] { window.move(to: page, count: 5) }
```

| 停靠页 | 挂载的对象编号 | 本次挂载峰值 | 缓存 |
| --- | --- | --- | --- |
| A | 1、2 | 2 | 空 |
| B | 1、2、3 | 3 | 空 |
| C | 2、3、4 | 4 | 1 |
| D | 3、4、1 | 4 | 2 |

这里能验证对象分配的先后顺序。实际内存还受视图、图片和解码器影响，不能拿对象个数换算。

## 三、滑到一半又拉回，C 到底算不算出现过？

这是自建容器最难写对的部分。示例[关闭了系统对子控制器外观事件的自动转发](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L104-L131)，自己决定何时通知页面进入和离开。按一次手势顺序读，能看到三种不同的判断。

**拖动时，判断哪一页正在露出来。** [scrollViewDidScroll](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L531-L597) 用当前位置减去当前页起点，取差值的符号判断相邻页，用绝对值除以页高得到进度。B 的起点是 844，滚到 1,100 时，C 露出 256 pt，约占 30.3%。容器在切入这个方向时让 B 开始退场、C 开始进场。C 可以在 [viewWillAppear](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L45-L61) 准备封面。

这里的“方向”有一个微妙之处。假设手指折返，偏移量从 1,100 降到 950。C 还露着 106 pt，差值仍为正。手指已经反向，**当前页旁边露出的仍是 C**。如果一反向就按瞬时速度把准备对象换成 A，这时会撤掉还在屏幕里的 C。示例用相对位置区分两侧，越过 B 的起点才进入 A 侧。

**松手时，判断系统预计会停在哪一页。** UIKit 通过 [targetContentOffset](https://developer.apple.com/documentation/uikit/uiscrollviewdelegate/scrollviewwillenddragging%28_%3Awithvelocity%3Atargetcontentoffset%3A%29) 给出预计落点。[示例读取该值](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L600-L620)，除以页高后转为无符号整数。这里假设目标已对齐到整页，没有另写速度阈值。

| 仍从 B 出发 | 预计落点 | 代码会做什么 |
| --- | --- | --- |
| 松手后回弹 | 844，仍为 B | 目标等于当前页，跳过提前通知 C 的分支 |
| 松手后翻页 | 1,688，目标为 C | 若 C 已挂载且处于转场中，直接触发 C 的 `viewDidAppear`，并暂时禁用平移手势 |

**滚动收尾时，更新实际页。** [进度超过一页时](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L580-L597)可以在滚动途中推进索引。普通减速结束后，代码先检查是否已跨页，方向仍未清空时再走 [\_finishScroll](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L491-L527)，按实际偏移除以页高加 0.5 后取整。注意[无减速结束和程序动画结束](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L630-L651)只调用 `scrollViewDidStopScroll`，它有跨页标志才推进。不同结束路径值得分别测。

### 我会改掉示例的哪一段

C 的 [viewDidAppear 会调用 playerStart](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoCellController.m#L50-L84)。提前发送这个事件能让起播请求与剩余减速时间重叠，但把“预计会选中”与“页面已经出现”绑在了一起。Apple 在 [自定义容器的外观转场文档](https://developer.apple.com/documentation/uikit/uiviewcontroller/beginappearancetransition%28_%3Aanimated%3A%29)里明确要求通过转场 API 通知子控制器，避免直接调用这些生命周期方法。示例还暂时禁用手势，连续快划时要验证下一次触摸能否及时接管。

我会保留提前准备的时机，把播放决策单独写出来。即使换成 `UICollectionView`，下面这组规则也适用。

- **只露出 C**。准备封面和可取消的资源请求，B 仍持有声音。C 的出现回调不计一次有效观看。
- **预计停在 C**。按内容 ID 记录候选，可提前准备静音首帧。新手势开始时撤销旧候选，旧请求回来要同时核对内容 ID 和本次绑定序号，防止 #1 已显示 E 却收到 A 的封面。
- **确定落点**。无减速松手、减速结束、程序动画完成，都进入同一个确认函数。用视口中心和最新数据找到内容 ID。仍是 B 就撤销候选，变成 C 才交接声音。相同 ID 重复确认不重启。若 C 在滑动期间被删，按[列表删除规则](feed.md)重新选页。

这个方案优先保证折返时不串音。等到落定才交接声音，可能比示例的提前起播晚一点。两者的差异可以用[上一篇的时序](scroll-and-playback.md)测量。

## 四、性能收益具体来自哪里？

[抖音工程师的滑动性能复盘](https://developer.volcengine.com/articles/7599494325920170027)记录了几类真实开销。滚动时访问一个懒加载控制器的 `.view`，可能连带触发整个页面初始化。拖动中首次读取偏好设置也会增加耗时。还有业务在 `willDisplayCell` 里遍历大数组做字符串匹配。换了容器，这些操作照样会占用主线程。

对照示例，我会重点检查三个位置。

| 位置 | 示例做法 | 仍需检查的成本 |
| --- | --- | --- |
| 拖动回调 | 重复滚动时计算相对位置，切入另一侧才启动相邻页转场 | 进度代理仍频繁触发，避免在里面反复创建视图、查找全表或刷新布局 |
| 翻页 | 相邻控制器已挂载，平移一页只补远端缺页 | 补 D 时首次加载 D 的视图，可能把耗时移到 C 的收尾帧。分别测首次翻页和复用命中 |
| 接近末尾 | [每批 10 条，剩余不超过 2 条](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L21-L25)、[往后滑且没有在途加载时](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L94-L100)尝试追加，成功后[扩展内容尺寸](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L145-L161) | 这两个数字控制列表请求。它们不能说明提前下载了几条视频 |

追加逻辑尤其值得继续追一层。容器的 [reloadContentSize](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/UIComponents/PageUIKit/VEPageViewController.m#L396-L420) 避开了全量清空页面，但同一次主队列回调随后调用 [setVideoStrategySource](https://github.com/volcengine/VEVodDemo-iOS/blob/305daae8346f0a2d7d9a66d82549df8e6aa47506/VOLCDemo/VESceneModule/Classes/ShortVideo/VEShortVideoViewController.m#L178-L188)，再次遍历整个 `videoModels` 生成播放策略输入。假设每次恰好返回 10 条，前 10 批一共访问 10 + 20 + … + 100 = **550** 个模型。这个数字是循环次数推算，不能说明发生了 550 次网络请求或已经造成卡顿。若耗时随列表增长，先用 Time Profiler 定位这段转换，再核对策略接口是否允许只提交增量。

## 五、如果自己做，选哪个？

我会先用 **`UICollectionView` 加独立的播放状态管理**。它能做整屏分页、复用、插入删除，也能拿到预测落点。[Apple 对 cell 预取的说明](https://developer.apple.com/videos/play/wwdc2021/10252/)还展示了 UIKit 如何把部分准备工作提前分摊到空闲帧。一个 cell 已准备好，不保证用户最终会看到它。视频下载、首帧和声音归属仍由业务决定。

如果每页本身就是一个复杂的子控制器，而且产品要求在手势开始前明确挂好上下两页、逐页控制可取消的转场，自建容器就有具体价值。相应地，团队要自己维护父子关系、外观事件配对、缓存淘汰、尺寸变化和列表修改时的索引一致性。只要缺少其中一项，顺滑地连续上划十次也暴露不了全部问题。

要验证自建是否值得，可以做两轮对照。先给两种容器完全相同的本地静态页，隔离播放器和网络。再接入相同的本地视频、解码配置和起播规则。在同一台真机、同一刷新率下分别记录冷启动首滑与缓存命中后的结果。

| 操作 | 观察什么 |
| --- | --- |
| 连续向上翻页，再回滑 | 用 Instruments 的 Animation Hitches 看卡顿时长，按拖动、松手、补页分段。用 Allocations 对比挂载峰值和缓存留存 |
| 露出约三成后拉回，减速中再次触摸 | 检查 B 是否被重启、C 是否误出声、第二次手势是否被吞 |
| 滑到列表末尾触发追加，同时删除候选页 | 对齐内容 ID、可见页和音频来源，检查追加时主线程遍历耗时是否随列表增长 |

**验证范围**　已运行上面的 Swift 窗口模型，并用 iOS 模拟器 SDK 对分页配置做了类型检查。另在模拟器中运行了[本仓库的教学实现](../examples/FeedPager/README.md)。没有运行抖音或火山引擎原版 App，也没有真机对照数据。现有证据可以解释自建容器接管了哪些工作，尚不能证明它比 `UICollectionView` 更快。

[返回目录](../README.md) · [上一篇 · 滑动与播放](scroll-and-playback.md)
