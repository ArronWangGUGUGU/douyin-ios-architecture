# 17 · 路由与依赖注入，打开详情时谁负责找播放器？

从搜索进入详情，至少要解决两个独立问题。一个是去哪儿、怎么呈现，另一个是新页面可以使用哪一个播放服务。如果路由仅保存作品号，播放服务又总是去全局取“当前视频”，登录或转场期间再点一次就可能串页。

## 包里能追到哪里

核对 41.7.0（417015）的[主程序与搜索导入记录](../evidence/routing-41.7.0.json)，三项桥接名称和选出的 21 项搜索引用都能在 AwemeCore 找到同名导出。JSON 中的 offset 来自提供方导出表。

| 观察位置 | 名称节选 | 证据边界 |
| --- | --- | --- |
| 主程序 | `_bridgeOpenURLForIntent`、`_bridgeOpenURLForControlWidgets` | 意图和控件存在单独的桥接入口，尚无证据说明它们统一转给哪个 Router |
| 搜索 | `AWERouter`、`AWESearchArticleRoute`、`AWERouteTransitionInfo`、`_AWERouterTopViewController` | 能区分具体业务路由、转场上下文和展示容器的命名，无法确认查表顺序 |
| 搜索 | `_AWEIMMessageRouterKeyShowKeyboard`、`_AWEIMMessageRouterKeyNeedFloatMode` | 有展示参数相关的键，无法据此确定默认值或构造真实跳转链接 |
| 搜索 | `_hts_get_protocol_or_nil`、`_hts_get_service`、`_lc_getObjectWithProtocol` | 存在按协议查找的线索，未证实这些入口共用一个实现 |

还有两处比类名更具体的 Swift 证据。取上面 JSON 中的原始名称，在 macOS 运行以下命令。

```sh
xcrun swift-demangle '_$s18AWEServiceKitSwift15ServiceRegistryC6sharedACvau' \
  '_$sSo8ProtocolC18AWEServiceKitSwiftE3getyxSgxmSo8NSObjectRzlFZ'
```

第一项是 `AWEServiceKitSwift.ServiceRegistry.shared` 的地址访问器。第二项是对 `Protocol` 的扩展，签名中 `get<A where A: NSObject>(A.Type) -> A?` 明确保留了“取不到”的可能。共享注册表不意味着每个服务只有一个实例。导入表也没有说明这两个符号互相调用。

## 把查找限制在组装页面的地方

[Swift 实验](../examples/Architecture/Routing.swift)用同步回调重放乱序。Router 保存一个可选工厂，确认请求有效后才创建服务。Detail 的初始化参数直接要求 Playback，内部无需查询注册表。这一步才体现构造器注入。若页面自行调用全局 get，缺失依赖只能等相关分支执行时发现。

| 先后发生的事件 | 待处理的请求 | 累计创建服务 |
| --- | --- | ---: |
| 尚未注册就尝试打开 10 | 明确返回不可用 | 0 |
| 注册工厂，拒绝重复注册，依次打开 11、12 | 仅 12 | 0 |
| 11 的登录结果先到 | 仍是 12，旧回调不能清空新请求 | 0 |
| 12 成功，随后重复收到回调 | 首次消费后清空 | 1 |
| 取消 13、14 未登录、账号 8 打开 15 | 仅最后一次放行 | 2 |

```sh
swift examples/Architecture/Routing.swift
```

本地断言通过，实际到达详情的是账号 7 的作品 12 和账号 8 的作品 15。关键在于先比对序号，再清掉待处理项，最后调用工厂。若第一步就清空，11 的过期回调会把 12 一并取消。

这里假设单个窗口串行处理，切换账号时由上层取消旧请求。多窗口需要按场景隔离待处理项，登录结果还应绑定发起时的账号会话。实验没有实现真实导航或认证。要验证抖音是否复用服务，可在授权的调用记录中对照路由请求、服务实例、播放器实例三个身份，结合[第 10 章的播放交接](handoff-41.7.0.md)排除只恢复了进度的情况。
