# 47 · VideoToolbox 硬解，第一份 CMSampleBuffer 为什么是空的？

[打开 VideoDecoder 独立工程](../examples/VideoDecoder/README.md) · [看模拟器录屏](../examples/VideoDecoder/Results/demo.mp4)

第一次写这份实验时，我要求 AVAssetReader 返回的每一项都含有压缩字节和一个样本。程序在第 0 帧就停住了。打印附件后发现，第一项是 EditBoundary。若遇到空数据就当作读完，整段 9 秒视频一帧都出不来。

## 三种硬解证据

[41.7.0（417015）的导入记录](../evidence/vt-decode-41.7.0.json)包括 11 个 VideoToolbox 和 4 个 CoreMedia 名称。VTIsHardwareDecodeSupported、VTDecompressionSessionCreate、VTSessionCopyProperty 和 UsingHardwareAcceleratedVideoDecoder 对应不同层次的问题。

| 问题 | 本机实验怎么查 | 能否证明某次播放用了硬解 |
| --- | --- | --- |
| 设备对这种编码有硬解能力吗 | 用轨道格式描述的媒体子类型查询 | 不能，还没有创建会话 |
| 当前参数能否创建硬解会话 | 创建时[要求硬件解码器](https://developer.apple.com/documentation/videotoolbox/kvtvideodecoderspecification_requirehardwareacceleratedvideodecoder) | 能验证创建请求，仍要检查帧是否正常输出 |
| 这次会话实际使用了什么 | 回读[硬件加速属性](https://developer.apple.com/documentation/videotoolbox/kvtdecompressionpropertykey_usinghardwareacceleratedvideodecoder)，核对所有回调 | 只覆盖本机这次会话 |

字典中有 fallback_soft_decoder，不能证明抖音何时回退，也不能把我们实验的强制硬解配置归给抖音。下文若设备不支持硬解会明确失败，不会改用软件解码混入结果。

## 从压缩轨道开始

在带 Xcode 的 macOS 上从仓库根目录运行[Swift 实验](../examples/Architecture/VTDecode.swift)。样本为单轨 H.264 High、720 × 1280、25 fps。

```sh
mkdir -p .local
swiftc -parse-as-library examples/Architecture/VTDecode.swift -o .local/vt-single
.local/vt-single
```

AVAssetReaderTrackOutput 使用 nil 输出设置，目的在于取得原始压缩样本。程序核对每份有效输入都有 dataBuffer、没有已解码的 imageBuffer，且样本数等于 1。真正送入解码器的有 225 份。另有四份零样本控制记录，本机观察如下。

| 到达位置 | 附件键 | 本次处理 |
| --- | --- | --- |
| 第一个压缩包前 | EditBoundary | 记录边界，不创建空帧 |
| 第 225 包后 | DrainAfterDecoding | 在收尾阶段显式排空会话 |
| 接下来 | PostNotificationWhenConsumed | 记录通知要求，本实验没有播放消费者 |
| 最后 | EmptyMedia、PermanentEmptyMedia | 记录空媒体标记，另查 reader.status 确认正常结束 |

这里仅对固定的连续时间线过滤控制项。若中途存在多个编辑边界、有效空白时段或格式改变，需要分别处理显示时间和会话切换。不能把所有零样本永久丢弃当作通用播放器实现。

## 80 毫秒的差异从哪儿看出来

前四个有效包的 presentationTimeStamp 分别为 80、240、160、120 ms，outputPresentationTimeStamp 则为 0、160、80、40 ms。逐项相减都是 80 ms。对照[第 44 章](mp4-index-41.7.0.md)的 −1024/12800 秒，刚好对应同一时间差。不能再把 80 ms 人工扣一次，也不能据此说硬解慢了 80 ms。

[解码会话](https://developer.apple.com/documentation/videotoolbox/vtdecompressionsession)从第一份有效输入的格式描述创建，输出请求为 8 位双平面视频范围的 4:2:0。回调检查状态、丢帧标记、像素缓冲和有效时间戳。程序只保留时间与形状统计，不长时间持有 225 张解码图像。

## 提交成功和解码完成分开记

1. 发送端先取得一个名额，上限 8。加锁增加在途数，解锁后调用 DecodeFrame。这样即使回调比预想更早发生，也不会和提交方争用一把仍被持有的锁。
2. 回调将显示时间换算到 1/12800 秒，统计宽、高和平面数，扣减在途数再归还名额。提交出错会终止该轮，程序不尝试在损坏的状态上继续。
3. 最后请求排出延迟帧，等待异步工作完成，核对统计，然后使会话失效。脚本再试一次提交，必须在进入系统接口前被拒绝。

在本机 Apple M3 Pro 上，硬件属性为 true，225 个回调均得到 720 × 1280 双平面图像，时间戳排序后与 0、512、1024 直到 114688 的完整序列相同。这里排序只检查缺帧与重复帧，没有假定回调到达顺序就是屏幕呈现顺序。一次运行在途峰值为 5，8 是上限，实际峰值随调度变化。

## 实验刻意没有覆盖的成本

为使后续并发实验能重复输入相同字节，先在内存中收齐压缩包。没有测量网络等待、存储读延迟、色彩转换、屏幕显示或手机能耗。真实播放应按[第 46 章](packet-queue-41.7.0.md)限制压缩队列，并在切换资源时拒收过期会话的回调。
