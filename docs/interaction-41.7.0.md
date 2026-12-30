# 12 · 点赞、评论和消息，迟到的回包听谁的？

在首页点了红心，进入搜索结果又取消。第一个请求这时才成功。两个页面应该显示哪一种状态？

[现有首页](../examples/FeedPager/App/VideoPage.swift#L201-L255)用同一个 FeedVideo 对象保存会话内互动。这能解释复用后如何恢复 UI。一旦有多个请求、多个进程和离线重放，共享一个布尔值就不够了。本章用同一份 IPA 查出三个边界，再逐个制造冲突。

## 一、点赞至少有三种通知语义

在[搜索框架与核心库的双向匹配](../evidence/interaction-41.7.0.json)中，`AWEAwemeDiggNotification`、`AWEAwemeDiggResponseNotification`、`AWEAwemeDiggRequestFailedNotification` 分别有独立导出，还能看到作品键、点赞状态键、是否转发的键。它们说明跨模块存在表达动作、响应和失败的接口。仅靠名字无法断定动作通知先于请求，也不能断言每次都发三条通知。

**可运行推演**　每个作品保留最后确认的状态和版本，另存用户尚未确认的目标。页面优先显示待确认目标。收到更高版本时更新确认值，只有属于最新操作的回包才能清除待确认目标。

| 事件 | 确认值 | 待确认目标 | 用户看到 |
| --- | --- | --- | --- |
| 点赞，再立即取消 | 未赞 | 取消 | 未赞 |
| 较早的点赞成功，版本 1 | 已赞 | 取消 | 未赞 |
| 最新的取消明确失败 | 已赞 | 无 | 已赞 |
| 再次取消成功，版本 2 | 未赞 | 无 | 未赞 |
| 旧的版本 1 重复到达 | 未赞 | 无 | 未赞 |

这里有两套顺序。客户端请求序号判断用户最后一次点了什么，服务端版本判断哪份快照更近。若服务端不提供版本，单靠网络返回顺序无法还原最终状态，可以按作品串行提交并在超时后重新核对。超时仍有可能已写入成功，不能直接当作明确拒绝。

## 二、评论总数为什么不能靠本地数组长度？

搜索模块同时引用了 `AWECommentAddNotification`、`AWECommentDeleteNotification`、`AWECommentLikeActionNotification` 和 `AWECommentTotalCountNotification`。同一组导入还有作品、评论、模型、总数及通用条目标识键。作品点赞与评论点赞有不同的名字，更新时必须先辨认对象层级。

设作品 A 有 200 条评论，首页只缓存前 20 条。删除一条尚未加载的评论，本地列表可以完全不变，服务端总数却应更新。再遇到迟到的旧分页，已经删除的评论还有可能重新出现。分页设计需要同时保留作品、评论、排序方式和当前刷新代次。旧分页应丢弃或与更新的删除记录合并。

实验把问题缩小到完整快照。以作品为键保存版本，只有更新的快照才能在 SQLite 同一事务中替换明细和总数。A 的评论 7 被删除后，版本 1 的旧快照被拒绝，作品 B 的评论 7 仍保留。完整快照可以按条数算总数，这个前提不能迁移到分页列表。

## 三、消息通知跨过了进程边界

[扩展清单](../evidence/aweme-41.7.0.json)中可以分出通知服务和内容展示两个入口。[Apple 的通知服务扩展说明](https://developer.apple.com/documentation/usernotifications/unnotificationserviceextension)解释了系统允许扩展在展示前处理通知内容的时机。41.7.0 的具体引用如下。

| 消费方 | 从 AWEExtensionsFramework 引用的选定类型 |
| --- | --- |
| AwemeNotificationService | `AWEExtensionPushPreviewStorage`、`AWEExtensionIMPushDataStorage` |
| AwemeVideoNotification | `AWEExtensionPushPreviewStorage` |

两个扩展都引用预览存储类，不能因此推出它们共享某个数据库文件，也不能把通知预览当成已经同步完毕的聊天记录。火山引擎公开的 [IM iOS 类型说明](https://docs.volcengine.com/docs/real-time-communication/im-ios-type-details-archived?lang=zh)区分客户端与服务端消息 ID，可作为分析发送重试的对照。抖音线上消息格式、补拉通道和已读算法在本次样本中未知。

**实验的约定**　一个会话从 1 开始连续编号。消息身份使用会话与消息 ID 的组合，单独维护“无缺口收到哪条”和“用户读到哪条”。运行下面的回放，重点看第三行。

| 到达事件 | 已保存的序号 | 连续收到 | 已读 |
| --- | --- | ---: | ---: |
| 收到 1、3，请求已读至 3 | 1、3 | 1 | 1 |
| 关闭数据库，重开后再投递 3 | 1、3 | 1 | 1 |
| 补回 2 | 1、2、3 | 3 | 1 |
| 再读至 3，旧已读 2 晚到 | 1、2、3 | 3 | 3 |

补回 2 只说明消息已到本地，不能代替用户阅读。若实际协议允许跳号、撤回或按权限过滤，等待每个整数会永久卡住，需要服务端给出有效游标或明确的缺口规则。示例只处理单账号，本地存储若跨账号复用还需按账号隔离。

## 复核

在仓库根目录运行 `python3 examples/Architecture/InteractionSync.py`。[脚本](../examples/Architecture/InteractionSync.py)使用标准库和临时 SQLite 文件。本机已通过表中三组断言，包括重新打开数据库、重复投递和跨会话相同消息 ID。没有发送真实消息，也未连接抖音服务。

在解包目录 `Payload/Aweme.app` 内可复查通知名称和存储类型。

```sh
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework | grep -E 'AwemeDigg|Comment.*Notification'
for name in AwemeNotificationService AwemeVideoNotification; do
  xcrun dyld_info -imports "PlugIns/$name.appex/$name" | grep -E 'PushPreviewStorage|IMPushDataStorage'
done
```

[上一章 · 首刷](first-feed-41.7.0.md) · [回到目录](../README.md)
