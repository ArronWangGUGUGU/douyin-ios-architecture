# 28 · 推荐流增量更新，删掉的作品为什么又回来了？

列表中有 A、B、C，正在播放 B。向上刷新插入 X，用户接着对 B 点了“不感兴趣”。这时早先请求的下一页返回 B、D。简单按作品 ID 去重也会出错，因为 B 已经从当前列表中消失，去重集合里没有它了。

## 包里有三个不同层次的更新线索

对 41.7.0（417015）的[13 个搜索侧导入、4 个 UIKit 引用和两份字段映射](../evidence/feed-updates-41.7.0.json)分别核对，先把网络模型、业务状态和渲染区分开。

| 层次 | 可核对的证据 | 解释范围 |
| --- | --- | --- |
| 数据 | `AWESmartFeedResponseModel` 将 isRecommendFlow 映射到 is_recommend_interested_flow，`AWEFeedResourceDataModel` 将 resp_id 映射到 id | 文件中有显式字段映射。后者不能直接充当全局作品 ID，也没有完整分页协议 |
| 本地意图 | `AWEAwemeDeleteNotification`、`...AwemeKey`、`...ReasonDislike`，以及 `AWEAwemeModelIsLocalDeleted` 与对应 Set 入口 | 可以追查删除原因与模型上的本地状态。通知顺序和标记有效期未知 |
| 渲染 | `AWEModernFeedCellModel`、`kAWEDCFeedListRefreshReasonKey`、Cachalot 刷新消息中的 ComponentName 和 InvalidateAllLayout | 有区分组件名与整体布局失效的入口。不同前缀可能属于不同界面 |

AwemeCore 还从 UIKit 引用了快照的插入、删除、重载和 reconfigureItems。按 [Apple 的列表更新示例](https://developer.apple.com/videos/play/wwdc2021/10252/)，稳定标识可以独立于内容变化。仅凭上述导入无法把这一 API 直接归给推荐首页，尤其不能将 DCFeed、搜索与首页单列视为同一个容器。

## 把顺序、内容与播放目标分开提交

[Swift 实验](../examples/Architecture/FeedUpdates.swift)中，顺序只保存作品 ID，内容按版本合并。先过滤过期的请求代次，再应用本地隐藏集合。最后用 Swift CollectionDifference 重放结构变化，另行返回内容变化的已有 ID。UI 可以按这两份结果分别处理。

```sh
swift examples/Architecture/FeedUpdates.swift
```

| 本机回放 | 合并后的顺序 | 播放目标 | 应留意的细节 |
| --- | --- | --- | --- |
| 头插 X，同批 B 先给版本 2 再给 1 | X A B C | B | B 移到下标 2，内容只更新一次 |
| 隐藏 B | X A C | C | 在旧顺序中找仍可见的后继，避免二次递增 |
| 同代分页返回 B 的版本 3 和两个 D | X A C D | C | 隐藏意图优先，重复 D 只占一个位置 |
| 刷新代次增加，旧请求要求插 E 删 C | X A C D | C | 整批丢弃，连隐藏集合也不能修改 |
| 同时移除 C、D，再清空 | X A，然后为空 | A，然后为空 | 后继不可用时选前驱，空列表清除播放目标 |

这组用例说明两种保护缺一不可。只检查请求代次，挡不住同一代返回的 B。只记隐藏集合，挡不住旧代删除当前的 C。对播放器而言，是否切换取决于提交后的目标身份，不能只看下标是否改变。

## 哪些条件会改变算法

实验限定一个会话、同一作品只展示一次，隐藏一直保留。撤销隐藏、换账号、服务端明确恢复都需要独立的失效规则。广告与自然内容共用素材时，还需区分作品和展示位置。这里没有推断抖音在线排序算法、真实版本字段或去重范围。对照[第 02 章](feed.md)可进一步检查滚动结束与删除通知是否会分别切换一次播放目标。
