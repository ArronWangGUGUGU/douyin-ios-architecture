# 35 · 端侧推理，能从任务对象追到具体模型吗？

[上一章](pitaya-features-41.7.0.md)解决了什么时候能取到特征。下一步要知道谁接收特征、谁执行计算、输出不合法时如何返回。我们先核对二进制中的对象，再用一个自己训练的微型模型走完整个输入输出过程。

## 先把一条类引用查到底

以 PTYTaskData 为例。41.7.0（417015）里可以从三处交叉检查，见[类引用、父类字段、系统导入与文件统计](../evidence/inference-41.7.0.json)。

| 所在镜像 | 位置 | 核对结果 |
| --- | --- | --- |
| AWESearchFramework | 0x01A26248 | 类引用槽绑定到 AwemeCore 的 PTYTaskData |
| AwemeCore | 0x3BEA3328 | 对应类对象的导出位置 |
| AwemeCore | 0x3BEA3330 | 父类指针绑定到 libobjc 的 NSObject |

同样核对 Pitaya、PTYRequestConfig、PTYTaskConfig 和 PTYTaskData，四个类直接继承 NSObject。把请求配置、任务配置和数据分开命名，为检查任务边界提供了方向。究竟谁负责超时、模型版本或执行队列，需要方法签名和运行记录才能确认。

这次还保留了两次未能解析的结果。PTYMobileCVMat 和 AWEClientAILLMRequest 的父类字段指向镜像内地址，在本次导出名集合中没有找到对应类名。记录中的 parent 为 null，表示尚未解析。另有 AWEClientAILLMGenerateResult 直接继承 NSObject。搜索同时依赖这些类型，无法说明排序、图像和对话任务共用推理后端。

## 为什么安装包里有模型也不能直接归到 Pitaya

按 ZIP 中 Aweme.app 下的非目录条目计数，含零字节文件共 5,447 项。忽略大小写检索路径中的 pitaya，命中 0 项。以 .bytenn 结尾的 5 个条目全部位于 PhotoSearchKit_Algorithm.bundle，展开共 7,591,141 字节。这个统计没有扫描嵌套压缩包内部，也不会识别改用其他后缀的模型。

核心库另有 7 个 Core ML 类导入，涉及 MLModel、配置、资源、预测选项、多维数组、特征值和字典输入。现在有三件可确认的事，搜索依赖 Pitaya 类型，包内有图像模型资源，核心库可见 Core ML 接口。缺少的是同一次任务的模型标识、版本、资源路径和引擎记录。不能把图像模型当成列表排序模型。

[字节的历史技术文章](https://developer.volcengine.com/articles/7129795544968495134)分别介绍了端上运行环境、算法包管理和模型执行。对应到本次排查，模型权重之外还要找特征预处理、任务选择与输出解释逻辑，才能判断某个分数怎样影响业务。

## 自己训练一次，再按发布后的接口重新载入

[Swift 实验](../examples/Architecture/LocalScore.swift)在 macOS 临时目录中完成训练、导出、编译和推理。使用 [Create ML 表格训练](https://developer.apple.com/documentation/createml/creating-a-model-from-tabular-data) 和 [Core ML 的 MLModel](https://developer.apple.com/documentation/coreml/mlmodel)。仅使用合成数据，未加载 IPA 里的模型。

```sh
swift examples/Architecture/LocalScore.swift
```

1. 构造 100 行训练集。兴趣值取 0 至 0.9，间隔 0.1。历史重复次数取 0 至 9。两个维度做笛卡尔积，避免训练数据中两者完全相关。
2. 用 `2 × interest − 0.1 × repeats` 生成标签，训练线性回归。公式特意设成可手算，便于检查字段是否对调。
3. 将模型写到临时文件，再编译并用 CPU 重新加载。读取部署产物的 modelDescription，核对输入名称集合、类型和输出字段。这里不直接调用训练器做预测。
4. 从字典构造输入，运行 prediction，取出有限数值。没有有效结果时返回 nil，调用方应保留原序或选择已定义的回退策略。

| 候选 | 兴趣值 | 重复次数 | 手算 | 本机一次输出，四舍五入 |
| --- | ---: | ---: | ---: | ---: |
| A | 0.8 | 8 | 0.8 | 0.800 |
| B | 0.6 | 1 | 1.1 | 1.100 |

脚本按绝对误差小于 0.02 和 B 高于 A 两个条件验证，不要求每台机器输出逐位相同。分数可以大于 1，不能直接当成点击概率。

## 模型接口通过，数据仍可能有错

实验另外测了缺少重复次数、版本号不符、NaN、重复次数为小数、两个字段都为 0。前四种返回 nil，最后一种照常执行。类型为 Double 的字段能容纳 0.5，但重复次数只能是整数。更隐蔽的是单位变化，毫秒和秒在接口看来都可能是同一种数值。

接入业务时可以把特征版本、时间单位、缺失处理、输出语义随模型一起校验。任务完成后还要检查列表版本。上表只能说明假设模型偏好 B，如果 B 已经离开候选集，这个结果没有再改动页面的资格。
