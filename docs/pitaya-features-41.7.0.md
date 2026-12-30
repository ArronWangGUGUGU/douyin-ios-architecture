# 34 · Pitaya 特征采集，刷过视频的那一刻究竟知道什么？

用户搜索咖啡，划过两张卡片，点开一条视频，又回到搜索。列表要不要重排，首先取决于客户端能否把这次观看归给正确的搜索、作品和时间窗口。这里先停在模型调用之前，研究输入怎样形成。

## 从两个场景和七个触发名开始

在 41.7.0（417015）的 AWESearchFramework 导入表中，按 `SmartFeatureBehaviouralCharacteristics` 查到 17 个名称，全部在 AwemeCore 导出表中有同名记录。[偏移和类别对照](../evidence/pitaya-features-41.7.0.json)保留了原始拼写。

| 按名字分组 | 名称后缀 | 能追问的细节 |
| --- | --- | --- |
| 场景 2 个 | SceneAfterSearch、SceneAfterView | 搜索结束和消费内容后，是否各生成一次快照 |
| 请求上下文 8 个 | Scene、TriggerType、TriggerSearchID、TriggerDocID、Features、EnterFrom、EnterFromGroupID、FromGroupID | 相同作品来自不同搜索时怎样归属，入口与来源是否允许为空 |
| 触发类型 7 个 | ManualSearch、DocListSlide、VideoWatchDuration、ReturnAfterConsume、FetchHistory、InspirationPanelShow、inspirationWordsAboveKeyboardShow | 哪些行为只写特征，哪些能直接触发任务 |

最后一组省略了共同的 TriggerType 前缀。最值得注意的是 TriggerSearchID 和 TriggerDocID 同时出现。若一个作品被两个查询召回，单用作品号聚合会串进另一次搜索。名称支持区分两个维度，未披露参数类型、是否必填、什么阈值触发或是否真的发送网络请求。

## 请求、存储与读取分别查

[字节跳动公开的 Pitaya 架构](https://developer.volcengine.com/articles/7129795544968495134)介绍了特征管理、本地存储和端上特征中心的分工。把这份历史设计和当前样本对照，可以按下列顺序查找。

1. 在搜索二进制的 `__objc_classrefs` 查 AWESearchClientAIFeatureRequestManager、AWESearchPerfPitayaFeatureStorageManager。前者带有请求语义，后者名称里还有 Perf，可能只覆盖性能数据。
2. 再核对 AWESearchSmartFeature、AWESearchSmartFeatureConfig 和 PTYFeatureCore。查到类引用比仅在压缩字典中命中 pitaya_features 更具体，但不能据此连出一条方法调用链。
3. 这五个类各命中一个搜索侧类引用槽，父类字段全部直接绑定到 NSObject。引用槽数不代表实例数。JSON 中 searchClassRefs 是搜索框架的地址，offset 和 parentSlot 来自核心库。两个镜像使用各自的坐标，不能直接相减得到调用距离。

手里有同一构建时，在解包后的 Aweme.app 目录运行下面的命令。对照 [04 章](feed-ipa-41.7.0.md)可以继续核对导出地址后 8 字节处的父类绑定。

```sh
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework |
  grep SmartFeatureBehaviouralCharacteristics
xcrun dyld_info -fixups Frameworks/AWESearchFramework.framework/AWESearchFramework |
  grep __objc_classrefs | grep -E 'FeatureRequestManager|FeatureStorageManager|SmartFeature|PTYFeatureCore'
```

## 同一条观看记录，为何线上算 300 ms，回放算 600 ms？

[可执行回放](../examples/Architecture/FeatureWindow.py)假设决策发生在第 2000 ms，统计窗口为左闭右开的 [1000, 2000)。同一时钟下分别记录事件发生时间和客户端收到时间。为了避免把缓冲或后台时间算成观看，只统计起止都已知的区间。这个选择会低估尚未闭合的观看。

| 发生时间 | 到达时间 | 事件 | 第 2000 ms 能否用 |
| ---: | ---: | --- | --- |
| 800 | 800 | B 开始观看 | 能，保留跨越左边界的状态 |
| 1000 | 1001、1500 | 同一次滑动重复到达 | 按事件键计一次 |
| 1300 | 1320 | B 第一次结束 | 能，截取 1000 至 1300 |
| 1600 | 1610 | B 再次开始 | 能，但缺少对应结束 |
| 1900 | 2200 | B 第二次结束 | 当时还没收到 |
| 2000 | 2000 | 下一次滑动 | 恰在右边界，留给下一窗口 |

```sh
python3 examples/Architecture/FeatureWindow.py
```

脚本先按查询、作品和可知时间筛选，再去重和恢复事件顺序。第一次输出 1 次滑动、300 ms 观看。把可知时间推到 2200 ms，统计窗口保持不动，新增 300 ms。若拿事后补齐的数据评价当时的推理，就让模型看到了未来才到达的信息。

还有两个容易漏掉的检查。把窗口向后移 1 ms，左边界丢掉一次滑动，右边界又进入一次，计数仍是 1，观看时长却变成 299 ms。另一作品 C 只有滑动，没有完整观看记录，脚本返回空值。没有观测不能直接填成用户看了 0 ms。

## 落到真实列表还缺什么

实验假设同一作品的区间不重叠，事件键稳定，时间来自同一单调时钟。它没有实现多端合并、后台切换或持久化。要验证当前版本，需要把特征快照时间、事件可知时间与任务开始时间对应起来。只保留最终累计值，就无法解释某次推理为什么少看了一次观看。
