# 50 · 多路硬解，提前准备下一条会拖慢当前视频吗？

[打开 DecodeConcurrency 独立工程](../examples/DecodeConcurrency/README.md) · [看模拟器录屏](../examples/DecodeConcurrency/Results/demo.mp4)

想象当前正在看 A，列表还保留了 B、C 两个候选。在[播放器池](player-pool-41.7.0.md)里，三个对象都可以存在。要判断代价，需要再问两个问题。候选此时送了多少压缩样本？前台解码还剩多少时间余量？

## 抖音包里的三个调节位置

在 [41.7.0 的 AwemeCore 引用](../evidence/decoder-budget-41.7.0.json)里可以分别找到以下入口。

| 位置 | 可核对的名字 | 仍然缺少的证据 |
| --- | --- | --- |
| 会话 | VTDecompressionSessionCreate、WaitForAsynchronousFrames、Invalidate | 谁创建会话、滑出后是否暂留 |
| 解码属性 | RealTime、ThreadCount、MaximizePowerEfficiency | 是否设置、值是多少、具体解码器是否接受 |
| 帧内存 | CVPixelBufferPoolCreatePixelBufferWithAuxAttributes、AllocationThresholdKey、os_proc_available_memory | 哪个池设置了阈值、是否随设备调整 |

压缩字典还出现 pred_decode_complexity 和 rec_decode_complexity。它们提供了复杂度相关的检索词，无法解出并发上限。尤其不能把线程数当作硬解通道数，或由像素池阈值反推出整机解码器数量。

## 把“同时持有”和“同时喂数据”分开

[本篇驱动程序](../examples/Architecture/DecoderBudget.swift)复用[第 47 篇解码器](../examples/Architecture/VTDecode.swift)。在支持该样本硬解的 Mac 上从仓库根目录运行。

```sh
swiftc -parse-as-library -D GROUP_RUN examples/Architecture/VTDecode.swift \
  examples/Architecture/DecoderBudget.swift -o /tmp/vt-group
/tmp/vt-group
```

1. 先一次性读取 225 个 H.264 样本。所有会话共享同一批输入，排除额外读盘、下载、不同素材难度等因素。
2. 预先建完本组所有 [VTDecompressionSession](https://developer.apple.com/documentation/videotoolbox/vtdecompressionsession)，每个都要求硬解，并回读[实际硬解属性](https://developer.apple.com/documentation/videotoolbox/kvtdecompressionpropertykey_usinghardwareacceleratedvideodecoder)。单会话最多允许 8 个未回调请求。
3. 启动单调计时器。一个提交者先送 A，按实验比例再送 B、C。回调可异步执行。前台送完后排空 A，确认 225 个 PTS 和图像格式全部匹配，关闭 A 后记第一个耗时。
4. 给候选补齐未送样本，再逐个排空校验。第二个耗时从同一个起点计算。各组轮换顺序，重复三轮，两列分别取中位数。

“四比一”是 A 每送 4 帧，B、C 各送 1 帧。A 送完时每路候选只送了前 56 帧，下一份从下标 56 继续。若写成只取每隔四张的压缩样本，就会漏掉中间参考帧。

## 三路都解 675 帧，谁先完成？

本机 Apple M3 Pro，720 × 1280，每个会话都通过硬件属性、双平面与时间戳断言。各组均以最快速度提交，未按视频的自然播放速度限流。

| 已建会话 | A 结束前每个候选已提交 | A 排空 ms | 全部排空 ms |
| ---: | ---: | ---: | ---: |
| 1 | 无候选 | 55.73 | 55.79 |
| 2 | 225 | 95.85 | 96.54 |
| 3 | 225 | 140.55 | 142.25 |
| 3 | 56 | 72.89 | 149.44 |
| 3 | 0 | 54.98 | 151.73 |

后三行总工作量相同。等量交错提交时，A 的提交循环也要等候选的容量信号。四比一让 A 早了 67.66 ms 完成，全组却晚了约 7.19 ms。完全延后候选时，A 接近单路成绩，同时失去了这段时间里的候选准备进度。三轮无法判断 54.98 与 55.73 的差异是否稳定。

每个会话分别记录到的峰值都是 5。这几个峰值可能出现在不同时间。实验测的是提交、等待、硬解、回调和收尾的合计，不能把差值全算成硬件排队，也不能用 140.55 ms 推导实时播放会掉多少帧。

## 如果把实验搬回滑动列表

可以先用两道限制做对照。第一道看 A 的已解码画面还能覆盖多久，用队尾 PTS 加持续时间减去当前媒体时间，遇到空洞只算连续部分。覆盖不足时冻结候选提交，保留已经下载的字节。第二道看候选还持有几张输出图。720 × 1280 的 8 位双平面 4:2:0 按紧密排列约 1.32 MiB 一张，两路各留五张就约 13.18 MiB，实际还要看行对齐、引用共享和内部参考图。

这两道限制分别管计算与驻留。用户突然滑向 C 时，先停止 B 的新提交，把 C 变为前台。B 已在途的回调仍要归还容量，旧画面不能送进 C。要验证优化，需另外采集真机前台错过显示截止时间的比例、候选首帧命中率和内存峰值。本实验没有把输出长期留在纹理队列，也没有测温升或 iPhone 的最大并发数。
