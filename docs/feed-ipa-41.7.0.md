# 抖音 iOS 41.7.0 首页上滑，IPA 能还原到哪一步？

**首页这一屏究竟是谁在滚？** 在构建 417015 中可以确认一个直接继承 `UIScrollView` 的业务类，也可以确认 Feed 相关的 `UICollectionViewCell` 子类。没有找到将其中任何一个绑定到首页单列推荐流的证据。此前用火山引擎示例讲解的三页窗口、先补后收和提前通知起播，都不能当成这个版本的实测实现。

样本为中国区 iPhone 包 `com.ss.iphone.ugc.Aweme`。下文的应用事实只取自本机 IPA。[本次提取结果](../evidence/feed-41.7.0.json)保留了两个二进制的 SHA-256、父类字段位置、配置原值和字典偏移，供独立复查。

## 1. 从类名追到父类，再查哪个模块引用它

只看到 UIKit 的导入表会留下很大的歧义。比如 `AwemeCore` 同时导入了 `UITableView`、`UICollectionView` 和 `UIScrollView`。继续沿导出的业务类查父类字段，能把结论缩小到具体类型。

| AwemeCore 导出的类 | 直接父类 | 能确定的结构 |
| --- | --- | --- |
| `AWESlidingScrollView` | `UIScrollView` | 这个类直接扩展了系统滚动视图。尚不知道它管横向切频道还是纵向翻视频 |
| `AWEDCFeedBaseCell` | `UICollectionViewCell` | 至少这支 Feed 单元格采用集合视图的类型体系。没有证据将 DCFeed 等同于首页单列 |
| `AWEUIListTableViewCell` | `UITableViewCell` | 同一框架也有表格单元格，名称没有给出首页归属 |
| `AWEAwemeFeedBaseController`、`AWEDCFeedBaseController` | `AWEBaseController`，再上一级是 `NSObject` | 两个基础控制器都不继承 `UIViewController`，不能仅凭 Controller 后缀把它们画成页面 |
| `AWEModernFeedCellManager` | `NSObject` | 可以确认是独立对象，是否管理复用池未知 |
| `AWEPlayVideoViewController`、`AWEDPlayerFeedPlayerViewController` | `UIViewController` | 有独立的视频页面类型，无法由此推出一页一个播放器 |

### 用 AWESlidingScrollView 走一遍

