# 19 · AB 实验，注册了多少服务，用户就进了多少组吗？

[启动分析](startup-41.7.0.md)中有 411 个以 `CaCABTestRegister` 结尾的入口。把它们与搜索的导入表连起来，可以回答“业务侧拿到的实验服务，与谁的注册名对应”。要回答用户究竟看到了哪个版本，还缺少运行时决策与展示记录。

## 用搜索侧的类反查启动入口

这次对 41.7.0 构建 417015 做了三次精确匹配。[逐项地址表](../evidence/experiments-41.7.0.json)保存了 AwemeCore 的导出偏移。以从搜索跳转到外部路由相关的命名为例。

1. 在 AWESearchFramework 找到来源为 AwemeCore 的 `_OBJC_CLASS_$_AWESearchOfAWEExternalRouterABTestServiceObjc`，先查对应类导出。
2. 去掉类前缀和末尾的 `Objc`，补上 `_AWESwiftStartup.` 和 `CaCABTestRegister`，查精确同名导出。
3. 给注册名追加 `$body`，再查一次。每一步保留偏移，未做模糊搜索。

筛出含 `ABTestService` 且以 `Objc` 结尾的 **21 个搜索侧类，21 个都能同时找到三项**。这是命名规则一致的直接证据，符合由统一规则生成业务访问入口的设计。是否使用代码生成、如何调用以及调用时间仍需看构建脚本和执行记录。

放大到 AwemeCore，411 个入口都有相应的 body。其中 287 个名字含 `Of`，按最后一个 `Of` 的右侧分组，出现最多的是 AWESearchABTestService（20）、AWEIMABTestService（17）。这里的 20 统计全库名称右半段，21 统计搜索框架导入的类。把两者相减找“缺失实验”会混用两个集合。

## 包内默认值是另一套计数

同一个 IPA 中，`BaseConfigResources.bundle/Settings_v2.plist` 可直接按 plist 结构读取。按 key 去重，stable 组 3,427 项，unstable 组 333 项，两组无同名键。

| 组 | 布尔默认值 | 字典默认值 | 缺少 default 字段 | 其他类型 |
| --- | ---: | ---: | ---: | ---: |
| stable | 1,987 | 668 | 87 | 685 |
| unstable | 187 | 53 | 17 | 76 |

缺字段与显式 false 必须分开统计。没有找到把 3,760 个配置键映射到 411 个注册入口的清单，也无法从 stable 这个标签推断灰度比例。关于分流与指标接入的背景可对照[火山引擎 DataTester 接入说明](https://docs.volcengine.com/docs/ab-testing-datatester-private-deployment/quick-start-for-developers?lang=zh)，它不能证明此包使用了同一套服务端。

## 一张预加载卡片会怎样污染曝光统计

[离线实验](../examples/Architecture/Experiments.py)只模拟一个开关。页面预取时收到版本 1 的 true，先冻结一份决策。页面还没出现，收到版本 2 的 false，随后版本 1 的旧包才到。直接在展示时读取最新状态，可能把按版本 1 排版的页面记到版本 2。

脚本选择同一账号、同一版本、同一分组在一次会话内只记一次。预取阶段记录为零，老卡片展示两次计一次，新卡片展示对照组再计一次。字符串 `"false"` 类型不对，展示默认样式且不记入对照组。跨账号请求和过期更新也分别测试。**最终只有两条曝光**。真实实验去重单位需要由指标口径确定，紧急关闭功能也不宜等待旧快照自然过期。

```sh
python3 examples/Architecture/Experiments.py
# 可选，在同一构建解包后将 APP 指向 Aweme.app，再从仓库根目录运行
xcrun dyld_info -imports "$APP/Frameworks/AWESearchFramework.framework/AWESearchFramework" > .local/search.txt
xcrun dyld_info -exports "$APP/Frameworks/AwemeCore.framework/AwemeCore" > .local/core.txt
python3 examples/Architecture/Experiments.py .local/search.txt .local/core.txt
```

带两个文件时还会重新匹配类、注册名、body，并与仓库中 21 组三元组逐项比对。
