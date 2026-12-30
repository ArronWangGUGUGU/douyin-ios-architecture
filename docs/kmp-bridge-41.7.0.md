# 42 · KMP 和 iOS 宿主，收到任务创建事件就应该跳转吗？

[第 41 章](compose-41.7.0.md)统计了资源命名空间。要继续分析代码接入，可以分别查启动导出、搜索框架引入的通知名和实际绑定位置。随后用一个能编译运行的宿主实验，检查页面退出、重进和任务重复上报。

## 从 14 个导出名缩小到 7 组

在 41.7.0（417015）的 AwemeCore 导出表里，筛选 AWESwiftStartup 前缀以及 KMP 或 Kmp，得到 [14 个导出名及地址](../evidence/kmp-bridge-41.7.0.json)。把带 `$body` 的条目与基础名配对，恰好 7 组。

| 基础名或命名模式 | 组数 | 能观察到的接入点 |
| --- | ---: | --- |
| AWEFeedKMPModule | 1 | Feed 名称出现在模块入口 |
| AWEKmpNavigationSystemDisplayImpl | 1 | 导航和展示有单独的命名 |
| 以 CaCABTestRegister 结尾 | 5 | 适配器、用户、知识、UGC 和搜索等组合出现在实验注册名中 |

前两组的基础导出地址分别为 `0x211F5B58`、`0x211F574C`。第一个地址更小，不能据此断言它先执行。五组注册名也不能当成五个正在生效的实验，计数方法见[第 19 章](experiments-41.7.0.md)。

## 消息名称和消息通道各自能证明什么

搜索框架的两个外部引用都能在 AwemeCore 找到同名导出。以下地址是搜索框架的引用槽与核心库目标的位置，分属两个二进制文件。

| 简写，共同前缀为 AWESearchKmpFlowerAssistantTaskCreated | AWESearchFramework 的 __got | AwemeCore 导出 |
| --- | --- | --- |
| Notification | 0x016C9358 | 0x35886370 |
| EnterFromUserInfoKey | 0x016C9350 | 0x35886378 |

搜索框架还在 `__objc_classrefs` 的 `0x01A226E8` 绑定到了 Foundation 的 NSNotificationCenter。这样能把“存在两个符号”推进到“搜索确实引用它们，并有通知中心类引用”。仍然不知道谁发谁收、通知字符串的值、来源字段的类型，以及任务创建后是否一定导航。更不能从上一章的图标目录推断整个 Feed UI 已经改用 Compose。

在同构建的 Aweme.app 下用以下命令复查。

```sh
xcrun dyld_info -exports Frameworks/AwemeCore.framework/AwemeCore |
  grep -E 'AWESwiftStartup.*(KMP|Kmp)|KmpFlowerAssistantTaskCreated'
xcrun dyld_info -fixups Frameworks/AWESearchFramework.framework/AWESearchFramework |
  grep -E 'KmpFlowerAssistantTaskCreated|__objc_classrefs.*NSNotificationCenter'
```

## 把跨语言边界压缩到四个步骤

[Kotlin/Native 的 Objective-C 互操作文档](https://kotlinlang.org/docs/native-objc-interop.html)解释了与 Apple 平台类型对接的方式。本次验证范围是宿主侧的 Objective-C → Foundation → Swift。脚本没有编译 Kotlin 框架，没有运行抖音或使用它的真实通知名。

```sh
sh examples/Architecture/HostEvents.sh
```

[构建脚本](../examples/Architecture/HostEvents.sh)在临时目录生成两个源文件和一个头文件。Clang 编译 Objective-C 发送端，Swift 通过桥接头引入发送函数，最终链接到同一进程。流程如下。

1. 发送端通过 [NSNotificationCenter](https://developer.apple.com/documentation/foundation/notificationcenter) 发布 StudyTaskCreated。实验自定义两个字段 id、origin。origin 由 Objective-C 的 id 类型传入，故意允许不正确的类型通过编译。
2. 宿主按通知名与发送对象订阅。重复 attach 直接返回。收到事件后先检查来源是否为允许的字符串，再把导航动作放进本地待执行数组。
3. 每次挂载和卸载都会改变页面代次。执行动作前重新核对页面是否活跃、代次是否一致，最后才把任务号放入已处理集合。
4. detach 移除观察者。此前已经排队的动作仍在数组中，故意留到下一次挂载后再执行，检验代次是否真的有用。

为了控制事件顺序，脚本限定在主线程发送与接收，手动调用 drain 处理待执行动作。没有测量跨线程切换延迟，也未实际展示页面。

## 逐条核算，为什么发了九次，只提交两次

| 顺序 | 事件 | 累计收到 | 累计提交 |
| --- | --- | ---: | ---: |
| 1 | 挂载前发送 | 0 | 0 |
| 2 | 连续挂载两次，再由另一个发送对象发布 | 0 | 0 |
| 3 | 来源传入 NSNumber | 1 | 0 |
| 4、5 | 连续发送两次 search/a，执行待办 | 3 | 1 |
| 6 | 收到 detail/b，尚未执行就卸载 | 4 | 1 |
| 7 | 卸载期间发送，重新挂载后清空旧待办 | 4 | 1 |
| 8、9 | 新页面收到 detail/b，再次收到 search/a，执行待办 | 6 | 2 |

本机输出为 `received 6 committed ["search/a", "detail/b"]`。第 6 步尤其容易误写。如果接收时就把 b 标成已处理，页面卸载会使旧动作失效，新页面却再也无法处理它。如果只检查页面当前是否活跃，重新挂载后旧动作又会被误放行。

实验将去重范围限制在同一个宿主实例。若切换账号、窗口或任务允许重新打开，应明确去重键与失效范围。若任务必须在订阅前后都能恢复，还要有可查询的任务状态。本次回放已演示，挂载前发出的通知没有自动补送。
