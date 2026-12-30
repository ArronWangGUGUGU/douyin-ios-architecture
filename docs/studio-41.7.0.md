# 14 · 拍摄、特效、剪辑与发布，哪里可以重新开始？

[看四秒成片](../examples/Architecture/studio-demo.mp4) · [运行实验](../examples/Architecture/Studio.py) · [41.7.0 符号记录](../evidence/studio-41.7.0.json)

用户从搜索页点“拍同款”，录完改了滤镜，导出到一半杀掉 App。恢复时需要知道三件事，哪些源素材还在、哪一版编辑决定有效、上传端已经确认了哪些字节。沿着这三个问题拆创作链路，比只看一个发布按钮更容易定位损失。

## 入口和相机之间隔着哪些对象？

在 AWESearchFramework 的导入表中，可以找到 `AWEStudioComposerNewCreation`、`AWEStudioGetCreationService` 和 `AWEStudioGetPublishService`。在 AwemeCore 的导出表里，它们对应 0x23F72328、0x2173ED9C、0x1725159C。搜索模块还引用了三组配置相关类型。

| 环节 | 引用到的类型 | 可以沿什么方向继续查 |
| --- | --- | --- |
| 拍摄入口 | APCDTOCameraComposer | 拍同款入口传递了哪些场景参数 |
| 编辑 | APCDTOEditorComposer、APCDTOEditorResource、APCDTOEditorEffect | 素材引用、效果参数与时间线如何组合 |
| 草稿与发布 | AWEDraftUtils、APCDTOPublishComposer | 草稿版本和提交参数什么时候冻结 |

这些名称支持创建、编辑、发布有各自的表达方式。导入表没有 DTO 字段、持久化格式和调用顺序。尤其不能因为搜索框架能取得发布服务，就断言它自己持有相机或执行编码。

## 一帧图像怎样走到特效层？

核心库引用 `AVCaptureSession`、音视频数据输出、`CMSampleBufferGetPresentationTimeStamp` 和像素缓冲池创建接口。特效框架引用 CoreVideo 的 Metal 纹理转换接口，并导出 `bef_effect_process_texture`。这些能力能组成如下教学路径。

```text
视频样本 → 读显示时间 → 像素缓冲映射为纹理 → 应用效果 → 预览
                                                └→ 录制或导出
音频样本 → 保留采集时间 ─────────────────────────────→ 对齐时间线
```

按 [Apple 的采集说明](https://developer.apple.com/documentation/AVFoundation/AVCaptureVideoDataOutput)，采集输出允许应用处理帧。[丢帧技术说明](https://developer.apple.com/library/archive/technotes/tn2445/_index.html)特别提醒不要长时间持有采集缓冲。以 30 fps 为例，帧间隔约 33.3 ms，若单个串行处理阶段每帧都要 45 ms，持续排队会让预览越来越落后。预览可以倾向显示新帧，离线导出则要保留时间线的完整性。仅有纹理转换接口无法证实整条链路实现了零拷贝。

### 调节美颜和切换滤镜是同一个操作吗？

对 EffectSDKFramework 的导出名分组，有个很具体的区别。

| 导出后缀，公共前缀为 `bef_effect_composer_` | 教学解释 |
| --- | --- |
| set_nodes、replace_nodes、remove_nodes | 选择、替换或撤掉一组效果 |
| update_node | 在已有节点上修改参数 |
| check_node_exclusion | 检查候选效果之间是否互斥 |
| query_preload_nodes、cancel_preload_nodes | 查询或取消准备中的节点资源 |

例如用户从滤镜 A 迅速切到 B，B 已显示后 A 才下载完成。应核对当前选择代次，再决定能否把 A 挂回效果链。调强度时可以只更新参数。名称能证明接口存在，无法确认每次拖动滑杆到底重建了多少资源。

## 草稿保存决定，成片保存结果

核心库引用 `AVMutableComposition`、`AVAssetReader` 与 `AVAssetWriter`。特效框架也引用 `AVAssetExportSession`、VideoToolbox 编码接口和来自 TTFFmpeg 的解码接口。这些可能是不同路径的能力，不能将它们全都串成一次导出的固定步骤。[火山引擎公开的拍摄编辑 SDK](https://docs.volcengine.com/docs/intelligent-video-creation-sdk/basic-shooting-and-editing-2?lang=zh)可用于对照产品边界。

本仓库的实验把两条编辑决定先写入 JSON，再从磁盘读取，使用 FFmpeg 截取并应用饱和度变化。素材来自[已有演示视频](../examples/FeedPager/MEDIA.md)，处理后的无声样片沿用其中的素材许可。

| 片段 | 源时间范围 | 输出时间范围 | 效果 |
| --- | --- | --- | --- |
| 海岸 | 0.4 至 2.4 秒 | 0 至 2 秒 | 饱和度 0 |
| 咖啡 | 0.1 至 2.1 秒 | 2 至 4 秒 | 饱和度 1.2 |

每段先减去自己的起始时间，统一为 25 fps、360 × 640，再拼接。第 49 帧的播放时间应为 1.96 秒，第 50 帧是 2.00 秒。脚本逐帧核对了全部 100 个时间戳。文件能打开并不足以发现剪切点多了一帧或少了一帧的问题。

## 上传成功之后还可能重复发布

[公开上传 SDK](https://docs.volcengine.com/docs/video_on_demand/SDKOverview?lang=en)提供分片上传能力。这里用本地 SQLite 代替接收端，刻意让“接收端已写入”和“客户端已知道结果”分离。每个阶段有自己的恢复依据。

1. **导出阶段。** 原素材与编辑参数决定成片，导出半成品不能直接发布。修改时间线后应换版本。本实验从完整草稿重新导出，没有实现编码中途续接。
2. **传输阶段。** 这次导出的 H.264 文件为 217,037 字节，按 32 KiB 切成 7 片。第 0 片提交后关库，重开查询已保存片号，只补后 6 片，顺序拼接后与源文件逐字节相等。分片身份由成片摘要和片号共同决定。
3. **发布阶段。** 用同一个草稿版本重复提交同一成片，两次取得相同作品 ID，最终只有一行记录。若同版本提交另一份成片则明确拒绝。真实产品若允许重复发布同一个草稿，应该给每次独立发布意图分配不同的幂等键。

在仓库根目录执行 `python3 examples/Architecture/Studio.py`，需要 FFmpeg、libx264 和 ffprobe。默认使用临时目录，可传一个不存在的 MP4 路径保留结果。文件大小会随编码版本变化。实验没有开启相机、运行抖音特效引擎、访问发布接口或上传到外部服务。

复核时可在解包后的 `Payload/Aweme.app` 下运行以下命令。

```sh
xcrun dyld_info -imports Frameworks/AWESearchFramework.framework/AWESearchFramework | grep -E 'AWEStudioGet|APCDTO(Camera|Editor|Publish)|AWEDraftUtils'
xcrun dyld_info -exports Frameworks/EffectSDKFramework.framework/EffectSDKFramework | grep -E 'composer_(update_node|check_node_exclusion|replace_nodes)|process_texture'
```

[上一章 · Lynx 与资源](lynx-41.7.0.md) · [回到目录](../README.md)