在 `AwemeCore` 的导出表中，类对象位于 `0x3B7FBE30`。按 [Apple 的 objc_class 布局](https://github.com/apple-oss-distributions/objc4/blob/main/runtime/objc-runtime-new.h#L2635-L2644)，这个 arm64 切片的父类指针在类对象起点后 8 字节。去查 `0x3B7FBE38` 的动态链接修正记录，目标明确写着 UIKit 的 `UIScrollView`。这条继承关系有二进制依据。

然后反查 `AWESearchFramework`，它在 `__objc_classrefs` 的 `0x01A28700` 处引用了这个类，在 `__objc_data` 中还能看到对应类与元类的绑定。**搜索框架也依赖它。** 如果把名字里的 Sliding 直接解释为首页上滑，就漏掉了这个使用方。反过来，搜索引用它也不排除首页复用它。

还有一个很具体的例子。包内 `AWESearchCommonImpl.bundle/search_cards_configuration_list.plist` 把编号 62 映射到 `AWEModernFeedVideoCellController`。名字里有 Feed、Video、Cell，实际找到的配置却属于搜索卡片。

## 2. 单条视频页面有哪些线索？

在 `AWETrackerAssets-zstd.bundle/vdouyin_20260721.dict` 中，可以直接检索到以下词项。偏移从字典文件开头计算，单位为字节。

| 位置 | 词项 | 证据边界 |
| --- | --- | --- |
| 120636 | `AWEFeedRootViewController` | 附近有 `last_page_name`，提供根页面命名线索 |
| 59544、59577、59731 | `VideoPlayerViewClicked`、两处 `AWEFeedCellViewController` | 附近有 `target` 和 `nearest_vc`，单条视频交互可能有自己的控制器 |
| 49708 | `AWEAwemeDetailTableViewController` | 名称明确带 Detail，无法据此认定首页使用 UITableView |

这是压缩字典，混有 Android 类名和不完整的词片段。词项相邻不能证明事件实际发生、类仍在使用或两者存在父子关系。尤其要区分 **Cell 内部由哪个控制器处理点击** 和 **外层列表用什么控件滚动**。即使完整确认了前者，后者仍可能有多种实现。

## 3. 一次上滑中，哪些工作被单独做成了优化项？

最有价值的文件是主包根目录的 `AWEPerformanceReversal.json`。下表按一次浏览过程组织，方便理解。顺序是分析视角，包里没有对应的回调时序。文件名含 Reversal，包内没有提供它何时加载、如何合并线上实验值的证据。**0 和 1 都只代表文件中的值。**

| 阶段 | 文件中的字段和值 | 具体工程问题与推断上限 |
| --- | --- | --- |
| 首屏拿到数据 | `is_feed_load_cache_v3 = 0`，`preload_after_init_refresh = 0` | Feed 数据缓存与初次刷新后的预加载分别可表达。没有缓存格式、首包大小或下载条数 |
| 拖动及落页 | `optimize_feed_get_current_index = 0` | 取得当前索引本身被列为优化项。看不到是读取已维护的索引、按偏移计算，还是查可见单元格 |
| 续页返回 | `preload_after_load_more = 0` | 追加数据后的预加载有独立字段。不能断言预加载只由相邻页面出现触发 |
| 操作完成前后 | `ban_cancel_when_complete = 0`，`ban_preload_when_complete = 0` | “完成后能否取消”和“完成后能否预加载”分别表达。没有证据说明 complete 指下载、播放还是其他任务完成 |
| 选择播放资源 | `select_once = 0`，`bitrate_select_safe_rw = 1` | 明确出现码率选择读写保护的命名。没有锁类型、线程或码率算法的信息，不能把 select_once 直接解释成只选一次码率 |
| 切换播放 | `optimize_re_create_player_code = 0`，`enable_ttplayer_cancel_group_fix = 0` | 播放器重建和成组取消被分别列出。没有播放器池大小或复用方式 |
| 首条视频与后续视频 | `ttplayer_post_prepare_msg_config` 下 `enable = 0`、`enable_first_video = 0` | 准备消息配置对首条视频单列控制项。无法确认消息发自哪个线程或何时开始解码 |

其中 `preload_after_*`、`ban_*_when_complete`、`select_once` 和 `bitrate_select_safe_rw` 位于同一个 `video_feed_optimize_config` 对象中。另有 `feed_play_optimize_type`、`feed_detail_play_optimize_type` 和 `feed_play_optimize_support_all_scene` 三个独立字段，均为 0。把详情页的播放策略直接套给首页，需要额外证据。

### 一个容易误读的数字

文件里确实有一个 3，字段全名是 `refresh_with_unconsumed_videos_loadmore_count`，同处还有 `enable_refresh_with_unconsumed_videos = 0`。名称指向带有未消费视频的刷新与续页场景。它无法回答挂载几页、开几个解码器、预取几条视频。另一个容易混淆的文件 `AWEAwemePreloadModel.json` 里只有 `commentPreloadTime` 映射到 `comment`，同样不能充当视频预加载证据。

### 对 B → C → B 的解释能走多远？

假设用户看 B，刚露出 C 又退回 B，恰好这时一批新数据返回。读这份配置会发现三个可以分别追问的问题。

1. 这次滑动是否改变了当前索引？对应 `optimize_feed_get_current_index`。
2. 即使索引未变，追加数据后能否安排预加载？对应 `preload_after_load_more`。
3. 如果之前的工作已完成，是否还要取消或再次预加载？对应两个 `ban_*_when_complete` 字段。

这是这份包对架构学习最有用的提示。**选中哪条、何时安排资源准备、已完成的工作如何处理，可以分开判断。** 没有发现能证明“露出 C 就开始解码”“松手就播”或“回滑必定取消 C”的方法体。

## 4. 首次进入时，包里准备了什么？

`jato_preload_cls.json` 的 `initialize` 数组共有 112 项。下标 0、1 是 `UITableViewCell`、`UITableView`，56 是 `AWEHPHomeContainerViewControllerManager`，58 至 60 依次为 `AWEPerfLoadRequest`、`AWEPerfLoadVideo`、`AWEPerfLoadImage`，75 是 `UICollectionViewData`。

这支持“存在类初始化预热清单”的判断。清单顺序不等于实际执行顺序，类初始化和创建具体页面、请求下一条视频又是不同动作。把第一次用到某个类的成本提前，理论上可能减少首滑时的工作，但没有真机数据可以量化收益。

## 5. 为什么父类能查，判页算法却查不到？

`AwemeCore` 的 `LC_ENCRYPTION_INFO_64` 声明 `cryptid = 1`，文件区间为 `[32768, 852279296)`。本次核实 `__text`、`__objc_methlist`、`__objc_methname` 和 `__objc_classname` 均完全落在该范围内。用于核对父类的 `__objc_data` 从文件偏移 991959328 开始，导出表和链接修正记录也可以直接读取。这里查的是可读元数据，未解密或运行抖音。

复核时可在解包后的 `Payload/Aweme.app` 目录运行以下命令。修正记录数量大，第二条可能耗时较久。地址仅适用于本构建。

```sh
core=Frameworks/AwemeCore.framework/AwemeCore
search=Frameworks/AWESearchFramework.framework/AWESearchFramework
xcrun dyld_info -exports "$core" | grep -E 'OBJC_CLASS_.*(AWESlidingScrollView|AWEDCFeedBaseCell|AWEAwemeFeedBaseController)$'
xcrun dyld_info -fixups "$core" | LC_ALL=C grep -E '0x(3B7FBE38|3B7A0920|3B7FA4E8|3B79CB18) '
xcrun dyld_info -fixups "$search" | grep 'AWESlidingScrollView'
python3 -m json.tool AWEPerformanceReversal.json
```

要把结论再往前推进，最有用的是授权调试环境中首页可见视频对应的祖先视图链，以及一次折返期间的索引、预加载和首帧事件时序。前者可以确定容器归属，后者可以检验哪些动作真正重叠。现有 IPA 无法提供这两项运行记录。

[返回目录](../README.md) · [安装包概览](ipa-41.7.0.md) · [静态证据](../evidence/feed-41.7.0.json) · [下一章 · 网络与视频起播](network-41.7.0.md)
