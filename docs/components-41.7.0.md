# 16 · 业务组件化，三个调用方共用一座核心库

改动 AwemeCore 的一个接口，应先回归搜索、特效，还是桌面组件？从[第 08 章](search-41.7.0.md)的搜索依赖继续追，能给出比“核心库改了，全测”更具体的第一轮名单。

## 同一个产物暴露了几套接口

抖音团队在[架构演进复盘](https://developer.volcengine.com/articles/7599494325920170027)中谈过组件拆分、二进制化和插件化。那里的组件按研发组织划分。这里的计数单位是 41.7.0（417015）中可单独检查的 Mach-O 文件。一个框架可以包含许多源码组件，无法从框架个数还原工程里的组件数。

把主程序、21 个框架、8 个扩展的 [67 对加载关系](../evidence/components-41.7.0.json)逐一对照导入表。41 对能找到指定提供方的导入，名字全部在对应导出表命中。另 26 对没有这种记录，初始化、副作用和动态查找仍需另查。排除了系统库与 Swift 运行库。

| 从 AwemeCore 导入的调用方 | 不同名称 | 挑一个能解释边界的例子 |
| --- | ---: | --- |
| Aweme | 11 | `_awemeMain`、`_bridgeOpenURLForIntent`，能看到主入口与系统意图的桥接 |
| AWESearchFramework | 2,897 | `_OBJC_CLASS_$_AWERouter` 等 1,137 个 Objective-C 类引用，另有 108 个元类引用 |
| EffectSDKFramework | 1,178 | 有 `_LEPUS_NewContext` 与大量 C++ 修饰名，只有 3 个以 `_OBJC_CLASS_$_` 开头的引用 |

三行相加等于去重后的 **4,086**，两两交集均为空。搜索和特效的接口形态也不同，C++ 重载、Swift 元数据、类和元类都可能各占一个名字。不能用两行数字相除估算业务复杂度。两条不同入口进到 AwemeCore 后，完全可能又访问同一份缓存。

## 做一个反向对照

同一算法看 StreamCore，5 个调用方合计使用 477 个不同名称，其中 217 个被至少两方导入。AWEExtensionsFramework 有 6 个调用方，176 个不同名称中只有 8 个重合。说明脚本能识别重合，AwemeCore 的零交集值得保留。

以一次接口调整为例，可以把回归分成三步。

1. 先按“提供方加精确符号”查调用方。改 Intent 桥接签名先测主程序接入，改路由类先查搜索入口。仅安装包中的外部引用已纳入统计。
2. 再看行为契约。若改的是路由参数默认值，导入名可能完全不变，仍要测通知、搜索和 Intent 打开同一作品时的上下文。框架内部调用也不会跨过这条边界。
3. 若动了共享线程池、内存预算或缓存失效规则，按运行场景补回归。评估拆库收益还要采集增量链接耗时和进程加载记录。这里没有这些时间数据。

## 复跑

在 macOS 的仓库根目录运行[扫描脚本](../examples/Architecture/Components.py)。脚本沿用[第 01 章清单](../evidence/aweme-41.7.0.json)里的加载命令，重新从本地 IPA 临时取出二进制，用 `dyld_info` 读取导入与导出。逐文件核对 SHA-256，其他构建需要更新基准清单。

```sh
python3 examples/Architecture/Components.py .local/Douyin.ipa > .local/components.json
diff -u evidence/components-41.7.0.json .local/components.json
```

`edges` 中的 imports 按调用方、提供方、名称去重。matched 是在提供方找到的名称数。`shared.reused` 对同一名字无论出现于多少个调用方都只计一次。即使某类在名称上只有一个外部使用者，也别据此移除它。
