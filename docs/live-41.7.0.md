# 15 · 直播间里，观众、连麦嘉宾和屏幕广播分别走哪条路？

一个直播间可以同时有大量只观看的用户、几个需要即时对话的嘉宾和一个分享屏幕的主播。三类用户面对的约束不同。观众希望打开就能看、不要卡，连麦希望来回对话延迟低，屏幕广播则要在独立扩展中接住系统交来的音视频样本。

## 从四个消费方逐一核对

读取 41.7.0 的导入表，按提供方和完整符号名去重，再到提供方导出表反查。表中列出选定的依赖，数量是成功匹配的不同符号数。详见[导入矩阵、样本摘要与代表符号](../evidence/live-41.7.0.json)。

| 消费方 | 提供方与数量 | 能定位的职责 |
| --- | --- | --- |
| AwemeCore | ByteRtsEngineKit 10，RTCLive 93，StreamCore 132 | 实时推、拉、探测引擎创建接口，以及房间、音频属性和网络质量类型 |
| RTCLive | StreamCore 427，byteaudio 42，TTFFmpeg 32 | 包含音频设备模块、音频流模块、帧分配和释放、日志传输等引用 |
| AwemeBroadcastExtension | RTCLiveScreenCapturer 1，StreamCore 3 | 屏幕采集扩展类与三个 deflate 压缩符号 |
| RTCLiveScreenCapturer | StreamCore 81，TTFFmpeg 3 | TTFFmpeg 提供的三项是 sws_getContext、sws_scale、sws_freeContext |

这里有两处反例。第一，广播扩展确实依赖 StreamCore，但只看它从该库直接导入的三个符号，完全不足以证明推流协议。第二，RTCLive 引用的 StreamCore 符号中也有 `LogTransportInit`，不能把 427 个名字全归给媒体传输。符号数量既不代表同时存在的流数，也无法估算 CPU 占用。

### 普通观众与上麦嘉宾

[火山引擎公开的转推方案](https://docs.volcengine.com/docs/real-time-communication/push-to-cdn-overview?lang=en)允许把 RTC 房间音视频以单流或合流形式转推到 CDN。按这一方案可推导出下面的两条路径。抖音不同房间的实际拓扑、协议和切换条件仍未知。

```text
主播摄像头和麦克风 ───→ RTC 房间 ←──→ 连麦嘉宾
                          │
                     单流转推或合流
                          ↓
                        CDN ───→ 普通观众
```

上麦时最容易漏掉的是两个时钟。普通播放可能落后于房间里的实时画面。新流到达时，若直接叠加声音，可能听到同一句话两遍。若先关旧流再开始建连，又会遇到一段静音。一个可测试的切换顺序如下。

1. 保留旧画面和声音，给本次上麦分配一个操作编号。新房间订阅先静音，等待音频可播、视频可显示。
2. 确认授权和当前操作编号仍有效，再交接音频输出和采集权。音视频到达顺序要分别记录，避免把房间连接成功当成可听可见。
3. 用户在等待期间取消，则释放新订阅并拒绝晚到的成功回调。下麦时先停止本地发布，再检查观众流是否已回到直播位置。旧流若落后太多，盲目恢复原播放点会重播刚说过的话。

以上是切换设计，不是从二进制还原出的线上状态机。真机验收还要覆盖耳机拔出、系统通话中断、权限撤销、丢包和房间关闭。

### 屏幕广播是另一个入口

`PlugIns/AwemeBroadcastExtension.appex/Info.plist` 声明了广播上传扩展，入口为 `SampleHandler`，处理模式为 `RPBroadcastProcessModeSampleBuffer`。与 [Apple ReplayKit 的样本处理接口](https://developer.apple.com/documentation/replaykit/rpbroadcastsamplehandler)相符。扩展引用了系统的 RPBroadcastSampleHandler 和包内的 RTCLiveScreenCapturerExt。

沿着这个边界往下，采集库中可见读取展示时间戳、缩放、提交编码帧以及码率、关键帧间隔和开放 GOP 选项的引用。可以据此区分两类故障。样本还没送到时先查扩展生命周期和系统回调。样本已到但画面迟迟出不来时，再看尺寸转换、编码等待与第一个可解码帧。选项名没有给出所选参数。

## 中途加入，第一帧为什么有时快、有时慢？

[视频直播的转码配置](https://docs.volcengine.com/docs/video-live/transcoding-configuration?lang=en)解释了 GOP 间隔与带宽的取舍。下面用[真实 UDP 回环实验](../examples/Architecture/LiveJoin.py)单独观察关键帧间隔。脚本把 4 秒海岸视频和 48 kHz 单声道静音轨封装为 MPEG-TS，通过 127.0.0.1 实时发送，再用 ffprobe 解码接收到的内容。固定 H.264、25 fps、无 B 帧、闭合 GOP，关闭场景切换插入关键帧。

| 一次接收结果 | 25 帧一组 | 50 帧一组 |
| --- | ---: | ---: |
| 视频帧数 | 100 | 100 |
| 音频帧数 | 189 | 189 |
| 视频首个 PTS 减音频首个 PTS | 21.33 ms | 21.33 ms |
| 相对首帧的关键帧时刻 | 0、1、2、3 秒 | 0、2 秒 |
| 接收的 TS 字节 | 454,396 | 429,768 |

两条轨道各自的 PTS 都严格递增。首个时间戳的差异说明不能按“第 n 个音频包配第 n 个视频帧”做同步。这里是静音轨，没有测量口型同步。短 GOP 在本次样片下多用了 24,628 字节，不能推广为固定比例。

**再做一个推算。** 假定加入时没有历史帧缓存，发送端也不会额外补关键帧。按[实收的关键帧时间](../examples/Architecture/live-result.json)向后找第一帧，得到下面的等待量。

| 加入时刻 | 25 帧一组 | 50 帧一组 |
| --- | ---: | ---: |
| 0.1 秒 | 900 ms | 1,900 ms |
| 0.9 秒 | 100 ms | 1,100 ms |
| 1.1 秒 | 900 ms | 900 ms |
| 1.9 秒 | 100 ms | 100 ms |

同样把间隔减半，前两行少等 1 秒，后两行没有收益。若服务端能回送前一个关键帧和之后的参考帧，等待可能转化成追赶播放的开销。这里的接收器从头收流，四个加入时点是离线计算，未模拟真实观众进房、CDN 或 RTC 网络。

## 复核

从仓库根目录运行 `python3 examples/Architecture/LiveJoin.py`，需要带 libx264 和 AAC 的 FFmpeg 及 ffprobe。仅使用本机临时端口和目录，不开启屏幕录制、摄像头或麦克风。

在解包的 `Payload/Aweme.app` 目录里可以分别检查扩展入口、扩展直接依赖与采集库的媒体接口。

```sh
plutil -extract NSExtension json -o - PlugIns/AwemeBroadcastExtension.appex/Info.plist
xcrun dyld_info -imports PlugIns/AwemeBroadcastExtension.appex/AwemeBroadcastExtension | grep -E 'RPBroadcast|from StreamCore|from RTCLiveScreenCapturer'
xcrun dyld_info -imports Frameworks/RTCLiveScreenCapturer.framework/RTCLiveScreenCapturer | grep -E 'PresentationTimeStamp|VTCompressionSessionEncodeFrame|from TTFFmpeg'
```

[上一章 · 创作与发布](studio-41.7.0.md) · [回到目录](../README.md)
